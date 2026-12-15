# Respaldo en dos partes y guardia del chat de la portada (D-074) · E-55 y E-64

**Estado (9 de diciembre de 2026, después de la revisión):** construido y probado en copias locales; **nada
instalado, aplicado ni publicado**. Son dos piezas del plan del corte de noviembre
(`docs/INCIDENTE-2026-11-29-PLAN.md`, «En paralelo, sin publicar el sitio»). La A no depende de nada. La B (la 0043),
con la numeración de hoy, va después de la 0041 y la 0042: necesita la versión 2 publicada y su botón presionado, y el
botón necesita antes la parte A instalada y en verde (E-61). Si quiere la guardia antes, pida que lleve otro número
(E-64, camino b; B.1). Después de la 0043 va la 0044 (versión 4, `docs/ACTIVACION-AVISOS.md`), que la necesita.

**El orden de todo** (plan, sección 4; el mismo en cada guía y en `docs/MIGRACIONES.md`): 1) versión 0 con el contador
(noviembre abierto o reabierto antes de cerrar la caja del día del corte o cualquier caja de un día de noviembre, y
antes de cualquier «Asentar»: el asiento automático está encendido; la caja de un día de diciembre, una vez abierta, se
cierra cada noche como siempre); 2) versión 1 publicada y abierta en cada aparato; 3) respaldo en dos partes en verde;
4) vigía de caída; 5) versión 2 publicada y su botón presionado, luego la 0041, la 0042 y la 0043 en una ventana (E-64);
6) la 0044 (con la 0043 aplicada y un «Respaldo inmediato» en verde antes) y la versión 4; 7) la 0045 (con la 0044
aplicada, fuera del horario; opcional: sin ella las páginas leen como hoy; su apagado es un ajuste de Inicio que no
revierte nada, y revertirla después del paso 8 quita también la versión 6) y después la versión 5 (E-69); 8) la 0046
(con la 0045 aplicada, fuera del horario; sus tablas y funciones quedan apagadas hasta la respuesta del contador, A-17)
y la versión 6, que apagada no cambia nada para el personal; encenderla, solo con esa respuesta (E-71); 9) la versión 7,
el sitio público aparte (E-72): primero su decisión, la excepción a D-001 (un repositorio público aparte, sin secretos)
y dónde publicar; la 0047 (con la 0046 aplicada y un «Respaldo inmediato» en verde; sola no cambia nada visible: quince
funciones de solo lectura que ninguna página usa mientras «publico» esté vacío); después el repositorio aparte con su
primera corrida en verde, el vigía de la copia (recomendado, E-73) y, al final, «publico» en el sitio publicado y cada
TV recargada; 10) el contrato (E-74), al menos dos semanas después de la 0047 y de la versión 7 en uso, cuando el
diagnóstico de la Pantalla A y de la Pantalla B diga «Copia publicada: en uso» (el tablero viejo no tiene esa línea y se
recarga solo cuando se publica una versión nueva del sitio; una TV que diga «no puede comprobarla (SHA-256)» lee siempre
de la base y no detiene este paso), con las corridas en verde y cada TV recargada justo antes; 11) los 14 días de
medición para volver al plan gratuito, que vuelven a empezar con cualquier cambio de consumo (una publicación, encender
o apagar un ajuste de cajas y cocina, aplicar o revertir la 0045, las primeras corridas del publicador, que copian las
fotos una vez; el contrato no los reinicia). En cada publicación, etiquete solo el commit que el asistente le nombre
para ese paso: el último commit de la rama `claude/proveedores` en GitHub (PR #8) trae juntas las versiones 0 a 7. Y
el commit de cada paso trae todo lo ya publicado: uno al que le falte una versión ya en uso (por ejemplo la 1, del
paso 2) la quitaría al publicarse; el asistente lo comprueba antes de nombrarlo (`tests/tools/release-contains-live.sh`).

Esta guía es el paso 3 (parte A) y, dentro del paso 5, la 0043 (parte B).

| Pieza | Qué cambia | Dónde lo hace usted | Necesita publicar el sitio |
|---|---|---|---|
| **A. Respaldo en dos partes** | La copia de la base ya no depende de las fotos; las fotos van aparte y solo se baja lo nuevo | Su repositorio privado `canopy-respaldos` (4 archivos) | No |
| **B. Guardia del chat** | El registro de preguntas del chat de la portada tiene topes para todos los visitantes juntos | Supabase → SQL Editor (migración 0043) | No para la 0043 misma; sí la versión 2 antes (por la 0042), salvo que la guardia lleve otro número |

Lo hace **solo usted**. El asistente **no abre** `canopy-respaldos` ni entra a Supabase: usted sube los archivos, corre
los trabajos y copia en el chat las líneas del resumen (no tienen datos privados). Ninguna de las dos piezas pide un
secreto, una llave ni una cuenta nueva, ni cuesta nada.

---

## A. El respaldo en dos partes

### A.0 Por qué

En el corte de noviembre, Supabase rechazó todas las solicitudes (402). El respaldo nocturno bajaba cada foto del menú
por esa misma vía y una sola foto rechazada detenía toda la corrida **antes de cifrar y guardar la copia de la base**:
ninguna noche del corte quedó copia. Además, una consulta que fallaba después de entrar a la base cortaba la corrida
sin la línea «ERROR en el paso» y sin anotar la falla, y las fotos se comprobaban solo por su tamaño.

Desde esta versión:

- **«Respaldo nocturno» (2:17 a. m.) copia solo la base**: copia, prueba de restauración, cifrado, guardado y la fila en
  la base («base: verificada»), pase lo que pase con las fotos. Toda falla de la base es visible: la línea «ERROR en
  el paso: …», una fila «falló» si la base contesta, y la corrida en rojo. La fila buena se anota solo cuando GitHub
  ya guardó el archivo cifrado.
- **«Respaldo de fotos» (1:47 a. m.) copia las fotos aparte**: lee la lista por la base, baja solo las nuevas o
  cambiadas (y cada 7 días una copia fresca de cada una), comprueba cada una (respuesta 200, tamaño, huella y md5), las
  cifra en `canopy-fotos-….tar.age` y dice «fotos: completas (M de M)», «incompletas (N de M)» u «omitidas». Nunca
  «completas» si falta una, ni la noche en que desaparecen de Storage muchas fotos de golpe. Si no son completas, esa
  corrida queda en rojo y GitHub le escribe; la de la base no cambia. Las facturas de gastos (cuando existan las llaves
  S3, E-17) van también aquí, cada una con su suma en la lista de la copia.
- `ops/backup/restore-fotos.sh` devuelve las fotos y las facturas comprobadas, también de otra fecha (`--hasta`), y si
  el archivo más nuevo está dañado usa el anterior y lo dice.
- Bajar las fotos ya no cuesta 34 MB cada noche (unos 1,04 GB al mes): cuesta lo nuevo, más una copia fresca de todas
  por semana (unos 150 MB al mes con las fotos de hoy; menos cuando la versión 2 las reduzca).
- La fila de cada noche lleva en su segunda línea el último estado de las fotos, en una forma fija que la tarjeta de
  Inicio leerá desde la versión 4 («base ok, fotos incompletas» se distingue de «base fallida»). Hasta entonces la
  tarjeta de Inicio sigue igual: muestra la base. Detalle: `docs/RESPALDOS.md`, «Cómo queda anotado».

### A.1 Antes

1. **Guarde el último respaldo bueno que tenga** (E-48). Reemplazar archivos no borra corridas ni archivos de corridas
   viejas, pero GitHub borra cada archivo a los 14 días por su cuenta.
2. Elija un momento sin una corrida en marcha (no entre la 1:40 y las 3:00 a. m., ni mientras «Actions» muestre una
   corrida amarilla).

### A.2 Los archivos que se reemplazan en `canopy-respaldos` (exactamente estos cuatro)

Todos están en la carpeta `ops/backup/repositorio-respaldos/` de este repositorio (rama de esta versión):

| En `canopy-respaldos` | Qué hacer | De dónde |
|---|---|---|
| `backup.sh` | **reemplazar** | `ops/backup/repositorio-respaldos/backup.sh` |
| `.github/workflows/respaldo.yml` | **reemplazar** | `ops/backup/repositorio-respaldos/.github/workflows/respaldo.yml` |
| `.github/workflows/respaldo-fotos.yml` | **agregar** (es nuevo) | `ops/backup/repositorio-respaldos/.github/workflows/respaldo-fotos.yml` |
| `README.md` | **reemplazar** | `ops/backup/repositorio-respaldos/README.md` |

No cambian (no los toque): `comprobar-conexion.yml`, `ensayo-pruebas.yml`, `ensayo.sh`, `anonimizar.sql`,
`restore-stub.sql`. No cambia ningún secreto ni variable. Opcional, en la pestaña **Variables**: `FOTOS_RENOVAR_DIAS`
(cada cuántos días se baja de nuevo cada foto; 7 si no la pone; 0 = todas cada noche, como antes).

Cómo:

1. `canopy-respaldos` → **Add file → Upload files** → arrastre `backup.sh` y `README.md` → **Commit changes**.
2. Entre a la carpeta `.github/workflows` del repositorio → **Add file → Upload files** → arrastre `respaldo.yml` y
   `respaldo-fotos.yml` → **Commit changes**. (Si los arrastra desde la carpeta completa, en Mac la carpeta `.github`
   está oculta: Cmd+Shift+. la muestra.)
3. Compruebe: `backup.sh` empieza con `# Canopy OS · nightly backup, in two independent parts`; en **Actions**
   aparecen «Respaldo nocturno» y «Respaldo de fotos».

### A.3 Las primeras corridas (unos 15 minutos)

1. **Actions → Comprobar la conexión (sin respaldo) → Run workflow.** Debe quedar verde con
   `conexión verificada: entró canopy_backup …`.
2. **Actions → Respaldo de fotos → Run workflow.** Verde. El resumen debe decir
   `fotos: completas (37 de 37; 37 nuevas, 0 ya copiadas) · …` (el número es el de fotos que tenga hoy) y
   `listo: canopy-fotos-….tar.age`. La primera vez baja todas (unos 34 MB).
3. **Otra vez Actions → Respaldo de fotos → Run workflow.** Verde, con `0 nuevas, 37 ya copiadas`: esta vez no bajó
   ninguna (la copia anterior ya las tiene).
4. **Actions → Respaldo nocturno → Run workflow.** Verde. El resumen debe decir `restauración verificada: …`,
   `base: verificada (…)`, `la fila lleva también: fotos: completas (37 de 37; 0 nuevas, 37 ya copiadas) · …` y
   `anotado: base: verificada …`. La tarjeta **Respaldos** de Inicio queda verde.
5. En cada corrida, abajo en **Artifacts**, descargue `respaldo-cifrado` y `fotos-cifradas`; compruebe que su llave abre
   cada `.tar.age` (`docs/RESPALDOS.md`, paso 3.6): sin mensaje = bien.
6. **Al día siguiente:** las dos corridas automáticas de la noche, verdes.
7. Copie en el chat las líneas de los resúmenes de 2, 3, 4 y 6.

Si algo sale distinto:

- `fotos: incompletas (…)` con `HTTP 404`: una foto que el menú nombra y Storage ya no tiene. La copia de la base no
  cambia. Copie la línea en el chat.
- `fotos: incompletas (0 de …; faltan …: …)` en todas las fotos, con «el contenido no coincide con su ETag»: Storage
  anota sus huellas de otra forma que la probada aquí; no es un problema de las fotos. Copie la línea en el chat: se
  ajusta la comprobación (nunca se dirá «completas» de más mientras tanto).
- `fotos: sin dato (…)` en la fila de «Respaldo nocturno»: todavía no corrió «Respaldo de fotos», o GitHub no le guardó
  su estado, o el último tiene más de 36 horas («el último estado tiene más de 36 horas: …»: «Respaldo de fotos» dejó
  de correr o de terminar). Corra «Respaldo de fotos» y luego «Respaldo nocturno».
- `fotos: incompletas (…; faltan …: ya no está en Storage)`: esa noche desaparecieron de Storage muchas fotos de la
  copia anterior (3 o más y una de cada cinco o más). Si fue a propósito, no haga nada (la noche siguiente vuelve a
  verde). Si no: `docs/RESPALDOS.md`, «Fotos de otra fecha».
- `ERROR en el paso: …` en «Respaldo nocturno»: la línea dice qué paso y por qué; si es `guardar la copia cifrada`,
  GitHub no guardó el archivo (por ejemplo, el espacio de 500 MB para archivos lleno: Settings → Billing). Copie la
  línea en el chat.

### A.4 Riesgos

- **Nada de esto corrió todavía en GitHub.** Los scripts se probaron en copias locales (con un Storage simulado que
  contesta 402, 404, otras versiones y tamaños); los pasos de GitHub (la caché que pasa el estado de las fotos de un
  trabajo al otro, las condiciones de cada paso) se revisaron pero solo la primera corrida los prueba de verdad.
- **Las fotos quedan en una cadena de archivos.** Para tenerlas todas hace falta el archivo de fotos más nuevo y los
  que su lista nombra (los de la última semana con 7 días). GitHub guarda cada archivo 14 días; su computadora (si
  sincroniza) los guarda todos sin retirarlos; el almacenamiento externo, si lo tiene, 45 días o más.
- **Si GitHub atrasa «Respaldo de fotos»** hasta después de «Respaldo nocturno», la fila lleva el estado de la noche
  anterior, con su hora. La copia de la base no espera a las fotos.
- **Si se pierde la caché** (GitHub la borra tras 7 días sin uso, o alguien la borra en Actions → Caches), la copia de
  fotos siguiente baja todas otra vez. Es seguro; solo más tráfico esa noche.
- **Un depósito de fotos vacío** desde el principio se anota «completas (0 de 0; depósito vacío)», con un aviso. Si la
  copia anterior tenía fotos, esa noche es «incompletas (0 de M; …: ya no está en Storage)», en rojo, una sola noche.
- **Las descargas se detienen a los 20 minutos** (las que falten: «no se intentó: tiempo agotado», en rojo; se piden la
  noche siguiente). Con 37 fotos tarda segundos; solo importa si Storage contesta muy lento.
- **La comprobación por md5**: cuando la huella que Storage anota es un md5 (la forma normal de una foto subida de una
  vez), el contenido bajado debe tener ese md5. Si Storage anotara otra cosa con esa forma, todas saldrían «el
  contenido no coincide con su ETag»: un «incompletas» de más, nunca un «completas» de más.
- **Su computadora** (opcional): el script nuevo de sincronización cuenta solo los respaldos de la base en «Más nuevo»
  y pone los archivos de fotos en su propia línea. Para tenerlo, vuelva a correr el instalador (`docs/RESPALDOS.md`,
  paso 4.4); en Windows además busca en las subcarpetas año/mes que deja `rclone` (sin eso, con `REMOTE`, no
  archivaba ningún respaldo). No se probó en Windows.
- **Las facturas de gastos** pasan del trabajo de la base al de las fotos (hoy no se copian: faltan las llaves S3, E-17).
- **Una falla pasajera de la base** ahora deja siempre la línea «ERROR en el paso», una fila «falló» y la corrida roja
  (antes, a veces, solo la corrida roja). Es lo que se quería: la tarjeta lo cuenta.

### A.5 Vuelta atrás

1. Vuelva a subir los tres archivos anteriores, tal como están en la versión publicada `v2026.11.10-1` (en GitHub:
   el repositorio de desarrollo → etiqueta `v2026.11.10-1` → `ops/backup/repositorio-respaldos/` → cada archivo →
   **Raw** → guardar): `backup.sh`, `.github/workflows/respaldo.yml` y `README.md` (no cambiaron desde el 15 de octubre;
   son iguales en `v2026.11.09-1`, que este paso nombraba antes).
2. En `canopy-respaldos`, borre `.github/workflows/respaldo-fotos.yml` (o **Actions → Respaldo de fotos → Disable
   workflow**).
3. Corra «Respaldo nocturno» y espere el verde. Vuelve a copiar base y fotos juntas, con la debilidad de antes (una foto
   rechazada deja la noche sin copia de la base).

No hay nada que deshacer en la base (esta pieza no tiene migración). Las filas anotadas con la versión nueva quedan; la
tarjeta de hoy lee solo su estado. Los archivos `canopy-fotos-…` siguen sirviendo con `restore-fotos.sh`. La caché
`fotos-estado-…` puede quedar o borrarse en Actions → Caches.

---

## B. La guardia del registro de preguntas del chat (migración 0043)

### B.0 Por qué y qué hace

La portada anota sin ingreso, con la llave pública (pública por diseño), cada pregunta que un visitante le hace a la
Guía del Jardín. La 0043 agrega una guardia para **todo** el registro:

- cada pregunta, a lo sumo 300 letras (la página manda 300 como máximo); la respuesta que usó la guía, a lo sumo 64.
  Más largo: se rechaza;
- la hora de cada pregunta la pone la base;
- a lo sumo **20 preguntas guardadas por minuto y 200 por hora**, entre todos los visitantes;
- a lo sumo **20 000 preguntas guardadas en total**; llegado ese número no se guarda ninguna nueva hasta que usted decida
  (leerlas, archivarlas o dejar de grabar: plan, decisión 5);
- dos preguntas en el mismo instante se cuentan de a una: la segunda no se guarda.

Una pregunta por encima de un tope **no se guarda, sin error**: la página no espera nada del registro y el chat contesta
igual (probado en el navegador con el código del chat de la página publicada, sin cambiarlo). La guardia limita lo que crece la base; no limita cuántas
solicitudes llegan.

### B.1 Antes

1. **La 0043 va después de la 0042** (los números van en orden de entrega: la 0041 es la versión 0, ventas en papel; la
   0042 es la versión 2, fotos livianas). La 0042 se aplica después de publicar la versión 2 y de presionar su botón, y
   el botón espera a la parte A en verde. La revisión independiente (D-075) pide la guardia en la **primera tanda** de
   cambios de base que usted aplique. Pero la versión 0 tiene fecha: la declaración de IVA de noviembre (A-20). Elija
   uno (E-64):
   - a) si la versión 0 puede esperar: la 0041, la 0042 y la 0043 en la misma ventana, en ese orden, con la parte A en
     verde y la versión 2 publicada y su botón presionado antes. Aplicar la 0041 no necesita el visto bueno del
     contador: su interruptor sigue apagado hasta que él apruebe;
   - b) pedir que la guardia lleve otro número y vaya antes que la 0041 (entonces solo necesita la 0040; si faltan la
     0039 y la 0040, van antes: E-60). Es un cambio de programa, no hecho;
   - c) si la versión 0 no puede esperar: la 0041 sola ahora, y la 0042 y la 0043 juntas en una ventana posterior. Con
     c) la guardia queda en la segunda tanda: anótelo.

   Con cualquier camino, la 0044 (versión 4) va después de la 0043, con su propio «Respaldo inmediato» en verde antes
   (paso 6 del orden).
2. «Respaldo inmediato» en verde (Actions → Respaldo nocturno → Run workflow).
3. Solo lectura, en el SQL Editor: `select count(*) from public.chat_questions;`. Debe ser menor que 20 000 (si no, no
   se guardaría ninguna pregunta nueva: avíselo antes de aplicar).
4. Solo lectura: `supabase/tools/production-snapshot.sql`; guarde el resultado para compararlo en B.3.

### B.2 Aplicar

Fuera del horario de atención, como cualquier migración (`docs/MIGRACIONES.md`, pasos 4 y 5): Supabase → SQL Editor →
New query → pegue **todo** `supabase/migrations/0043_chat_preguntas_guardia.sql` → **Run**. Debe decir *Success*. Es
una sola transacción: si sale un error, no se aplicó nada; copie el mensaje en el chat.

### B.3 Comprobar

1. `supabase/tools/release-check.sql` (solo lectura): `migrations_missing` = `[44, 45, 46, 47]` (de la 0044 a la 0047
   van después: pasos 6, 7, 8 y 9 del orden). Otro valor: deténgase y copie el resultado en el chat.
2. Solo lectura:
   `select tgname from pg_trigger where tgrelid = 'public.chat_questions'::regclass and not tgisinternal order by 1;`
   Debe mostrar `chat_questions_guard` y `chat_questions_guard_total`.
3. `supabase/tools/production-snapshot.sql` (solo lectura), comparado con el que guardó antes: `0043` = 1 en
   `functions_by_version`, `functions_total` uno más, `functions_changed` y `functions_unknown` vacíos,
   `triggers_differ` = `{}`, `chat_questions_asked_at_idx` en `indexes` → `chat_questions`; lo demás igual (en
   `data_fingerprint` solo puede cambiar `chat_questions`, si alguien preguntó algo entretanto).
4. En un teléfono, abra la portada, pregúntele algo a la Guía: contesta como siempre.
5. Si corrió la pausa del registro (B.6): decida volver a grabar (B.6) o seguir sin grabar.

### B.4 Riesgos

- En un minuto con más de 20 preguntas (todas las visitas juntas), las de más no quedan anotadas. Es un registro para
  conocer las preguntas, no un dato del negocio.
- Al llegar a 20 000 no se anota ninguna más hasta que usted decida.
- Crear el índice bloquea el registro de preguntas un instante: una pregunta que llegue en ese instante espera (la
  página no lo nota).

### B.5 Vuelta atrás

SQL Editor → pegue **todo** `supabase/tools/reversion-0043.sql` → Run. Debe decir `listo: la 0043 se quitó; …`. Quita
la guardia, su función y su índice; no borra ni cambia ninguna pregunta; la guardia de la 0028 queda. Después,
`release-check.sql` dice `migrations_missing` = `[43, 44, 45, 46, 47]`. Si una migración posterior (de la 0044 a la
0047) ya está aplicada, se niega sin cambiar nada: revierta antes, de la más nueva a la más vieja, la 0047 (`reversion-0047.sql`, con su contrato revertido antes si está aplicado: `docs/ACTIVACION-SITIO-PUBLICO.md`, «Vuelta atrás»), la 0046, la 0045
(`docs/ACTIVACION-MARCAS-GUARDADAS.md` §8, `docs/ACTIVACION-CONSULTAS.md` §7) y la 0044 (`reversion-0044.sql`, con el trabajo «Lectura de consumo» desactivado antes;
`docs/ACTIVACION-AVISOS.md`, «Cómo deshacer»). No hace falta publicar nada.

### B.6 La pausa del registro hasta la 0043 (opcional, D-084)

Por el camino c (el que usted eligió el 2026-12-14), la 0043 llega en la segunda tanda. Mientras tanto puede dejar de
grabar las preguntas nuevas (E-75):

- **Pausar**, con su autorización, fuera de la hora del respaldo nocturno (02:17) y sin un «Respaldo inmediato»
  corriendo: SQL Editor → pegue **todo** `supabase/tools/pausa-registro-chat.sql` → **Run**. Debe dar una fila con
  `registro_de_preguntas` = `pausado` y `visitantes_pueden_escribir` = `false`; guarde la fila (`permisos_antes`).
  Mientras dure, la Guía sigue contestando y, cuando no sabe una respuesta, sigue diciendo «La guardé para el equipo del
  café», pero esa pregunta no se guarda. Si un respaldo coincidió con la pausa y salió en rojo, repítalo.
- **Volver a grabar**, después de B.3 y si usted lo decide: pegue **todo** `supabase/tools/reanudar-registro-chat.sql`
  → Run: `grabando`, `visitantes_pueden_escribir` = `true`, `guardia_0043` = `activa`. Antes de la 0043, o con su guardia apagada, se
  niega sin cambiar nada. También puede seguir sin grabar (la opción «dejar de grabar» de «Lo que usted decide», punto 5).
- **Después de restaurar en producción** un respaldo tomado antes de la pausa, la pausa se deshace: vuelva a correrla
  mientras falte la 0043.
- Si se detiene con «No quedó pausado…», no cambió nada: copie el mensaje en el chat.

---

## Lo que usted decide

1. Cuándo cambiar los cuatro archivos (A) y cuándo aplicar la 0043 (B), con uno de los caminos de B.1.
2. Cada cuántos días se baja de nuevo cada foto (`FOTOS_RENOVAR_DIAS`, 7 si no dice nada).
3. Si una copia de fotos incompleta debe escribirle cada noche (hoy: sí, la corrida queda en rojo).
4. Dónde vive una copia fuera de GitHub (almacenamiento externo E-17/E-12, o su computadora). Cloudflare R2 pide una
   tarjeta registrada aunque se quede en lo gratis (`docs/RESPALDOS.md`, «Costos»).
5. Qué hacer con el registro de preguntas cuando se acerque a 20 000.
6. Si su computadora debe retirar los archivos de fotos viejos (hoy los guarda todos: unos 150 MB por mes).
7. Si desaparecen fotos de Storage de a poco (menos de una de cada cinco por noche), hoy solo queda un aviso en el
   resumen: si prefiere rojo también en ese caso, avíselo.
