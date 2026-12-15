# canopy-respaldos (repositorio PRIVADO del dueño)

Este repositorio existe para el respaldo nocturno de la base de datos del café, el de las fotos del menú y el ensayo
en pruebas. Debe ser **privado** y **no** debe conectarse a sesiones de asistentes de IA.

Contenido (copiado de `ops/backup/` del repositorio de desarrollo; actualícelo solo cuando
`docs/RESPALDOS.md`, `docs/ACTIVACION-RESPALDO-Y-CHAT.md` o `docs/PRUEBAS.md` lo indiquen):

- `.github/workflows/respaldo.yml`: «Respaldo nocturno», la **base de datos** todas las noches (02:17) y con el
  botón "Run workflow". Ya no copia las fotos: una foto rechazada no deja la noche sin copia de la base.
- `.github/workflows/respaldo-fotos.yml`: «Respaldo de fotos», las **fotos del menú** (y las facturas de gastos cuando
  existan las llaves S3) todas las noches (01:47) y con el botón. Baja solo las fotos nuevas o cambiadas, y cada 7 días
  cada una de nuevo. Dice «fotos: completas», «incompletas (N de M)» u «omitidas»; nunca «completas» si falta una, ni
  la noche en que desaparecen de Storage muchas fotos de golpe («ya no está en Storage»). Si no son completas, la
  corrida queda en rojo; la de la base no cambia.
- `.github/workflows/comprobar-conexion.yml`: "Comprobar la conexión (sin respaldo)": revisa los secretos sin
  mostrarlos y entra como `canopy_backup` para mirar sus permisos; no copia nada. Úselo después de cambiar
  `CANOPY_DB_URL`.
- `backup.sh`: las dos partes del respaldo (base: copia, prueba de restauración de filas, contenido y permisos,
  cifrado, subida y la fila en la base; fotos: copia de lo nuevo, comprobada, cifrada y subida).
- `restore-stub.sql`: imitación mínima de Supabase para la prueba de restauración.
- `.github/workflows/ensayo-pruebas.yml`, `ensayo.sh`, `anonimizar.sql`: "Ensayo en pruebas" (solo con el botón):
  copia anonimizada de producción y ensayo del reinicio operativo y de las migraciones sobre ella. Destino normal:
  `desechable`, una base temporal dentro del trabajo que desaparece al terminar (no hace falta proyecto de pruebas ni
  secretos nuevos; decisión del dueño, 2026-10-14). Destino `proyecto-pruebas`: un proyecto de Supabase de PRUEBAS, si
  algún día existe (secretos `STAGING_DB_URL` y `STAGING_PIN`). `restore-stub.sql` también sirve aquí: hace que la
  base desechable se parezca a Supabase.

Instalación paso a paso: `docs/RESPALDOS.md` y `docs/PRUEBAS.md` del repositorio de desarrollo; el cambio al respaldo
en dos partes: `docs/ACTIVACION-RESPALDO-Y-CHAT.md`. Secretos y variables que usan los respaldos: comentario al
comienzo de `respaldo.yml` y de `respaldo-fotos.yml` (no hace falta ninguno nuevo). Contraseñas y llaves van solo en
**Settings → Secrets and variables → Actions**, nunca en archivos de este repositorio.

Cada corrida deja un **resumen** con lo verificado:

- «Respaldo nocturno»: `restauración verificada: …`, `base: verificada (…)`, la línea `fotos: …` que lleva la fila y
  `anotado: base: verificada …`. La copia cifrada está abajo, en **Artifacts** (`respaldo-cifrado`, 14 días).
- «Respaldo de fotos»: `fotos: completas (… de …; …)` (o `incompletas`, u `omitidas`) y `listo: canopy-fotos-….tar.age`.
  La copia cifrada está en **Artifacts** (`fotos-cifradas`, 14 días). Las fotos y las facturas se recuperan en la
  computadora con `ops/backup/restore-fotos.sh` y la llave (también de otra fecha, con `--hasta AAAA-MM-DD`).
