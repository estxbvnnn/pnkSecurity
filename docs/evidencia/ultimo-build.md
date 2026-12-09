# Último build de Jenkins

- **Build:** #26
- **Commit construido:** a8c0e5eccdf54706d41ab2ab4a8bffa299a00033
- **Fecha (hora de Chile):** 09-12-2026 15:57:10
- **Job:** carta-digital-pipeline
- **URL del build:** null

## Tiempo por etapa

| Etapa | Estado | Duración | Nota |
| --- | --- | --- | --- |
| Checkout | OK | 3 s |  |
| Instalar dependencias | OK | 16 s |  |
| Build | OK | 19 s |  |
| QA: pruebas funcionales | OK | 20 s |  |
| Seguridad: npm audit | OK | 3 s |  |
| Seguridad: OSV-Scanner | OK | 4 s |  |
| Seguridad: OWASP Dependency-Check | Advertencia | 49 s |  |
| Aprobación manual para Producción | OK | 3 s | incluye la espera de una persona |
| Despliegue a Producción | OK | 3 min 10 s |  |
| Registrar build | En curso | 329 ms |  |
| Total del build |  | 5 min 11 s | sin la espera de aprobación: 5 min 7 s |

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
| Rate limiting de login (equivalente VUL-20) | 1 | OK | 0 | 3.288 s |
| Panel de administración | 4 | OK | 0 | 2.74 s |
| Autenticación y control de acceso | 6 | OK | 0 | 2.361 s |
| Ventas: estado de pedido y panel General | 3 | OK | 0 | 2.155 s |
| API pública (carta) | 6 | OK | 0 | 0.896 s |
| Carrito y checkout | 5 | OK | 0 | 0.605 s |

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
