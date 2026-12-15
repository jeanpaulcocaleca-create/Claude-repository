# Activar las fotos livianas (versión 2) y las fotos públicas fuera de la cuota (versión 3)

Plan del corte de noviembre (`docs/INCIDENTE-2026-11-29-PLAN.md`, D-071), versiones 2 y 3; registro D-073. Esta guía la sigue el dueño.
Claude preparó y probó todo **en copias locales**; **no publicó nada, no aplicó nada en Supabase y no cambió ninguna foto
ni ningún dato de producción**. Cada paso que toca producción lo hace usted, cuando lo decida.

**Por qué:** 13 fotos PNG de 2,0 a 2,7 MB, subidas tal cual por el Gestor del menú, eran el 87 % de los 34,2 MB de fotos;
cada visita las descargaba enteras y así se agotó la cuota de fotos del plan gratuito, que detuvo el café (D-071). La
versión 2 quita el peso; la versión 3 saca las fotos públicas de la cuota que comparten las cajas.

---

## Versión 2 · Fotos livianas

### Qué cambia

- **Cada foto nueva del Gestor del menú se aligera en el aparato antes de subirla.** Nunca se sube el archivo elegido:
  se dibuja de nuevo y se guardan dos archivos con nombres nuevos (nunca encima de otro):
  - la **grande**, de 1600 px como máximo en el lado largo, en JPEG, a lo sumo **350 KB** (la calidad baja por pasos
    hasta caber; si aún no cabe, la foto se achica). El producto apunta a esta: todas las páginas y TV que leen la foto
    siguen funcionando sin ningún cambio de base;
  - su **miniatura**, de 480 px, a lo sumo **60 KB**, para las listas.
  - Nombres: `<producto>-<momento>-<ancho>x<alto>.g.jpg` y el mismo con `.t.jpg`. Cada nombre es nuevo, así que los
    teléfonos pueden guardarla un año en su memoria (antes, una hora).
  - La foto queda **derecha** (como la tomó el teléfono) y **sin datos de la cámara ni la ubicación GPS**.
  - Una foto **con transparencia** (un logo recortado, también un SVG) sigue en PNG, sin fondo negro ni blanco: a lo
    sumo 700 KB la grande y 120 KB la miniatura. Por eso queda con menos píxeles que una foto común (un recorte de
    2400 × 1800 queda de unos 840 px y su miniatura de unos 370 px): para la foto más nítida, tómela como foto normal.
  - Una foto **HEIC** que el aparato no puede leer, o un archivo que no es foto, se rechaza con un mensaje en español
    (en un iPhone: Ajustes › Cámara › Formatos › Más compatible). El límite de entrada sube de 8 a 25 MB, porque ya no se
    sube el original.
  - Lo que **no** se guarda: el archivo original de las fotos nuevas (su decisión 6 del plan).
- **Botón «Reducir las fotos guardadas»** (tarjeta «Fotos del menú» del Gestor), **solo para el dueño con el código del
  teléfono**. Para cada producto cuya foto es un original en el depósito `menu-photos` (las 37 de hoy, que no tienen el
  nombre `.g.`; ni las de las diapositivas de Pantallas ni las de otro servidor): la descarga, la reduce igual que una
  nueva, sube la grande y la miniatura con nombres nuevos y cambia la foto del producto **solo si sigue siendo ese
  original** (si alguien la cambió mientras tanto, la deja). **Nunca borra ni reemplaza un archivo**: los originales
  quedan en Storage.
  - Si se interrumpe (se cierra la página, se va el internet), se presiona otra vez y sigue con lo que falta; lo que ya
    subió no se vuelve a subir.
  - **Registro:** antes de cada cambio escribe una línea (un archivo JSON pequeño en `menu-photos/registro-fotos/`):
    producto, foto de antes, foto de después, pesos y hora; después del cambio, otra línea corta con su resultado. Así
    el «Registro de cambios» marca «no se aplicó» en una línea cuyo cambio no ocurrió (otro aparato ya lo había hecho, o
    la foto cambió mientras tanto), y sobrevive a recargar la página o a cambiar de aparato. No guarda datos personales.
    Se eligió ese lugar porque vive junto a las fotos, con los mismos permisos que el botón ya necesita, y no pide un
    cambio de base (el botón se usa antes de la 0042). **No es una bitácora de auditoría:** un encargado con su código
    puede escribir en esa carpeta. Por eso «Deshacer» solo acepta una línea que va de un original del depósito a una foto
    reducida, y la bitácora de verdad sigue siendo la del menú y los respaldos.
  - **Deshacer la reducción** devuelve el original a cada producto que el botón redujo, **solo si el producto todavía
    muestra la foto reducida**: una foto cambiada después nunca se tapa con una vieja. También escribe su línea. No borra
    nada (lo reducido queda en Storage).
- **Menú QR, portada y página de habitaciones:** muestran la **miniatura** cuando existe (si no, la foto como está),
  piden cada foto solo al acercarse a la pantalla (`loading="lazy"` puesto antes de la dirección: antes llegaba tarde) y
  con su tamaño. La foto ampliada del menú QR sigue siendo la grande. Si una miniatura falta, se muestra la foto grande
  una vez; si tampoco carga, el cuadro se quita. **Las TV no cambian en la versión 2.**
- **Gestor del menú:** sus cuadritos de fotos también usan la miniatura.
- **Pantallas:** las fotos de diapositivas se suben a lo sumo de **900 KB** (antes, calidad fija sin tope) y con un año de
  memoria, para caber en el tope de la 0042.
- **Migración 0042** (`supabase/migrations/0042_fotos_tope.sql`): el depósito `menu-photos` acepta archivos de **1 MB**
  como máximo y solo **JPEG, PNG y JSON** (el registro del botón). Guarda lo que el depósito tenía antes, para la
  reversión. No toca ninguna foto (el tope solo se mira al subir) ni cambia si el depósito es público.

**Cuánto baja (medido en las pruebas, en copia local, con los pesos reales del 29 de noviembre):** la primera visita
del menú QR pidió a Supabase **11,75 MB** antes y **0,80 MB** después; la portada 11,98 → 0,86 MB; la página de
habitaciones 14,49 → 1,04 MB (D-073). Cuántas fotos pide una primera visita depende de hasta dónde las cargue el
navegador. Con **todas** las fotos de la página cargadas, cada una de esas páginas baja de 34,2 MB a **2,27 MB** como
mucho (37 miniaturas en su tope de 60 KB): es el límite que la prueba exige (R7). Las 37 grandes juntas pesarían a lo
sumo 13 MB (hoy 34,2 MB).

### Orden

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

Esta guía es el paso 5: la versión 2 y su botón, y la 0042 en la ventana de la 0041 y la 0043; la versión 3
(abajo) se publica después de la versión 2 (E-62).

1. **Respaldo** verde (docs/RESPALDOS.md, «Respaldo inmediato») y, si quiere, `supabase/tools/production-snapshot.sql`
   guardado.
2. **Publicar la versión 2** con su etiqueta (docs/PUBLICAR.md), solo después de su decisión 6 (E-61). Antes de
   publicar, guarde el sitio de hoy (`sitio-AAAA-MM-DD`). Desde ese momento cada foto nueva sube reducida. Etiquete el
   commit que el asistente le nombre para este paso: un commit de la rama `claude/proveedores` en GitHub (PR #8) trae
   también las demás versiones de esa rama (hoy de la 0 a la 7; vea `docs/CHECKLIST.md`), que tienen su propio paso en el orden; y debe traer lo ya publicado (la versión 1 del paso 2, y la 0 si
   ya salió): sin eso, publicarlo lo quitaría. Revise con el asistente la lista de lo que trae la etiqueta.
3. **Antes del botón: el respaldo en dos partes instalado y en verde** (plan, «En paralelo»: «Debe estar antes del botón
   de la versión 2»). El botón agrega unas 74 fotos (unos 13 MB) y sus líneas de registro al depósito; el respaldo de
   hoy baja cada foto cada noche y se detiene entero si una sola falla. Con el respaldo en dos partes, la base se
   respalda aunque falle una foto. Hasta tenerlo, no presione el botón (las fotos nuevas ya suben livianas desde el
   paso 2).
4. **Presionar «Reducir las fotos guardadas»**, desde la computadora o el teléfono del dueño, con el código del teléfono,
   con buena conexión: descarga unos 34 MB una sola vez y sube unos 10 MB. Tarda unos minutos. Al terminar dice «Listo:
   N fotos reducidas, X MB → Y MB». Si dice «No se pudieron reducir: …», presione otra vez. **Cambia la foto de 37
   productos en producción** (su decisión 6).
5. **Aplicar la 0042** en el SQL Editor (docs/MIGRACIONES.md, pasos 1–5), fuera del horario de atención. Requiere la
   0041 (versión 0): en la misma ventana, antes de la 0042, o en una anterior. La 0043 (la guardia del chat,
   `docs/ACTIVACION-RESPALDO-Y-CHAT.md`, parte B) va enseguida en la misma ventana (E-64); la 0044 (versión 4) va
   después, en el paso 6 del orden. **Siempre después de los
   pasos 2 y 4**: con la 0042 aplicada, una página vieja del Gestor ya no podría subir una foto pesada. Si usa el
   «Ensayo en pruebas» (paso 2 de MIGRACIONES): suba antes a `canopy-respaldos` el `anonimizar.sql` y el
   `restore-stub.sql` de esta versión (conocen la tabla nueva `canopy.deposito_fotos_antes` y las dos columnas del
   depósito que la 0042 lee); con los de antes, el ensayo se detiene.

### Comprobaciones

- Tras el paso 2: en el Gestor, cambie la foto de un producto de prueba con una foto del teléfono: dice «Foto
  actualizada» y el cuadrito muestra la foto derecha. En el menú QR se ve.
- Tras el paso 4: la tarjeta dice «Fotos guardadas por reducir: 0. Reducidas con este botón: 37.» (o las que había).
  Abra el menú QR en un teléfono: las fotos se ven igual. En las TV, la foto de cada producto sigue (ahora la grande
  reducida). El «Registro de cambios» lista cada producto con su peso antes y después.
- Tras el paso 5, consulta de solo lectura en el SQL Editor:
  `select id, public, file_size_limit, allowed_mime_types from storage.buckets where id = 'menu-photos';`
  debe decir `true · 1048576 · {image/jpeg,image/png,application/json}`. Suba una foto nueva en el Gestor y una en
  Pantallas: entran.
- Una semana después: lea en Supabase «Usage» las fotos servidas («Cached Egress» o su total en Pro) y compárelas con la
  semana anterior.

### Riesgos

- **Las fotos siguen en la cuota de las cajas** hasta la versión 3: un pico de visitas todavía la consume, unas 4 veces
  más lento que antes.
- **Probado solo en Chromium** en una computadora: no en el iPhone, el iPad ni la TV. En Safari el giro de la foto, la
  reducción y la lectura de HEIC dependen del navegador; un iPhone convierte el HEIC a JPEG al elegir la foto.
- El aparato del dueño parece producir archivos 1,6 veces más pesados que el navegador de prueba (deducido de un
  archivo): por eso el peso máximo baja la calidad por pasos en vez de fijarla.
- La tarjeta de favoritos del menú QR (240 px de ancho) usa la miniatura en pantallas normales y dobles, y la grande en
  un teléfono de pantalla triple (la miniatura se vería borrosa): en ese teléfono, cada favorito visible pide hasta
  350 KB en vez de 60 KB (medido en la prueba R7).
- Los originales siguen en Storage: el respaldo nocturno los sigue bajando hasta que el respaldo en dos partes baje solo
  las fotos nuevas (plan, «En paralelo»).

### Vuelta atrás

- **Paso 2 (las páginas):** volver a publicar la versión anterior (o el sitio guardado `sitio-AAAA-MM-DD`). Las fotos
  reducidas siguen sirviendo: las páginas viejas leen la misma dirección de la foto.
- **Paso 4 (el botón):** «Deshacer la reducción» en la misma tarjeta (dueño con código). Devuelve los originales donde el
  producto todavía muestra la foto reducida; lo demás queda como está. Nada se borra.
- **Paso 5 (la 0042):** `supabase/tools/reversion-0042.sql` en el SQL Editor: devuelve exactamente el tope y los tipos que
  el depósito tenía antes. No hace falta volver a publicar nada. Si una migración posterior (de la 0043 a la 0047) ya está
  aplicada, la reversión se niega sin cambiar nada: las reversiones van de la más nueva a la más vieja. Primero la 0047 (`reversion-0047.sql`, con su contrato revertido antes si está aplicado: `docs/ACTIVACION-SITIO-PUBLICO.md`, «Vuelta atrás»),
  la 0046 y la 0045, si están (`docs/ACTIVACION-MARCAS-GUARDADAS.md` §8, `docs/ACTIVACION-CONSULTAS.md` §7); luego la 0044
  (`reversion-0044.sql`, con el trabajo «Lectura de consumo» desactivado antes: `docs/ACTIVACION-AVISOS.md`, «Cómo
  deshacer»); luego `reversion-0043.sql`, que quita la guardia del chat (condición 2 para volver al plan gratuito:
  pregunte antes); al final la 0042. Después, `release-check.sql` dice `migrations_missing` = `[42, 43, 44, 45, 46, 47]`.

---

## Versión 3 · Fotos públicas fuera de la cuota de las cajas

### Qué cambia

- **Al publicar, cada foto que muestran las páginas públicas y las TV se copia dentro del sitio** (GitHub Pages, sin
  costo): la grande y la miniatura de cada producto, las fotos de las diapositivas de la TV de promociones y de las
  promociones intercaladas en la TV de menú (incluidas la foto de respaldo y las fotos de cada zona de una composición),
  y el logo y demás imágenes de `website/ASSETS.md` (que la publicación ya trae a `assets/`). Lo hace el flujo «Publish
  website» (`.github/workflows/pages.yml`) con `tools/fotos/copiar-fotos.py`: solo lee, con la llave pública del sitio;
  no escribe nada en Supabase.
  - Las copias quedan en `fotos/` con un nombre sacado de su contenido, y la lista en `fotos/manifest.json` y
    `fotos-lista.js`: para cada dirección original, la ruta de la copia, sus bytes, su huella SHA-256 y la fecha de la
    foto que dio Supabase («Last-Modified»). Solo se guarda una fecha válida y no futura; si no, la próxima publicación
    vuelve a bajar esa foto entera (*agregado en la enmienda a D-083*).
  - Solo copia del depósito de fotos de Supabase y de los servidores de `ASSETS.md`; una foto de otro servidor no se
    copia y el resumen lo dice. Una redirección a otro servidor no se sigue.
  - Solo lista una foto que llegó **entera** (con el tamaño que anunció el servidor o, si no lo anunció, con el final
    propio de un JPEG o PNG). Una descarga cortada cuenta como no bajada: conserva su copia anterior si la tenía; si no,
    queda en Supabase y el resumen la nombra. Nunca se publica una copia cortada.
  - Lee las diapositivas de las TV `promos-1` y `menu-1` (las que están en pantalla o empiezan en menos de un día). Si
    una TV no se puede leer o está apagada, se conservan las copias anteriores de las fotos de las TV y el resumen lo
    dice. Una diapositiva de otra TV, o que empieza más de un día después, se copia en una publicación posterior.
  - El programa solo lee producción dentro de la corrida «Publish website» (`--produccion`); en una computadora se niega
    sin pedir nada, salvo contra una base de prueba (`--supabase`).
- **Menú QR, portada, habitaciones, la TV vieja (`tv.html`) y las dos TV nuevas** usan la copia del sitio para toda foto
  de la lista: **cero pedidos a Supabase** por esas fotos.
  - **Si una copia no carga, no se muestra foto** (nunca se vuelve a pedir a Supabase): el cuadro se quita en las listas
    y la diapositiva queda con el fondo de la marca.
  - **Una foto subida después de la última publicación** (todavía no está en la lista) sale de Supabase, su miniatura
    primero en las listas y la grande en las TV. Al publicar otra vez, se copia.
  - Las TV usan una sola dirección por foto (la grande). Bajan una vez cada foto, guardan sus bytes en la memoria de
    la página mientras están abiertas, y el tablero, cada diapositiva y cada zona dibujan esa copia. No vuelven a bajar
    una foto en cada diapositiva ni en cada lectura del menú, haga lo que haga la memoria del navegador de la TV. Se
    evita así la trampa que tuvo el prototipo: miniaturas en el tablero y grandes en las diapositivas.
    - Vale para las copias del sitio y también para una foto que todavía sale de Supabase (más nueva que la última
      publicación).
    - La copia dura lo que dure la página abierta: una foto que sale de las diapositivas (pausada, agotada) y vuelve se
      dibuja de la misma copia, sin bajarla otra vez. Hay una sola copia por foto, nunca más: a lo sumo las fotos de la
      lista publicada y las pocas más nuevas. La página las suelta al recargarse, y cada publicación la hace recargarse.
    - Una foto lenta no se corta: si no llega en 12 s, la zona sigue sin ella (el producto con su nombre, o el respaldo)
      y la muestra en cuanto llega; la diapositiva que la espera también. Solo una descarga que no termina en 5 minutos
      se da por perdida y se vuelve a pedir en la lectura siguiente.
    - Una foto que falló se vuelve a pedir pasado el tiempo de reintento (un minuto en las TV nuevas, 5 en la vieja).
    - Antes guardaban solo una imagen por dirección, y eso no bastaba: en GitHub la TV vieja bajó cada foto de 2 a 5
      veces por minuto.
    - Si Supabase no dejara a la página leer los bytes de una foto (CORS), la TV la muestra igual por su dirección, como
      antes, y desde entonces dibuja así las fotos de Supabase: una descarga de más, una sola vez.
  - La TV vieja y la página de habitaciones toman el logo, el fondo del bosque y los adornos de `assets/` del sitio, ya no
    del servidor ajeno.
- **Gestor del menú:** la tarjeta «Fotos del menú» dice cuántas fotos siguen saliendo de Supabase hasta la próxima
  publicación («Fotos del menú que siguen saliendo de Supabase hasta que la próxima publicación las copie al sitio: N.»),
  o «Todas las fotos del menú están copiadas en el sitio.». Para el dueño dice también las de las TV que la próxima
  publicación copiaría («Fotos de las TV que siguen saliendo de Supabase hasta la próxima publicación: N.»).
- **Publicar durante un corte:** si el menú no se puede leer o llega vacío, la publicación **conserva las copias del
  sitio publicado ahora** (la rama `gh-pages`), comprobando cada una por su huella, y el resumen de la corrida lo dice
  («Se reutilizan las N copias de la publicación anterior…»). Si no hay copias que conservar (la primera publicación de
  la versión 3 hecha durante un corte), **la publicación sigue sin lista** (nunca una lista vacía): las fotos salen de
  Supabase como en la versión 2 y el resumen lo dice en negrita: «Fotos: SIN COPIAS EN ESTA PUBLICACIÓN…». Así un
  arreglo urgente de las cajas nunca espera a Supabase. Una sola foto que no se puede bajar conserva su copia anterior
  si la tenía; si no, queda en Supabase y el resumen la nombra.
- **El titular del resumen dice lo que pasó:** «las páginas públicas y las TV ya no las piden a Supabase» solo cuando
  ninguna quedó afuera; si no, cuántas siguen saliendo de Supabase y qué TV no se leyó.
- Ningún cambio de base de datos.

### Orden

1. Versión 2 publicada, el botón presionado y la 0042 aplicada (arriba). La versión 3 funciona sin ellos, pero copiaría
   las fotos pesadas tal como están.
2. **Publicar la versión 3** con su etiqueta, como siempre (docs/PUBLICAR.md), con el sitio guardado antes
   (`sitio-AAAA-MM-DD`). Al terminar, en la página de la corrida («Summary») debe aparecer «**Fotos:** N copiadas al
   sitio…».
3. **Después de subir o cambiar fotos, publique otra vez** (la misma etiqueta sirve, o la siguiente) para sacarlas de
   Supabase. Mientras tanto se ven igual, servidas por Supabase. El sello de cada publicación lleva ahora también la
   huella de la lista de fotos: aunque sea la misma etiqueta, las TV y páginas abiertas ven una versión nueva, se
   recargan en un momento tranquilo y toman la lista nueva.

### Comprobaciones

- En el resumen de la corrida: «Fotos: N copiadas al sitio (X MB)…» y, si los hay, los avisos (fotos de otro servidor,
  fotos que no se pudieron bajar). También «Bytes de fotos bajados de Supabase en esta publicación: N»: si no hubo fotos
  nuevas ni cambiadas desde la publicación anterior, debe ser 0 o casi 0.
- Abra `https://hanginggardencafe.com/fotos/manifest.json`: la lista, con `"origen": "menu"` y la versión publicada.
- En el Gestor: «Todas las fotos del menú están copiadas en el sitio.»
- En una computadora, abra el menú QR con las herramientas del navegador (pestaña «Red»/«Network», filtro `supabase`):
  ninguna foto. Repita con la portada y con cada TV.
- Una semana después, en Supabase «Usage»: el tráfico de fotos debe bajar casi a cero (queda el del respaldo nocturno y
  el de las fotos nuevas hasta su publicación).

### Riesgos

- **Una foto nueva sale de Supabase hasta la siguiente publicación** (en noviembre llegaron 13 en 19 días). La copia
  automática es la versión 7 (decisión 7 del plan).
- **Volver a publicar una versión anterior a la 3 devuelve todas las fotos a Supabase** (las páginas viejas no conocen la
  lista). Restaurar un sitio guardado (`sitio-AAAA-MM-DD`) trae las copias que ese sitio tenía.
- GitHub Pages sostiene ahora también las fotos (unos 10 a 15 MB por publicación; su límite blando es 100 GB al mes de
  tráfico y 1 GB de sitio). Sus condiciones no contemplan operar un negocio (riesgo que ya existía con las cajas).
- Si GitHub Pages cae, las fotos de la lista no se ven (no vuelven a Supabase, a propósito); las páginas siguen.
- Las TV y teléfonos se probaron solo en Chromium de computadora; falta un iPhone y las dos TV reales.
- Una TV que estuvo en otra dirección de foto la baja una vez al publicarse la versión (se recarga sola).
- **Si la lista misma no carga** (`fotos-lista.js` falla en esa visita, o una página guardada de otra versión), esa
  visita pide todas las fotos a Supabase, como en la versión 2. Es poco probable (es un archivo del mismo sitio), pero
  es lo contrario de «no volver a Supabase»; se acepta como límite conocido.
- Una diapositiva programada para empezar en más de un día, o dirigida a una TV que no es `promos-1` ni `menu-1`, no se
  copia en esa publicación: sale de Supabase hasta una publicación hecha cuando ya está en pantalla (o falta menos de
  un día).
- La primera publicación de la versión 3 hecha durante un corte no trae copias (sigue como la versión 2) hasta la
  siguiente publicación con Supabase en servicio.
- **Al publicar, solo se bajan las fotos nuevas o cambiadas** (D-083). Una foto que ya tiene su copia en el sitio
  publicado, con su huella SHA-256 y su fecha, se pregunta a Supabase «¿cambió desde esa fecha?». Sin cambios, Supabase
  contesta sin mandar la foto y se publica la misma copia. Una segunda publicación sin fotos nuevas baja 0 bytes de
  fotos, y el resumen lo dice. Una copia que no coincide con su huella, o que no tiene fecha, se baja entera otra vez:
  nunca se publica una copia sin comprobar. Esto se probó solo contra una imitación local de Supabase
  (`tests/ops/test-copiar-fotos.py`). Si el Supabase real no contestara así, cada foto se bajaría entera, como antes, y
  el número de bytes del resumen lo mostraría.
- **El publicador de la versión 7 copia una foto una vez por dirección:** no vuelve a pedir una foto ya copiada. El
  Gestor del menú y Pantallas nunca suben una foto sobre otra (cada subida es una dirección nueva, que se copia en la
  siguiente publicación o corrida). Reemplazar una foto en el panel de Supabase con el **mismo nombre** llega al sitio
  en la siguiente publicación, pero no a la copia del publicador: para cambiar una foto, súbala otra vez desde el Gestor
  del menú o Pantallas. Una foto que el publicador rechazó (no es una foto, un formato que las páginas no pueden
  asegurar, más de 15 MB) se vuelve a pedir al día siguiente, solo «si cambió desde entonces» (sin cambios, Supabase no
  la manda: `docs/ACTIVACION-SITIO-PUBLICO.md`, «Si el publicador se detiene»).

### Vuelta atrás

- **Paso 2:** volver a publicar la versión anterior o el sitio guardado (`sitio-AAAA-MM-DD`). Las fotos vuelven a salir de
  Supabase (vuelve el consumo de antes).
- Una copia mala (se ve otra foto o ninguna): publique otra vez la misma etiqueta. Se baja otra vez toda copia que no
  coincide con su huella y toda foto que cambió en Supabase. Si sigue mal, suba esa foto otra vez desde el Gestor del
  menú o Pantallas (es una dirección nueva: se copia entera en la siguiente publicación). Si el problema sigue, vuelva a
  la versión anterior.
- Nada que revertir en la base: la versión 3 no la cambia.

---

## Lo que no se verificó

- Ningún aparato del café (iPhone, iPad, las dos TV) ni Safari: todo se probó en Chromium de computadora, contra copias
  locales (`tests/e2e/specs/440_fotos_livianas.spec.js` y `445_fotos_publicas.spec.js`).
- La corrida real de «Publish website» en GitHub (el paso nuevo se probó como programa local contra la base de prueba).
- El tope de la 0042 en el Storage real de Supabase (se probó la fila en una base local y el comportamiento con una
  imitación en las pruebas del navegador).
- El valor que el depósito `menu-photos` tiene hoy en producción (la 0042 lo guarda antes de cambiarlo).
