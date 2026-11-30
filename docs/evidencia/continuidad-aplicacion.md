# Evidencia: continuidad de la aplicación (failover del Load Balancer)

Demostración controlada de que la arquitectura de Load Balancer + Auto
Scaling Group (ver `docs/infraestructura-load-balancer-auto-scaling.md`)
mantiene el servicio disponible cuando se saca de servicio una instancia
sana, sin intervención manual y sin downtime observable para el cliente.

## Método

1. Se arrancó un monitor que hace `GET /api/restaurantes` (ruta dinámica,
   consulta real a PostgreSQL, sin cachear) directo contra el DNS del
   Application Load Balancer
   (`carta-digital-alb-66064109.us-east-1.elb.amazonaws.com`) cada **2
   segundos**, registrando timestamp UTC, código HTTP y tiempo de
   respuesta en `continuidad-aplicacion.log` (archivo completo en esta
   misma carpeta).
2. Con el monitor ya corriendo y estable, se sacó de servicio **una** de
   las dos instancias `InService` del Auto Scaling Group
   (`carta-digital-asg`) con el mismo mecanismo que usa
   `scripts/deploy.sh` para el reemplazo gradual:
   ```
   aws autoscaling terminate-instance-in-auto-scaling-group \
     --instance-id i-00d5e716883947606 \
     --no-should-decrement-desired-capacity
   ```
   (`--no-should-decrement-desired-capacity` le dice al ASG que debe
   lanzar una instancia de reemplazo para mantener la capacidad deseada,
   en vez de simplemente quedarse con una instancia menos).
3. Se siguió el estado del Target Group (`aws elbv2
   describe-target-health`) y del Auto Scaling Group hasta que la
   instancia de reemplazo quedó `healthy`, sin detener el monitor en
   ningún momento.

## Cronología real (UTC, 2026-11-30)

| Hora (UTC) | Evento |
|---|---|
| 02:29:06 | Monitor arrancado — primera petición, `200 OK` |
| 02:30:48 | `terminate-instance-in-auto-scaling-group` sobre `i-00d5e716883947606` (una de las 2 instancias sanas) |
| 02:30:48 – 02:31:3x | `i-00d5e716883947606` pasa a `draining` en el Target Group (deja de recibir conexiones nuevas, pero el tráfico sigue fluyendo por la otra instancia, `i-04f01c47df4e82924`, que nunca dejó de estar `healthy`) |
| ~02:31:1x | El ASG lanza la instancia de reemplazo, `i-09acd4f26e94b51ef` |
| 02:33:37 | `i-09acd4f26e94b51ef` confirmado `healthy` en el Target Group — el ASG vuelve a tener 2 instancias sanas |
| 02:35:42 | Última petición del monitor, `200 OK` — monitor detenido manualmente (ya con el objetivo cumplido; la instancia vieja seguía en `draining`/`terminating` por el *connection draining* normal del ALB, lo cual no afecta a clientes nuevos) |

**Ventana de reemplazo** (desde que se pide terminar la instancia hasta
que la de reemplazo queda sana): **≈2 minutos 49 segundos**.

## Resultado

```
Total de peticiones registradas: 169
Peticiones con código distinto de 200: 0
```

**Cero caídas.** Ninguna de las 169 peticiones (una cada 2 segundos,
durante ~6 minutos y medio, cubriendo todo el ciclo completo:
antes/durante/después del reemplazo) recibió un código de error ni quedó
sin respuesta. Durante los ~2m49s en que una de las dos instancias
estuvo fuera de servicio (`draining` → `terminating`) y su reemplazo
todavía no estaba listo, **toda** la carga fue atendida por la única
instancia que seguía sana (`i-04f01c47df4e82924`) — exactamente el
comportamiento esperado de un Load Balancer con Auto Scaling Group
cuando hay más de una instancia `InService`.

Extracto del log alrededor del momento de la terminación (archivo
completo: `continuidad-aplicacion.log`):

```
2026-11-30T02:30:44.968Z 200 0.273394
2026-11-30T02:30:47.315Z 200 0.268025
2026-11-30T02:30:49.653Z 200 0.275170   <- instancia terminada ~1s antes
2026-11-30T02:30:52.013Z 200 0.270244
2026-11-30T02:30:54.349Z 200 0.266782
2026-11-30T02:30:56.689Z 200 0.283773
2026-11-30T02:30:59.032Z 200 0.380834
2026-11-30T02:31:01.487Z 200 0.282279
...
2026-11-30T02:33:33.928Z 200 0.271939
2026-11-30T02:33:36.265Z 200 0.268574   <- instancia nueva healthy ~1s después
2026-11-30T02:33:38.603Z 200 0.269734
2026-11-30T02:33:40.945Z 200 0.271361
```

## Estado final verificado

```
i-00d5e716883947606   Terminating   (saliendo, drenaje normal)
i-04f01c47df4e82924   InService     healthy
i-09acd4f26e94b51ef   InService     healthy
```

El Auto Scaling Group vuelve a su capacidad deseada (2 instancias
sanas) sin que nadie haya tenido que intervenir manualmente más allá de
la orden inicial de terminar la instancia — el ASG decide, lanza y
registra la instancia de reemplazo por sí solo.
