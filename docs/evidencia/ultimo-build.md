# Último build de Jenkins

- **Build:** #28
- **Commit construido:** 24a305eeb5b934bd97018a211deb1fe4d6ecd149
- **Fecha (hora de Chile):** 09-12-2026 16:41:24
- **Job:** carta-digital-pipeline
- **URL del build:** null

## Tiempo por etapa

| Etapa | Estado | Duración | Nota |
| --- | --- | --- | --- |
| Checkout | OK | 3 s |  |
| Instalar dependencias | OK | 15 s |  |
| Build | OK | 19 s |  |
| QA: pruebas funcionales | OK | 20 s |  |
| Seguridad: npm audit | OK | 3 s |  |
| Seguridad: OSV-Scanner | OK | 3 s |  |
| Seguridad: OWASP Dependency-Check | Advertencia | 5 min 49 s |  |
| Aprobación manual para Producción | OK | 8 s | incluye la espera de una persona |
| Despliegue a Producción | OK | 3 min 10 s |  |
| Registrar build | En curso | 350 ms |  |
| Total del build |  | 10 min 13 s | sin la espera de aprobación: 10 min 5 s |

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
| Rate limiting de login (equivalente VUL-20) | 1 | OK | 0 | 3.078 s |
| Panel de administración | 4 | OK | 0 | 2.875 s |
| Autenticación y control de acceso | 6 | OK | 0 | 2.521 s |
| Ventas: estado de pedido y panel General | 3 | OK | 0 | 2.196 s |
| API pública (carta) | 6 | OK | 0 | 0.643 s |
| Carrito y checkout | 5 | OK | 0 | 0.597 s |

## npm audit (dependencias de producción)

| Severidad | Cantidad |
| --- | --- |
| Críticas | 0 |
| Altas | 0 |
| Moderadas | 0 |
| Bajas | 0 |

## OSV-Scanner (CVE/GHSA conocidos; incluye dependencias de desarrollo)

| Severidad | Cantidad |
| --- | --- |
| Críticas | 1 |
| Altas | 3 |
| Moderadas | 19 |
| Bajas | 3 |
| Sin clasificar | 0 |
| Total de avisos únicos | 26 |

(El tiempo de esta última etapa y el total se cierran al terminar el build; el detalle completo está en el correo y en la consola de Jenkins.)
