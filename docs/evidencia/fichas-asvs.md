# Fichas de prueba de seguridad — ASVS 5.0.0 (4ta entrega)

6 fichas de prueba, cada una mapeada a un requisito concreto de OWASP ASVS
5.0.0, con una prueba automatizada real (Jest/Supertest, corre en cada
build de Jenkins — ver `Jenkinsfile`, etapa "QA: pruebas funcionales") como
evidencia reproducible. Commit de referencia: `fc9a609`.

---

## Ficha 1 — Manejo de errores sin divulgación de información interna

- **Requisito ASVS:** 16.5.1 (V16 — Security Configuration / manejo de
  errores) — la aplicación no debe revelar detalles de depuración,
  trazas de pila, ni información sensible del entorno (credenciales,
  rutas internas, mensajes nativos del motor de base de datos) en
  respuestas de error hacia el cliente.
- **Componente:** `src/middlewares/errorHandler.ts` (manejador de errores
  centralizado de Express).
- **Precondiciones:** aplicación corriendo con `NODE_ENV`/`env.isProd`
  en modo producción; existe al menos una ruta pública que depende de
  una consulta a base de datos (`GET /api/restaurantes`).
- **Datos de prueba:** un error simulado de conexión a PostgreSQL con
  un mensaje real y sensible:
  `connection to server at "db-interna.red-privada.local" (10.0.5.17), port 5432 failed: FATAL: password authentication failed for user "carta_app"`.
- **Pasos:**
  1. Forzar que la siguiente consulta a la base de datos (`pool.query`)
     falle con el mensaje de error anterior (mock de un solo uso).
  2. Forzar `env.isProd = true` (comportamiento real de producción).
  3. Hacer `GET /api/restaurantes`.
  4. Inspeccionar el cuerpo completo de la respuesta buscando la IP,
     el usuario de base de datos, y las palabras "password"/"FATAL".
  5. Repetir la misma petición sin el mock, para confirmar que el
     servicio sigue funcionando con normalidad después del fallo.
- **Resultado esperado:** `500` con un mensaje genérico
  (`"Error interno del servidor."`), sin que la IP, el usuario de BD,
  ni los textos "password"/"FATAL" aparezcan en ningún lugar del
  cuerpo de la respuesta; la siguiente petición responde `200` normal.
- **Resultado observado:** ✅ igual al esperado. Test:
  `tests/publico.test.ts` → *"un fallo de acceso a datos devuelve un
  error genérico, sin divulgar detalles internos"*.
- **Estado:** PASS.
- **Evidencia:** build de Jenkins `#48` (etapa "QA: pruebas
  funcionales", log completo archivado como `junit.xml`); commit que
  agregó la prueba: `701d6a2`/historial posterior.

---

## Ficha 2 — Registro de eventos de seguridad (logging)

- **Requisito ASVS:** 16.3.1 / V7 (Error Handling and Logging) — los
  eventos relevantes para la seguridad (intentos de autenticación,
  cambios de 2FA, acciones administrativas destructivas) deben quedar
  registrados con suficiente contexto (quién, cuándo, desde dónde, qué
  pasó), y **sin** incluir secretos (contraseñas, códigos 2FA, tokens).
- **Componente:** `src/utils/logSeguridad.ts` (`registrarEvento`),
  usado desde `src/controllers/authController.ts` y
  `src/controllers/seguridadController.ts`.
- **Precondiciones:** aplicación corriendo con salida estándar
  capturable (stdout/stderr — en Docker, `docker compose logs`).
- **Datos de prueba:** un login válido (`admin@test.local` / `admin01`)
  y varios intentos de login fallidos (`admin@test.local` /
  `clave-incorrecta`).
- **Pasos:**
  1. Hacer login válido y observar la línea de log generada.
  2. Hacer login con contraseña incorrecta y observar la línea de log.
  3. Revisar el contenido de ambas líneas: deben incluir `ts`, `evento`
     (`login_exitoso`/`login_fallido`), `ip`, y el `usuarioId`/`rol` o
     `email` según corresponda — nunca la contraseña enviada.
- **Resultado esperado:** cada intento de login (exitoso o fallido)
  genera una línea `[seguridad] {...}` estructurada en JSON, con
  timestamp, tipo de evento e IP, y sin la contraseña en texto plano
  en ningún campo.
- **Resultado observado:** ✅ igual al esperado. Evidencia tomada
  directamente de la consola real del build de Jenkins (`npm test`),
  por ejemplo:
  ```
  [seguridad] {"ts":"2026-11-30T02:04:43.216Z","evento":"login_exitoso","ip":"127.0.0.1","usuarioId":1,"rol":"admin"}
  [seguridad] {"ts":"2026-11-30T02:04:45.574Z","evento":"login_fallido","ip":"127.0.0.1","email":"admin@test.local"}
  ```
  Ninguna línea de log en toda la corrida de pruebas contiene la
  contraseña (`admin01`, `clave-incorrecta`) ni ningún código 2FA.
- **Estado:** PASS.
- **Evidencia:** consola completa del build de Jenkins `#48` (etapa
  "QA: pruebas funcionales"); eventos cubiertos listados en
  `docs/OWASP.md` → sección A09.

---

## Ficha 3 — Validación server-side de entradas (independiente del cliente)

- **Requisito ASVS:** 2.2.2 / V5 (Validation, Sanitization and
  Encoding) — toda validación de negocio debe aplicarse en el
  servidor; nunca se debe confiar en que el cliente (JS en el
  navegador) haga cumplir una regla obligatoria.
- **Componente:** `src/controllers/adminController.ts` (creación de
  ítems del menú) + `src/middlewares/upload.ts`.
- **Precondiciones:** sesión de administrador autenticada; existe al
  menos una categoría válida (`categoriaId=1`).
- **Datos de prueba:** una petición `POST /admin/items` con todos los
  campos obligatorios **excepto la foto** (`nombre`, `categoriaId`,
  `precio`, `puntuacion`, token CSRF — sin archivo adjunto).
- **Pasos:**
  1. Autenticarse como admin y obtener el token CSRF del formulario.
  2. Enviar `POST /admin/items` sin archivo de foto.
  3. Verificar el código de estado y el parámetro de error en el
     `Location` de la redirección.
- **Resultado esperado:** la petición es rechazada en el servidor
  (`302` con `error=foto_requerida` en la URL de redirección),
  independientemente de que el formulario HTML del navegador también
  marque el campo como `required` — la regla real vive en el backend.
- **Resultado observado:** ✅ igual al esperado. Test:
  `tests/admin.test.ts` → *"crear un producto sin foto es rechazado (la
  foto es obligatoria al crear)"*.
- **Estado:** PASS.
- **Evidencia:** build de Jenkins `#48` (`junit.xml`); mismo patrón de
  validación server-side documentado en `docs/OWASP.md` → A04.

---

## Ficha 4 — Consultas a base de datos parametrizadas (prevención de SQL Injection)

- **Requisito ASVS:** 1.2.4 / V5.3.4 (Output Encoding and Injection
  Prevention) — toda consulta SQL que incorpore datos de entrada del
  usuario debe usar parámetros ligados (prepared statements), nunca
  concatenación o interpolación de strings.
- **Componente:** `src/models/restauranteModel.ts`
  (`obtenerRestaurantePorSlug`, `WHERE r.slug = $1`), expuesto vía
  `GET /api/restaurantes/:slug` (`src/controllers/cartaController.ts`).
- **Precondiciones:** base de datos con datos semilla (`restaurantes`,
  `direcciones`); API pública accesible sin autenticación.
- **Datos de prueba:** tres payloads clásicos de SQL injection usados
  como `slug`:
  - `' OR '1'='1`
  - `x'; DROP TABLE restaurantes; --`
  - `' UNION SELECT NULL,NULL,NULL,NULL--`
- **Pasos:**
  1. Para cada payload, hacer `GET /api/restaurantes/<payload codificado>`.
  2. Verificar que la respuesta sea siempre `404` (nunca `500` por error
     de sintaxis SQL, ni `200` con datos de otro restaurante).
  3. Después de los 3 intentos, hacer `GET /api/restaurantes` y
     confirmar que la tabla sigue intacta (el `DROP TABLE` no tuvo
     efecto) y la API responde con normalidad.
- **Resultado esperado:** cada payload se trata como un valor de texto
  literal sin coincidencias (`404` en los tres casos); la tabla
  `restaurantes` sigue existiendo y con sus datos originales.
- **Resultado observado:** ✅ igual al esperado. Test:
  `tests/publico.test.ts` → *"un slug con un payload de SQL injection
  se trata como texto literal (consulta parametrizada)"*.
- **Estado:** PASS.
- **Evidencia:** commit `fc9a609` (agrega la prueba); corrida local
  verificada sobre la base de pruebas real del Jenkins
  (`ssh ubuntu@<jenkins> ~/carta-digital-node`, `npm test` →
  `Tests: 25 passed, 25 total`) antes de pushear, y en el build de
  Jenkins subsecuente tras el push (ver Console Output del job
  `carta-digital-pipeline`).

---

## Ficha 5 — Autorización por tenant / prevención de IDOR

- **Requisito ASVS:** V8 (Authorization) — un usuario autenticado solo
  debe poder operar sobre los recursos que le pertenecen (en este
  caso, un administrador solo sobre pedidos de **su** restaurante
  activo), nunca sobre recursos de otro tenant adivinando/alterando un
  ID (Insecure Direct Object Reference).
- **Componente:** `src/controllers/ventasController.ts` +
  `src/models/pedidoModel.ts` (el `UPDATE` de estado de un pedido debe
  filtrar también por `restaurante_id`, no solo por `id`).
- **Precondiciones:** dos restaurantes con id `1` y `2`; un admin
  autenticado; un pedido existente que pertenece al restaurante `1`.
- **Datos de prueba:** el admin cambia su restaurante activo en sesión
  al `2` (`GET /admin/2`), y luego intenta `POST
  /admin/pedidos/<id-del-pedido-del-restaurante-1>/estado` con
  `estado=cancelado`.
- **Pasos:**
  1. Login como admin, activar el restaurante `2` en sesión.
  2. Insertar un pedido de prueba en el restaurante `1` con estado
     `confirmado`.
  3. Intentar cambiar su estado a `cancelado` desde la sesión parada
     en el restaurante `2`.
  4. Releer el pedido desde la base de datos y verificar su estado.
- **Resultado esperado:** el intento no tiene efecto — el pedido del
  restaurante `1` conserva su estado original (`confirmado`), aunque
  la petición HTTP en sí no falle con un error explícito (el `UPDATE`
  simplemente no afecta ninguna fila por el filtro de tenant).
- **Resultado observado:** ✅ igual al esperado. Test:
  `tests/ventas.test.ts` → *"el admin NO puede cambiar el estado de un
  pedido de OTRO restaurante (IDOR)"*. Como contraste, el mismo archivo
  prueba también el camino positivo (*"el admin puede cambiar el
  estado de un pedido de SU restaurante activo"*), confirmando que el
  filtro bloquea específicamente el cruce de tenant y no la
  funcionalidad en general.
- **Estado:** PASS.
- **Evidencia:** build de Jenkins `#48` (`junit.xml`); mismo patrón de
  autorización por tenant documentado en `docs/OWASP.md` → A01.

---

## Ficha 6 — Autenticación, gestión de sesión y fuerza bruta

- **Requisito ASVS:** V6/V7 (Authentication / Session Management) —
  credenciales verificadas de forma segura, sesión regenerada al
  autenticarse (previene *session fixation*), destruida al cerrar
  sesión, protegida con token CSRF, y con límite de intentos ante
  fuerza bruta.
- **Componente:** `src/controllers/authController.ts`,
  `src/middlewares/auth.ts`, `src/middlewares/csrf.ts`,
  `src/middlewares/rateLimiter.ts`.
- **Precondiciones:** usuario `admin@test.local`/`admin01` (rol
  `admin`) y `cliente@test.local`/`cliente01` (rol `cliente`) ya
  sembrados en la base de pruebas.
- **Datos de prueba:** credenciales válidas e inválidas, peticiones sin
  token CSRF, y 6 intentos consecutivos de login fallido desde la
  misma sesión/IP.
- **Pasos y resultados esperados/observados** (cada uno es una prueba
  independiente en `tests/auth.test.ts` y `tests/rateLimiter.test.ts`):

  | Paso | Resultado esperado | Resultado observado |
  |---|---|---|
  | Login con credenciales válidas | `200`, sesión creada, se devuelve un nuevo `csrfToken` | ✅ PASS |
  | Login con contraseña incorrecta | `401`, sin indicar si el email existe o no | ✅ PASS |
  | `POST /api/login` sin token CSRF | `403` (rechazado antes de tocar la base de datos) | ✅ PASS |
  | `GET /admin` sin sesión | `403` | ✅ PASS |
  | `GET /admin` con sesión de rol `cliente` (no `admin`) | `403` | ✅ PASS |
  | `POST /api/logout` y luego `GET /admin` | `403` (la sesión quedó destruida) | ✅ PASS |
  | 5 logins fallidos consecutivos + 1 más | el 6to intento responde `429` (bloqueado), no `401` | ✅ PASS |

- **Estado:** PASS (7/7 sub-pruebas).
- **Evidencia:** build de Jenkins `#48` (`junit.xml`); tests:
  `tests/auth.test.ts` (6 casos) y `tests/rateLimiter.test.ts` (1 caso,
  en archivo separado a propósito para no compartir el contador de
  intentos en memoria con el resto de los tests de login).

---

## Resumen

| # | Requisito ASVS | Estado |
|---|---|---|
| 1 | 16.5.1 — Manejo de errores | PASS |
| 2 | 16.3.1 — Registro de eventos de seguridad | PASS |
| 3 | 2.2.2 — Validación server-side | PASS |
| 4 | 1.2.4 — Consultas parametrizadas (SQLi) | PASS |
| 5 | V8 — Autorización / IDOR | PASS |
| 6 | V6/V7 — Autenticación y sesión | PASS |

Las 6 fichas tienen evidencia ejecutable y reproducible (Jest/Supertest),
corren automáticamente en cada build de Jenkins (etapa "QA: pruebas
funcionales"), y sus resultados quedan archivados como artefacto
(`junit.xml`) en cada corrida.
