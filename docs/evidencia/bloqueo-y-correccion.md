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

_(completar tras el build de corrección)_

- **Commit:** `__PENDIENTE__`
- **Mensaje:** `fix: revertir multer a la version 2.5.0 (sin la vulnerabilidad de dicer/busboy)`
- **Cambio:** `package.json` — `"multer": "1.4.3"` → `"multer": "2.5.0"`.
- **Build de Jenkins:** `__PENDIENTE__`
- **Resultado:** `__PENDIENTE__`

Una vez corregido, se espera que las etapas de QA, npm audit, Dependency-Check
y Despliegue a Producción pasen todas en verde, y que `scripts/deploy.sh`
confirme la versión desplegada en cada instancia del Auto Scaling Group.
