# Volver al plan gratuito de Supabase: la regla, las mediciones y los pasos

Para el dueño del café. Martes 8 de diciembre de 2026; revisado el miércoles 9 de diciembre.

Va con el plan del corte (`docs/INCIDENTE-2026-11-29-PLAN.md`, sección 5). Reemplaza sus «3 o 4 ciclos», su margen del
50 % y su traslado a otra organización (decisión D-075 de `docs/DECISIONS.md`).

Responde a su condición 9: «Demuestra con mediciones reales cuándo podemos regresar al plan gratuito de Supabase.
No establezcas tres o cuatro meses como requisito sin justificación técnica.»

Nada de esto cambia programas ni datos. Todas las lecturas las hace usted, con su propia cuenta, en páginas que solo
muestran cifras. Nadie necesita su contraseña ni una llave: usted manda capturas o números.

## 1. Respuesta corta

- **Los «3 o 4 ciclos» del plan se retiran.** No eran un requisito técnico. Eran el tiempo estimado para construir
  cuatro versiones más un mes entero «de prueba». Supabase muestra el consumo **día por día**: no hace falta esperar
  un mes completo para saber si el plan gratuito alcanza.
- **La regla:** se puede volver al plan gratuito cuando se cumplen cuatro condiciones de seguridad (sección 3.A) y,
  durante **14 días seguidos** medidos después del último cambio que mueve el consumo, **cada cupo gratuito alcanza
  para 45 días o más** al ritmo del peor día medido (sección 3.B).
- **Cuándo:** el día siguiente a una medición que pasa, con las cuatro condiciones cumplidas, ya es seguro. Lo
  recomendable es bajar **dos noches antes de la renovación** que sigue, porque esos días de Pro ya están pagados y
  siguen protegiendo.
- **Con lo que se sabe hoy:** si la versión 1 (la caja sigue vendiendo), la versión 2 (fotos livianas, con su botón), el
  tope del chat (la 0043, que va después de la 0041 y la 0042) y el respaldo en dos partes están en uso antes del 20 de
  diciembre, la medición del 21 de diciembre al 3 de enero (temporada alta: la mejor para medir) podría pasar. Antes de
  bajar se cumplen además las otras condiciones: el respaldo 14 noches en verde, una restauración de prueba y una copia
  fuera de GitHub, el vigía probado y una segunda persona con rol Owner o Administrator (sección 3.A). Si pasa, lo más
  pronto seguro sería el 4 de enero; lo recomendable, dos noches antes de la renovación siguiente. La fecha de la
  renovación y cuántos pagos de US$25 van, más impuesto si lo hay, los dice «Billing» (la página de cobros), no este
  documento.
- **Pero:** el propio plan estimó los registros («Logs Ingest») en 1,9 a 3,6 GB al mes, y el cupo gratuito es 1 GB.
  La versión 5 (menos consultas, D-078) ya está construida, pero con el café abierto hace el mismo número de consultas
  que hoy, a propósito: achica las respuestas, y cuánto baja «Logs Ingest» no se midió (sección 6, al final). Si la
  medición confirma la cifra, hacen falta además el ajuste «café quieto» o un ritmo más lento con el café abierto
  (E-70), y otros 14 días. La hoja de la sección 5 dice qué cupo falla y qué lo corrige. Ninguna fecha se fija sin
  esas cifras.

## 2. Lo que Supabase documenta, y por qué decide la regla

Cada punto lleva la frase original de Supabase (en inglés) y su dirección.

1. **El consumo se cuenta por ciclo y por día.** «Egress accumulates over the billing cycle and resets at the start
   of the next cycle.» En la página «Usage» (consumo) se puede ver cada día: «Hover over a specific date to view a
   breakdown by service.» (supabase.com/docs/guides/platform/manage-your-usage/egress). Por eso basta medir días, no
   un mes entero.
2. **Ya no hay plazo de gracia.** «If you exceed your plan limits again, you will not receive another grace period and
   your project will be restricted.» El aviso se borra solo «if you continue to stay under plan limits for multiple
   billing cycles», sin decir cuántos (supabase.com/docs/guides/platform/billing-faq). Esperar en Pro no hace más
   seguro el plan gratuito; lo que lo hace seguro es que el café aguante un corte y que alguien pueda volver a Pro.
3. **Volver a Pro quita el corte enseguida.** «You can also lift restrictions immediately by upgrading to Pro (if on
   Free Plan).» Si no, el corte dura hasta que el cupo se renueve: «once your quota refills at the start of the next
   billing cycle» (misma página).
4. **El corte puede ser más que el 402.** Supabase puede «Pausing projects», «Switching databases to read-only mode»
   o «Responding with a 402 status code for all API requests», y lo aplica «to all projects of the restricted
   organization» (misma página).
5. **La base y los archivos se miden como promedio del ciclo.** La base: «based on the average daily database size
   over the billing period, not the live size», sumando «the database size across all of your projects»
   (supabase.com/docs/guides/platform/database-size). Los archivos: «effectively the average across the billing
   period» (…/manage-your-usage/storage-size). Achicar tarde no sirve, y en el café los registros no se borran.
6. **El disco del plan gratuito es de 2 GB, y lleno apaga la base.** «Free Plan projects have a fixed disk size of
   2 GB.» «If the disk becomes full, Postgres shuts down. It stays down until you upgrade to the Pro Plan.» Además,
   el registro interno de cambios de la base (WAL) puede pasar de 1 GB en ratos de mucha escritura (misma página).
7. **Pro cuenta las fotos de otra manera.** «Smart CDN caching is automatically enabled for Pro Plan and above»
   (…/storage/cdn/smart-cdn). En Pro más fotos salen «con caché»; en el gratuito parte de ellas saldría «sin caché».
   Por eso la hoja tiene una prueba prudente (renglón 2b).
8. **Registros (Logs Ingest): 1 GB gratis.** Hoy se cuentan pero no se cobran: «a grace period that runs through the
   start of 2027» (…/manage-your-usage/logs-ingest). Desde enero de 2027 hay que contarlo como un cupo más.
   La misma página aconseja mirar varios días: «Volume can be uneven day-to-day depending on traffic, so look at the
   trend over several days before drawing conclusions.»
9. **Supabase no avisa por porcentaje.** «The Spend Cap doesn't allow for … receiving notifications when certain
   costs are reached» (…/platform/cost-control). Solo escribe al correo de facturación cuando el cupo ya se pasó.
10. **Bajar es inmediato y lo pagado vuelve como crédito.** «Downgrades take effect immediately.» «Any prepaid
    subscription fee will be credited back to your organization for unused time in the billing cycle. These credits
    do not expire.» Y: «Excessive usage is charged whenever a billing cycle resets, so either when your monthly cycle
    resets, or whenever you do a plan change» (…/platform/manage-your-subscription). Supabase no dice si el conteo
    del ciclo vuelve a cero al bajar; la regla de la noche (sección 7, paso 8) sirve en los dos casos.
11. **El ciclo empieza el día en que se creó la organización.** «A billing cycle starts with the creation of a
    Supabase organization.» Si ese día no existe en el mes, se usa el último día del mes
    (…/platform/your-monthly-invoice). La fecha real está en «Billing», bajo «Upcoming Invoice».

## 3. La regla

### A. Cuatro condiciones de seguridad (todas, sí o no)

| # | Condición | Por qué (técnico) |
|---|---|---|
| 1 | La versión 1 está en uso en **todas** las cajas, y cada caja se abrió al menos una vez con ella | Sin plazo de gracia, el próximo exceso corta de inmediato (punto 2). La caja tiene que seguir vendiendo durante ese corte |
| 2 | **Toda entrada pública que guarda algo tiene tope**: la guardia del chat (migración 0043) aplicada, y cualquier otra página pública que guarde algo, con su tope | Con el disco de 2 GB lleno, la base se apaga y solo vuelve pagando Pro (punto 6). Es el único daño que no se arregla en minutos |
| 3 | **Respaldo propio**: la versión en dos partes, en verde 14 noches seguidas, una restauración de prueba hecha y una copia fuera de GitHub | El plan gratuito no trae copias de Supabase. GitHub guarda cada copia 14 días: tras 14 noches en verde, todas las copias guardadas son buenas |
| 4 | **Aviso y reacción**: el vigía de caída avisa a dos personas, con su simulacro (`ops/vigia/INSTALAR.md`, paso 1 de `docs/ACTIVACION-AVISOS.md`, E-54), una segunda persona con rol Owner o Administrator en Supabase puede volver a Pro («Upgrade»; sección 7, paso 2), y la tarjeta está vigente | Supabase solo avisa al correo de facturación y ya no da plazo (puntos 2 y 9). Volver a Pro quita el corte enseguida (punto 3) |

No son condiciones, salvo que la hoja lo pida: las versiones 3 (fotos fuera de Supabase), 4 (avisos: la lectura de
consumo y las tarjetas; su vigía sí es la condición 4), 5 (menos consultas), 6 (marcas guardadas) y 7 (sitio público
aparte). La versión 7 protege contra abusos desde afuera. Sin
ella, un abuso terminaría en un corte que la caja aguanta y que se quita volviendo a Pro. Si usted no acepta ese
riesgo, la versión 7 va antes.

### B. Las cifras: 14 días seguidos

**Qué días cuentan.** 14 días seguidos, que empiezan el día después del último cambio que mueve el consumo:
una publicación de Caja, Cocina, Reloj, las TV o las fotos; el cambio del respaldo; un cambio de horario de las TV; el
encendido del publicador de la versión 7 o de su «publico» en `config.js`. Sin ningún día de corte dentro. Con dos
fines de semana.

*El publicador de la versión 7* (`ops/publicador/`, `docs/ACTIVACION-SITIO-PUBLICO.md`) pide cada foto a Supabase una
sola vez: sus primeras corridas copian todas las fotos del menú (a lo sumo 40 fotos y 2 minutos por corrida), y
después solo las fotos nuevas. Cuánto pesan no está medido: unos 13 MB es una **estimación** de las fotos grandes
solamente (37 fotos al tope de 350 KB que deja el botón de la versión 2, D-073; las miniaturas y las fotos de las TV se
suman); la medida es la suma que muestre «Usage» esos días. El resumen de cada corrida dice «Fotos pedidas a Supabase en
esta vuelta» y «Bytes de fotos bajados de Supabase en esta vuelta» (también cuando no hubo cambios) y cuántas quedan
para las siguientes. Además, cada corrida hace una pregunta diminuta a la base y una lectura de todo solo si algo
cambió, o cada 6 horas (el latido), o cuando le toca a una foto pendiente (unas 4 lecturas de todo más por día). **Los 14 días empiezan el día después de la última de estas dos cosas:** la
publicación de la versión 7 (su «publico» en `config.js`) y la primera corrida cuyo resumen ya no deja fotos para las
siguientes. Una corrida posterior que copia fotos nuevas (una foto subida en el Gestor del menú) es consumo normal del
café y no la vuelve a empezar. El contrato (paso 10 del orden) tampoco: no cambia lo que leen las páginas de la
versión 7.

*Por qué 14:* el café tiene un ritmo semanal; dos semanas muestran cada día de la semana dos veces, y un día raro no
decide. Supabase aconseja mirar varios días (punto 8). Pro guarda 7 días de registros: una lectura el día 7 y otra el
día 14 cubren los 14. Siete días sería el mínimo absoluto.

**Cupos que corren por día** (tráfico sin caché, tráfico con caché, registros):

> **Días de cupo** = cupo gratuito ÷ (peor día de los 14 × factor de temporada). Debe dar **45 o más**.

*Por qué el peor día:* el cupo suma todos los días del ciclo; el peor día multiplicado por 31 cubre el ciclo más largo.

*Por qué 45:* 31 días de ciclo más una reserva de 14. La reserva aguanta una semana entera al triple del peor día:
lo que puede pasar entre dos miradas semanales a «Usage» sin que nadie lo vea (Supabase no avisa antes). Triple es un
supuesto (un fin de semana de temporada alta, un grupo grande, un robot que baja fotos); usted puede cambiarlo. Si
mira «Usage» dos veces por semana, basta con 38.

*Factor de temporada:* ventas por día del mes más fuerte que el café haya tenido ÷ ventas por día de los 14 días
medidos. Nunca menos de 1. Si se mide entre el 21 de diciembre y el 3 de enero, da cerca de 1. El sistema tiene ventas
desde octubre: si después un mes supera al de la ventana, vuelva a calcular F y los días de cupo con ese mes (sección
7, paso 12).

**Tamaños** (base de datos y archivos):

> Tamaño de hoy + 12 meses de crecimiento medido ≤ **80 %** del cupo. Disco usado ≤ **1 GB**.

*Por qué:* los tamaños solo crecen (los registros del negocio no se borran) y se cobran como promedio del ciclo
(punto 5): no hay arreglo rápido. Un año da tiempo para decidir con calma; el 20 % que queda absorbe un error en el
crecimiento. El disco: el gratuito tiene 2 GB, pasa a solo lectura al 95 %, y el registro interno puede ocupar 1 GB
más en un rato de mucha escritura (punto 6).

**El respaldo de la base crece con cada venta.** Cada noche la copia viaja completa y sin comprimir, y cuenta como
tráfico «Shared Pooler». Por eso el renglón del tráfico se revisa también con 12 meses de crecimiento del respaldo.

### C. El momento

- **Lo más pronto seguro:** el día siguiente al día 14 de una medición que pasa, con las cuatro condiciones.
- **Lo recomendable:** dos noches antes de la renovación siguiente, después de cerrar. Esos días de Pro ya están
  pagados. Dos noches, y no una, porque Supabase no dice a qué hora renueva y Costa Rica va seis horas detrás de la
  hora universal.
- **Condición de esa noche:** lo acumulado en el ciclo, en cada renglón de «Usage», está por debajo del 80 % del cupo
  gratuito. *Por qué:* Supabase no dice si el conteo vuelve a cero al bajar. Si no vuelve, los dos días que faltan, al
  triple del peor día, suman cerca de un 13 %; 80 + 13 queda bajo 100. Si algún renglón pasa del 80 %, se baja la
  primera noche **después** de la renovación: el pago de ese ciclo vuelve como crédito, y ese crédito paga una
  vuelta de emergencia a Pro.

### D. En corto

La misma regla en una lista (está igual en `docs/ACTIVACION-AVISOS.md`, paso 6):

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

## 4. Qué medir y dónde

| Cifra | Dónde se lee (sin dar claves a nadie) | Cuándo |
|---|---|---|
| Tráfico total («Total Egress») y tráfico con caché («Cached Egress»), por día, con el desglose por servicio (Database, Auth, Storage, Shared Pooler) | Supabase → su organización → **Usage**. Elija el periodo de los 14 días y pase el cursor sobre cada día. El tráfico sin caché es el total menos el de caché. Una captura por día basta | Día 7 y día 14 |
| Registros («Logs Ingest»), por día | **Usage** | Día 7 y día 14 |
| Usuarios activos («Monthly Active Users») y archivos («Storage Size») | **Usage** | Día 1 y día 14 |
| Tamaño de la base | **SQL Editor**, consulta S2 (abajo): suma todas las bases, como cuenta Supabase. El dato «size» de `supabase/tools/production-snapshot.sql` es solo la base del café: sirve para comparar, no para la hoja | Día 1 y día 8 |
| Disco usado | Configuración de la base del proyecto (la página de «Database Settings») | Día 14 |
| Archivos por depósito (fotos del menú, facturas de gastos) | **SQL Editor**, consulta S3, o el dato «storage_fingerprint» de `production-snapshot.sql` | Día 1 y día 8 |
| Ventas por día y por mes | **SQL Editor**, consulta S1 | Día 14 |
| Respaldos de cada noche (resultado y peso del archivo) | **SQL Editor**, consulta S4, o la tarjeta de Inicio | Día 14 |
| Qué parte del café pide más (pedidos por ruta y día) | **Logs Explorer** (en el proyecto, «Explorer» → «Run SQL» → fuente «Logs»), consulta L2, un día a la vez | Día 7 y día 14 |
| Fechas del ciclo, créditos, cobros desde el 29 de noviembre, si dice «Your grace period is over» | Supabase → organización → **Billing** («Upcoming Invoice», «Invoices») | Antes de empezar |

Mande capturas o cifras; tape los últimos dígitos de la tarjeta si aparecen. El asistente hace las cuentas; usted
las puede comprobar con la hoja.

Con la versión 4 en uso, la tarjeta «Consumo del plan gratuito» de Inicio y cada corrida «Lectura de consumo» muestran
dos de estas cifras ya calculadas (sección 3.D): son estimaciones, y valen solo calibradas (E-68). La hoja se llena con
**Usage**, que decide.

## 5. Hoja para llenar

Ventana medida: del ____ al ____ (14 días). Último cambio antes de la ventana: ________.

| # | Renglón | Cupo gratuito | Su cifra | Cuenta | Debe dar | ¿Pasa? |
|---|---|---|---|---|---|---|
| A | Ventas por día en la ventana | — | ____ | — | — | — |
| B | Ventas por día del mes más fuerte | — | ____ | F = B ÷ A (mínimo 1) | — | — |
| 1 | Tráfico sin caché: peor día (total menos caché) | 5 GB | ____ GB | 5 ÷ (cifra × F) | 45 o más | |
| 2 | Tráfico con caché: peor día | 5 GB | ____ GB | 5 ÷ (cifra × F) | 45 o más | |
| 2b | Prueba prudente: peor día del 1 + peor día del 2 | 5 GB | ____ GB | 5 ÷ (cifra × F) | 45 o más | |
| 3 | Registros («Logs Ingest»): peor día | 1 GB | ____ GB | 1 ÷ (cifra × F) | 45 o más | |
| 4 | Respaldo: «Shared Pooler» de la primera noche y de la última | — | ____ / ____ GB | g = (última − primera) ÷ 13 | — | — |
| 4b | Renglón 1 dentro de un año | 5 GB | — | 5 ÷ ((peor día del 1 + 365 × g) × F) | 45 o más | |
| 5 | Tamaño de la base: día 1 y día 8 | 500 MB | ____ / ____ MB | día 8 + 52 × (día 8 − día 1) | 400 MB o menos | |
| 6 | Disco usado | 2 GB | ____ GB | — | 1 GB o menos | |
| 7 | Archivos: día 1 y día 8 | 1 GB | ____ / ____ MB | día 8 + 52 × (día 8 − día 1) | 800 MB o menos | |
| 8 | Usuarios activos del ciclo | 50 000 | ____ | — | 40 000 o menos | |

**Ejemplo con cifras inventadas (no son las suyas):** ventana del 21 de diciembre al 3 de enero, F = 1. Renglón 1:
peor día 0,070 GB → 5 ÷ 0,070 = 71 días: pasa. Renglón 2: 0,030 GB → 167: pasa. Renglón 2b: 0,100 GB → 50: pasa.
Renglón 3: 0,070 GB → 1 ÷ 0,070 = 14 días: **no pasa**. Renglón 4: 0,012 y 0,013 GB → g ≈ 0,000077 GB por noche;
4b: 5 ÷ (0,070 + 0,028) = 51: pasa. Renglón 5: 90 y 92 MB → 92 + 104 = 196 MB: pasa. En este ejemplo solo fallan
los registros: hace falta lo del renglón 3 en la sección 6 y medir otros 14 días después.

## 6. Cómo decidir

1. Antes de empezar a medir: lo que cambia el consumo ya está en uso (la versión 1 en todas las cajas, la guardia
   0043, el respaldo en dos partes instalado, la versión 2 con su botón). Las 14 noches en verde, la restauración de
   prueba, la copia fuera de GitHub y el simulacro del vigía pueden completarse durante la medición. Las cuatro
   condiciones de la sección 3.A se cumplen todas antes de bajar (sección 7). Lo que vaya a publicar y mueva el consumo
   (la versión 4, con sus TV que preguntan «¿cambió algo?»; la versión 3; la versión 5 con su 0045, que cambia cómo
   miran las cajas y la cocina; la versión 6, que cambia el Reloj aunque salga apagada; la versión 7, que cambia lo
   que leen las páginas públicas y las TV, con las primeras corridas de su publicador) va antes: publicarlo después
   vuelve a empezar los 14 días (es el paso 11 del orden de sus pasos, plan sección 4). Encender o apagar el ajuste
   «Cajas y cocina con el café quieto», o el apagado de la versión 5 («Cajas y cocina: lectura de una llamada»),
   también mueve el consumo.
2. ¿La ventana vale? 14 días seguidos, sin publicaciones que cambien el consumo, sin días de corte, con dos fines
   de semana.
3. Llene la hoja. Si todos los renglones pasan, vaya a la sección 7.
4. Si un renglón no pasa, esto lo corrige. Después de corregirlo, se miden otros 14 días.

| Renglón que falla | Qué lo corrige |
|---|---|
| 1, según el servicio que más pesa en el desglose: «Database» | Versión 5 (respuestas más cortas en Caja y Cocina; abajo) y las TV que preguntan «¿cambió algo?» (versión 4) |
| 1 o 4b, si pesa «Shared Pooler» | Un respaldo nuevo: copia completa una vez por semana y, cada noche, solo lo nuevo (no está diseñado todavía) |
| 1, 2 o 2b, si pesa «Storage» | Versión 2 si aún no está; si ya está, versión 3 (fotos públicas fuera de Supabase) |
| 3 (registros) | La versión 5 sola probablemente no alcanza: con el café abierto hace las mismas consultas que hoy (abajo). Con ella publicada, el ajuste «Cajas y cocina con el café quieto» (por sí solo no se espera que baje de 1 GB: su estimación es de 1,1 a 2,6 GB al mes; lo decide la medición) o un ritmo más lento con el café abierto, más demora para la cocina (E-70: lo decide usted). Reducir los registros de la base es otra opción, pero es un cambio en producción que decide usted; Supabase aconseja reducir, no apagar |
| 5 (base) | No se corrige borrando: los registros del negocio no se borran. Si no pasa, el plan gratuito no alcanza a largo plazo y se decide entre Pro y mudar la base |
| 6 (disco) | Preguntar a soporte qué ocupa el disco antes de bajar |
| 7 (archivos) | Reducir las fotos de facturas antes de subirlas, con el tamaño mínimo que su contador acepte por escrito (A-18). Las facturas ya guardadas no se tocan |

**Lo que la versión 5 cambia en la medición** (D-078, `docs/ACTIVACION-CONSULTAS.md`). Medido en pruebas locales, con un
navegador de computadora contra una copia local de Supabase; no en el café ni en el Supabase real:

- Con el café abierto y la pantalla a la vista, las cajas y la cocina hacen **el mismo número de consultas que hoy**
  (una caja, 720 por hora; la cocina, unas 900), a propósito: un pedido nuevo tarda lo mismo en verse. Las consultas de
  permiso del navegador (OPTIONS) tampoco cambian de forma medible.
- Baja el cuerpo de cada respuesta: por hora, de 1 022 400 a 55 440 bytes en una caja y de 834 300 a 70 840 en la
  cocina, del 91 al 95 % menos. Son bytes sin comprimir y sin encabezados: lo que de verdad viaja, y cuenta en el
  renglón 1, baja bastante menos, y en el Supabase real no se midió.
- Menos consultas solo con la pestaña escondida (120 por hora), con el café cerrado según el reloj del servidor (48 por
  hora en cada pantalla) o, con el ajuste «café quieto» encendido, en los ratos quietos (240 por hora). Eso ahorra solo
  si esos aparatos quedan encendidos de noche o escondidos, lo que hoy no se sabe.
- «Logs Ingest» (renglón 3) no se midió: la guía de la versión 5 lo estima (su sección 3). Se lee en «Usage» una semana
  después de publicarla (E-50, E-70), y esa lectura decide el ajuste.
- Publicar la versión 5, aplicar o revertir la 0045 y encender o apagar uno de sus dos ajustes («café quieto» y
  «lectura de una llamada») mueven el consumo: los 14 días empiezan el día después del último de esos cambios.

## 7. Cómo bajar, paso a paso

**Una semana antes**

1. En **Billing**: anote la fecha de renovación («Upcoming Invoice»), los créditos y si aparece «Your grace period is
   over». Si aparece, igual se baja en el mismo lugar: la regla ya cuenta con que no hay plazo de gracia.
2. Pida a la segunda persona que entre a Supabase y confirme que su rol es Owner o Administrator y que ese rol le deja
   cambiar el plan (en «Billing» debe ver «Change subscription plan»); si no, hágala Owner. Revise que la tarjeta no
   venza pronto.
3. En la organización: cuántos proyectos tiene. Cada Owner o Administrator puede tener solo dos proyectos gratuitos
   activos, sumando todas sus organizaciones: cada Owner o Administrator de la organización del café, también la
   segunda persona, debe tener a lo sumo un proyecto gratuito activo en otras organizaciones.
4. En el proyecto: el tamaño de cómputo («Compute»). Si es mayor que «Nano», cuente con que el proyecto se reinicie al
   bajar: Supabase lo documenta para el traslado a una organización gratuita (cerca de un minuto); para el cambio de
   plan en el mismo lugar no lo dice. Por eso se baja después de cerrar. Confirme que no hay complementos encendidos
   (IPv4, PITR, dominio propio).
5. Disco usado: 1 GB o menos (renglón 6).

**La noche (dos noches antes de la renovación, después de cerrar)**

6. Todas las cajas dicen «en línea» y no tienen ventas pendientes.
7. Respaldo manual en verde, descargado y abierto con su llave; una copia fuera de GitHub. Al bajar desaparecen las
   siete copias diarias que Supabase guarda en Pro.
8. En **Usage**, el ciclo actual: cada renglón por debajo del 80 % del cupo gratuito (tráfico sin caché 4 GB, con
   caché 4 GB, registros 0,8 GB). Tome capturas. Si alguno pasa del 80 %, no baje esta noche: bájelo la primera noche
   después de la renovación.
9. **Billing** → «Change subscription plan» → «Free». Lea toda la ventana de avisos. Si nombra algo que no esperaba
   (complementos, proyectos de más, otro cobro), cancele y pregunte.
10. En cada aparato abra Caja, Cocina y Reloj, sin cerrar la sesión: deben seguir funcionando. El vigía no debe avisar
    nada.

**Después**

11. A la mañana siguiente, antes de abrir: en **Usage**, anote las fechas del ciclo y las cifras. Eso responde lo que
    Supabase no documenta: si el conteo volvió a cero al bajar.
12. Mire **Usage** los días 3, 7 y 14, y luego una vez por semana mientras los días de cupo den 45 o más (calculados
    con lo que va del ciclo); entre 38 y 45, dos veces por semana. Por debajo de 38, o con cualquier 402: vuelva a Pro
    («Upgrade»). El crédito paga parte.

## 8. Trampas

1. **No hay plazo de gracia.** El primer exceso corta de inmediato, en todos los proyectos de la organización.
2. **Achicar tarde no sirve.** La base y los archivos se cuentan como promedio del ciclo, y lo ya consumido en el ciclo
   sigue contando aunque se pause o borre algo.
3. **Disco de 2 GB.** Si se llena, la base se apaga y solo vuelve pagando Pro.
4. **Bajar es inmediato y no devuelve dinero.** Lo pagado vuelve como crédito: no vence, pero solo paga facturas de
   Supabase.
5. **Desaparecen las copias de Supabase.** El plan gratuito no las trae: solo queda su respaldo.
6. **Registros de un solo día.** En el gratuito, el «Logs Explorer» guarda un día: si algo pasa, mírelo ese mismo día.
7. **Pausa tras una semana sin uso.** Si el café cierra más de una semana, revise que el proyecto siga activo. Supabase
   no dice qué cuenta como uso.
8. **No traslade el proyecto a una organización nueva para «recuperar» el plazo de gracia.** No se deshace; el crédito
   se queda en la organización vieja; y Supabase advierte: «An organization on the Free Plan has no billing records,
   so support might not be able to restore access.»
9. **No baje durante un corte, con ventas pendientes en un aparato, ni con la tarjeta por vencer.** En Pro, una factura
   impaga hace que Supabase pause los proyectos y baje la organización al plan gratuito.
10. **No apague los registros de la base para «caber».** Es un cambio en producción; Supabase aconseja reducir, no
    apagar.
11. **Un proyecto de pruebas cuenta.** Si crea uno en otra organización gratuita, usa uno de sus dos proyectos
    gratuitos activos; el café usa el otro.

## 9. Consultas para copiar

Todas solo leen. En el **SQL Editor**: «New query», pegue una consulta, «Run». La primera línea hace que la base
rechace cualquier cambio. Corra una consulta a la vez. Las cuatro se probaron en una base de prueba local (no en la
suya), con todas las migraciones hasta la 0043, el 9 de diciembre.

**S1 · Ventas por mes** (para el factor de temporada)

```sql
set transaction read only;
select to_char(created_at at time zone 'America/Costa_Rica', 'YYYY-MM') as mes,
       count(*) as ventas,
       count(distinct (created_at at time zone 'America/Costa_Rica')::date) as dias_con_ventas,
       round(count(*)::numeric / nullif(count(distinct (created_at at time zone 'America/Costa_Rica')::date), 0), 1) as ventas_por_dia
  from public.orders
 where voided_at is null and part_of is null and refund_of is null
 group by 1 order by 1;
```

**S2 · Tamaño de la base** (la consulta que publica Supabase)

```sql
set transaction read only;
select pg_size_pretty(sum(pg_database_size(pg_database.datname))) as todas_las_bases from pg_database;
```

**S3 · Archivos por depósito**

```sql
set transaction read only;
select bucket_id as deposito, count(*) as archivos,
       pg_size_pretty(coalesce(sum((metadata ->> 'size')::bigint), 0)) as peso
  from storage.objects group by bucket_id order by bucket_id;
```

**S4 · Respaldos de las últimas tres semanas**

```sql
set transaction read only;
select (finished_at at time zone 'America/Costa_Rica')::date as noche, source, status,
       pg_size_pretty(size_bytes) as archivo, restore_test
  from canopy.backup_runs
 where finished_at > now() - interval '21 days'
 order by finished_at;
```

En el **Logs Explorer** del proyecto («Explorer» → «Run SQL» → fuente «Logs»), elija **un solo día** como rango:
Supabase dice que un día revisa unas siete veces menos datos que siete días.

**L1 · Qué parte de las fotos sale de la caché** (copiada tal cual de la documentación de Supabase,
supabase.com/docs/guides/storage/cdn/metrics)

```sql
select
  toStartOfHour(timestamp) as timestamp,
  countIf(log_attributes['response.headers.cf_cache_status'] in ('HIT', 'STALE', 'REVALIDATED', 'UPDATING')) / count() as ratio
from logs
where source = 'edge_logs'
  and startsWith(log_attributes['request.path'], '/storage/v1/object')
  and log_attributes['request.method'] = 'GET'
group by timestamp
order by timestamp desc
limit 100;
```

**L2 · Pedidos por ruta y por origen** (armada con los ejemplos de esa documentación; nadie la ha corrido todavía.
Si da error, mande el mensaje). Cuenta pedidos, no peso (el peso por servicio se lee en «Usage»). La ruta
dice qué parte del café pidió (por ejemplo, la tabla de pedidos para Caja y Cocina, la función de pantallas para las
TV); «desde» separa el sitio del café de otros sitios o robots.

```sql
select
  toDate(timestamp) as dia,
  if(startsWith(log_attributes['request.path'], '/storage/v1/object/public/'),
     '/storage/v1/object/public/(fotos)', log_attributes['request.path']) as ruta,
  domain(log_attributes['request.headers.referer']) as desde,
  count() as pedidos
from logs
where source = 'edge_logs'
group by dia, ruta, desde
order by pedidos desc
limit 100;
```

## 10. Lo que Supabase no documenta (preguntar a soporte por escrito)

- Si el conteo del ciclo vuelve a cero al cambiar de plan, y si el cupo gratuito de un ciclo empezado en Pro es
  completo o proporcional.
- Cuántos ciclos son «multiple billing cycles» para que se borre el aviso del plazo de gracia.
- Si el cupo de registros de 1 GB cortará organizaciones gratuitas desde enero de 2027.
- A qué hora (y en qué zona horaria) se renueva el ciclo.
- Si Supabase cobra impuesto a una dirección en Costa Rica (la factura del 29 de noviembre ya lo muestra). Si el banco
  agrega IVA a servicios digitales del exterior lo dice su contador.

## Fuentes (consultadas el 9 de diciembre de 2026)

- supabase.com/docs/guides/platform/billing-faq
- supabase.com/docs/guides/platform/your-monthly-invoice
- supabase.com/docs/guides/platform/manage-your-subscription
- supabase.com/docs/guides/platform/cost-control
- supabase.com/docs/guides/platform/database-size
- supabase.com/docs/guides/platform/manage-your-usage/egress
- supabase.com/docs/guides/platform/manage-your-usage/storage-size
- supabase.com/docs/guides/platform/manage-your-usage/logs-ingest
- supabase.com/docs/guides/platform/manage-your-usage/logs-query
- supabase.com/docs/guides/storage/cdn/smart-cdn y …/storage/cdn/metrics
- supabase.com/docs/guides/observability/advanced-log-filtering
- supabase.com/docs/guides/platform/project-transfer, …/requirements y …/what-changes
- supabase.com/pricing (plan gratuito: pausa tras una semana sin uso, dos proyectos activos, registros de un día)
- La revisión completa, en inglés, está en `docs/CRITICA-PLAN-2026-12-08.md` (archivada el 10 de diciembre, con una
  nota en español al principio); su resumen y la respuesta a cada punto, en la decisión D-075 de `docs/DECISIONS.md`.
  Lo que usted lee y decide está en la fila E-65 de `docs/DEPENDENCIES.md` (la E-56 quedó reemplazada); el vigía en la
  E-54, y la lectura de consumo de la versión 4 y su calibración en la E-67 y la E-68.
