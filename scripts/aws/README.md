# Scripts de AWS — guía rápida

Para correr en **AWS CloudShell**. Documentación completa:
[`docs/infraestructura-load-balancer-auto-scaling.md`](../../docs/infraestructura-load-balancer-auto-scaling.md)
y el manual en PDF (`docs/manual-implementacion.pdf`). Esto es solo el resumen
para llegar y usar.

## ¿Se perdió el acceso a la cuenta/lab de AWS? → `bootstrap-full.sh`

Si la cuenta anterior quedó inaccesible (sesión de AWS Academy vencida o
reseteada) y hay que reconstruir **todo** de cero (RDS, Load Balancer, Auto
Scaling y Jenkins) en una cuenta nueva y vacía, usá este único script en vez
de los pasos de abajo uno por uno:

```bash
git clone --branch carta-digital-nodejs --single-branch \
  https://github.com/estxbvnnn/pnkSecurity.git
cd pnkSecurity
chmod +x scripts/aws/bootstrap-full.sh
./scripts/aws/bootstrap-full.sh
```

No hace falta exportar nada: genera contraseñas/secretos aleatorios solos y
los imprime al final (y los deja guardados en
`$HOME/carta-digital-deploy-info.txt` dentro de CloudShell — no se pierden
aunque se cierre la pestaña). Tarda unos 10-15 minutos en total (la mayor
parte esperando a RDS y a que Jenkins termine de instalarse solo).

Qué hace de punta a punta: security groups, key pair nueva (el .pem queda en
`$HOME`, es la única forma de entrar por SSH de ahora en adelante), RDS
Multi-AZ con el esquema y los datos reales ya cargados, una instancia de
Jenkins completamente configurada (usuario admin, las 6 credenciales del
`Jenkinsfile`, y el job `carta-digital-pipeline` apuntando a este repo), y el
Load Balancer + Auto Scaling Group de siempre.

Qué sigue siendo manual después: actualizar el `ORIGIN` del Worker de
Cloudflare al DNS nuevo del ALB, confirmar en la UI de Jenkins que el job y
las credenciales quedaron bien (el script imprime exactamente qué revisar),
y lanzar el primer build. El detalle completo de cada paso, qué hacer si algo
no se automatizó solo, y por qué está armado así, está en los comentarios al
principio de `bootstrap-full.sh` — leelos antes de correrlo.

**Importante:** este script no se pudo probar de punta a punta contra una
cuenta de AWS real durante su creación (se armó y se verificó por partes —
sintaxis, y la sustitución de variables dentro de los heredocs anidados,
renderizando el user-data con valores de prueba). Es razonablemente probable
que la primera corrida real necesite algún ajuste chico, igual que pasó con
`migrate-to-rds.sh` y `setup-load-balancer-asg.sh` la primera vez. Si algo
falla, pegá el error tal cual (y si es de la instancia de Jenkins, el
contenido de `/var/log/user-data.log` por SSH) para poder corregirlo rápido.

## Orden de ejecución manual, paso por paso (si preferís ir controlando cada parte)

```bash
git clone --branch carta-digital-nodejs --single-branch \
  https://github.com/estxbvnnn/pnkSecurity.git
cd pnkSecurity/scripts/aws
chmod +x *.sh

# 1) Base de datos administrada (RDS) -- tarda 5-10 min
export RDS_MASTER_PASSWORD="elegí-una-contraseña-nueva"
./migrate-to-rds.sh
# anotar el RDS_ENDPOINT que imprime al final

# 2) Load Balancer + Auto Scaling Group
export DB_PASSWORD="contraseña real del usuario carta_app"
export SESSION_SECRET="el SESSION_SECRET real de produccion"
./setup-load-balancer-asg.sh
# anotar el ALB_DNS que imprime al final
```

Después de correr `setup-load-balancer-asg.sh`:

1. Migrar los datos reales (`pg_dump` / `pg_restore` desde la instancia que
   tiene la base de datos original hacia el `RDS_ENDPOINT`) — comandos
   exactos en la guía completa, sección 5 / Paso 2.
2. Pegar el `ALB_DNS` como `ORIGIN` en `cloudflare-worker/security-proxy.js`
   y volver a pegarlo en el dashboard de Cloudflare (Workers & Pages →
   `carta-digital-security` → Edit code → Deploy) — paso manual, no hay
   forma de automatizarlo desde acá.

## Desplegar una nueva versión (`deploy.sh`)

Este es el mecanismo real que usa el pipeline de Jenkins (etapa
"Despliegue a Producción" del `Jenkinsfile`) — no hace falta correrlo a
mano salvo para probar algo puntual o para un rollback:

```bash
export DB_HOST="<endpoint-rds>"               # mismo endpoint de siempre
export DB_PASSWORD="<contraseña de carta_app>"
export SESSION_SECRET="<SESSION_SECRET real>"
./deploy.sh produccion <rama-tag-o-commit>     # ej. carta-digital-nodejs, o un SHA como b3c80df
```

Qué hace: publica una nueva versión de la Launch Template (apuntando al
`<rama-tag-o-commit>` pedido), y reemplaza las instancias del Auto
Scaling Group **una por una** — nunca todas juntas —, esperando que
cada instancia nueva quede `healthy` en el Load Balancer y confirmando
por SSH que su `/health` informa la versión correcta antes de seguir
con la siguiente. Si algo falla, el script termina con código distinto
de cero (y en Jenkins, el pipeline queda en rojo).

### Rollback de un despliegue

No existe un comando "deshacer" aparte: un rollback es simplemente
volver a desplegar una versión anterior conocida-buena con el mismo
script, pasándole el commit (o tag) al que se quiere volver:

```bash
./deploy.sh produccion <commit-sha-anterior-bueno>
```

El mismo mecanismo de reemplazo gradual aplica igual — nunca deja el
servicio sin instancias sanas mientras vuelve a la versión anterior.

### Evidencia real de este mecanismo (demo de bloqueo y corrección)

`docs/evidencia/bloqueo-y-correccion.md` documenta, con los builds reales
de Jenkins, que el pipeline **bloquea** un despliegue que incumple el
filtro de seguridad (`npm audit`) sin tocar Producción (build `#45`,
commit `9ec1f67`), y que **despliega automáticamente** una vez corregido
(build `#48`, commit `b3c80df`), verificando la versión real en cada
instancia del Auto Scaling Group.

## Operación del día a día (`runbook.sh`)

Para lo que no es un despliegue de código (estado, reinicios, logs):

```bash
./runbook.sh estado                 # ¿está todo sano?
./runbook.sh reiniciar-app          # la app se cuelga -> reinicia el contenedor
./runbook.sh reemplazar-instancias  # problema a nivel instancia -> reemplazo sin downtime
./runbook.sh parar                  # apaga la capacidad extra (no la instancia principal)
./runbook.sh iniciar                # vuelve a prender la capacidad extra
./runbook.sh logs                   # últimos logs de la app
```

## ⚠️ Si subís estos scripts a OTRO lab / otra cuenta de AWS

Los scripts **no tienen bugs** — los valores por defecto que traen adentro
(`VPC_ID`, `EXISTING_INSTANCE_ID`, `EXISTING_SG_ID`, el endpoint de RDS, el
nombre del ALB) son los de **esta** cuenta puntual, porque los tomé de la
instancia real que ya existía. En una cuenta/lab distinto no van a existir
esos recursos, así que hay que **sobreescribirlos con variables de entorno**
antes de correr el script (ningún archivo necesita editarse):

```bash
export VPC_ID="vpc-xxxxxxxx"                 # VPC de la cuenta nueva
export EXISTING_INSTANCE_ID="i-xxxxxxxx"     # instancia que ya corre la app en esa cuenta
export EXISTING_SG_ID="sg-xxxxxxxx"          # security group de esa instancia
export AMI_ID="ami-xxxxxxxx"                 # AMI base (Amazon Linux 2023) de esa región
export DB_HOST="<endpoint-rds-nuevo>"        # solo necesario si NO corrés migrate-to-rds.sh de nuevo
```

Si es una cuenta totalmente nueva (sin ninguna instancia corriendo todavía),
primero hay que desplegar la app una vez por el flujo normal (Jenkins →
una instancia) para tener algo que registrar como instancia principal;
estos scripts agregan Load Balancer + Auto Scaling + RDS **sobre** una app
que ya existe, no la crean de cero.
