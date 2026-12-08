# Evidencia: cambio visual real desplegado por Jenkins

Demostración simple y directa de que el pipeline no solo corre pruebas:
reconstruye la aplicación real y la redespliega en Producción. Para
probarlo de la forma más clara posible, se hizo un cambio puramente
visual (un texto del encabezado público) y se verificó que, después de
que Jenkins termina el pipeline, ese cambio se ve en la página pública
real.

## El cambio

- **Commit:** `c84bbb0`
- **Archivo:** `frontend/src/components/Header.tsx`
- **Cambio:** el texto del encabezado público (visible arriba de
  cualquier página del sitio) pasó de `"Carta Digital"` a
  `"Carta Digital - Edicion 2026"`.
- **Por qué este cambio y no otro:** es un cambio mínimo, inocuo, y
  100% visible a simple vista en la página pública — ideal para
  demostrar en vivo que el pipeline realmente reconstruye el frontend
  (`npm run build:frontend`, Vite) y lo sirve desde una instancia nueva
  del Auto Scaling Group, no solo corre `npm test`.

## Qué se espera que pase

1. Jenkins detecta el commit `c84bbb0` (polling de SCM, cada ~2 minutos).
2. El pipeline corre: instala dependencias, compila (incluye el build
   de Vite con el texto nuevo), corre los 25 tests, pasa `npm audit`,
   corre OWASP Dependency-Check (informativo), y despliega a
   Producción reemplazando las instancias del Auto Scaling Group una
   por una.
3. Una vez que `scripts/deploy.sh` confirma la versión `c84bbb0` como
   sana en el Load Balancer, la página pública debe mostrar
   **"Carta Digital - Edicion 2026"** en el encabezado.

## Verificación

_(completar con el build real y una captura/confirmación de la página
pública una vez que termine de correr)_

- **Build de Jenkins:** `__PENDIENTE__`
- **Resultado:** `__PENDIENTE__`
- **Confirmación visual:** `__PENDIENTE__` (ej. `curl` a la página
  pública mostrando el texto nuevo, o una captura de pantalla)
