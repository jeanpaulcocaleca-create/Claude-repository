# Activar el sitio público separado (versión 7)

Plan del corte de noviembre (`docs/INCIDENTE-2026-11-29-PLAN.md`), versión 7; registro D-081; lo que queda de usted: E-72
(el sitio aparte), E-73 (el vigía de la copia) y E-74 (el contrato). Esta guía la sigue el dueño.

Claude preparó y probó todo **en copias locales**. **No publicó nada, no creó ningún repositorio ni cuenta, no aplicó
nada en Supabase y no cambió ningún dato de producción.** Cada paso que toca producción lo hace usted, cuando lo decida.

**Por qué.** Hoy cada visita a las páginas públicas lee el menú directamente de la base, con la llave pública:

- la portada;
- el menú QR;
- la página de la habitación;
- el tablero viejo;
- las dos TV.

Son unas cuantas tablas, de día y de noche, en la misma cuota que usan las cajas. Con esta versión:

- un **publicador** deja cada 10 minutos una copia del menú, de los datos de cada TV y de sus fotos en un **lugar aparte**,
  gratuito;
- las páginas leen esa copia y le hacen a la base **una sola pregunta** por visita (la portada, el menú QR y la página de
  la habitación), cuando ya bajaron y comprobaron su copia: «¿esta copia sigue siendo la de ustedes?»; si lo es, la
  respuesta es diminuta, unos 150 bytes, con lo agotado; si no (o si la copia no llegó a tiempo), la respuesta es el
  menú mismo, algo más liviana que lo que la página lee hoy. Las TV preguntan cada poco si algo cambió y, mientras nada
  cambie, reciben unos 60 bytes.

Después, un **contrato** quita a los visitantes el permiso de leer las tablas.

---

## Qué cambia

**Para los clientes: nada visible, si todo va bien.**

- Las páginas se ven igual. Ningún color, texto ni orden cambia.
- Los precios y lo agotado son siempre los de la base **en ese momento**:
  - la página compara el sello de cada parte publicada con el de la base y usa la copia **solo si es igual**;
  - además calcula ella misma la huella (SHA-256) del archivo que bajó y exige que sea ese sello: quien llegara a
    controlar el lugar aparte no puede hacer pasar otro menú u otros precios por los de la base. Un archivo así se
    descarta y la página lee la base;
  - si no lo es (alguien cambió el menú y el publicador todavía no pasó), la misma pregunta trae el menú de la base, con
    funciones de forma fija;
  - si el lugar aparte tarda (o no contesta), la página no lo espera más de 2 segundos (el manifiesto), 3 (una parte) o
    1,5 (la lista de fotos): lee la base;
  - un navegador que no puede calcular esa huella (sin SHA-256) nunca usa la copia: lee la base;
  - nunca lee las tablas;
  - un producto que se agota desaparece al instante, porque lo agotado viene siempre de la base.

**Si la base no contesta:**

| Página | Qué muestra |
|---|---|
| Menú QR | La copia publicada, con la nota «Este es el menú publicado a las HH:MM. No pudimos confirmarlo en este momento: los precios y lo disponible se confirman en la caja.» Nunca una de más de 3 días. Si el teléfono tiene una copia propia más nueva (según la hora del servidor, no la del teléfono), muestra esa, como hoy. Sin ninguna copia, «no se pudo cargar», como hoy. |
| Portada | Su menú escrito en la página, como hoy. |
| Página de la habitación | **Nuevo:** «No logramos comunicarnos con el café en este momento. Por eso no pudimos comprobar su tarjeta. Intente de nuevo en un minuto o pida en el mostrador.», con el botón «Intentar de nuevo». Lo mismo cuando Supabase rechaza las peticiones (402, como en la restricción de noviembre, 429 o 401). Antes decía, por error, «Esta tarjeta no es válida». Solo una tarjeta que la base no conoce dice eso. |
| Pantalla A (menú) | Recién encendida sin copia propia: los **nombres** publicados, sin precios. |
| Pantalla B | Nunca muestra una copia sin confirmar, como hoy. |
| Tablero viejo | Nunca muestra una copia sin confirmar, como hoy. |

**Para las TV.** La regla de frescura (`docs/PANTALLAS.md` §4.4) sigue exactamente igual:

- un sello vivo igual al anterior confirma los precios;
- sin respuesta de la base, los precios pasan de «al día» a «por confirmar» y luego a «sin verificar», y desaparecen;
- la copia publicada **nunca** confirma un precio.

El diagnóstico de cada TV tiene una línea nueva, «Copia publicada»: en uso, atrasada o en pausa, y de cuándo es.

**Para el personal: nada.** Cajas, cocina, reloj, Inicio, Gestor del menú y Pantallas no cambian.

**Para la base:**

- **Migración 0047:** quince funciones nuevas de solo lectura (seis que leen las páginas y el publicador, y nueve
  ayudantes internos). Ninguna tabla, regla ni permiso cambia.
- **Contrato 0048 (después):** quita a los visitantes el permiso de leer las tablas, y la lista de las fotos (las fotos
  se siguen viendo por su dirección).

---

## Decisiones suyas antes de empezar

1. **La excepción a D-001.** El publicador vive en un **repositorio público aparte**, fuera del repositorio del café.
   Publica solo lo que las páginas ya muestran a cualquiera: el menú con sus precios, los datos de las TV y las fotos.
   - No hay ningún secreto: usa la llave pública de `website/config.js`.
   - Ese repositorio no tiene código del café ni datos privados.
   - Debe ser y seguir **público**. Privado costaría dinero (paso 2, punto 1).
   - Decidir si acepta esta excepción es **suyo**.
2. **Dónde publicar.** GitHub Pages (recomendado: no necesita otra cuenta) o Cloudflare Pages. La comparación está en
   `ops/publicador/README.md`.
3. **El vigía para la copia publicada** (recomendado): una propiedad más en el vigía de caída (`ops/vigia`).
4. **Cerrar también la lectura pública de las fotos** (opcional, **no** recomendado ahora): ver «Opcional» abajo.
5. **El texto nuevo de la página de la habitación** cuando no logra comunicarse con el café: «No logramos comunicarnos
   con el café en este momento. Por eso no pudimos comprobar su tarjeta. Intente de nuevo en un minuto o pida en el
   mostrador.» (arriba, «Si la base no contesta»). Sale con la versión 7 **aunque «publico» esté vacío**: si no lo
   quiere así, dígalo antes de publicar (E-72).

---

## Orden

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

Esta guía es el paso 9 (sus pasos 0 a 6) y el paso 10 (sus pasos 7 a 9). Primero, sus decisiones de arriba: sin la
excepción a D-001 no se crea nada de esta versión. La 0047 sola es inofensiva (quince funciones de solo lectura que
ninguna página usa mientras «publico» esté vacío), pero exige la 0046: va después de la versión 6 (paso 8).

### Paso 0 · Respaldo

«Respaldo inmediato» en verde, como antes de cualquier migración.

### Paso 1 · Aplicar la migración 0047

Supabase → SQL Editor → New query. Pegue **todo** `supabase/migrations/0047_sitio_publico.sql` y pulse Run.

- Exige la 0046 aplicada: sin ella dice «Falta aplicar antes la migración 46…» y no cambia nada (las migraciones van
  en orden; la 0045 y la 0046 son los pasos 7 y 8 del orden de todo).
- Corre en una sola transacción. Si algo falla, no cambia nada.
- **No cambia nada visible.** Las páginas de hoy no usan estas funciones, y las nuevas tampoco mientras «publico» esté
  vacío.

**Comprobación.** En el mismo editor:

```
select public.sitio_vivo();
```

Debe devolver una línea con `"v": 1`, la hora, un sello del menú y la lista de agotados (`"igual": false`: es la
primera pregunta).

Después, `supabase/tools/release-check.sql`: `migrations_missing` debe quedar vacío.

### Paso 2 · Crear el lugar aparte y copiar los archivos

1. En GitHub, con la cuenta del café, cree un repositorio **público** nuevo, por ejemplo `canopy-publico`. Sin plantilla,
   con un README. **Déjelo siempre público.** Público, GitHub no cobra ni las corridas ni GitHub Pages. Privado, costaría
   dinero por dos lados **[documentado por GitHub; confírmelo en sus páginas el día que lo cree]**:
   - en una cuenta gratuita, GitHub Pages no publica desde un repositorio privado: haría falta un plan de pago;
   - el publicador corre 6 veces por hora, unas 4 464 veces al mes, y GitHub cuenta cada corrida como un minuto por lo
     menos. Los repositorios privados tienen 2 000 minutos gratis al mes, compartidos con su repositorio de respaldos
     (`docs/RESPALDOS.md`, «Costos»). Se pasaría en menos de dos semanas: con tarjeta y presupuesto, GitHub cobra; sin
     ellos, el publicador se detiene.
   Esto vale también si elige Cloudflare Pages: el publicador corre igual en este repositorio de GitHub.
2. Copie en la **raíz** de ese repositorio estos archivos, **tal como están en el commit que el asistente le nombre para
   este paso** (el asistente puede dejárselos listos en una carpeta; ese día también confirma que las dos acciones de
   GitHub fijadas en `publicar.yml` por su SHA son las de sus versiones publicadas: usted no tiene que comprobarlo):
   - `ops/publicador/publicar.py`
   - `tools/fotos/copiar-fotos.py`: el mismo archivo, junto a `publicar.py`.
   - `ops/publicador/origen.json`, **llenado**: en «url» la dirección de producción de `website/config.js`, y en
     «clave» la llave **pública** que está al lado (empieza con `eyJ`). **Cópiela solo de `website/config.js`**, nunca
     del panel de Supabase, donde la secreta está al lado. El publicador rechaza la `service_role` o cualquier otra,
     pero solo cuando corre: para entonces ya quedó en la historia del repositorio público. Si alguna vez se guardó
     ahí una llave secreta, **cámbiela en Supabase en seguida** (genere otra y deje de usar esa); borrar el archivo no
     basta.
   - `ops/publicador/github/publicar.yml`, en la carpeta `.github/workflows/` de ese repositorio.

   Los tres archivos de programa (`publicar.py`, `copiar-fotos.py` y `publicar.yml`) van siempre juntos y del mismo
   commit, también cuando el asistente le pida cambiarlos más adelante. Un `publicar.yml` viejo con un `publicar.py`
   nuevo no guarda la memoria de un corte de Supabase: cada corrida quedaría en rojo y mandaría un correo (D-083).
3. Settings → Actions → General → «Workflow permissions»: elija **Read and write permissions**. El flujo escribe la rama
   `gh-pages` con el permiso de cada corrida; no hace falta crear ningún token.
4. Actions → «Publicar menú y fotos» → **Run workflow**. En unos minutos:
   - la corrida debe quedar en **verde**;
   - su resumen debe decir «Publicado»;
   - debe aparecer la rama `gh-pages`.

   La primera corrida copia las fotos: unas 40 por corrida y a lo sumo 2 minutos (el resumen dice cuántas quedan para
   las siguientes). Las fotos grandes del menú de hoy serían unos 13 MB de Supabase **una sola vez**: es una
   **estimación, no una medida** (37 fotos al tope de 350 KB que deja el botón de la versión 2, D-073; sin ese botón,
   las fotos de hoy pesan más), y a eso se suman las miniaturas y las fotos de las TV. La primera corrida real lo dice.
   Después solo pide las fotos nuevas: la línea «Fotos pedidas a Supabase en esta vuelta» del resumen debe decir 0 casi
   siempre (una foto que no pudo copiar no se vuelve a pedir en cada corrida: ver «Si el publicador se detiene»).

   Si queda en rojo, el resumen dice por qué. Por ejemplo, «la dirección de Supabase no es válida» o «la llave no es la
   pública».

### Paso 3 · Encender la publicación

**GitHub Pages:** Settings → Pages → «Deploy from a branch» → rama `gh-pages`, carpeta `/ (root)` → Save.

En uno o dos minutos, abra `https://<cuenta>.github.io/canopy-publico/manifiesto.json`. Debe verse un texto con
«leido_en» de hace pocos minutos.

**Cloudflare Pages** (si eligió esa opción):

1. En Cloudflare, cree un proyecto de Pages conectado a ese repositorio: rama de producción `gh-pages`, sin comando de
   compilación, directorio `/`.
2. En `publicar.yml`, cambie `--latido 6` por `--latido 12` (es lo único que cambia).
3. Use la dirección `….pages.dev` en el paso 5.

### Paso 4 · El vigía (recomendado)

En el proyecto de Apps Script del vigía de caída:

1. Pegue primero el `vigia.gs` nuevo de esta versión (`ops/vigia/INSTALAR.md`, «Actualizar el vigía»). El anterior no
   sabe mirar la copia.
2. Configuración del proyecto → Propiedades del script → agregue `PUBLICADO_URL` con la dirección del paso 3, **sin**
   `/manifiesto.json` al final. Con Cloudflare, agregue también `PUBLICADO_HORAS` = `14`.

Después ejecute `instalar` otra vez (como en `ops/vigia/INSTALAR.md`):

- revisa la dirección: si está mal escrita, lo dice y no instala;
- lee la copia una vez, y el correo «vigía de caída instalado» dice cómo la encontró.

Una dirección mal escrita **nunca** detiene la vigilancia de la base: solo deja la copia sin vigilar.

Desde ahí, el vigía lee el manifiesto una vez por hora:

- avisa **una vez** si la copia lleva más de 8 horas sin moverse, o si no se puede leer dos horas seguidas;
- avisa otra vez cuando se mueve de nuevo.

### Paso 5 · Poner la dirección en el sitio y publicarlo

Dígale al asistente la dirección del paso 3. **El asistente** la pone en `website/config.js`, en `production`, en
`publico`, y le nombra el commit que debe etiquetar (con todo lo ya publicado: `tests/tools/release-contains-live.sh`).
Queda así:

```
publico: 'https://<cuenta>.github.io/canopy-publico'
```

Solo `https://…`, sin barra al final, sin `?`. Una dirección inválida cuenta como vacía. Usted publica ese commit como
siempre (`docs/PUBLICAR.md`).

Después, **recargue cada TV**, así usan las páginas nuevas:

- apague y encienda el aparato, o
- abra la página de nuevo (`docs/INSTALACION-TV.md`).

Publicar esta versión y las primeras corridas del publicador (las que copian las fotos) mueven el consumo: los 14 días
de medición para volver al plan gratuito empiezan después de los dos (`docs/VOLVER-AL-PLAN-GRATUITO.md`, 3.B).

### Paso 6 · Comprobar

| Dónde | Qué debe verse |
|---|---|
| Diagnóstico de la Pantalla A y de la Pantalla B | «Copia publicada: en uso · leída de la base …». Una TV cuyo navegador no puede comprobar la copia dice en cambio «Copia publicada: atrasada: el menú viene de la base · … · este aparato no puede comprobarla (SHA-256): lee de la base»: con esa última frase, «atrasada» es lo normal en ese aparato y no una falla del publicador; funciona bien, sin el ahorro (no detiene el paso 10). El tablero viejo (`tv.html`) no tiene esta línea. |
| Menú QR en un teléfono | Igual que siempre |
| Gestor del menú | Cambie un precio. En el menú QR se ve **en seguida** (la página nota que la copia está atrasada y lee la base). En 10 a 20 minutos la copia se pone al día y el diagnóstico de la TV vuelve a «en uso». |
| Supabase → Reports → API | En los días siguientes, lo que sale de Supabase por las páginas públicas baja mucho: con la copia al día, una visita recibe unos 150 bytes en vez de 7 a 12 KB (una pregunta por visita, como hoy) |

### Paso 7 · Esperar dos semanas

Deje funcionar así **al menos dos semanas** antes del contrato: dos semanas después de la 0047 **y** con la versión 7
en uso (paso 5). En ese tiempo:

- el vigía no debe haber avisado de una copia detenida, o se resolvió;
- las corridas deben estar en verde casi siempre;
- el diagnóstico de la Pantalla A y de la Pantalla B dice «Copia publicada: en uso».

**Una Pantalla A o B sin la línea «Copia publicada» todavía corre una página vieja:** recárguela. El tablero viejo
(`tv.html`) no tiene esa línea: se recarga solo cuando se publica una versión nueva del sitio (y en el paso 8, a mano).
Una TV que diga «no puede comprobarla (SHA-256)» usa la página nueva pero lee siempre de la base: no detiene el
contrato. Después del contrato, una página vieja ya no puede leer el menú (ver «Riesgos»).

### Paso 8 · Recargar las TV, otra vez

El mismo día del contrato, **justo antes**, recargue cada TV (también el tablero viejo) y confirme en el diagnóstico de
la Pantalla A y de la Pantalla B «Copia publicada: en uso» (o «no puede comprobarla (SHA-256)», que lee de la base) y la
versión del sitio publicada en el paso 5.

### Paso 9 · El contrato

Antes: «Respaldo inmediato» en verde, y el `anonimizar.sql` de esta versión subido a `canopy-respaldos` si usa el
«Ensayo en pruebas» (clasifica la tabla nueva del contrato: con el de antes, el primer ensayo después del contrato se
detendría sin copiar nada).

Supabase → SQL Editor. Pegue **todo** el contrato y pulse Run: `supabase/contrato/0048_sitio_contrato.sql`, o el
archivo con el número que el asistente le nombre si entretanto se aplicó otra migración (ver «Renumerar el contrato»).

- Anota en `canopy.sitio_contrato_antes` exactamente lo que cierra. La vuelta atrás lo devuelve tal cual.
- Quita a `anon` el permiso de leer cada tabla de `public`.
- Hace lo mismo con las tablas que se creen después.
- Deja la lista de fotos (`storage.objects`) solo para el personal con sesión: cada regla de Storage que la dejaba
  leer sin sesión, también una creada a mano con otro nombre o «para todos» (`public`). El depósito sigue público:
  cada foto se sigue viendo por su dirección.
- Al final comprueba que ninguna tabla ni columna quede legible para `anon` y que ninguna regla deje listar las fotos.
  Si queda alguna, no cambia nada y dice cuál. Una columna que alguien dio a mano a `anon` hace que se niegue: quite
  ese permiso primero.

**Comprobación:**

- `supabase/tools/release-check.sql`: `anon_reads_tables` debe quedar `[]`, `anon_reads_new_tables` en `false` y
  `anon_lists_menu_photos` en `[]`;
- abra el menú QR, la portada, la página de una habitación y mire las TV: todo igual;
- en un teléfono, pida algo desde la página de la habitación, como siempre.

El contrato **no** vuelve a empezar los 14 días de medición para volver al plan gratuito: las páginas de la versión 7 leen
lo mismo con él y sin él.

---

## Comprobaciones (resumen)

| Paso | Qué mirar | Bien |
|---|---|---|
| 1 | `select public.sitio_vivo();` | `"v": 1`, un sello, la lista de agotados |
| 2 | Actions → la corrida | Verde, «Publicado» |
| 3 | `…/manifiesto.json` | `leido_en` de hace minutos |
| 4 | Correo del vigía | Ninguno de «DETENIDA» |
| 5 y 6 | Diagnóstico de la Pantalla A y de la Pantalla B | «Copia publicada: en uso» |
| 9 | `release-check.sql` | `anon_reads_tables: []`, `anon_reads_new_tables: false`, `anon_lists_menu_photos: []` |

---

## Riesgos

- **Un cambio del menú tarda de 5 a 20 minutos en llegar a la copia.**
  - Mientras tanto **no se ve nada viejo**: la misma pregunta de cada visita trae el menú de la base.
  - Esos minutos cada visita gasta algo menos que hoy, medido en la base de pruebas: la respuesta trae las mismas
    columnas que la página lee hoy y la hora del servidor, en JSON compacto (portada 6 704 bytes frente a 7 215 hoy;
    menú QR 11 212 frente a 12 091; habitación 8 738 frente a 9 331; el menú de la Pantalla A 6 952 frente a 7 388;
    tablero viejo 9 585 frente a 10 205; sin compresión ni encabezados). Es una sola pregunta por visita también
    entonces (prueba 483 R9).
  - Un menú QR que queda abierto vuelve a mirar el manifiesto después de una respuesta completa (a lo sumo cada 20
    segundos): cuando el publicador se pone al día, la siguiente actualización vuelve a recibir la respuesta diminuta.
  - GitHub puede atrasar un horario en horas de mucha carga.
- **El publicador se detiene:** ver «Si el publicador se detiene», abajo.
- **El lugar aparte se cuelga** (acepta la conexión y no contesta). Las páginas no lo esperan: el manifiesto a lo sumo
  2 segundos, una parte 3 y la lista de fotos 1,5 (el manifiesto no espera la lista de fotos, y una página nunca espera
  dos veces la misma lectura del manifiesto); después hacen su única pregunta a la base (prueba 483 R7). Mientras dure,
  una visita puede tardar unos segundos más en mostrar el menú, y lo muestra correcto.
- **Una baja brusca no se publica sola.** Si quita a propósito muchos productos (más del 30 % frente a la copia más
  grande de los últimos 14 días, aunque sea de a poco en varias corridas), la corrida queda en rojo y la copia anterior
  sigue publicada. Un menú con menos de 3 productos no se publica nunca, ni la primera vez. Las páginas no usan la copia
  vieja (su sello ya no es el de la base) y leen la base. Acéptela una vez: «Run workflow» con *aceptar_baja*.
  - Mientras siga en rojo, **cada corrida manda un correo de GitHub** (cada 10 minutos). Acéptela o arréglela pronto,
    o apague el flujo («Disable workflow») mientras lo resuelve. El latido semanal sigue corriendo aunque se rechace la
    lectura.
- **La copia se comprueba; las fotos se confían.** Un archivo de datos cuyo texto no da su sello se descarta (cuenta en
  el diagnóstico como «falsas»). Las **fotos** no llevan sello: quien controlara el lugar aparte podría cambiar una
  foto (nunca un precio, un nombre ni lo agotado). Por eso el repositorio aparte se cuida como el del café, y se vacía
  «publico» **antes** de borrar el lugar (ver «Vuelta atrás»).
- **Si no se puede leer la rama `gh-pages`** (un error de GitHub, no que todavía no exista), la corrida queda en rojo y
  no publica nada: nunca la trata como una primera publicación.
- **La copia sin confirmar tiene fecha de vencimiento.** Con la base callada, el menú QR muestra la copia publicada solo
  si tiene menos de 3 días.
- **Páginas viejas después del contrato (rotura documentada).** Una página guardada desde **antes** de esta versión
  (en caché de un teléfono o abierta en una TV desde antes del paso 5) ya no puede leer las tablas:

  | Página vieja | Qué pasa |
  |---|---|
  | Menú QR | Dice «no se pudo cargar», o muestra la copia propia del teléfono con su nota, hasta que se recargue |
  | Portada | Muestra su menú escrito |
  | Página de la habitación | Muestra la habitación sin el menú |
  | Tablero viejo ya abierto | **Sigue mostrando lo último que dibujó, con esos precios**, hasta que se recargue: nunca tuvo la regla de frescura |
  | Pantalla A ya abierta | Pierde los precios por su regla de frescura: la de la versión publicada hoy (v2026.11.10-1) en minutos aunque el menú no cambie; la de las versiones 4 a 6, cuando cambia el menú |
  | Pantalla B | No se afecta (solo usa funciones) |

  **Por eso el paso 8: recargar todas las TV antes del contrato.**
- **El personal sin sesión.** Una página del personal que perdió su sesión ya no puede leer el menú como visitante después
  del contrato. Ninguna lo hace hoy a propósito: todas piden iniciar sesión.
- **Tablas nuevas.** Después del contrato, una tabla nueva **no** es legible por los visitantes. Es lo que se busca. Una
  página pública nueva debe leer con una función de forma fija.
- **La regla de fotos.** `alter policy` sobre `storage.objects` necesita ser dueño de esa tabla. En el SQL Editor de
  Supabase lo es. Si Supabase lo rechazara, el contrato no cambia nada (una sola transacción) y dice por qué.
- **El repositorio aparte es público**, como lo que publica. Nunca ponga en él una llave secreta, una contraseña ni datos
  de clientes o del personal.

## Si el publicador se detiene

(Corrida en rojo, horario apagado, repositorio borrado.)

- Las páginas siguen correctas: leen la base, con la misma pregunta de cada visita.
- Cada visita vuelve a gastar casi lo que gasta hoy, algo menos (las cifras de «Riesgos», arriba), y las fotos nuevas
  salen de Supabase.
- Avisan la corrida en rojo (correo de GitHub), el vigía (`ops/vigia`, si le dio la dirección en el paso 4) y el
  diagnóstico de la Pantalla A y de la Pantalla B («Copia publicada: atrasada», sin la frase «este aparato no puede
  comprobarla (SHA-256)», que en ese aparato es lo normal: ver el paso 6).
- **Si es Supabase el que no responde** (sin conexión, sin respuesta a tiempo, 402, 408, 429, 502 a 504, los 520 a 530
  de Cloudflare, un 5xx sin código de PostgREST o con uno de «base no disponible», o, *desde la segunda enmienda a
  D-083*, una consulta que la base cortó por tardar demasiado, el código 57014, y un error de sistema o de disco de la
  base, los códigos 58: así responde una base lenta o sobrecargada), la copia publicada se mantiene y no llega un correo
  cada 10 minutos (D-083). Quedan en rojo solo tres corridas: la primera del corte, la que corre cuando la copia pasa de
  8 horas (14 con Cloudflare y `--latido 12`) y, después, una por día. Las demás quedan en verde: su resumen dice
  «Supabase no responde: se mantiene la copia publicada de <hora>» y cuándo toca el próximo aviso. Cuando Supabase
  vuelve, el resumen dice «Supabase volvió a responder». Las fallas propias del publicador (una lectura rara o
  falsificada, un 401, 403 o 404, un 5xx con otro código de PostgREST, una dirección que no existe, un certificado
  inválido, un error inesperado, una publicación que falla; *precisado en la enmienda a D-083*) siguen en rojo en cada
  corrida (`ops/publicador/README.md`, «Supabase no responde»). Se probó solo con un reloj simulado, contra una
  imitación local de Supabase.
- Qué revisar: en el repositorio aparte, Actions → «Publicar menú y fotos». En rojo, abra la última corrida y lea su
  resumen: dice por qué no publicó. Apagado («disabled»): botón «Enable workflow».
- GitHub apaga un horario tras 60 días sin actividad. El flujo hace un commit semanal (`latido.txt`) para evitarlo.
- Una foto que el publicador no pudo copiar (no es una foto, un formato que las páginas no pueden asegurar, más de
  15 MB, o un error) queda anotada y no se vuelve a pedir a Supabase antes de su turno: un día, o 10 minutos que se
  duplican tras un error de red o un rechazo pasajero de Supabase (401, 402 como en la restricción de noviembre, 403,
  408, 429). El publicador la rechaza sin bajarla entera: mira primero el tipo y el tamaño que dice Supabase y, si
  hace falta, los primeros 16 bytes. Al día siguiente la pide solo «si cambió desde entonces»: si no cambió, Supabase
  contesta «sin cambios» sin mandarla (0 bytes). El resumen de cada corrida dice cuántas fotos pidió («Fotos pedidas a
  Supabase en esta vuelta») y cuántos bytes de fotos bajó («Bytes de fotos bajados de Supabase en esta vuelta»),
  también cuando no hubo cambios.
- Una foto se copia una vez por dirección. Para cambiar una foto, súbala otra vez desde el Gestor del menú o Pantallas
  (cada subida es una dirección nueva y se copia en la corrida siguiente); reemplazarla en el panel de Supabase con el
  mismo nombre no llega a la copia (`docs/ACTIVACION-FOTOS.md`).

---

## Vuelta atrás, por paso

| Paso | Cómo volver | Qué queda |
|---|---|---|
| 9 (contrato) | Pegue `supabase/tools/reversion-0048.sql` en el SQL Editor (o la del número que tenga el contrato) | Devuelve exactamente lo anotado en `canopy.sitio_contrato_antes` (permisos de cada tabla, el de las tablas nuevas y cada regla de fotos), borra esa nota y la fila del contrato en el registro de migraciones. Se niega si no se aplicó el contrato o si después se aplicó otra migración. |
| 5 (dirección en el sitio) | Deje `publico: ''` en `website/config.js` y publique | Las páginas leen exactamente como antes de esta versión. Si el contrato está puesto, primero vuelva atrás el paso 9: con «publico» vacío las páginas nuevas siguen funcionando con el contrato (leen las funciones), pero las viejas no. |
| 4 (vigía) | Borre la propiedad `PUBLICADO_URL` | El vigía deja de mirar la copia |
| 2 y 3 (lugar aparte) | **Primero** el paso 5 (vacíe «publico» y publique el sitio). Después Settings → Pages → «None», y Actions → el flujo → «Disable workflow». O borre el repositorio. **Nunca borre el lugar (ni el proyecto de Cloudflare) mientras «publico» apunte a él**: otra persona podría tomar esa dirección y servir otras fotos. | Las páginas no encuentran el manifiesto y leen la base con las funciones. Nada se rompe. |
| 1 (0047) | Pegue `supabase/tools/reversion-0047.sql` | Quita las quince funciones. Las páginas nuevas notan que falta su función (404) y leen como antes durante una hora, luego preguntan otra vez. Se niega si el contrato está aplicado: vuelva atrás el paso 9 primero. |

---

## Opcional · cerrar también la lectura pública de las fotos

Hoy, y después del contrato, el depósito `menu-photos` es **público**: cualquiera con la dirección de una foto la ve.
Así funcionan las páginas, las TV y las copias de la versión 3. Cerrarlo del todo es posible, pero:

- el publicador necesitaría una llave **secreta** para leer las fotos privadas;
- esa llave tendría que guardarse como secreto en el repositorio aparte (Settings → Secrets);
- con eso se rompe la regla «ningún secreto» de esta versión;
- toda foto que no esté en la copia (una recién subida) dejaría de verse hasta la siguiente corrida.

**No se recomienda ahora.** Si algún día lo decide, es una versión aparte, con su propia guía.

## Nota · la llave «publishable»

Supabase ofrece llaves nuevas, `sb_publishable_…`, en lugar de la `anon` (JWT). El publicador y el vigía ya aceptan las
dos. **Pasar a ella es otro cambio, que aquí no se hizo:** `website/config.js`, el `origen.json` del repositorio aparte
y la propiedad del vigía, todos a la vez.

---

## Renumerar el contrato

El contrato lleva el número **48, provisional**, y espera en `supabase/contrato/`, fuera de `supabase/migrations/`.
`canopy.migration_begin` exige que cada migración sea la siguiente a la última aplicada. Si antes del día del contrato
se integra otra migración en `supabase/migrations/`, esa toma la 48 y el contrato pasa al número libre siguiente (N)
**el día en que usted lo vaya a aplicar**, no antes. Quien lo prepare (el asistente) cambia, con ese número:

1. **El archivo:** de `supabase/contrato/0048_sitio_contrato.sql` a `supabase/migrations/00NN_sitio_contrato.sql`, y
   dentro `migration_begin(48, …)` y `migration_end(48, …)` por N.
2. **Su reversión:** `supabase/tools/reversion-0048.sql` pasa a `reversion-00NN.sql`, con cada 48 de sus guardias y
   mensajes cambiado por N.
3. **Las pruebas:** `tests/sql/630_sitio_contrato.test.sql` y `tests/sql/635_reversion_0048.test.sql` (sus mensajes
   esperados y los nombres de archivo), la sección 2c de `tests/backup/test-backup-pipeline.sh`,
   `tests/e2e/sitio-prueba.js` y la prueba 482, que lo aplican; `supabase/tools/release-check.sql` (la serie de
   `migrations_missing` llega a N) con su prueba 240, la instantánea (`tests/tools/snapshot-known.sh`) y las pruebas
   encadenadas, que revierten desde la más nueva.
4. **Los documentos:** `docs/MIGRACIONES.md`, esta guía, E-74 y los comentarios que nombran el archivo o su número
   (`ops/backup/restore.sh`, `ops/backup/repositorio-respaldos/anonimizar.sql`, `tests/pantallas/no-tocar.sh`,
   `tools/fotos/copiar-fotos.py` en `leer_productos`, el encabezado de `supabase/tools/release-check.sql` y el de
   `supabase/tools/reversion-0047.sql`).

La guardia del contrato pide la 0047 **por su número y su nombre** (`sitio_publico`), no «la anterior»: vale con
cualquier número y con lo que se haya aplicado entre las dos (prueba 630, con el contrato renumerado a 49 y otra 48
en medio). Ni `release-check.sql`, ni la instantánea, ni las pruebas encadenadas cuentan hoy la 48 como una migración
del repositorio: solo las pruebas del contrato (630, 635, 482 y la sección 2c) lo aplican, con su número. Se mueve a
`supabase/migrations/` solo cuando usted lo vaya a aplicar: allí `tests/build-db.sh` lo aplicaría en todas las
pruebas, y las páginas viejas que todavía leen tablas dejarían de funcionar en ellas a propósito.
