# Activar las fotos livianas (versión 2) y las fotos públicas fuera de la cuota (versión 3)

Plan del corte de noviembre (`docs/INCIDENTE-2026-11-29-PLAN.md`, D-071), versiones 2 y 3. Esta guía la sigue el dueño.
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
  - Una foto **con transparencia** (un logo recortado) sigue en PNG, sin fondo negro: a lo sumo 700 KB la grande y
    200 KB la miniatura.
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
    producto, foto de antes, foto de después, pesos y hora. Se ve en «Registro de cambios» y sobrevive a recargar la
    página o a cambiar de aparato. No guarda datos personales. Se eligió ese lugar porque vive junto a las fotos, con los
    mismos permisos que el botón ya necesita, y no pide un cambio de base (el botón se usa antes de la 0042).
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

**Cuánto baja (medido en las pruebas, con los pesos reales del 29 de noviembre):** la primera visita del menú QR en un
teléfono pide a Supabase **12,1 MB** antes y **0,9 MB** después, con cada miniatura en su tope de 60 KB (el peor caso);
la portada 12,0 MB → 0,86 MB; la página de habitaciones 14,5 MB → 1,0 MB. Las 37 grandes juntas pesarían a lo sumo
13 MB (hoy 34,2 MB).

### Orden

1. **Respaldo** verde (docs/RESPALDOS.md, «Respaldo inmediato») y, si quiere, `supabase/tools/production-snapshot.sql`
   guardado.
2. **Publicar la versión 2** con su etiqueta (docs/PUBLICAR.md). Antes de publicar, guarde el sitio de hoy
   (`sitio-AAAA-MM-DD`). Desde ese momento cada foto nueva sube reducida.
3. **Presionar «Reducir las fotos guardadas»**, desde la computadora o el teléfono del dueño, con el código del teléfono,
   con buena conexión: descarga unos 34 MB una sola vez y sube unos 10 MB. Tarda unos minutos. Al terminar dice «Listo:
   N fotos reducidas, X MB → Y MB». Si dice «No se pudieron reducir: …», presione otra vez. **Cambia la foto de 37
   productos en producción** (su decisión 6).
4. **Aplicar la 0042** en el SQL Editor (docs/MIGRACIONES.md, pasos 1–5), fuera del horario de atención. Requiere la 0041
   (versión 0). **Siempre después de los pasos 2 y 3**: con la 0042 aplicada, una página vieja del Gestor ya no podría
   subir una foto pesada.

### Comprobaciones

- Tras el paso 2: en el Gestor, cambie la foto de un producto de prueba con una foto del teléfono: dice «Foto
  actualizada» y el cuadrito muestra la foto derecha. En el menú QR se ve.
- Tras el paso 3: la tarjeta dice «Fotos guardadas por reducir: 0. Reducidas con este botón: 37.» (o las que había).
  Abra el menú QR en un teléfono: las fotos se ven igual. En las TV, la foto de cada producto sigue (ahora la grande
  reducida). El «Registro de cambios» lista cada producto con su peso antes y después.
- Tras el paso 4, consulta de solo lectura en el SQL Editor:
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
- Una miniatura puede verse menos nítida en la tarjeta de favoritos de un teléfono de pantalla muy densa (480 px para
  243 px de ancho).
- Los originales siguen en Storage: el respaldo nocturno los sigue bajando hasta que el respaldo en dos partes baje solo
  las fotos nuevas (plan, «En paralelo»).

### Vuelta atrás

- **Paso 2 (las páginas):** volver a publicar la versión anterior (o el sitio guardado `sitio-AAAA-MM-DD`). Las fotos
  reducidas siguen sirviendo: las páginas viejas leen la misma dirección de la foto.
- **Paso 3 (el botón):** «Deshacer la reducción» en la misma tarjeta (dueño con código). Devuelve los originales donde el
  producto todavía muestra la foto reducida; lo demás queda como está. Nada se borra.
- **Paso 4 (la 0042):** `supabase/tools/reversion-0042.sql` en el SQL Editor: devuelve exactamente el tope y los tipos que
  el depósito tenía antes. No hace falta volver a publicar nada.

---

## Versión 3 · Fotos públicas fuera de la cuota de las cajas

(Se completa con la versión 3.)
