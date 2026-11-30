# Capa de seguridad con Cloudflare (Workers)

Capa de seguridad en el borde (edge) delante de Producción (el Application
Load Balancer, ver `docs/infraestructura-load-balancer-auto-scaling.md`),
pedida como parte de la 4ta entrega. No usa un dominio propio: se despliega
en un subdominio gratis `*.workers.dev`.

## Qué protege

1. **Protección DDoS / anti-bot de red**: automática en Cloudflare para
   todo el tráfico que pasa por su infraestructura, incluido un Worker en
   `workers.dev`. No requiere configuración.
2. **WAF ligero** (`security-proxy.js`): bloquea patrones típicos de SQL
   Injection y XSS en la URL, el query string y el body de la petición
   antes de que lleguen al servidor real.
3. **Rate limiting por IP** (Workers KV): 180 peticiones/minuto por IP en
   rutas dinámicas, y un límite más estricto (10/minuto) en `/login` para
   mitigar fuerza bruta. Los activos estáticos (`/css`, `/js`,
   `/vendors`, `/img`, `/imagenes`, `/fonts`) no cuentan para este
   límite — una sola página de menú carga 15-20 de estos archivos, y
   contarlos agotaba la cuota en pocos clics.
4. **Bloqueo de herramientas de escaneo conocidas** por User-Agent
   (sqlmap, nikto, nmap, masscan, acunetix, nessus, dirbuster, gobuster,
   wpscan).
5. **Reverse proxy transparente** hacia el origen real: todo lo que pasa
   los filtros anteriores se reenvía a `http://52.0.165.26` tal cual.

## Despliegue (vía dashboard, sin CLI)

1. Entra a [dash.cloudflare.com](https://dash.cloudflare.com) → **Workers & Pages** → **Create** → **Create Worker**.
2. Ponle un nombre (ej. `carta-digital-security`) → **Deploy** (esto crea un worker "Hello World" de placeholder).
3. Click en **Edit code** → borra todo → pega el contenido de `security-proxy.js`.
4. Crea el KV Namespace que usa el rate limiting:
   - **Storage & Databases** → **KV** → **Create a namespace** → nómbralo `RATE_LIMIT_KV` → **Add**.
5. Vuelve al Worker → **Settings** → **Variables and Secrets** (o **Bindings**, según la versión del dashboard) → **KV Namespace Bindings** → **Add binding**:
   - Variable name: `RATE_LIMIT_KV`
   - KV namespace: el que creaste en el paso 4.
6. **Save and deploy**.
7. Tu URL pública queda como `https://carta-digital-security.<tu-usuario>.workers.dev` — pruébala, debe mostrar la app igual que `http://52.0.165.26`.

## Cómo demostrarlo

- **WAF**: `curl "https://<tu-worker>.workers.dev/restaurante/1?id=1' OR '1'='1"` → debe responder `403`.
- **Rate limiting**: hacer ~15 peticiones rápidas a `/login` desde el
  mismo IP → las últimas deben responder `429`.
- **Bot blocking**: `curl -A "sqlmap/1.7"  https://<tu-worker>.workers.dev/` → `403`.
- **DDoS/anti-bot de red**: no se "demuestra" con una petición — se
  explica que es la capa automática de la red de Cloudflare, activa
  para todo el tráfico que entra por el Worker.

## Limitaciones conocidas (para mencionar si pregunta el profesor)

- El plan gratis de Workers KV tiene una cuota diaria de escrituras
  (1,000/día) — de sobra para una demo de clase, pero no para tráfico
  real alto. En producción real se usaría el WAF nativo de Cloudflare
  (requiere tener el dominio como "zona" en Cloudflare) en vez de este
  WAF hecho a mano en el Worker.
- La conexión Worker → origen (el ALB) va por HTTP plano. El tramo
  cliente → Worker sí es HTTPS (Cloudflare lo da gratis en
  `workers.dev`). Es el mismo modelo que "SSL flexible" de Cloudflare.
  Ver la sección siguiente para el detalle de por qué, y qué haría
  falta para pasar a "Full (strict)".

## DNS / proxy / TLS hacia el origen — estado y limitación conocida

La pauta de la 4ta entrega pide Cloudflare con "DNS/proxy/TLS-to-origin
documentado". Esto se documenta en dos partes: lo que existe hoy, y lo
que falta (y por qué) para el modelo completo de Cloudflare con DNS
proxied + TLS "Full (strict)".

### Modelo actual (sin dominio propio)

```
Navegador  --HTTPS-->  Worker (*.workers.dev)  --HTTP-->  ALB  --HTTP-->  instancias EC2
           (TLS que da Cloudflare gratis)      (sin cifrar)   (sin cifrar, dentro de la VPC)
```

- El tramo navegador → Worker es HTTPS automático: Cloudflare termina
  TLS para cualquier Worker en `*.workers.dev`, sin configuración.
- El tramo Worker → origen (`fetch()` dentro de `security-proxy.js`)
  usa `http://carta-digital-alb-....elb.amazonaws.com` (ver `ORIGIN` en
  `security-proxy.js`). Esto es equivalente al modo **"SSL flexible"**
  de Cloudflare: el cliente está protegido, pero el tramo final no va
  cifrado.
- No existe una configuración de "modo de cifrado SSL/TLS" (Off /
  Flexible / Full / Full strict) que se pueda ajustar aquí, porque esa
  opción es una propiedad de una **zona** de Cloudflare (un dominio con
  DNS proxied, nube naranja) — un Worker suelto en `workers.dev` no
  tiene zona ni registro DNS proxied asociado, así que esa perilla
  simplemente no existe en este modelo.

### Qué se necesitaría para "Full (strict)" (TLS real de punta a punta)

1. **Un dominio propio** agregado como zona en Cloudflare (nameservers
   apuntando a Cloudflare). Hoy el proyecto no cuenta con uno — se
   evaluó conseguir uno solo para esta demo y se decidió no hacerlo
   (dominios de pago; Cloudflare Registrar no ofrece gratuitos).
2. Un registro DNS **proxied** (nube naranja) en esa zona, ej.
   `carta.midominio.com` tipo `CNAME`/`A` apuntando al ALB.
3. Un **certificado de Origen de Cloudflare** (Origin CA, gratis, 15
   años de validez, emitido desde SSL/TLS → Origin Server en el
   dashboard), importado a AWS Certificate Manager
   (`aws acm import-certificate`) y asociado a un **listener
   HTTPS:443 nuevo en el ALB** (el security group del ALB ya deja 443
   abierto desde internet, ver `scripts/aws/setup-load-balancer-asg.sh`;
   solo falta el listener).
4. Cambiar el modo de cifrado de la zona a **Full (strict)** — ahí
   Cloudflare exige que el origen presente un certificado válido (el
   Origin CA de Cloudflare cuenta como válido para este propósito) y
   cifra también el tramo Cloudflare → ALB.
5. Mover el `fetch()` del Worker (o, más simple, el propio registro DNS
   proxied con un Route del Worker sobre esa zona) a `https://` en vez
   de `http://`.

### Por qué queda así por ahora

Se decidió, como parte del alcance de este proyecto académico, no
adquirir un dominio solo para habilitar este tramo — queda documentado
como limitación conocida y como la ruta exacta a seguir si en el futuro
se dispone de un dominio. La protección de red de Cloudflare (DDoS,
anti-bot, WAF del Worker, rate limiting) sigue aplicando igual sobre
todo el tráfico independientemente de este modo de cifrado.
