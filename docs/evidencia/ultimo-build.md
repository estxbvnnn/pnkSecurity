# Último build de Jenkins

- **Build:** #20
- **Commit construido:** 3dd7567e044f7c80fffb4aea7456e0837b24fe2a
- **Fecha (UTC):** 2026-12-09T17:29:43Z
- **Job:** carta-digital-pipeline
- **URL del build:** null

## Tiempo por etapa

| Etapa | Estado | Duración | Nota |
| --- | --- | --- | --- |
| Checkout | OK | 2 s |  |
| Instalar dependencias | OK | 10 s |  |
| Build | OK | 12 s |  |
| QA: pruebas funcionales | OK | 20 s |  |
| Seguridad: npm audit | OK | 2 s |  |
| Seguridad: OWASP Dependency-Check | Advertencia | 13 s |  |
| Aprobación manual para Producción | OK | 10 s | incluye la espera de una persona |
| Despliegue a Producción | OK | 3 min 22 s |  |
| Registrar build | En curso | 313 ms |  |
| Total del build |  | 4 min 34 s | sin la espera de aprobación: 4 min 24 s |

## Herramientas utilizadas

| Herramienta | Versión |
| --- | --- |
| Node.js | v20.20.2 |
| npm | 10.8.2 |
| Git | 2.34.1 |
| TypeScript (tsc) | Version 5.9.3 |
| Vite | vite/5.4.11 linux-x64 node-v20.20.2 |
| Jest | 30.5.2 |
| OWASP Dependency-Check | 13.0.0 |
| Paquetes instalados (npm ci) | 637 |

## Pruebas automatizadas (por suite)

| Suite | Pruebas | Resultado | Omitidas | Tiempo |
| --- | --- | --- | --- | --- |
| Rate limiting de login (equivalente VUL-20) | 1 | OK | 0 | 2.511 s |
| Panel de administración | 4 | OK | 0 | 2.334 s |
| Autenticación y control de acceso | 6 | OK | 0 | 2.345 s |
| Ventas: estado de pedido y panel General | 3 | OK | 0 | 2.211 s |
| Carrito y checkout | 5 | OK | 0 | 0.785 s |
| API pública (carta) | 6 | OK | 0 | 0.717 s |

## npm audit (dependencias de producción)

| Severidad | Cantidad |
| --- | --- |
| Críticas | 0 |
| Altas | 0 |
| Moderadas | 0 |
| Bajas | 0 |

(El tiempo de esta última etapa y el total se cierran al terminar el build; el detalle completo está en el correo y en la consola de Jenkins.)
