# Activar los avisos y el respaldo a la vista (versión 4)

Plan del corte de noviembre (`docs/INCIDENTE-2026-11-29-PLAN.md`, D-071), versión 4 «Avisos y respaldo a la vista»;
registro D-077. Sus pasos: E-54 (paso 1), E-67 (pasos 2 a 5) y E-68 (paso 6).
Esta guía la sigue el dueño. Claude preparó y probó todo **en copias locales**: **no publicó nada, no aplicó nada en
Supabase, no entró a ninguna cuenta y no abrió su repositorio privado**. Cada paso que toca producción lo hace usted,
cuando lo decida, y cada uno se puede deshacer solo (vea «Cómo deshacer»).

**Por qué:** del 24 al 29 de noviembre Supabase restringió el proyecto por cuota (HTTP 402) y nadie se enteró a tiempo:
no había quien avisara desde fuera, nadie veía cuánto del cupo se iba gastando, y la tarjeta de Inicio no decía que
la copia de la base tenía días. Esta versión agrega tres avisos y quita trabajo inútil a las TV, **sin ningún servicio
ni suscripción nueva**: todo corre en su cuenta de Google, en su repositorio privado de GitHub (minutos gratuitos) y en
la misma base.

---

## Qué cambia

1. **Vigía de caída** (`ops/vigia/`): un programa corto en **su cuenta de Google** que cada 5 minutos pregunta al
   sistema del café una cosa pequeña con la llave pública. Si dos veces seguidas no contesta bien, **escribe a dos
   correos** (usted y una segunda persona): **una vez por caída**, otra cuando vuelve, y uno cada semana «sigo
   vigilando». Distingue el 402 (cuota: asunto **URGENTE**) de los demás errores, de «no contestó a tiempo» y de «sin
   respuesta». Un 402 sale **siempre** (y si una caída ya avisada pasa a ser un 402, llega un URGENTE aparte); solo las
   caídas cortas (menos de 30 minutos, sin 402) tienen tope: 3 al día y luego un correo «sube y baja». El simulacro
   corre **al lado** del vigía real, que sigue revisando. La llave se revisa por dentro: una `service_role` o de otro
   proyecto se rechaza. Guía: `ops/vigia/INSTALAR.md`.
2. **Lectura de consumo cada 6 horas** (trabajo «Lectura de consumo» en su repositorio privado `canopy-respaldos`):
   entra con una cuenta que **solo puede tomar la lectura** (`canopy_consumo`) y estima, contra los cupos del **plan
   gratuito**, las fotos servidas desde la copia rápida (Cached Egress), el resto del tráfico (Egress), las consultas
   registradas (Logs Ingest), el tamaño de la base (Database Size), los archivos (Storage Size) y, si se deja leer, el
   disco. Por cada cosa: el porcentaje y cuántos días quedan. El tráfico se proyecta al **peor** de dos ritmos: el de
   las últimas ~24 horas y el del **peor día completo de los últimos 14** (un día de mucho tráfico sigue contando dos
   semanas; hoy cuenta solo cuando termina; el mensaje dice cuál usó). El nivel sale del porcentaje tal como se muestra (74,96 % se ve «75,0 %» y es un
   75). Además, las dos cifras con que se decide volver al plan gratuito: **días de cupo al peor día** (45 o más) y
   cada **tamaño en 12 meses** (80 % o menos).
   - **50 %**: solo la tarjeta de Inicio (ámbar).
   - **75 % y 90 %**: la corrida queda en **rojo** y GitHub le manda un correo con una línea simple, por ejemplo
     «AVISO 90 %: Resto del tráfico (Egress) llegaría al 92 % del cupo gratuito (5 GB) en un ciclo de 31 días al ritmo
     del peor día de los últimos 14 (…); a este ritmo, el cupo entero dura unos 4 días». Mientras dura, en rojo una vez
     cada 20 horas (y en seguida si sube de nivel). Entre tanto, la corrida queda verde pero su título dice **«Sigue el
     AVISO»** y deja una anotación amarilla: nunca «bien» con algo en 75/90 %.
   - Un ritmo de tráfico necesita **un día de lecturas** (20 horas) para poner la corrida en rojo; con menos, dice
     **«Posible AVISO … (ventana corta de N h)»** en el título y la anotación, salvo un 90 % con 6 horas o más, que sí
     avisa (y lo dice). Una lectura hecha menos de una hora después de la anterior no calcula ritmo.
   - **La lectura falla en rojo, nunca en verde con un 0**: sin la extensión que cuenta las consultas, sin permiso,
     **sin ver el texto de las consultas** (la cuenta dueña de la función necesita `pg_read_all_stats`: sin eso las
     fotos no se pueden estimar), contadores reiniciados, la lectura anterior vieja (más de 14 h), Storage sin el
     tamaño de ningún archivo, una respuesta vacía, nula o imposible, o sin conexión. La falla queda anotada en la base
     y la tarjeta la muestra. Si la corre otra vez a mano después de una falla, **mide de nuevo** (hasta 3 lecturas en
     20 minutos; después repite la última **con su color**, rojo si falló).
   - Lo que no es falla pero conviene saber va en una **Nota** (tarjeta y resumen): archivos sin tamaño anotado (la
     cifra de Archivos es un mínimo), o el servidor que descartó entradas poco usadas de su conteo.
   - Es una **estimación**: dice «sin calibrar» hasta que usted la compare una semana con la página **Usage** de
     Supabase (paso 6), pero **avisa igual** (las fotos también): mejor un aviso que confirmar en Usage que un silencio.
     Las constantes viven en **un solo lugar** (`canopy.consumo_calibracion`, una fila por calibración; vale la más
     nueva) y se cambian solo con `supabase/tools/consumo-calibrar.sql`.
3. **Tarjeta «Respaldos» de Inicio en dos partes**: la **base de datos** y las **fotos**, cada una con su punto de color
   y su edad. La base se pone **roja con más de 50 h sin copia verificada** (ámbar después de 26 h; `docs/RESPALDOS.md`),
   digan lo que digan las fotos: **nunca una línea verde tapa una copia vieja de la base**. Las fotos dicen «copia
   completa / incompleta (copiadas N de M) / fotos omitidas / sin copia en las últimas 36 h» con el motivo anotado.
   Una fila del respaldo viejo de una parte se muestra como «en la misma copia que la base». Sin la 0044, la tarjeta de
   siempre.
4. **Tarjeta «Consumo del plan gratuito» de Inicio**: la última lectura, cada cupo con su punto (verde, ámbar al 50 %,
   rojo al 75 y 90 %; sin punto = «no disponible», con el motivo), «sin calibrar» mientras lo esté, y «atrasada» si la
   última lectura tiene más de 14 h. El título toma el nivel más alto de las filas: una fila roja nunca queda bajo un
   título verde. Cada fila dice también «peor día: el cupo dura N días (45 o más para volver al plan gratuito)» o «en
   12 meses: N % (80 % o menos…)», y Archivos en ámbar con «un mínimo: N archivos sin tamaño anotado» si los hay.
5. **Las TV preguntan «¿cambió algo?»** antes de bajar el menú y sus datos (la Pantalla A, la Pantalla B y el tablero
   viejo `tv.html`). La pregunta pesa de 110 a 150 bytes (más los encabezados); la lista completa se baja **solo
   cuando cambió** (y una vez por hora de todos modos). Una respuesta «no cambió» cuenta como confirmación de los
   precios (la regla de 2 y 10 minutos sigue igual). Si la pregunta falla o la función no existe, la TV hace
   **exactamente lo de hoy**. Una foto que no cargó se vuelve a pedir pasado su tiempo de espera (1 minuto en las
   Pantallas A y B, 5 minutos en el tablero viejo), aunque no se baje nada; cada foto se baja una sola vez y queda en la
   memoria de la TV (versión 3).
   Medido en las pruebas (prueba 455, 2026-12-09, a escala de los intervalos reales; «después» incluye la bajada
   completa de cada hora):
   | Página | Antes, por hora | Después, por hora |
   |---|---|---|
   | Pantalla A (cada 30 s) | 240 peticiones · 952 KB | 124 peticiones · 25 KB |
   | Pantalla B (cada 30 s) | 120 peticiones · 67 KB | 122 peticiones · 14 KB |
   | Tablero viejo (cada 45 s) | 240 peticiones · 834 KB | 84 peticiones · 22 KB |

   Son bytes del **cuerpo** de las respuestas con el menú y las diapositivas de prueba (en producción el menú es
   parecido; la Pantalla B con más diapositivas baja más antes y lo mismo después). **Los encabezados no cuentan aquí**:
   según el estudio del corte son cerca de 1,5 KB por petición (2 489 bytes con el cuerpo) y siguen yendo con cada
   pregunta, así que el ahorro real en tráfico es menor que en la tabla (Pantalla A: de unos 1,3 MB a unos 0,2 MB por
   hora). La Pantalla B no hace menos peticiones: cada una pesa una fracción. Cada petición cuenta igual en las
   consultas registradas (Logs Ingest); la Pantalla A y el tablero hacen la mitad o menos.
6. **Migración 0044** (`supabase/migrations/0044_avisos_consumo.sql`): dos tablas nuevas (`canopy.consumo_lecturas`,
   `canopy.consumo_calibracion` con su fila de partida) y nueve funciones nuevas: `canopy.consumo_tomar` (la única que
   puede ejecutar la cuenta de consumo), `public.avisos_inicio` (las tarjetas, solo el dueño), `public.pantalla_sello`
   (la pregunta de las TV, con la llave pública: solo sellos cortos y la hora) y seis ayudantes internos. **Ninguna
   tabla, regla, permiso ni función que ya existe cambia; ningún registro del negocio se toca.** Las lecturas se guardan
   400 días: al tomar una, `consumo_tomar` borra las de más de 400 días (son mediciones del consumo, no registros del
   negocio). Las calibraciones no se borran nunca.

Qué **no** cambia para el personal: nada. Cajas, cocina, reloj, menú QR y contabilidad no la usan.

---

## Orden de los pasos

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

Esta guía es el paso 4 (su paso 1, el vigía) y el paso 6 (sus pasos 2 a 6). El paso 1 no depende de nada: puede ir hoy
mismo. El paso 2 (la 0044) necesita la 0043 aplicada (sin ella se niega sin cambiar nada; la 0043 va con la 0041 y la
0042, E-64) y un «Respaldo inmediato» en verde justo antes. El 3 y el 4 necesitan la 0044. El 5 (publicar) puede ir
antes o después de la 0044: las páginas nuevas funcionan sin ella (la tarjeta de siempre, las TV como hoy). Lo más
simple: el 1 hoy; el 2, el 3, el 4 y el 5 después de la primera tanda de cambios de base; el 6 una semana después.

### Paso 1 · Vigía de caída (hoy mismo, 15 minutos)

Siga `ops/vigia/INSTALAR.md`: instalación y **simulacro** (los dos correos de prueba, marcados «SIMULACRO», deben
llegar a las dos personas). Anote la fecha en «Registro» al final.

### Paso 2 · Aplicar la migración 0044

1. Antes: **«Respaldo inmediato»** en verde (Actions → «Respaldo nocturno» → Run workflow) y la tarjeta de Inicio al
   día.
2. Fuera del horario de atención (espera a lo sumo 8 s por un bloqueo; si no, se detiene entera sin cambiar nada).
   Supabase → SQL Editor → New query → pegar **todo** `supabase/migrations/0044_avisos_consumo.sql` → Run.
   Si usa el «Ensayo en pruebas» (paso 2 de `docs/MIGRACIONES.md`): suba antes a `canopy-respaldos` el
   `anonimizar.sql` de esta versión (`ops/backup/repositorio-respaldos/anonimizar.sql`: conoce las columnas nuevas de
   las lecturas y la nota de la calibración); con el de antes, el ensayo se detiene sin copiar nada.
3. Después, solo lectura: `supabase/tools/release-check.sql` → `migrations_missing` = `[45, 46, 47]` (la 0045, la 0046 y la
   0047 van después: pasos 7, 8 y 9 del orden) y `functions_missing` = las siete de la 0046 (`reloj_…`); y
   `supabase/tools/production-snapshot.sql` → `0044` = 9 en `functions_by_version`, `functions_changed` y
   `functions_unknown` vacíos.
4. Inicio no cambia todavía: la tarjeta en dos partes y la de consumo llegan con la publicación (paso 5). Las páginas
   publicadas hoy no usan la 0044.

### Paso 3 · La cuenta de la lectura de consumo

1. Supabase → SQL Editor → New query (pestaña nueva y vacía) → pegar **todo** `supabase/tools/consumo-cuenta.sql` →
   Run, **sin nada seleccionado**.
2. Resultado esperado: una fila, «estado» que empieza con «lista» y «contrasena» (64 caracteres). Si dice «NO SE CAMBIÓ
   NADA…» o «REVISAR», copie **solo ese mensaje** en el chat (nunca la contraseña).
3. Supabase → **Connect** → **Session pooler**: copie la dirección (`postgresql://postgres.<proyecto>:[YOUR-PASSWORD]@…:5432/postgres`),
   cambie `postgres.` por `canopy_consumo.` (con el punto), ponga la contraseña en lugar de `[YOUR-PASSWORD]` y agregue
   `?sslmode=require` al final.
4. GitHub → `canopy-respaldos` → Settings → Secrets and variables → Actions → **New repository secret**: nombre
   `CONSUMO_DB_URL`, valor esa dirección. La variable `SUPABASE_URL` ya existe (la de los respaldos).
5. Copie cualquier otro texto para sacar la contraseña del portapapeles y cierre la pestaña del SQL Editor. No la
   guarde en ningún otro lugar: si se pierde, vuelva a ejecutar el paso 3 (da una nueva) y cambie el secreto.

La cuenta **no puede leer ni escribir nada del café** (ventas, personal, inventario, contabilidad, fotos, respaldos,
ni las mismas lecturas): solo ejecutar la lectura; a lo sumo 2 conexiones y 60 s por consulta. El archivo se revisa a
sí mismo antes de terminar y se niega si no fuera así (prueba SQL 583).

### Paso 4 · El trabajo «Lectura de consumo» en su repositorio privado

1. Copie a `canopy-respaldos`, igual que los archivos del respaldo: `ops/backup/repositorio-respaldos/consumo.sh` (a
   la raíz) y `ops/backup/repositorio-respaldos/.github/workflows/consumo.yml` (a `.github/workflows/`). Commit.
2. Actions → **Lectura de consumo** → **Run workflow**. Espere 1 minuto.
   - **Verde** con «Bien: todo lo medido está por debajo del 50 %…» y «Las estimaciones de tráfico están sin
     calibrar»: listo. La primera lectura no tiene ritmo todavía («primera lectura: el ritmo se mide desde la
     próxima»): normal; desde la segunda (6 h después) aparecen los porcentajes de tráfico.
   - **Rojo**: lea la línea del resumen. «falta la extensión pg_stat_statements»: Supabase → Database → Extensions →
     active **pg_stat_statements** y vuelva a correrlo. «sin permiso…» (también «sin permiso para ver el texto de las
     consultas de la API»: la cuenta dueña de la función, `postgres`, necesita el rol `pg_read_all_stats`, que no se
     pudo comprobar en su proyecto): copie la línea en el chat. Un error de conexión: revise el secreto (paso 3.3).
     Después de corregir, vuelva a correrlo: tras una lectura fallida mide de nuevo (no repite la falla).
3. Corre solo a las 00:41, 06:41, 12:41 y 18:41 de Costa Rica (GitHub puede atrasarla). Unos 4 minutos de Actions al
   día (unos 120 al mes de los 2 000 gratuitos). **GitHub manda un correo por cada corrida roja**: revise que le llegan
   (Settings de su cuenta GitHub → Notifications → Actions → «Send notifications for failed workflows only»).

### Paso 5 · Publicar la versión 4

Como siempre (`docs/PUBLICAR.md`): la versión trae `website/home.html`, `website/lang.js`, `website/pantalla-menu.html`,
`website/pantalla-promos.html` y `website/tv.html`. Etiquete **solo el commit que el asistente le nombre para esta
versión**: un commit de la rama `claude/proveedores` en GitHub (PR #8) trae también las demás versiones de esa rama
(hoy de la 0 a la 7; vea `docs/CHECKLIST.md`), cada una con su paso en el orden de todo (arriba); publicarlo antes de tiempo pondría en uso, por ejemplo, las fotos livianas antes de su decisión 6.
Y debe traer todo lo ya publicado (la versión 1 y las demás que ya estén en uso): sin ellas, publicarlo las quitaría.
Revise con el asistente la lista de lo que trae la etiqueta antes de publicar. Después:

- Inicio (dueño, con el código del teléfono): la tarjeta **Respaldos** con dos filas y la tarjeta **Consumo del plan
  gratuito**.
- **Las TV:** cada una toma la versión nueva cuando se recarga. **Anote la hora en que publicó** y, en cada TV, la hora en
  que la recargó (o en que se encendió por la mañana): desde ahí sus lecturas pesan una fracción. Ese momento separa
  el «antes» y el «después» en Usage (paso 6). Con `&diag=1` en la dirección de una Pantalla A o B, el diagnóstico no
  cambia; la prueba de que pregunta primero es el conteo de peticiones de Usage del día siguiente.

### Paso 6 · Calibrar (una semana después)

La lectura estima el tráfico con constantes de partida (del estudio del corte). Para que diga la verdad del café:

1. Espere **7 días completos** con lecturas cada 6 horas (la tarjeta de Inicio no debe decir «atrasada»).
2. Supabase → la organización → **Usage**: anote, para un rango de días **completos y en UTC** (por ejemplo del lunes
   00:00 al domingo 23:59 UTC; Usage cuenta por día UTC): **Egress**, **Cached Egress**, de ese total la parte del
   **Shared Pooler** si la muestra aparte (es el respaldo nocturno), y **Logs Ingest** (si aparece), en GB.
3. Supabase → SQL Editor → pegar `supabase/tools/consumo-calibrar.sql`, cambiar **solo** las líneas marcadas con ▶
   (fechas, los GB, el día de inicio del ciclo de Billing si lo sabe) → Run con `guardar := false`: muestra lo que
   calcularía. Si se ve razonable, `guardar := true` → Run. Desde la próxima lectura deja de decir «sin calibrar».
   - Si dice «NO SE CAMBIÓ NADA…», lea el motivo (día sin terminar, sin lecturas suficientes, contadores reiniciados…).
   - Volver a la calibración anterior: `volver_a_la_anterior := true`. Nunca se borra ninguna.
4. Repita cada 3 meses, o si cambia mucho el café (otra TV, otra página pública).

**Cuándo se puede volver al plan gratuito.** La regla está en `docs/VOLVER-AL-PLAN-GRATUITO.md` (sección 3, con su
hoja en la sección 5 y los pasos en la 7); aquí es la misma, sin cambiar nada:

<!-- regla-volver: el mismo bloque, palabra por palabra, en docs/VOLVER-AL-PLAN-GRATUITO.md (3.D) y docs/ACTIVACION-AVISOS.md (paso 6); tests/lint.sh 19 los compara -->
- **las cuatro condiciones**, todas: la versión 1 en todas las cajas, cada una abierta una vez con ella; toda entrada
  pública que guarda algo con tope (la guardia del chat, 0043); el respaldo en dos partes 14 noches seguidas en verde,
  una restauración de prueba y una copia fuera de GitHub; el vigía con su simulacro, una segunda persona con rol Owner
  o Administrator y la tarjeta vigente;
- **14 días seguidos** (dos semanas), medidos después del último cambio que mueve el consumo, sin días de corte;
- tráfico sin caché, tráfico con caché y registros: **días de cupo = cupo gratuito ÷ (peor día × factor de
  temporada) ≥ 45** (38 si mira Usage dos veces por semana); el renglón del tráfico se revisa también con 12 meses de
  crecimiento del respaldo (la copia de cada noche crece con cada venta);
- base de datos y archivos: **lo de hoy + 12 meses de crecimiento ≤ 80 %** del cupo; **disco usado ≤ 1 GB**.

La tarjeta «Consumo del plan gratuito» de Inicio y cada corrida «Lectura de consumo» (versión 4) muestran dos de esas
cifras ya calculadas: «peor día: el cupo dura N días» (sin el factor de temporada: divida N por él) y «en 12 meses:
N %». Son estimaciones, y valen solo calibradas (E-68): sirven para mirar más seguido. La hoja se llena con la página
Usage de Supabase, que decide. Que la tarjeta esté por debajo del 75 % no basta: el 75 % de un ciclo de 31 días es un
cupo de unos 41 días al peor día. Es una decisión suya: la lectura la mide, no la supone. Hasta entonces, no baje de
plan.
<!-- fin regla-volver -->

---

## Qué hacer con un aviso

| Aviso | Qué hacer |
|---|---|
| Correo **URGENTE … CUOTA (402)** del vigía | Es el corte de noviembre. Con la versión 1 publicada, las cajas siguen vendiendo con lo guardado; sin ella, notas en papel (`docs/RECUPERACION-CORTE-2026-11.md`). **El Reloj no guarda marcas: hoja de papel**. Para quitarlo ya: Supabase → Billing → Upgrade a Pro (si está en el gratuito) o revise el tope de gasto (Spend Cap) si ya está en Pro. Avise a quien abre. |
| Correo **NO responde** del vigía | Mire <https://status.supabase.com> y abra la Caja en un aparato. Si dice «llave pública rechazada» (401), alguien cambió las llaves: hay que publicar con la nueva y cambiarla en el vigía. |
| Correo **VOLVIÓ** del vigía | Abra la Caja en cada aparato: que diga «en línea» y suba sus ventas pendientes. El Reloj: pase las marcas del papel. Mañana, la tarjeta Respaldos en verde. |
| Corrida **roja** «AVISO 75 %» o «AVISO 90 %» de la Lectura de consumo | Lea qué cupo y cuántos días quedan (y si es al ritmo del peor día). Abra Usage en Supabase y compare. Si es real: busque la causa (una TV nueva, una página pública muy visitada, fotos pesadas) o pase a Pro antes de que se acabe. Con 90 % y menos de 7 días: pase a Pro **hoy**. Si dice «sin calibrar», compare con Usage antes de decidir. |
| Corrida **verde** con título «Sigue el AVISO» o «Posible AVISO» (anotación amarilla) | Ya se avisó en las últimas 20 horas, o la estimación todavía es de una ventana corta. Mírelo en la tarjeta de Inicio; el correo vuelve si sube de nivel o pasan 20 horas. |
| Corrida **roja** «FALLÓ la lectura de consumo» | Lea el motivo. «Lectura anterior vieja» o «contadores reiniciados»: la siguiente lectura suele volver a verde sola. «Falta la extensión», «sin permiso» o «sin permiso para ver el texto de las consultas»: paso 4.2 (la cuenta dueña de la función necesita `pg_read_all_stats`). Si corrige algo, córrala otra vez a mano: mide de nuevo. Tres corridas rojas seguidas: copie el motivo en el chat. |
| Tarjeta Respaldos: **base** en rojo o ámbar | `docs/RESPALDOS.md`, «Si la tarjeta está ámbar o roja». Corra «Respaldo inmediato». |
| Tarjeta Respaldos: **fotos** en ámbar o rojo | La copia de la base sigue sirviendo. Abra la corrida «Respaldo de fotos» y lea su resumen (`docs/RESPALDOS.md`). |
| No llegó el correo semanal del vigía | `ops/vigia/INSTALAR.md`, «Si el vigía se detiene». |

---

## Riesgos

- **Es una estimación.** El tráfico no se puede medir desde la base: se estima con constantes. Sin calibrar puede
  equivocarse por mucho, hacia arriba o hacia abajo: por eso dice «sin calibrar», y aun así avisa (revisión del
  2026-12-09: el corte de noviembre fue justamente de fotos). Un aviso sin calibrar puede ser de más: compárelo con
  Usage. La verdad sigue siendo la página Usage de Supabase.
- **Si el trabajo «Lectura de consumo» se detiene** (alguien lo desactiva, se borra el archivo o GitHub deja de
  correrlo), **no llega ningún correo**: la tarjeta de Inicio se pone ámbar
  («atrasada») a las 14 horas, y la primera lectura que vuelva a correr falla en rojo («faltaron lecturas»). Mire la
  tarjeta de Inicio al menos una vez por semana. (No se puso en rojo el respaldo nocturno por esto: su correo rojo
  tiene que seguir significando «el respaldo falló».)
- **Un 75/90 % que sigue** solo manda correo una vez cada 20 horas; entre tanto la corrida queda verde con «Sigue el
  AVISO» en el título y una anotación amarilla (GitHub no manda correo por las anotaciones).
- **pg_stat_statements:** en Supabase viene activa, pero no se probó en su proyecto si la función puede leer el conteo de
  las cuentas de la API ni el texto de las consultas (para distinguir las lecturas con fotos). Si no puede, la lectura lo
  dice («no disponible» o falla en rojo), nunca da 0. Supabase reinicia esos contadores a veces (al reiniciar el
  servidor): esa lectura queda en rojo («contadores reiniciados») y la siguiente vuelve a medir.
- **El vigía depende de su cuenta de Google.** Si la cuenta se desactiva o se quita el permiso, se detiene sin avisar:
  por eso el correo semanal. Los correos pueden caer en spam: márquelos «No es spam» en el simulacro.
- **Las TV y un cambio que vuelve atrás:** el sello de cada TV incluye la versión de cada fila (no solo su contenido),
  así que un cambio y su vuelta atrás (un precio de 1 800 a 2 000 y otra vez a 1 800) también cambian el sello y la
  TV baja la lista otra vez (prueba 582 y 455 S8). Lo único que hace es una bajada de más: una edición que no cambia
  nada visible (guardar sin cambios) también la provoca. Un cambio normal se ve en la lectura siguiente, como hoy
  (prueba 455, S2 y S6).
- **La 0044 suma muy poco a la base:** una fila cada 6 horas (unos 1 400 al año, unos KB cada una).
- **Una cuenta más con contraseña** (`canopy_consumo`): solo puede tomar la lectura; su contraseña vive solo en el
  secreto de GitHub. Si sospecha que se filtró: paso 3 otra vez (da una nueva) o quítela (abajo).

---

## Cómo deshacer (cada paso por separado)

| Paso | Cómo deshacer | Qué queda |
|---|---|---|
| 1 Vigía | script.google.com → Vigía Canopy → función **desinstalar** → Ejecutar (pausa); o mover el proyecto a la papelera | Nada del café cambia |
| 4 Trabajo de consumo | `canopy-respaldos` → Actions → Lectura de consumo → «…» → **Disable workflow** (o borrar `consumo.yml`) | Las lecturas anotadas quedan; la tarjeta dirá «atrasada» |
| 3 Cuenta | Desactive antes el trabajo (paso 4); luego SQL Editor → `supabase/tools/consumo-cuenta-quitar.sql`; borre el secreto `CONSUMO_DB_URL` | — |
| 5 Publicación | Vuelva a publicar la versión anterior (`docs/PUBLICAR.md`) | La 0044 no estorba a las páginas viejas |
| 2 Migración 0044 | Desactive antes el trabajo (paso 4). SQL Editor → `supabase/tools/reversion-0044.sql` (quita las nueve funciones; las tablas y sus filas quedan). Si la 0045, la 0046 o la 0047 ya están aplicadas, se niega sin cambiar nada: antes la 0047 (`reversion-0047.sql`, con su contrato revertido antes si está aplicado: `docs/ACTIVACION-SITIO-PUBLICO.md`, «Vuelta atrás»), la 0046 y luego la 0045 (`docs/ACTIVACION-MARCAS-GUARDADAS.md` §8, `docs/ACTIVACION-CONSULTAS.md` §7). Después `release-check.sql` → `migrations_missing` = `[44, 45, 46, 47]`. **No hace falta volver a publicar:** Inicio vuelve a la tarjeta de antes y oculta la de consumo; las TV preguntan una vez, ven que la función no está y leen como antes (vuelven a preguntar cada hora) | Las lecturas y calibraciones (se reusan si se vuelve a aplicar) |
| 6 Calibración | `consumo-calibrar.sql` con `volver_a_la_anterior := true` | Todas las calibraciones anteriores |

---

## Registro

| Fecha | Paso | Quién | Resultado |
|---|---|---|---|
| | 1 Vigía instalado y simulacro (correos recibidos por las dos personas) | | |
| | 2 Migración 0044 aplicada (respaldo verde antes) | | |
| | 3 Cuenta canopy_consumo y secreto | | |
| | 4 Primera corrida de la Lectura de consumo | | |
| | 5 Versión 4 publicada (hora) · TV recargadas (horas) | | |
| | 6 Calibración (rango UTC usado) | | |
