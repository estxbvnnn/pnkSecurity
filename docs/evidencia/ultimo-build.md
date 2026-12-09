# Último build de Jenkins

- **Build:** #22
- **Commit construido:** 6ee72667a386a0b779141f3c99786b75fad615fa
- **Fecha (hora de Chile):** 09-12-2026 15:37:39
- **Job:** carta-digital-pipeline
- **URL del build:** null

## Tiempo por etapa

| Etapa | Estado | Duración | Nota |
| --- | --- | --- | --- |
| Checkout | OK | 3 s |  |
| Instalar dependencias | OK | 21 s |  |
| Build | OK | 23 s |  |
| QA: pruebas funcionales | OK | 23 s |  |
| Seguridad: npm audit | OK | 4 s |  |
| Seguridad: OWASP Dependency-Check | Advertencia | 5 min 54 s |  |
| Aprobación manual para Producción | OK | 4 s | incluye la espera de una persona |
| Despliegue a Producción | OK | 3 min 11 s |  |
| Registrar build | En curso | 332 ms |  |
| Total del build |  | 10 min 27 s | sin la espera de aprobación: 10 min 23 s |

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
| Rate limiting de login (equivalente VUL-20) | 1 | OK | 0 | 3.581 s |
| Autenticación y control de acceso | 6 | OK | 0 | 2.813 s |
| Panel de administración | 4 | OK | 0 | 3.405 s |
| Ventas: estado de pedido y panel General | 3 | OK | 0 | 2.507 s |
| Carrito y checkout | 5 | OK | 0 | 0.726 s |
| API pública (carta) | 6 | OK | 0 | 0.604 s |

## npm audit (dependencias de producción)

| Severidad | Cantidad |
| --- | --- |
| Críticas | 0 |
| Altas | 0 |
| Moderadas | 0 |
| Bajas | 0 |

(El tiempo de esta última etapa y el total se cierran al terminar el build; el detalle completo está en el correo y en la consola de Jenkins.)
