# Respaldos de Canopy OS

## Cómo funciona

1. **Todas las noches**, en un repositorio **privado** suyo de GitHub, corren **dos trabajos independientes**
   (desde el respaldo en dos partes, D-071 y D-074: en el corte de noviembre una sola foto rechazada dejaba la noche
   sin copia de la base):
   - **«Respaldo nocturno», a las 2:17 a. m.: la base de datos, sola.** Copia los datos del café (las cuentas de
     acceso no: vea "Qué no se respalda"), **la restaura en una base de prueba desechable** y verifica tabla por tabla
     que no falte nada, la **cifra**, la guarda y la anota en la base. No depende de las fotos: con las fotos
     rechazadas, la copia de la base se hace igual. **Eso se probó solo en una copia local, con un rechazo («402»)
     simulado en las fotos** (`tests/backup/test-backup-pipeline.sh`, 5e). La parte de la base **nunca se ha probado
     contra una restricción real** del servicio: nadie sabe todavía si Supabase deja copiar la base durante un corte
     como el de noviembre (qué hacer si falla: «Uso diario», abajo).
   - **«Respaldo de fotos», a la 1:47 a. m.: las fotos del menú, aparte.** Baja **solo** las fotos nuevas o
     cambiadas (y cada 7 días una copia fresca de cada una), comprueba cada una, las **cifra** en un archivo aparte
     (`canopy-fotos-….tar.age`) y dice cómo quedó: «fotos: completas», «incompletas (N de M)» u «omitidas». Nunca
     dice «completas» si falta una, ni la noche en que desaparecen de Storage muchas fotos de golpe. Si no son
     completas, esa corrida queda en rojo; la de la base sigue igual.
   - Cada copia va a un almacenamiento externo **protegido contra borrado** (si lo tiene) y queda 14 días como archivo
     de la corrida.
   - La hora es la programada: GitHub puede atrasarla varias horas (las dos primeras corridas automáticas, el 14 y
     el 15 de octubre de 2026, empezaron hacia las 7:30 a. m.). No pasa nada: la cuenta solo lee, la prueba de
     restauración usa una base desechable y la copia incluye el día anterior completo.
2. **Su computadora** trae esas copias cifradas a la carpeta `Documentos\HangingGarden-Respaldos`.
   - Revisa cada hora y al encender.
   - Si estuvo apagada varios días, al encender **trae todo lo que falta**. El café nunca depende de que
     esa computadora esté encendida.
3. **Una vez al mes**, copie la carpeta a una memoria USB y guárdela desconectada, fuera del café.
4. En **Inicio** (área del dueño), la tarjeta **Respaldos** muestra **dos filas**, cada una con su punto de color y su
   edad (desde la versión 4 del plan y la migración 0044, `docs/ACTIVACION-AVISOS.md`; antes, una sola línea de la base):
   - **Base de datos**, por su última copia **verificada** (restaurada y comparada): **verde** en las últimas 26 h,
     **ámbar** después, **rojo** con más de 50 h, digan lo que digan las fotos. Una copia más nueva sin la prueba de
     restauración se nombra, pero no cuenta como verificada; el último intento fallido y las fallas de la semana, también.
   - **Fotos**, por la línea «fotos:» más nueva ("Cómo queda anotado"): **verde** «copia completa» de las últimas 36 h;
     **ámbar** incompleta, sin dato o más vieja de 36 h; **rojo** «fotos omitidas»; con las copiadas (N de M) y el motivo.
     Una fila del respaldo viejo de una parte se muestra «en la misma copia que la base».
   - La tarjeta toma el color de la peor de las dos: **nunca una línea verde tapa una copia vieja de la base**.

   La tarjeta muestra lo que el respaldo anota de sí mismo. La prueba de que el volcado sirve es el resumen verde de
   la corrida en GitHub; la prueba de que **usted** puede leerlo es descifrarlo y restaurarlo con su llave cada tres
   meses (vea "Prueba de restauración"): el trabajo nunca tiene llaves privadas y no puede hacerla por usted.
5. Si un respaldo falla, GitHub le envía un correo.

**Cifrado.** Los respaldos se cifran con `age` (gratuito) para **dos llaves**:

- la **suya**, guardada en su gestor de contraseñas;
- la **de recuperación**, impresa y guardada en un lugar seguro, como una caja fuerte.

Sin una de esas llaves **nadie** puede leer un respaldo, ni GitHub, ni el almacenamiento, ni yo.
**Si pierde ambas llaves, los respaldos no sirven.** Por eso son dos y una está en papel.

**Qué se respalda:**

- Toda la información del negocio: ventas, cuentas abiertas, pagos, caja, inventario, compras,
  horas, personal, contabilidad y bitácora de aprobaciones.
- La estructura de la base (esquema `public`; también `canopy` y `acct` cuando existan).
- Los PIN del personal (cifrados, en la tabla del personal).
- Las fotos del menú (depósito público `menu-photos`; 37 el 2026-11-29), cada una comprobada, en los archivos
  `canopy-fotos-….tar.age` de «Respaldo de fotos» (vea "Las fotos, aparte").
- Las facturas de gastos (depósito privado `expense-receipts`): para copiarlas hacen falta llaves S3 de Storage
  (E-17). Sin ellas no se copian y «Respaldo de fotos» lo avisa («facturas: sin copiar (N; …)»). Van con las fotos,
  cada una en la lista de la copia con su suma sha256, y `restore-fotos.sh` las devuelve comprobadas.

**Qué no se respalda (está en otro lado o se vuelve a poner a mano):**

- **las cuentas de acceso** (correos, contraseñas cifradas, sesiones, enlaces de recuperación, código del teléfono):
  la cuenta de respaldo no puede leerlas, así que ni una contraseña de respaldo robada ni un respaldo robado sirven
  para entrar como nadie. Después de un desastre se crean otra vez a mano (vea "Cuentas de acceso");
- el código del sitio (está en GitHub);
- los secretos de Vault (token del BCCR y otros);
- la configuración de Supabase: inicio de sesión, y el depósito `menu-photos` con sus reglas (vea "Después de restaurar");
- las fotos del menú guardadas fuera de Supabase (una dirección de foto que no es la de su proyecto): siguen donde
  están, pero no van en el respaldo.

## Primer respaldo: ANTES de aplicar cualquier migración

El primer respaldo verificado se hace con la base tal como está hoy (sin la migración 0000). Para eso no hace
falta el almacenamiento externo del paso 1: la copia **cifrada** queda como archivo descargable de la corrida de
GitHub ("Artifacts", 14 días) y usted la guarda en su computadora.

Orden: paso 2 (cuenta de respaldo) → paso 3 (repositorio privado, sin los secretos `RCLONE_*`) → **Run workflow**
→ descargar el archivo → paso 1 y 4 cuando quiera (antes de dejar el respaldo nocturno solo).

Qué se verifica en cada respaldo (si algo no coincide, la corrida queda en **rojo**):

- la copia de la base se restaura en una base desechable y **cada tabla tiene las mismas filas y el mismo contenido**
  (huella md5 de cada fila; las tablas que cambiaron durante la copia se revisan por cantidad de filas). El archivo
  guarda las filas y la huella de lo que la copia trae, y `restore.sh` las compara todas;
- **los mismos permisos**: quién puede ejecutar cada función y leer cada tabla, qué tablas tienen reglas de filas;
- cualquier falla de la base (no se pudo entrar, una consulta que falla después de entrar, el volcado, la prueba, el
  cifrado, la subida) deja la línea **«ERROR en el paso: …»**, la corrida en rojo y, si la base contesta, una fila
  «falló» en el registro (la tarjeta de Inicio la cuenta);
- en «Respaldo de fotos», **cada foto del menú** listada en Storage está en la copia: bajada hoy (respuesta 200, el
  tamaño que Storage anotó, la misma huella ETag y, cuando la huella es un md5, el md5 del contenido) o en un archivo de
  fotos de los últimos 7 días con el mismo nombre, tamaño y huella.

Lo ve en el **resumen** de cada corrida (paso 3.6).

## Las fotos, aparte

«Respaldo de fotos» (`respaldo-fotos.yml`, con el mismo `backup.sh` en su parte `fotos`) lee la lista de fotos por la
base (nombre, tamaño y huella de cada una; leer la lista no baja nada) y la compara con la copia anterior, que GitHub
le guarda en su caché (Actions → Caches, «fotos-estado-…»):

- baja solo lo que la copia no tiene: una foto nueva, una cambiada (otra huella o tamaño con el mismo nombre) o una
  que lleva 7 días o más en la copia (`FOTOS_RENOVAR_DIAS`, variable opcional de 0 a 13: 0 = todas cada noche);
- si Supabase rechaza tres fotos seguidas (402, 429, 401, 403, 5xx o sin respuesta), deja de pedir las demás: no
  insiste contra un servicio que está rechazando. Tampoco baja más después de 20 minutos (las que faltan dicen «no se
  intentó: tiempo agotado» y se piden la noche siguiente): así siempre llega a escribir su estado;
- la noche en que desaparecen de Storage muchas fotos de la copia anterior (la cantidad baja en 3 o más y en una de
  cada cinco o más), o todas, no dice «completas»: dice «incompletas (N de M; faltan K: ya no está en Storage)», queda en rojo y esa copia
  guarda cada foto desaparecida con su versión anterior. Si fue a propósito, no haga nada: la noche siguiente la copia
  sigue a Storage. Si no, vea "Fotos de otra fecha". Unas pocas fotos borradas solo dejan un aviso;
- cada noche deja un archivo `canopy-fotos-AAAAMMDD-HHMMSSZ.tar.age` con las fotos que bajó y la **lista de toda la
  copia** (en qué archivo está cada foto, su tamaño y su suma sha256). Para tener todas las fotos hace falta el archivo
  más nuevo y los que su lista nombra: con 7 días, los de la última semana. Su computadora guarda todos los
  `canopy-fotos-…` sin retirarlos;
- dice cómo quedó, en una línea: «fotos: completas (37 de 37; 2 nuevas, 35 ya copiadas)», «fotos: incompletas (36 de
  37; faltan 1: HTTP 404)» u «fotos: omitidas (falló en: …)». Si no es «completas», la corrida queda en rojo;
- no escribe nada en la base: ese estado lo lleva «Respaldo nocturno» en la segunda línea de su fila, y el resumen
  de «Respaldo nocturno» lo repite («la fila lleva también: fotos: …»);
- el estado se guarda solo si GitHub guardó el archivo de esa corrida: una copia que no quedó guardada no cuenta.

Las fotos (y las facturas) se recuperan con `ops/backup/restore-fotos.sh` (vea "Prueba de restauración").

### Fotos de otra fecha

Si se borraron o se reemplazaron fotos por error, restaure la copia de antes de que pasara:
```
bash restore-fotos.sh --hasta AAAA-MM-DD <carpeta con los archivos de fotos> llave.txt ./fotos-de-esa-fecha
```
Toma el archivo de fotos más nuevo hecho ese día o antes (la fecha del nombre del archivo, en hora UTC: la copia de la
1:47 a. m. de Costa Rica lleva la misma fecha) y los que su lista nombra. Con `--archivo canopy-fotos-….tar.age` usa
exactamente ese archivo. La copia de la noche en que desaparecieron (la de «ya no está en Storage») también las trae,
en su versión anterior. GitHub guarda los archivos de fotos 14 días; su computadora, todos.

## Cómo queda anotado (para la tarjeta de Inicio)

Cada corrida de «Respaldo nocturno» escribe **una** fila en `canopy.backup_runs`, como siempre: `status` es `ok` o
`failed` y habla solo de la **base**; `restore_test` es la prueba de restauración. «Respaldo de fotos» no escribe filas
(una fila suya contaría como un respaldo de la base en la tarjeta de hoy, en `release-check.sql` y en el informe de
recuperación). Lo que no cabe en esas columnas va en `detail`, en líneas de forma fija:

| Línea | Forma | Qué dice |
|---|---|---|
| 1 | `base: verificada (<tablas> tablas, <filas> filas; contenido idéntico en <n> tablas…)` | la copia de la base se restauró y coincide (`status` = `ok`, `restore_test` = `passed`) |
| 1 | `base: copiada sin prueba de restauración` | una corrida sin base desechable (computadora o manual; `restore_test` = `skipped`) |
| 1 | `base: falló en: <paso>` | la copia de la base falló (`status` = `failed`); el paso, como en la línea «ERROR en el paso» |
| 2 | `fotos: completas (<M> de <M>; <detalle>) · <hora UTC>` | la última copia de fotos tenía todas; `<hora>` = cuándo empezó esa copia (`AAAA-MM-DDTHH:MM:SSZ`) |
| 2 | `fotos: incompletas (<N> de <M>; faltan <M−N>: <motivo>) · <hora UTC>` | le faltaban fotos (N menor que M); con el motivo `ya no está en Storage`, esa noche desaparecieron de Storage muchas fotos de la copia anterior (3 o más y una de cada cinco o más; cuentan en M) |
| 2 | `fotos: omitidas (<motivo>) · <hora UTC>` | esa copia no llegó a comparar (sin `SUPABASE_URL`, la base rechazó la conexión, la lista no se pudo leer, una falla) |
| 2 | `fotos: sin dato (<motivo>)` | esta corrida no encontró un estado de fotos válido: aún no hay copia de fotos, no tiene esta forma, tiene más de 36 horas al empezar la corrida (`sin dato (el último estado tiene más de 36 horas: <completas\|incompletas\|omitidas>, del <hora>)`, sin línea de facturas) o una hora posterior a la corrida |
| 3 | `facturas: copiadas (<N>) · <hora>`, `facturas: sin copiar (<N>; faltan las llaves S3) · <hora>` o `facturas: no se copiaron (<motivo>) · <hora>` | solo si hay facturas de gastos o llaves S3 |

Reglas para quien lea la fila (la tarjeta de la versión 4): la línea 1 decide la **base** (y concuerda con `status`);
la que empieza con `fotos: ` decide las **fotos**: «base ok, fotos incompletas» es `status` = `ok` con
`fotos: incompletas` o `fotos: omitidas`; «base fallida» es `status` = `failed`, diga lo que diga la línea de fotos.
`backup.sh` ya cambia por «sin dato» un estado de más de 36 horas al escribir la fila; la fila envejece después: al
leerla, una línea `fotos: …` con `<hora>` de más de 36 horas es una copia vieja: trátela como «sin dato reciente».
Una fila «falló» que escribe el paso «Anotar» antes de leer el resultado de la copia (no llegó) lleva la hora de ese
paso y ningún nombre de archivo; también trae su línea de fotos.
Ningún texto de motivo lleva paréntesis ni saltos de línea. `backup.sh` solo pasa a la fila una línea de fotos de esta
forma exacta, y «completas» solo con N = M. Las filas de antes del 2026-12 no tienen `base:`: allí `ok` quería decir
base y fotos juntas.

## Instalación (una sola vez, aprox. 1 hora)

### Paso 1 · Almacenamiento externo con protección contra borrado

Recomendado: **Cloudflare R2**, gratis hasta 10 GB (los respaldos del café ocupan mucho menos).
Pide una tarjeta para abrir la cuenta. Alternativa: Backblaze B2.

1. Cree la cuenta y **active el código del teléfono (2FA)**.
2. Cree un *bucket* llamado `canopy-respaldos`.
3. En el bucket, cree una regla de **bloqueo (bucket lock)** de **45 días**. Así nadie puede borrar un
   respaldo de menos de 45 días, ni con una contraseña robada.
4. Cree **dos llaves de API** limitadas a ese bucket:
   - **Escritura** (*Object Write*), para GitHub.
   - **Solo lectura** (*Object Read*), para su computadora.

### Paso 2 · Base de datos (Supabase)

1. SQL Editor → New query → pegue **todo** `supabase/tools/backup-account.sql` → Run. Debe mostrar UNA fila:
   **"lista: la cuenta canopy_backup puede leer 26 tablas del café y la lista de fotos; no puede cambiar los datos
   del café ni leer las cuentas de acceso (aún no puede entrar: paso 3.4)"**.
   - Si sale un **ERROR**, no se cambió nada: copie el mensaje en el chat.
   - No necesita ninguna migración. No toca ventas, inventario, personal ni fotos, ni ningún ingreso: usted y Jorge
     siguen siendo dueños y el ingreso de los aparatos del café queda igual.
   - Quita a todas las cuentas (PUBLIC) el permiso de ejecutar las funciones internas de los disparadores del café
     (hoy 3); siguen funcionando igual. Con ese permiso, cualquier cuenta que entra a la base (también la de
     respaldo) podía usarlas para cambiar una venta.
   - La cuenta queda sin contraseña y sin poder entrar hasta el paso 3.4.
2. Después de cada tanda de migraciones, vuelva a ejecutarlo como revisión: debe decir otra vez "lista" (con más
   tablas, y sin "aún no puede entrar" si ya hizo el paso 3.4). Así la cuenta también lee las tablas nuevas.

### Paso 3 · Repositorio privado de respaldos (GitHub, gratis)

1. GitHub → **New repository** → nombre `canopy-respaldos` → **Private**.
   No lo conecte a sesiones de asistentes de IA.
2. En el repositorio vacío, el enlace **uploading an existing file** (después: **Add file → Upload files**): suba el contenido de la carpeta `ops/backup/repositorio-respaldos/` de este
   repositorio, **con la carpeta `.github`** (en Mac está oculta: Cmd+Shift+. la muestra). En **Actions** deben
   aparecer "Respaldo nocturno" y "Respaldo de fotos". (Si corren esa noche antes del punto 4, fallan con "Falta …": no
   pasa nada.) Si su repositorio ya existe y tiene la versión de una sola parte, el cambio está en
   `docs/ACTIVACION-RESPALDO-Y-CHAT.md`.
3. En su computadora, instale `age`: **Windows**, en PowerShell `winget install --id FiloSottile.age` (luego abra
   otra ventana); **Mac**, `brew install age`. Cree las dos llaves:
   ```
   age-keygen -o llave-dueno.txt
   age-keygen -o llave-recuperacion.txt
   ```
   - Cada una muestra `Public key: age1…` (unos 60 caracteres; no use la opción `-pq`).
   - Guarde `llave-dueno.txt` en su gestor de contraseñas.
   - **Imprima** `llave-recuperacion.txt`, guárdela en un lugar seguro, y luego **borre ese archivo de la
     computadora**.
4. `canopy-respaldos` → **Settings → Secrets and variables → Actions**:
   - Pestaña **Secrets** → **New repository secret**:
     - `AGE_RECIPIENTS`: las **dos** llaves públicas `age1…`, separadas por un espacio. Nunca la línea
       `AGE-SECRET-KEY-…`.
     - `CANOPY_DB_URL`, armada directamente en la casilla del secreto (nunca en un chat, un correo ni un archivo):
       1. Supabase → **Connect** (arriba) → en la conexión por dirección (URI), **Method: Session pooler**: copie la
          dirección y péguela en la casilla. No pulse «Reset database password»: cambia la contraseña de `postgres`,
          no la de esta cuenta.
       2. **Cambie la cuenta:** `postgres.` (justo después de `postgresql://`) por `canopy_backup.`. La casilla debe
          empezar con `postgresql://canopy_backup.nbvczarfweanoxvdqplk:`. Deje igual el resto, también `/postgres` al
          final (es el nombre de la base, no la cuenta). Si vuelve a pegar la dirección de Supabase, repita este punto.
       3. Supabase → SQL Editor → **New query** (pestaña nueva y vacía) → pegue **todo**
          `supabase/tools/backup-password.sql` → **Run**, sin nada seleccionado. Debe mostrar UNA fila con la celda
          **`contrasena`**: 64 caracteres hexadecimales (cifras 0-9 y letras a-f), generados por la base a partir de
          dos UUID aleatorios. Cópiela en lugar de `[YOUR-PASSWORD]`, sin dejar ningún corchete (no trae caracteres que
          haya que cambiar).
          - Solo cambia dos cosas, y solo de `canopy_backup`: puede entrar, y su contraseña. Nada más.
          - No hace falta guardarla en otro lado: si se pierde, repita este punto (cada ejecución reemplaza la
            contraseña anterior) y actualice el secreto.
          - No queda escrita en Supabase: no está en el texto de la consulta guardada, no la escribe el registro del
            servidor ni las estadísticas de consultas, y si algo falla el mensaje de error no la lleva (vea
            "Seguridad").
          - Si sale un **ERROR** (empiece o no con "NO SE CAMBIÓ NADA"): no se cambió nada; todo el pegado es una sola
            transacción. **No cambie ningún ajuste**: copie el mensaje en el chat. Las causas que el script mismo
            detecta y nombra: la cuenta no existe (paso 2); la base anotaría el texto de las órdenes internas y, con
            él, la contraseña (`pg_stat_statements.track = all`, `pgaudit.log` con `all` o `role`, `log_min_messages`
            en `debug`); una función de revisión de contraseñas (pg_tle); o no se pudo poner la contraseña (un
            bloqueo, un permiso que falta).
          - Si la fila empieza con **REVISAR**: no corrió como una sola ejecución (por ejemplo, con una parte
            seleccionada) y puede que se haya puesto una contraseña sin mostrarla. No pasa nada: ejecútelo otra vez,
            completo, sin seleccionar nada.
          - Después de pegarla en el secreto (punto 4): copie cualquier otra cosa para que salga del portapapeles y,
            en Windows con el historial del portapapeles (Win+V) activado, bórrelo. Nunca la pegue en el chat, en un
            correo ni en un archivo. Cierre la pestaña del SQL Editor.
          - Opcional, para comprobar la cuenta: `supabase/tools/backup-account-check.sql` (solo lectura; la celda no
            trae contraseñas, correos ni valores, puede copiarla en el chat) antes y después de este punto: la única
            diferencia debe ser `can_login`, de `false` a `true`.
       4. Agregue al final `?sslmode=require` (la dirección del Session pooler no trae `?`; si trajera algo después
          de un `?`, bórrelo: después del `?` solo puede ir `sslmode=require`). Antes de
          **Add secret**, mire el comienzo de la casilla: debe decir `postgresql://canopy_backup.` y **no**
          `postgresql://postgres.` (con `postgres.` el respaldo entra como la cuenta del dueño y falla con
          `password authentication failed for user "postgres"`, como el 2026-10-13). → **Add secret**.
     - `RCLONE_CONF` y `RCLONE_REMOTE`: solo con el almacenamiento externo (paso 1; plantilla abajo).
   - Pestaña **Variables** → **New repository variable**: `SUPABASE_URL` = la dirección `production` de
     `website/config.js` (hoy `https://nbvczarfweanoxvdqplk.supabase.co`; es pública).

   Por qué el Session pooler: GitHub solo tiene IPv4 y la conexión directa de Supabase es IPv6 (salvo con el
   complemento IPv4, que se paga). El Session pooler es gratis, usa IPv4 y, en modo sesión, admite `pg_dump`.
5. Primero, sin respaldar. Si el repositorio privado todavía tiene los archivos de antes del 2026-10-14, suba
   (**Add file → Upload files**, reemplazando) `backup.sh` y, dentro de `.github/workflows/`,
   `comprobar-conexion.yml`, los dos de `ops/backup/repositorio-respaldos/`. Luego **Actions → Comprobar la
   conexión (sin respaldo) → Run workflow → Run workflow**.
   Revisa los secretos sin mostrarlos, entra como `canopy_backup` y mira solo sus permisos; no copia nada. El
   resumen debe decir `conexión verificada: entró canopy_backup (PostgreSQL 17.…); lee 26 de 26 tablas del café y
   no puede cambiar ninguna. No se copió nada`. Si dice `ERROR en el paso: revisar el secreto …`, el mensaje nombra
   la parte de `CANOPY_DB_URL` (o de `AGE_RECIPIENTS`) que hay que corregir, sin mostrar valores: corríjala
   (punto 4) y vuelva a comprobar. Si dice `ERROR en el paso: conectar con la base: …`, la línea trae la respuesta
   del servidor y qué hacer: `password authentication failed for user "canopy_backup"` es una contraseña que no es la
   de la cuenta (o la anterior, que el pooler guarda hasta un día): paso 3.4, punto 3, y arme el secreto otra vez.
   Con el verde, **Actions → Respaldo de fotos → Run workflow → Run workflow** y, cuando termine, **Actions →
   Respaldo nocturno → Run workflow → Run workflow**. Cada uno tarda unos 2 minutos; deben terminar en verde.
6. Abra las corridas:
   - El **resumen** de «Respaldo nocturno» debe decir `restauración verificada: … tablas, …; contenido idéntico en …`,
     `base: verificada (…)`, `la fila lleva también: fotos: completas (… de …; …) · …` y `anotado: base: verificada …`.
     El de «Respaldo de fotos», `fotos: completas (… de …; …)` y `listo: canopy-fotos-….tar.age`. Esas líneas no tienen
     datos privados: puede copiarlas en el chat. Un "aviso" no hace fallar la corrida, pero cópielo también.
   - Abajo, en **Artifacts**, descargue `respaldo-cifrado` (y `fotos-cifradas` de la otra corrida). Descomprímalos:
     dentro, en la carpeta del año y el mes (por ejemplo `2026/12/`), están el `canopy-respaldo-….tar.age` (o
     `canopy-fotos-….tar.age`) y su `.sha256`. Guárdelos en `Documentos/HangingGarden-Respaldos/antes-de-migraciones/`
     (fuera de `archivo`, así nunca se retira).
   - Compruebe que su llave lo abre: en la ventana del punto 3 escriba `age -d -i llave-dueno.txt -o NUL ` (Mac:
     `-o /dev/null `), arrastre el archivo `.tar.age` a la ventana y pulse Enter. Sin mensaje = bien. "no identity
     matched" = esa llave no es la de `AGE_RECIPIENTS`. Después borre `llave-dueno.txt` de la computadora (queda en
     su gestor de contraseñas).
   - Si la corrida dice "password authentication failed", vuelva a armar `CANOPY_DB_URL` (punto 4). Con
     `for user "postgres"`, la dirección quedó con la cuenta del dueño: cambie `postgres.` por `canopy_backup.`.
     Desde 2026-10-14 `backup.sh` revisa la dirección antes de conectar y lo dice así, sin intentar entrar. Un
     secreto no se puede leer: para armarlo otra vez hace falta la contraseña; si ya no la tiene, el paso 3.4
     (punto 3) genera otra.

   Cuando ya esté aplicada la migración 0002, la tarjeta Respaldos de Inicio también queda verde.

Plantilla `RCLONE_CONF` para Cloudflare R2:

```
[offsite]
type = s3
provider = Cloudflare
access_key_id = <llave de ESCRITURA>
secret_access_key = <secreto de ESCRITURA>
endpoint = https://<cuenta>.r2.cloudflarestorage.com
no_check_bucket = true
```

### Paso 4 · Su computadora

1. Instale **rclone** (https://rclone.org/downloads).
2. Cree el destino de **solo lectura**: `rclone config` → nombre `offsite` → el mismo tipo de la plantilla,
   pero con la llave de **solo lectura**.
3. Archivo de configuración:
   - **Windows**: cree `canopy-respaldos.conf.ps1` en su carpeta de usuario con
     `$REMOTE = "offsite:canopy-respaldos"`.
   - **Mac**: cree `~/.canopy-respaldos.conf` con `REMOTE="offsite:canopy-respaldos"`.
4. Instale la tarea automática:
   - **Windows**: `powershell -ExecutionPolicy Bypass -File ops\backup\computer\instalar-windows.ps1`
   - **Mac**: `bash ops/backup/computer/instalar-mac.sh`
5. Revise `Documentos/HangingGarden-Respaldos/ESTADO.txt`. Debe decir **Estado: BIEN**. «Más nuevo» es siempre el
   respaldo de la base (`canopy-respaldo-…`); los archivos de fotos van en su propia línea («Archivos de fotos: N (más
   nuevo: canopy-fotos-…)») y aquí no se retira ninguno (son una cadena: vea "Las fotos, aparte"). Si instaló la
   tarea antes del respaldo en dos partes, vuelva a correr el instalador de este paso para que copie el script nuevo.

### Paso 5 · Copia sin conexión (mensual)

El primer día de cada mes, copie la carpeta `HangingGarden-Respaldos/archivo` a una memoria USB.
Desconéctela y guárdela fuera del café. Con dos memorias que se turnan, mejor.

## Uso diario

- **No hay que hacer nada.** Mire la tarjeta **Respaldos** de vez en cuando.
- **Respaldo inmediato** (por ejemplo, antes de aplicar una migración):
  `canopy-respaldos` → Actions → Respaldo nocturno → **Run workflow**. Espere el verde. (Las fotos no hacen falta para
  una migración; si quiere también una copia de fotos al día: Respaldo de fotos → Run workflow.)
- **Si la tarjeta está ámbar o roja**, o llega un correo de falla: abra la corrida en GitHub
  Actions y lea el paso en rojo. Los mensajes están en español.
- **Si «Respaldo de fotos» queda en rojo** (llega un correo): la copia de la base no cambia. Lea la línea `fotos: …`
  del resumen. Una foto que Storage ya no tiene («HTTP 404») se arregla volviendo a subirla o quitándola del menú;
  «HTTP 402» u «omitidas» con el servicio rechazado es un corte como el de noviembre: siga la guía de recuperación.
  Mientras la línea diga «incompletas», la copia anterior de cada foto sigue en sus archivos.
- **Si «Respaldo nocturno» (la base) queda en rojo durante un corte** (*agregado el 10 de diciembre*): no se ha probado
  nunca contra un corte real, así que puede pasar.
  1. No borre nada y no lo corra una y otra vez: cada corrida pide al servicio y no arregla el corte.
  2. Abra la corrida y lea la línea «ERROR en el paso: …». «conectar con la base: … No se copió nada» quiere decir que
     el servicio no dejó entrar: esa noche no hay copia nueva. Si antes del error dice «restauración verificada», la base
     sí se copió y lo que falló fue otro paso: avise al asistente con la línea exacta.
  3. Su copia buena es la última en verde: la de su computadora (`HangingGarden-Respaldos`) y el archivo de la última
     corrida verde en GitHub, que dura **14 días**: descárguelo ya si todavía está.
  4. **No restaure nada en Supabase** por esto: la base del café no se pierde porque falle una copia. Restaurar es solo
     para una base dañada o borrada, y es una decisión suya con el asistente.
  5. Mientras dure el corte, la tarjeta de la base pasa a ámbar después de 26 horas y a rojo después de 50: es lo
     esperado, no un daño nuevo.
  6. Cuando el servicio vuelva: «Respaldo inmediato», espere el verde y guarde esa copia también fuera de GitHub (su
     computadora o la memoria USB).
  7. Volver al plan Pro para poder copiar es su decisión (`docs/VOLVER-AL-PLAN-GRATUITO.md`); este documento no la toma.

  *Sin verificar:* si las corridas rojas de noviembre llegaron a copiar la base (la línea «restauración verificada»
  antes del error de las fotos) está en sus registros de `canopy-respaldos`; nadie los ha mirado.

## Prueba de restauración (cada 3 meses, 30 minutos)

Cada noche el respaldo se restaura solo en una base desechable **antes de cifrarse**: eso prueba el volcado, no sus
llaves. La única prueba de que usted puede abrir un respaldo es descifrarlo con su llave y restaurarlo. Se hizo por
primera vez el 2026-10-17 con el respaldo #9 (D-046): las dos llaves lo abrieron y la copia quedó igual a producción
en filas, contenido y permisos. La prueba se hace en su computadora, en un PostgreSQL 17 desechable en Docker. Nunca en
producción ni en un proyecto con datos (ya no hay proyecto de pruebas: D-039).

**Necesita, una sola vez.** Mac: Docker Desktop, `brew install age postgresql@17 coreutils` y `python3` (viene con las
Command Line Tools de Xcode, que Homebrew ya instala). Windows: WSL con Ubuntu,
Docker Desktop, `age` y `postgresql-client-17` del repositorio de PostgreSQL (el mismo paso que usa el trabajo nocturno).
En cada Terminal nueva de la Mac, antes de empezar:
```
export PATH="$(brew --prefix postgresql@17)/bin:$(brew --prefix coreutils)/libexec/gnubin:$PATH"
```
`pg_restore` debe ser de la versión 17 o más nueva, nunca más vieja que la del trabajo nocturno, que hizo el volcado;
`coreutils` da `sha256sum` (sin él, el script usa `shasum`).

**Archivos.** El `.tar.age` con su `.sha256` al lado (de `Documentos/HangingGarden-Respaldos/archivo`, o el artefacto
`respaldo-cifrado` de la corrida), y `ops/backup/restore.sh` con `ops/backup/restore-stub.sql` **en la misma carpeta**,
de esta versión o una posterior (la primera que incluye D-046; las etiquetas anteriores a esa fecha traen un `restore.sh`
que no da la forma de Supabase por sí mismo: con uno de esos, antes del paso 3 corra
`psql -X -q "$URL/canopy_restore" -f restore-stub.sql`). La llave privada se usa desde un archivo en su disco; nunca se
pega en un chat, un correo ni GitHub.

1. **Las dos llaves abren el archivo.** Con la del gestor de contraseñas y con la impresa, cada una copiada completa a un
   archivo temporal:
   ```
   age -d -i llave.txt -o /dev/null <archivo>.tar.age
   ```
   Sin mensaje = bien. «no identity matched» = esa llave no es de `AGE_RECIPIENTS`: cree dos llaves nuevas (3.3 y 3.4),
   corra un respaldo y repita con el archivo nuevo.
2. **Base desechable.**
   ```
   docker rm -f canopy-prueba 2>/dev/null
   docker run --name canopy-prueba -e POSTGRES_PASSWORD=prueba -p 127.0.0.1:5433:5432 -d postgres:17
   until pg_isready -h 127.0.0.1 -p 5433 -U postgres >/dev/null 2>&1; do sleep 1; done
   URL="postgresql://postgres:prueba@127.0.0.1:5433"
   psql -X -q "$URL/postgres" -c "create database canopy_restore"
   ```
   El `127.0.0.1:` delante del puerto importa: la copia tendrá datos reales del café y el stub crea un ingreso con una
   contraseña pública; así solo esta computadora puede conectarse, nadie más en la red.
3. **Restaurar.**
   ```
   KEEP_STORAGE_TO=./fotos-prueba bash restore.sh <archivo>.tar.age llave.txt "$URL/canopy_restore"
   ```
   Escriba **RESTAURAR** cuando lo pida. El script comprueba la suma, descifra, verifica cada archivo interno, confirma
   que la base está vacía, le da la forma de Supabase con `restore-stub.sql` en una sola transacción (roles de la API,
   esquemas `auth`, `storage` y `extensions`; en un proyecto Supabase no hace falta y no lo hace; una base preparada a
   medias se rechaza), carga, y compara filas, contenido y
   **permisos** (quién puede ejecutar o leer qué, RLS y políticas) con los de producción al momento del respaldo. Debe
   mostrar la línea **`OK: … tablas y … filas iguales al respaldo; contenido idéntico en … tablas`** (paso 5/6);
   después la lista de lo que queda a mano. Un respaldo de la versión en dos partes dice en 6/6 «Este respaldo no trae
   fotos del menú»: las fotos van en el punto 3b. «Los PERMISOS
   restaurados no son los del respaldo» o «NO coinciden» = no use esa copia: copie la línea y avise.
3b. **Las fotos.** Con los archivos `canopy-fotos-….tar.age` (y sus `.sha256`) en una carpeta (por ejemplo la de
   `archivo`, o los artefactos `fotos-cifradas` de las corridas de la última semana descomprimidos juntos), y
   `ops/backup/restore-fotos.sh`:
   ```
   bash restore-fotos.sh <carpeta con los archivos de fotos> llave.txt ./fotos-prueba
   ```
   Toma el archivo de fotos más nuevo, comprueba la suma de cada archivo, descifra el más nuevo y los que su lista
   nombra, y copia cada foto y cada factura de gastos comprobando su sha256. Debe terminar con **`OK: … de … fotos
   restauradas y comprobadas (copia del …)`** (con facturas: «además N facturas restauradas y comprobadas»). Si dice
   «FALTA el archivo …», ponga ese archivo en la carpeta y repita; si una foto falta en la copia más nueva, la busca
   en los archivos más viejos de la carpeta y lo dice. Si el archivo más nuevo está dañado (cortado, por ejemplo), lo
   dice («DAÑADO: …») y usa el anterior: la línea `OK:` lo repite con «ATENCIÓN: no se pudo usar el archivo más
   nuevo»; esa copia es de un día antes. «La llave no abre los archivos de fotos» = use la otra llave. Para una fecha
   anterior: "Fotos de otra fecha".
4. **Permisos reales en la copia.**
   ```
   psql -X "$URL/canopy_restore" -c "select max(version), count(*) from canopy.migrations" \
     -c "set role anon" -c "select count(*) from public.orders" -c "reset role" \
     -c "set role authenticated" -c "select count(*) from public.orders"
   ```
   Como `anon` debe salir `permission denied for table orders`; como `authenticated` la consulta responde sin error (las
   reglas deciden las filas: sin una sesión de la Caja el número puede ser 0; lo que importa es que un visitante sin
   sesión es rechazado y un ingreso no). Opcional: `supabase/tools/release-check.sql` contra la copia (`psql -X -f`): `migrations_applied`, `anon_can_run`
   y `tables_without_rls` iguales a los de producción; las comprobaciones de Storage salen incompletas en una copia,
   es lo esperado.
5. **Limpiar.** `rm -rf fotos-prueba` (fotos y facturas **sin cifrar**), `docker rm -f canopy-prueba`, y borre la copia
   temporal de la llave: queda en el gestor y en papel.
6. Anote la fecha y la línea `OK:` en `docs/DEPENDENCIES.md` (E-24).

**Una vez al año, haga la prueba con la llave de recuperación impresa**, para comprobar que sirve.

## Desastre: recuperar el café en otro proyecto

1. Cree un proyecto nuevo de Supabase.
2. Use `restore.sh` con el respaldo más reciente:
   ```
   bash ops/backup/restore.sh <archivo> <llave> "<conexión del proyecto NUEVO>"
   ```
   - El script **se niega** a restaurar encima de una base que ya tenga datos. Si el destino es un PostgreSQL limpio
     (no Supabase), él mismo le da la forma de Supabase con `restore-stub.sql`, que debe estar en su misma carpeta.
   - Las fotos del menú y las facturas de gastos: `bash ops/backup/restore-fotos.sh <carpeta con los
     canopy-fotos-….tar.age> <llave>` las deja en la carpeta `fotos-restauradas-<fecha>`, junto a esos archivos (un
     respaldo de antes de la versión en dos partes las trae dentro: `restore.sh` las deja allí mismo). Si el desastre
     borró fotos antes de la última copia, use `--hasta` con el día anterior ("Fotos de otra fecha"). No está cifrada: bórrela cuando haya subido las fotos (vea
     "Después de restaurar").
   - Las cuentas de acceso no van en el respaldo: se crean a mano (vea "Cuentas de acceso").
3. Haga lo de "Después de restaurar" y "Cuentas de acceso".
4. Cambie la dirección del proyecto en `website/config.js` y publique la versión (`docs/PUBLICAR.md`).

Tiempo estimado: **menos de 2 horas**. Las ventas del día que quedaron en las tabletas sin internet se suben
solas cuando vuelven a conectarse.

### Después de restaurar

- **Authentication**: apague otra vez "Allow new users to sign up" y los ingresos anónimos; ponga la dirección del
  sitio (URL Configuration).
- **Fotos**: el depósito y sus reglas no van en el respaldo. SQL Editor del proyecto NUEVO:
  ```sql
  insert into storage.buckets (id, name, public) values ('menu-photos', 'menu-photos', true) on conflict do nothing;
  create policy "menu photos read" on storage.objects for select to anon, authenticated using (bucket_id = 'menu-photos');
  create policy "menu photos owner write" on storage.objects for all to authenticated
    using (bucket_id = 'menu-photos' and ((select public.is_owner()) or (select public._unlocked_any_device())))
    with check (bucket_id = 'menu-photos' and ((select public.is_owner()) or (select public._unlocked_any_device())));
  ```
  Luego suba la carpeta `menu-photos` (dentro de `fotos-restauradas-<fecha>`) a Storage → `menu-photos`, y después
  borre `fotos-restauradas-<fecha>` de la computadora (no está cifrada). Las fotos subidas guardan la dirección del
  proyecto viejo; en el SQL Editor del proyecto NUEVO (cambie `<viejo>` y `<nuevo>`
  por las dos direcciones de proyecto):
  ```sql
  update public.menu_items set photo_url = replace(photo_url, 'https://<viejo>.supabase.co/', 'https://<nuevo>.supabase.co/')
   where photo_url like 'https://<viejo>.supabase.co/%';
  ```
- **Facturas de gastos** (solo si ya aplicó la 0015): cree también el depósito `expense-receipts` y sus reglas con
  las líneas de `storage.` de las migraciones 0015 y 0025; los archivos se suben igual que las fotos (la carpeta
  `expense-receipts` dentro de `fotos-restauradas-<fecha>`, cuando la copia las tenía: hace falta E-17).
- **Vault**: vuelva a poner los secretos (token del BCCR).
- **Respaldos**: en el proyecto nuevo, paso 2 y una contraseña nueva (paso 3.4); actualice `CANOPY_DB_URL` y
  `SUPABASE_URL` en `canopy-respaldos`.

### Cuentas de acceso

No van en el respaldo. En el proyecto NUEVO, en este orden:

1. Authentication → Users → **Add user**: su ingreso personal, el de Jorge y el de los aparatos del café, cada uno
   con una contraseña nueva.
2. SQL Editor: `select public.make_owner('<su correo>');` y `select public.make_owner('<correo de Jorge>');`. Los dos
   son dueños.
3. El ingreso de los aparatos del café: `supabase/tools/cafe-login.sql` con su correo y su fecha de creación en UTC
   (el día de la restauración; si lo creó después de las 6 p. m., es el día siguiente). Si responde «… (creado
   AAAA-MM-DD) no es el ingreso creado el …» y el correo que muestra es el de los aparatos, use la fecha entre
   paréntesis. Se niega si no hay otro dueño. Esto es solo para el proyecto NUEVO: el ingreso de hoy no se toca.
4. Cada aparato vuelve a iniciar sesión (en un proyecto nuevo pasa de todos modos: las sesiones nunca viajan).
5. El código del teléfono (2FA) se vuelve a activar, solo en el ingreso personal de cada dueño.
6. El contador (después de la 0025, primero active el código del teléfono en su ingreso personal): Inicio →
   Ingreso del propietario → Ingreso del contador → Dar acceso.

El personal **no** pierde sus PIN: están en la base.

## Quitar la cuenta de respaldo

Solo si deja de usar estos respaldos o sospecha de la cuenta. **Para una contraseña sospechosa no basta con generar
otra** (paso 3.4, punto 3): el pooler de Supabase guarda la contraseña anterior hasta un día y una conexión que ya
estaba abierta sigue viva. Haga esta reversión completa (cierra sus conexiones y quita la cuenta) y luego el paso 2, el
paso 3.4 y el secreto nuevo:

1. GitHub → `canopy-respaldos` → **Actions**: desactive "Respaldo nocturno", "Respaldo de fotos", "Comprobar la
   conexión (sin respaldo)" y "Ensayo en pruebas" (**Disable workflow**).
2. SQL Editor → New query → pegue **todo** `supabase/tools/backup-account-rollback.sql` → Run. Debe decir
   **"listo: la cuenta canopy_backup ya no existe (…)"**. Si dice "REVISAR" o sale un **ERROR**, copie la fila o el
   mensaje en el chat; ejecutarlo otra vez no hace daño.
3. Borre el secreto `CANOPY_DB_URL` (ya no sirve).
4. **Nunca** borre la copia cifrada guardada ni las llaves age: sin ellas esa copia no se puede abrir.

No sirve `drop role canopy_backup` solo: falla en cuanto la cuenta tiene permisos y no cierra sus conexiones. El
historial de respaldos (la tarjeta de Inicio) no se borra. Para volver a tenerla: paso 2 y paso 3.4.
Tampoco devuelve a todas las cuentas el permiso de ejecutar las funciones internas de los disparadores que quitó el
paso 2: no hace falta, el café sigue funcionando igual.

## Cuánto se guarda

- **Almacenamiento externo**: 45 días bloqueados contra borrado. Después, el bucket puede borrarlos.
  Sugerido: borrar después de 120 días.
- **Su computadora**:
  - todo lo de los últimos 14 días;
  - uno por semana por 8 semanas;
  - uno por mes por 24 meses;
  - uno por año para siempre.

  Los archivos de fotos (`canopy-fotos-…`) se guardan todos: unos 150 MB por mes con las fotos de hoy (cada foto se
  vuelve a copiar cada 7 días). Retirar los viejos es una decisión suya (E-55).

La ley exige guardar los registros contables y tributarios varios años. Plan: al menos 10 años, a confirmar
con su contador. Los respaldos anuales y la base misma cubren ese período.

## Costos

| Concepto | Costo |
|---|---|
| GitHub Actions en el repositorio privado: dos corridas por noche de 1–3 min cada una, unos 150 minutos al mes de los 2 000 gratis (con los demás trabajos, unos 270 a 300: la suma, abajo). Las copias de 14 días ocupan el espacio de artefactos (500 MB gratis): 14 copias de la base más las de fotos, que traen solo lo nuevo (todas las fotos una vez por semana, unos 34 MB hoy). Hoy, con el respaldo de antes (todas las fotos cada noche), probablemente ya se pasa de los 500 MB (D-075): lea el uso en Settings → Billing (E-48). Sin tarjeta registrada GitHub no cobra, pero pasado el espacio no guarda copias nuevas: con el respaldo de antes la corrida queda en rojo en el paso «Guardar la copia cifrada…» aunque la tarjeta de Inicio diga que el respaldo está al día (esa versión anota la fila antes de guardar el archivo). Revise cada mañana que la corrida de anoche tenga «respaldo-cifrado» en Artifacts; si no, avise ese mismo día (el respaldo en dos partes ocupa menos y anota la fila solo después de guardar el archivo). Si se acabaran los minutos, GitHub detiene las corridas. La caché de las fotos ocupa unos pocos KB de los 10 GB gratis | $0 |
| Cloudflare R2 (dentro de los 10 GB gratis; pide una tarjeta, y lo que pase de 10 GB se cobra) | $0 |
| age, rclone, PostgreSQL | $0 (gratuitos) |
| Supabase Free: no da copias propias (por eso este respaldo); tiene cupos mensuales que, al pasarse, cortan todo (D-071); pausa un proyecto tras una semana sin uso (Supabase no dice qué cuenta como uso) | $0 |
| Supabase Pro (hoy, como puente desde el 29 de noviembre: agrega copias propias de Supabase por 7 días, sin las fotos; volver al plan gratuito: `docs/VOLVER-AL-PLAN-GRATUITO.md`) | US$25 por renovación, más impuesto si lo hay |

**Los minutos de GitHub Actions del repositorio privado, sumados** (agregado el jueves 10 de diciembre de 2026).
GitHub redondea cada trabajo al minuto entero **[documentado por GitHub]**.

| Trabajo en `canopy-respaldos` | Minutos al mes |
|---|---|
| «Respaldo nocturno» y «Respaldo de fotos» (dos corridas por noche) | unos 150 |
| «Lectura de consumo» (`consumo.yml`, de la versión 4, cuando la instale: cuatro corridas al día) | unos 120 |
| «Ensayo en pruebas», cada vez que usted lo corre | hasta 45 por corrida |
| «Comprobar la conexión (sin respaldo)», cada vez que usted lo corre | hasta 10 por corrida |
| **Total** | **unos 270 a 300, más las corridas a mano, de 2 000 gratis** |

- Los 2 000 minutos gratis son de la cuenta, no de un repositorio: los gasta también cualquier otro repositorio
  privado de la misma cuenta.
- Si se acaban, GitHub detiene las corridas (sin tarjeta, o con el presupuesto de Actions en US$0): el respaldo deja
  de correr hasta el mes siguiente. Con tarjeta y un presupuesto mayor, cobra.
- Los repositorios públicos no gastan estos minutos. Por eso el de desarrollo (sus pruebas completas duran unos 80
  minutos por corrida) y el aparte de la versión 7 (`canopy-publico`, unas 4 464 corridas al mes) deben seguir
  **públicos** (`docs/INCIDENTE-2026-11-29-PLAN.md`, sección 5, «Costos posibles»).

## Seguridad

- **`canopy_backup` no puede cambiar ni borrar los datos del café ni entrar como nadie**: no lee las cuentas de
  acceso (correos, contraseñas cifradas, sesiones, enlaces de recuperación) ni las contraseñas de la base. **Sí lee
  todos los datos del negocio** (ventas, personal y PIN cifrados, teléfonos de huéspedes): su contraseña solo vive en
  el secreto de GitHub. Si sospecha algo: "Quitar la cuenta de respaldo" (cierra sus conexiones), paso 2, paso 3.4 y
  el secreto nuevo.
- **La contraseña de respaldo no queda escrita en Supabase.** La genera la base dentro del pegado
  (`supabase/tools/backup-password.sql`) y se muestra una sola vez: no está en el texto de la consulta guardada, no la
  escribe el registro del servidor ni las estadísticas de consultas (medido en PostgreSQL 16 y 17 con los ajustes de
  Supabase; el script se niega, sin cambiar nada, si un ajuste sí la anotaría), y si algo falla el mensaje de error no
  la lleva. Queda solo en el secreto de GitHub (y en su portapapeles hasta que copie otra cosa).
- Como toda cuenta que entra a la base, con esa contraseña alguien también podría guardar objetos temporales (llenar
  el espacio de la base), enviar avisos internos o cambiar la contraseña de la propia cuenta (eso solo deja sin
  respaldo; el remedio es "Quitar la cuenta de respaldo"). Desde la 0002 anota sus respaldos, así que también
  podría poner verde la tarjeta de Inicio: la prueba es el resumen de la corrida en GitHub o su propia restauración.
- **Mantenga privado el repositorio `canopy-respaldos` y active el código del teléfono (2FA) en su cuenta de
  GitHub**: quien pueda cambiar ese repositorio puede usar el secreto.
- **GitHub y el almacenamiento solo tienen llaves públicas** (`age1…`). Pueden cifrar, nunca descifrar.
- **La llave de escritura del almacenamiento no puede borrar** respaldos bloqueados.
- **Con la contraseña de respaldos solo corre código del repositorio privado.** El "Ensayo en pruebas"
  (docs/PRUEBAS.md) usa las migraciones del repositorio público, pero solo contra la base desechable del propio trabajo
  (D-039), enviadas
  como SQL puro (`psql -c`: ningún comando de terminal escrito en esos archivos se ejecuta), y la comparación final
  corre en un paso sin contraseñas.
- **Restaurar no abre permisos.** Supabase da a los visitantes acceso a cada función nueva; al restaurar, eso se
  apaga mientras se cargan las funciones y se comprueba que los permisos quedaron idénticos a los del respaldo.
- **Nunca envíe** contraseñas, llaves privadas ni direcciones de conexión por chat ni por correo.
