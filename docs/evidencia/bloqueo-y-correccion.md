# Evidencia: bloqueo y corrección (4ta entrega)

Demostración de que el pipeline de Jenkins **rechaza automáticamente** un
despliegue que incumple un control de seguridad, y que **lo acepta** una
vez corregido.

El control que se viola es el filtro obligatorio real del pipeline
(`Jenkinsfile`, etapa "Seguridad: npm audit (filtro principal)"):

```
npm audit --omit=dev --audit-level=high
```

## 1. Commit que bloquea el pipeline

- **Commit:** `9ec1f679b47a99e7b7d5a07ca10cef55e1da69e2`
- **Mensaje:** `fix: downgrade de multer a 1.4.3`
- **Cambio:** `package.json` — `"multer": "2.5.0"` → `"multer": "1.4.3"`
  (y `package-lock.json` regenerado).
- **Por qué es una vulnerabilidad real:** `multer@1.4.3` depende de una
  versión de `busboy`/`dicer` con una falla de severidad **high**
  conocida y publicada: [GHSA-wm7h-9275-46v2](https://github.com/advisories/GHSA-wm7h-9275-46v2)
  ("Crash in HeaderParser in dicer").
- **Build de Jenkins:** `#45` (job `carta-digital-pipeline`)
- **Resultado:** `FAILURE`

### Qué pasó en el pipeline (build #45)

| Etapa | Resultado |
|---|---|
| Checkout | OK |
| Instalar dependencias (`npm ci`) | OK |
| Build | OK |
| QA: pruebas funcionales (`npm test`) | **PASS** — 6 suites, 24 tests, 24 passed |
| Seguridad: npm audit (filtro principal) | **FALLÓ** — 3 vulnerabilidades high |
| Seguridad: OWASP Dependency-Check | *Skipped due to earlier failure(s)* |
| Despliegue a Producción | *Skipped due to earlier failure(s)* |
| Resultado final | **FAILURE** (exit code 1) |

Esto confirma que el bloqueo ocurre específicamente por la vulnerabilidad
de la dependencia, y no por un problema funcional: los 24 tests de Jest
siguen pasando igual con `multer@1.4.3` (la etapa de QA quedó en verde),
y el pipeline nunca llega a desplegar nada a Producción.

Salida real de la etapa de npm audit:

```
+ npm audit --omit=dev --audit-level=high
# npm audit report

dicer  *
Severity: high
Crash in HeaderParser in dicer - https://github.com/advisories/GHSA-wm7h-9275-46v2
fix available via `npm audit fix --force`
Will install multer@2.5.0, which is a breaking change
node_modules/dicer
  busboy  <=0.3.1
  Depends on vulnerable versions of dicer
  node_modules/busboy
    multer  <=2.2.0
    Depends on vulnerable versions of busboy
    node_modules/multer


3 high severity vulnerabilities

To address all issues (including breaking changes), run:
  npm audit fix --force
```

```
Stage "Seguridad: OWASP Dependency-Check (MITRE/NVD)" skipped due to earlier failure(s)
Stage "Despliegue a Producción" skipped due to earlier failure(s)
Pipeline FALLÓ (QA o npm audit) — NO se despliega a Producción. Revisar los logs de la etapa que falló.
ERROR: script returned exit code 1
Finished: FAILURE
```

El log completo del build #45 queda archivado en Jenkins (consola del
job, build #45) y como artefacto (`junit.xml`, evidencia de que QA pasó
antes del corte).

## 2. Commit de corrección

- **Commit:** `b3c80df2146ca9c0b6ca4a621d7573a10a9ffbd5`
- **Mensaje:** `fix: revertir multer a la version 2.5.0 (sin la vulnerabilidad de dicer/busboy)`
- **Cambio:** `package.json` — `"multer": "1.4.3"` → `"multer": "2.5.0"` (y `package-lock.json` regenerado).
- **Build de Jenkins:** `#48` (job `carta-digital-pipeline`)
- **Resultado:** `UNSTABLE` (no `FAILURE` — ver nota sobre Dependency-Check abajo)

### Qué pasó en el pipeline (build #48)

| Etapa | Resultado |
|---|---|
| Checkout | OK |
| Instalar dependencias (`npm ci`) | OK |
| Build | OK |
| QA: pruebas funcionales (`npm test`) | **PASS** — 6 suites, 24 tests, 24 passed |
| Seguridad: npm audit (filtro principal) | **PASS** — `found 0 vulnerabilities` |
| Seguridad: OWASP Dependency-Check | **UNSTABLE** — CVEs preexistentes de CVSS≥9 en `ejs@3.1.10` ([CVE-2023-29827](https://nvd.nist.gov/vuln/detail/CVE-2023-29827), 9.8) y `vite@5.4.11` ([GHSA-587h-7wmj-h5pm](https://github.com/advisories/GHSA-587h-7wmj-h5pm), 10.0). Por diseño del pipeline, esta etapa **no bloquea** el despliegue (el filtro obligatorio es npm audit); solo deja el reporte como evidencia. |
| Despliegue a Producción | **SUCCESS** |
| Resultado final | **UNSTABLE** (amarillo/naranja, no rojo) |

Salida real de la etapa de npm audit:

```
+ npm audit --omit=dev --audit-level=high
found 0 vulnerabilities
```

### Despliegue real a producción (rolling, sin downtime)

`scripts/deploy.sh produccion b3c80df2146ca9c0b6ca4a621d7573a10a9ffbd5`
reemplazó las dos instancias del Auto Scaling Group **una por una**,
verificando la salud en el Load Balancer y la versión real (vía SSH a
`/health`) de cada instancia nueva antes de seguir con la siguiente:

```
-- Reemplazando instancia i-03713077775285218 --
   Instancia nueva: i-00d5e716883947606 -- esperando que quede healthy...
   OK: i-00d5e716883947606 healthy.
   Version confirmada en i-00d5e716883947606: b3c80df2146ca9c0b6ca4a621d7573a10a9ffbd5
-- Reemplazando instancia i-0a814f4556f7f12fd --
   Instancia nueva: i-04f01c47df4e82924 -- esperando que quede healthy...
   OK: i-04f01c47df4e82924 healthy.
   Version confirmada en i-04f01c47df4e82924: b3c80df2146ca9c0b6ca4a621d7573a10a9ffbd5

=============================================================================
 Despliegue de 'b3c80df2146ca9c0b6ca4a621d7573a10a9ffbd5' a [produccion] completado y verificado en todas las instancias.
=============================================================================
```

```
Pipeline con advertencias (ver OWASP Dependency-Check) — se desplegó igual porque el filtro obligatorio (npm audit) pasó.
Finished: UNSTABLE
```

## Conclusión

El par de commits `9ec1f67` → `b3c80df` demuestra, con evidencia real de
dos corridas de Jenkins (build #45 y build #48), que el pipeline:

1. **Bloquea automáticamente** un cambio que introduce una dependencia con
   una vulnerabilidad de severidad high conocida, sin llegar nunca a tocar
   Producción (build #45, `FAILURE`).
2. **Despliega automáticamente** una vez que la vulnerabilidad se corrige,
   reemplazando las instancias de Producción de forma gradual (rolling) y
   verificando la versión real en cada una antes de continuar (build #48,
   `UNSTABLE` por hallazgos preexistentes no relacionados y no bloqueantes
   de Dependency-Check, pero con despliegue `SUCCESS`).
