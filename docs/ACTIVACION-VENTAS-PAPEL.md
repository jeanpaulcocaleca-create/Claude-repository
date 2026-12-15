# Activar «Ventas en papel» con su fecha real (versión 0 · migración 0041)

Para el dueño y el contador. Martes 8 de diciembre de 2026; revisada el miércoles 9 de diciembre (dos revisiones
independientes: lo que encontraron está corregido y anotado aquí).

**Estado:** construida y probada en desarrollo, en una base de pruebas local. **No se aplicó nada en producción ni se
publicó nada.** Cada paso que cambia producción lo hace usted. Usarla en producción necesita además el **visto bueno del
contador** (A-19). El sistema no lo puede comprobar: el interruptor pide el nombre del contador y la fecha de su
aprobación (y, si lo escribe, dónde consta), y todo queda en la bitácora. Enciéndalo solo con esa aprobación por
escrito. El registro de esta versión es la decisión D-072. El límite de tiempo ya no es el 7 de diciembre (pasó): es la
declaración de IVA de noviembre. Su contador dice la fecha y si esa declaración incluye estas notas (A-20).

El diseño y sus razones: `docs/VENTAS-PAPEL-FECHA-REAL.md`. El contexto del corte: `docs/RECUPERACION-CORTE-2026-11.md`.

## 1. Qué es, en una página

- **Una página aparte, «Ventas en papel»** (`papel.html`). La Caja no cambia. Se abre con el ingreso del café y el **PIN
  de un encargado**. La página olvida el PIN a los 10 minutos sin uso, **siempre a los 15 minutos de escribirlo** (aunque
  se siga usando) o con «Bloquear ahora». Mientras el interruptor está encendido, Ventas muestra una línea «Registrar las
  notas en papel»; apagado, Ventas se ve como siempre (su menú no cambia).
- **Un interruptor, apagado.** Solo lo encienden **el dueño con el código del teléfono o el contador**, en Contabilidad ›
  Ingresos › «Ventas en papel y días tardíos», escribiendo **el nombre del contador que aprobó, la fecha de su aprobación**
  (no futura y no anterior al primer día permitido) y **los días permitidos** (como mucho 28 seguidos, todos antes de hoy;
  el primero, a lo sumo 92 días antes de hoy: para el 24 de noviembre, se puede encender hasta el 24 de febrero de
  2027). Cada cambio queda en la bitácora. La tableta del café ve «contador» o «dueño», nunca un correo.
- **Una nota a la vez:** número (P24-001: la P, el día del mes, el consecutivo), hora de la nota, quién cobró según la
  nota (también alguien que ya no está en el equipo), forma de pago (efectivo en colones, tarjeta o SINPE) y los productos
  del menú con el precio de la nota.
- **Nunca dos veces:** el número normalizado es la llave de la nota. La misma nota, escrita otro día, en otro aparato o
  como «p24-1», responde **«Esta nota ya estaba registrada. Nada se registró dos veces.»** con el recibo que la tiene.
- **Con su día y su hora reales:** la venta entra por la misma función del servidor que usa la Caja. El servidor la marca
  «llegó tarde» (toda venta que llega más de 12 horas después de su hora: todas las del corte) y, si la caja de ese día ya
  se cerró, «llegó después del cierre»; además lleva la marca nueva **«Venta en papel»** (Ventas la muestra con su número y
  quién la registró y aprobó). **No va a la cocina.**
- **Se niega:** hoy y días futuros; días fuera de los permitidos; un número que no lleva el día de la nota; un día cuya
  **caja sigue abierta** (primero se cierra, forma 1 de la guía); una nota cuyo número exacto («P24-001») está en
  «Nombre o mesa» de una venta de Caja que sigue en pie (ya se digitó en Caja: su dinero ya cuenta el día en que se digitó).
  Cada nota negada (con el PIN correcto) queda en la bitácora con su motivo.
- **Pide confirmar, mostrando cuáles y por qué,** si encuentra una venta parecida:
  - del sistema, ese día, con el **mismo total y forma de pago a menos de una hora** (una caja la guardó y la subió);
  - **otra nota en papel** de ese día con el mismo total y forma de pago a menos de una hora (la misma nota con un número
    mal escrito), o **con el mismo número y otra letra** mientras la primera siga en pie;
  - una venta de **Caja digitada después** (ese día o hasta el día siguiente al último permitido) con **los mismos
    productos, total y forma de pago** (la opción A de la guía, sin número);
  - una venta de Caja cuyo «Nombre o mesa» o nota **menciona el número de otra forma** («Nota P24 1», «24-001»).
  El encargado coteja contra el papel; «Es otra venta: registrarla» la registra y la bitácora guarda lo que se mostró.
- **Inventario:** se descuenta con **la receta y el costo de la hora de la venta**, con su fecha y hora: su costo de
  ventas queda en su día (una receta cambiada o una compra posterior no lo tocan). Si un **conteo físico guardado después**
  de esa hora ya había encontrado el ingrediente gastado, un **ajuste con la fecha del día en que se registra la nota** lo
  devuelve al inventario: la existencia no baja dos veces. Lo mismo al anular una nota después de un conteo.
- **Anular una nota mal registrada:** botón «Anular» con el PIN del encargado y el motivo. La venta queda, anulada; su día
  deja de contarla. El número queda usado: la nota corregida va con una letra (P24-001B).
- **En Contabilidad › Ingresos, «Asentar desde … hasta …»:** asienta lo que falta en cada día del rango: un día sin ningún
  asiento recibe «Ventas y movimientos del (día)»; uno ya asentado, solo un «Ajuste tardío del (día)». **No asienta días
  anteriores al primer día de los libros** (van en el asiento de apertura del contador). Avisa antes si un mes del rango
  está cerrado.
- **Reloj de marcas › Horas y equipo › «Otra semana»:** un encargado abre cualquier semana anterior (desde el 7 de
  diciembre los días 24–29 de noviembre no salían en ninguna vista), con el mismo PIN y motivo de siempre.
- **Informe del dueño, de solo lectura:** `supabase/tools/ventas-papel.sql`, versión v4 (su línea 2 termina en «· v4»),
  la de la rama `claude/proveedores` en GitHub (PR #8); `64b7a52` trae la v2, y la v3 también es vieja: sección 6 (una
  celda, en este orden: `info`; `dias`, con lo que falta en los libros; `notas`,
  con las parecidas que se confirmaron; `caja_con_numero`, las ventas de Caja con un número de nota en «Nombre o mesa»;
  `caja_subida_despues`, las ventas de Caja que subieron después de registrar notas del mismo día, nueva el jueves 10 de
  diciembre; `rechazadas`, las negadas; y `bitacora`).

**No hace:** dólares, descuentos ni cortesías (el contador decide cada nota así); comprobantes de Hacienda; ventas de
hoy (van por Caja); cambiar el cierre de caja del día del corte; cambiar una venta que ya subió una caja.

## 2. Lo que se comprobó el 8 de diciembre (implicaciones contables)

Ensayado en una base local con las migraciones publicadas (hasta la 0040) y repetido por las pruebas de la 0041. No
probado en producción.

1. **Venta con fecha pasada de un día cuya caja se cerró y se asentó** (asiento automático encendido): cuenta en su día
   (Ventas, IVA de ventas, cobros por forma de pago); el cierre guardado **no cambia** (sus totales, su esperado, su
   diferencia); la bitácora anota «llegó después del cierre de caja»; a los libros de ese día les falta hasta que alguien
   asienta: entonces sale un **«Ajuste tardío del (día)»** con la diferencia, nunca dos veces.
2. **Día sin caja** («sin caja»): cuenta en su día. Mientras ese día no tenga ningún asiento aparece en «por asentar», y
   al asentarlo sale **«Ventas y movimientos del (día)»**. Si ya tenía uno (por las ventas que subieron las cajas), **ya no
   aparece como pendiente**: solo «Asentar desde … hasta …» lo completa, con un «Ajuste tardío del (día)».
3. **Día cuya caja sigue abierta:** el cierre posterior la contaría en el efectivo esperado; si la gaveta se cuenta sin
   los sobres, saldría una **falta falsa**. Por eso la 0041 **niega** notas de un día con la caja abierta.
4. **Noviembre abierto:** cada asiento queda con la fecha del día. **Noviembre cerrado:** «Asentar» no se niega: asienta
   con la **fecha del día en que se asienta** (diciembre), con el texto del día real («Ajuste tardío del 24/11/2026»);
   Ventas y el informe de IVA siguen poniendo esas ventas en noviembre, los libros en diciembre. **Esto no tiene vuelta
   atrás:** si después se reabre noviembre, esos asientos se quedan en diciembre («Asentar» ya no encuentra nada que
   falte: el día está al día); moverlos es un asiento manual del contador. Por eso: **reabrir primero, asentar
   después.** Reabrir: Contabilidad › Libros › Períodos › «Reabrir», el dueño con código o el contador; se niega si un
   mes posterior está **bloqueado**, y un mes bloqueado nunca se reabre. Si el mes de hoy también estuviera cerrado,
   «Asentar» se detiene y lo dice. *Agregado el jueves 10 de diciembre:* lo mismo vale para el **cierre de la caja del
   día del corte** (forma 1 de la guía). En producción el asiento automático está encendido (lecturas del lunes 26 de
   octubre, D-058 y D-059; nadie lo ha vuelto a mirar), y encendido, cada cierre de caja asienta su día en ese momento
   (`0013_ledger.sql`). Con noviembre cerrado, ese asiento sale con la fecha del cierre (diciembre) y reabrir después no
   lo mueve. Por eso noviembre se confirma abierto, o se reabre, **antes de cerrar la caja del día del corte (o
   cualquier caja de un día de noviembre)**, no solo antes de asentar. La caja de un día de diciembre, una vez abierta,
   se cierra cada noche como siempre: se asienta en diciembre, donde corresponde.
5. **IVA y efectivo por día:** el informe de IVA y «Efectivo por día» usan el día de cada venta: las notas salen en su día.
   En un día con caja cerrada, «Efectivo por día» muestra las ventas en efectivo con las notas incluidas, y el esperado, el
   contado y la diferencia **tal como se guardaron en el cierre** (el efectivo de las notas está en los sobres).
6. **Inventario y costo de ventas:** sin la 0041, el movimiento de inventario de una venta que llega tarde queda con la
   fecha del día en que llega: **el costo de ventas cae en diciembre** y la venta en noviembre (ensayado). Con la 0041, el de
   una venta en papel queda con su fecha y hora reales y con **la receta y el costo de esa hora** (comprobado con una receta
   cambiada y un costo nuevo después de la venta: se usan los de la venta): costo y venta en el mismo día. Las ventas que
   subieron las cajas siguen como siempre (su costo en el día en que llegaron): eso lo ajusta el contador a mano si es
   material.
7. **Conteo físico guardado después del día de la venta y antes de registrarla:** sin cuidado, el ingrediente sale dos
   veces (ensayado: el conteo deja la existencia real; la venta la baja otra vez) y el costo se cuenta dos veces (faltante
   del conteo + costo de ventas). Con la 0041 **no sale dos veces**: el movimiento de la venta queda en su día (costo de
   ventas de ese día) y un **ajuste con la fecha en que se registra la nota**, al costo del conteo, devuelve lo que el
   conteo ya había encontrado gastado. Ese ajuste va a «conteos y ajustes» y compensa allí el faltante que anotó el conteo
   (el faltante queda en el día del conteo y el ajuste en el día en que se registra la nota: si caen en meses distintos,
   el contador lo ve en ambos). **Al anular una nota después de un conteo** pasa lo mismo al revés: un ajuste quita lo que
   la anulación devolvería; la existencia queda como se contó. El informe `ventas-papel.sql` muestra esos ajustes por día
   («ajustes_por_conteo_crc») y por nota («ajustes_por_conteo»).
8. **Notas digitadas en Caja con la opción A de la guía** (el 29 de noviembre desde las 15:26 o el 30, «un día por tanda,
   sin clientes»): cuentan el día en que se digitaron. **La guía no pedía escribir el número de la nota en «Nombre o
   mesa»**: lo más probable es que no lo tengan. La 0041 las reconoce así:
   - con el número exacto en «Nombre o mesa» («P24-001»): **niega** la nota mientras esa venta de Caja siga en pie;
   - con el número escrito de otra forma («Nota P24 1», «24-001»), o sin número pero con **los mismos productos, total y
     forma de pago**, digitada después de la hora de la nota y **hasta el día siguiente al último día permitido**:
     **pide confirmar** y muestra esa venta;
   - **no reconoce** una venta digitada sin número con otro total, otros productos u otra forma de pago (un error al
     digitarla), ni una digitada más tarde que ese día.

   Por eso, **antes de encender**: quien digitó en Caja dice qué días, a qué hora y en qué aparato; el dueño ubica esas
   ventas en Ventas (o con `recuperacion-interrupcion.sql` y la sección «caja_con_numero» de `ventas-papel.sql`), y el
   contador decide cada una: **dejarla en Caja** (y esa nota no se registra en la página: se sella «YA EN SISTEMA») o
   **devolverla hoy en Caja** y registrar después la nota con su fecha real.
9. **Efectivo recibido y vuelto:** el servidor guarda ese detalle solo si la venta tiene menos de 14 días; la venta se
   guarda igual. Una venta en papel no lo necesita: no lo envía, y el día la cuenta como efectivo por su total. Una venta
   que todavía espera en la cola de una caja sí lo pierde a los 14 días de la hora en que se marcó (`0010_fx_cash.sql`):
   la del 24 de noviembre desde el martes 8 de diciembre, la del 25 desde el miércoles 9, la del 26 desde el jueves 10,
   la del 27 desde el viernes 11, la del 28 desde el sábado 12 y la del 29 desde el domingo 13, a la misma hora.
10. **Números de recibo:** se dan al registrar, en ese orden (rango de diciembre); un hueco no es una venta borrada.
11. **«Anular» de Caja no sirve en esos días:** el servidor no deja anular una venta de un día pasado sin caja ni de un día
    con la caja cerrada (ensayado: «closed_day»). Por eso la 0041 trae su propio «Anular» solo para notas en papel.
12. **Primer día de los libros** (el que se eligió al encender los asientos automáticos): lo anterior a ese día está en el
    asiento de apertura del contador. Si fuera posterior a algún día del corte, ese día no se asienta: «Asentar» lo niega
    y la página lo marca «antes de los libros» (sus ventas igual cuentan en Ventas y en el informe de IVA).

## 3. Lo que el contador revisa y aprueba

Antes de encender:
1. La **hoja de cada día** (totales por forma de pago; efectivo de las notas contado; cierre del datáfono; SINPE según el
   banco) y la lista de notas apartadas (dólares, descuentos, cortesías), con su decisión para cada una.
2. **Noviembre abierto** antes del cierre de la caja del día del corte y hasta asentar (o acepta, por escrito, que lo que
   falte se asiente en diciembre, sabiendo que reabrir después no lo mueve: punto 4 de la sección 2).
3. Que el costo de las **ventas que subieron las cajas** quede en el día en que llegaron, o un ajuste manual suyo.
4. Las notas digitadas en Caja con la opción A (punto 8 de la sección 2): la lista de esas ventas, con o sin número, y su
   decisión para cada una.
5. Que el **primer día de los libros** sea anterior o igual al 24 de noviembre (punto 12).
6. Si Hacienda pide algo por esos días (el sistema no emite ni cambia comprobantes).

Su aprobación se registra al encender: su nombre, la fecha y dónde consta (un correo, una hoja firmada).

Después de registrar:
7. `ventas-papel.sql`, corrido otra vez después de la última subida de cualquier caja: por día, papel contra hoja; notas
   anuladas y negadas con su motivo; quién digitó y quién aprobó; las parecidas que el encargado confirmó como otra
   venta («parecidas_confirmadas»); las ventas de Caja con un número de nota («caja_con_numero»): cada «posible_doble»
   true es la misma venta dos veces hasta que usted decida; y las «ventas de caja subidas después de registrar notas del
   mismo día» (`caja_subida_despues`; sección 8, paso 7), que el encargado ya cotejó: cada una que sea la misma venta
   que una nota la decide usted. Ahí «posible_doble» mira todas las notas vigentes de ese día que se le parecen,
   registradas antes o después de que la venta subiera. Deja fuera una nota solo si, al registrarla, la página le
   mostró al encargado **esa misma venta** y él confirmó que era otra (la bitácora guarda las dos cosas: la nota negada
   «parecida a otra venta» con esa venta en su lista, y la nota registrada con esa venta entre sus
   «parecidas_confirmadas»). Que la nota se registrara después no basta: la página busca parecidas con reglas más
   estrechas que el informe y muestra 12 como mucho, así que pudo no mostrarla; y una venta que llegó entre la lista y
   la confirmación queda entre las «parecidas_confirmadas» sin que el encargado la viera. Esas siguen con
   «posible_doble» true. También sigue así la venta cuando el encargado corrigió el número de la nota después de que la
   página le mostró la lista: la nota negada quedó con el número de antes, y usted la decide con el papel. *Cambiado en
   la segunda enmienda a D-083 (`ventas-papel.sql` v4); la v3 dejaba fuera toda nota registrada después de que la venta
   subió.*
8. Asienta con «Asentar desde (primer día) hasta (último día)» y confirma que cada día dice «al_dia»: true en el informe.
9. Revisa «ajustes_por_conteo_crc» (lo que un conteo ya había encontrado): queda en «conteos y ajustes».
10. Apaga el interruptor.

## 4. Antes (dueño): leer primero, y dos pasos del café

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

Esta guía es el paso 1 (con el contador) y, dentro del paso 5, la 0041 (o antes, sola, por el camino c).

*Cambiado el jueves 10 de diciembre:* esta sección se llamaba «sin tocar producción». Los puntos 1 a 3, 6 y 9 solo leen;
el 7 puede pedir cambiar el primer día de los libros y el 8 sube un archivo al repositorio privado. El 4 (reabrir
noviembre, si está cerrado) y el 5 (cerrar la caja del día del corte, si sigue abierta) sí cambian la base: son
operaciones normales del café, en sus pantallas de siempre, no un cambio de la base de datos. Van en ese orden.

1. **Respaldo** («Respaldo nocturno» o «Respaldo inmediato») en verde, descargado, con su llave probada (`docs/RESPALDOS.md`).
2. **¿En qué migración está producción?** SQL Editor → `supabase/tools/release-check.sql`, la de la rama
   `claude/proveedores` en GitHub (PR #8), no la de `64b7a52` (sección 6):
   - `migrations_missing` = `[41, 42, 43, 44, 45, 46, 47]`: siga. La 0042 (fotos) y la 0043 (guardia del chat) son de otras
     versiones del plan. Pueden ir en la misma ventana, después de la 0041, solo si la versión 2 ya está publicada y su
     botón presionado (E-64, camino a). Si no, la 0041 va sola y la 0042 y la 0043 juntas en una ventana posterior
     (camino c). La 0044 (avisos) **nunca va en esta ventana**: es el paso 6 del orden, después de la 0043 y de su
     propio «Respaldo inmediato» en verde; la 0045, la 0046 y la 0047 son los pasos 7, 8 y 9.
   - `migrations_missing` = `[39, 40, 41, 42, 43, 44, 45, 46, 47]`: la 0041 **no se puede aplicar sola** (las migraciones van en orden: diría
     «Falta aplicar antes la migración 40»). Hay que aplicar antes la 0039 y la 0040 (Proveedores, `docs/ACTIVACION-PROVEEDORES.md`,
     etapa 3; las páginas publicadas siguen funcionando con ellas, probado en D-067). Eso es **su decisión** (E-43): avíseme
     antes.
   - `migrations_missing` = `[41]` sola, o `[39, 40, 41]`: si dice `[41]` sola, es la copia vieja de
     `release-check.sql`, la de `64b7a52`, que no conoce las migraciones posteriores (lo mismo con `[39, 40, 41]`).
     No aplique nada con esa lectura. Tome la de la rama `claude/proveedores` en GitHub (PR #8) y córrala otra vez:
     su línea `with expected as (select generate_series(0, 47) as v)` dice `47` (la vieja dice `41`).
3. **Solo leer, no cerrar nada todavía:** `supabase/tools/recuperacion-interrupcion.sql` tal como viene en la rama
   `claude/proveedores` en GitHub (PR #8), no el de `64b7a52` (sección 6), sin cambiarle nada. Su primera línea ▶,
   `select 45 … as dias`, dice `45`: mira 45 días y ve el 24 de noviembre hasta el viernes 8 de enero de 2027. Si dice
   `14`, es una copia vieja (guía de recuperación, 6.2).
   Anote cuatro respuestas:
   - ¿se cerró la caja del día del corte? (`f_operacion_pendiente`: `cajas_de_dias_anteriores_sin_cerrar`);
   - ¿está cerrado noviembre? (`d_contabilidad`, `meses`: «202611: abierto», «202611: CERRADO» o «202611: BLOQUEADO»;
     un mes bloqueado nunca se reabre: avise al contador), y ¿está encendido el asiento automático? (`d_contabilidad`,
     `asiento_automatico_al_cerrar_caja`: `true` es encendido);
   - ¿se guardó un conteo de inventario después del 24?
4. **Noviembre abierto, antes de cerrar la caja del día del corte (o cualquier caja de un día de noviembre) y antes de
   cualquier «Asentar».** Si el punto 3 dice «202611: CERRADO», el contador lo reabre (Contabilidad › Libros › Períodos
   › «Reabrir») **antes** del punto 5 y antes de encender. Con el asiento automático encendido, cerrar la caja del día
   del corte con noviembre cerrado asienta ese día en ese momento con fecha de diciembre, y reabrir después no lo mueve
   (sección 2, punto 4). Si el contador prefiere no reabrir, lo acepta por escrito (sección 3, punto 2). La caja de un
   día de diciembre, una vez abierta, se cierra cada noche como siempre.
5. **La caja del día del corte**, solo si el punto 3 dice que sigue abierta y solo después del punto 4: ciérrela una
   sola vez con la forma 1 (guía de recuperación, 2.3) y abra la del día. La página niega notas de un día con la caja
   abierta («La caja de ese día sigue abierta»). Mientras esa caja siga abierta, ningún día posterior pudo abrir caja:
   cada uno quedó «sin caja» y entra a los libros solo con «Asentar» (guía de recuperación, «Si la caja del día del corte
   sigue abierta»).
6. **Opción A:** pregunte a quien digitó notas en Caja el 29 o el 30 de noviembre (si alguien lo hizo) qué días, a qué
   hora y en qué aparato; ubique esas ventas en Ventas, con número o sin él, y páselas al contador (sección 2, punto 8).
7. **Primer día de los libros:** que sea el 24 de noviembre o antes (sección 2, punto 12).
8. Si usa el «Ensayo en pruebas»: suba antes el `anonimizar.sql` de esta versión a `canopy-respaldos` (conoce las tablas
   nuevas: sin él el ensayo se detiene).
9. `supabase/tools/production-snapshot.sql` y guarde la celda.

## 5. Aplicar la 0041 (fuera del horario de atención)

1. Supabase → SQL Editor → New query. Pegue **todo** `supabase/migrations/0041_ventas_papel.sql` → Run. Debe decir
   *Success*. Si dice «ya estaba aplicada», no pasó nada. Cualquier otro error: no se aplicó nada; copie el mensaje.
2. `release-check.sql`: `migrations_missing` = `[42, 43, 44, 45, 46, 47]` (o `[44, 45, 46, 47]` si en la misma ventana aplicó
   también la 0042 y la 0043), `functions_missing` = las siete de la 0046 (`reloj_…`, versión 6, que va después), `anon_can_run` igual
   que antes, `tables_without_rls` vacío. Si `migrations_missing` y `functions_missing` salen vacías (`[]`), es la copia
   vieja de `release-check.sql`, la de `64b7a52`: corra la de `claude/proveedores` (sección 4, punto 2; sección 6).
3. `production-snapshot.sql`: `0041` = 14 funciones; `functions_total` + 14; `functions_changed` y `functions_unknown`
   vacíos; tres tablas nuevas (`paper_sales_switch`, `paper_notes`, `paper_note_stock_skips`); `data_fingerprint` de las
   tablas existentes igual.
4. No cambia nada para el personal: el interruptor queda apagado.

## 6. Publicar

Con «Tests» en verde, la etiqueta y «Publish website» como siempre (`docs/PUBLICAR.md`), **después** de guardar el sitio
de hoy. **Etiquete solo el commit que el asistente le nombre para esta versión.** Un commit de la rama
`claude/proveedores` en GitHub (PR #8) trae también las demás versiones de esa rama (hoy de la 1 a la 7; vea
`docs/CHECKLIST.md`): publicarlo pone en uso, por ejemplo, las fotos livianas (de las fotos nuevas ya no se guarda el
original: su decisión 6, E-61) y la copia de fotos al publicar, antes de su paso en el orden. Y al revés, el commit
debe traer **todo lo ya publicado**: `64b7a52` (la rama `wip/v0-ventas-papel`, que todavía no está en GitHub: abajo)
tiene la versión 0 sola, sin la versión 1. Si la versión 1 ya está publicada (paso 2), publicar ese commit quitaría a
las cajas su arranque sin conexión y el ingreso que aguanta un rechazo como el de noviembre
(`docs/ACTIVACION-CAJA-CONTINUA.md`, secciones 8 y 9): no lo publique.
Solo antes del paso 2 serviría tal cual. El asistente comprueba el commit antes de nombrarlo
(`tests/tools/release-contains-live.sh`). La versión publicada trae también lo que esté sin publicar en la rama (hoy,
la página de don Gabriel con las correcciones de la familia: D-070, E-46): revise con el asistente la lista de lo que
trae la etiqueta antes de publicar.

**El commit de la versión 0 sola y su calendario** (agregado el jueves 10 de diciembre de 2026):

- Hoy ese commit es `64b7a52`. Es el único con la versión 0 sin las demás. Sirve solo antes del paso 2 (arriba).
- **Todavía no está en GitHub:** hoy ninguna rama de GitHub termina en `64b7a52`. Antes de etiquetar, pídale al
  asistente que suba a GitHub la rama `wip/v0-ventas-papel` (termina en `64b7a52`); necesita su permiso, porque hoy el
  asistente solo sube a `claude/proveedores`; espere a que «Tests» salga verde sobre esa rama (unos 30 minutos).
  Después ponga la etiqueta sobre esa rama, nunca sobre `claude/proveedores`, y compruebe en Tags que la etiqueta
  muestra `64b7a52` (`docs/PUBLICAR.md`, «Publicar», paso 2).
- Trae todo lo ya publicado. El sitio en vivo es `v2026.11.10-1` (`cb1d740`): usted lo publicó el martes 10 de
  noviembre a las 15:26. Incluye Proveedores, publicado el domingo 8 de noviembre. Si la base todavía no tiene la 0039
  y la 0040, van antes de la 0041 (sección 4, punto 2; E-60).
- Trae también la página de don Gabriel con las correcciones de la familia (D-070). Esa página nunca se publicó: su
  etiqueta `v2026.11.11-1` existe, sin publicar. Publicar `64b7a52` la pone en uso. Antes, apruébela con la familia
  (E-46) o pida al asistente un commit sin ella. Lo mismo vale para cualquier commit posterior de este trabajo.
- Nunca corrió en GitHub. Su primera corrida de «Tests» empieza cuando el asistente sube esa rama, y la etiqueta corre
  otra sobre el mismo commit. Se calculan unos 30 minutos cada una: la última corrida sin la versión 0, la del lunes
  30 de noviembre, tardó 27. Es una estimación: en ese commit nunca se midió. Su límite es de 60 minutos. Publique
  solo con las dos en verde; si una sale en rojo, no publique y avise al asistente. Ni la rama ni la etiqueta publican
  nada: pueden ir antes de la ventana de la 0041, para tener el verde a tiempo.
- «Publish website» baja primero 14 archivos (el video, las fotos de la portada y el logo) de un servidor ajeno,
  `d2ol7oe51mr4n9.cloudfront.net` (E-57). Si uno no baja, la corrida se detiene sin publicar nada y el sitio de hoy
  sigue igual. Intente otra vez más tarde y avise al asistente. Volver atrás con «restaurar» no baja nada.
- **Los tres archivos que se pegan en el SQL Editor y no salen de `64b7a52`:** `release-check.sql`,
  `recuperacion-interrupcion.sql` y `ventas-papel.sql`. Ese commit trae copias viejas de los tres:
  `release-check.sql` conoce solo hasta la 0041 (dice `[41]` o `[]` donde esta guía espera más),
  `recuperacion-interrupcion.sql` mira 14 días y `ventas-papel.sql` es la v2, sin la sección «caja_subida_despues».
  Tome los tres de la rama `claude/proveedores` en GitHub (PR #8). Antes de pegar cada uno, compruebe:
  - `release-check.sql`: la línea `with expected as (select generate_series(0, 47) as v)` dice `47` (si dice `41`, es
    la copia vieja);
  - `recuperacion-interrupcion.sql`: la primera línea marcada ▶, `select 45 … as dias`, dice `45` (si dice `14`, es la
    copia vieja);
  - `ventas-papel.sql`: la línea 2 termina en «· v4». La v3 y las anteriores son viejas: la v3 no marcaba
    «posible_doble» con notas parecidas que la página nunca le mostró al encargado (sección 3, punto 7). La v4 llega
    a GitHub cuando el asistente suba esta ronda; mientras la copia de GitHub diga «· v3», no la use.

  La 0041, `production-snapshot.sql` y `reversion-0041.sql` sirven igual de los dos commits. Estos archivos no se
  publican: usar la copia buena no cambia lo que `64b7a52` publica.
- El límite es la declaración de IVA de noviembre. Se cree que vence el martes 15 de diciembre; no está confirmado
  (A-20). Con el contador, elija la noche de la ventana dejando tiempo para la corrida, la publicación y el registro de
  las notas.
- El sitio de hoy ya está guardado: la etiqueta `sitio-2026-11-11` nombra `66cb289`, lo que se ve hoy. Guarde igual uno
  nuevo el día que publique (`docs/PUBLICAR.md`).

Comprobar: con el interruptor apagado, Ventas se ve igual que antes; la página `papel.html` abre y dice «Apagado».

## 7. Encender (el contador, o usted con el código)

Contabilidad › Ingresos › «Ventas en papel y días tardíos»: primer y último día permitido (los del corte), nombre del
contador, fecha de su aprobación (no anterior al primer día permitido), dónde consta → «Encender». Debe decir
«Encendido · Días permitidos: …». Ventas muestra entonces la línea «Registrar las notas en papel».

## 8. Registrar (un encargado, un día a la vez, en un solo aparato)

*Agregado el jueves 10 de diciembre.* **Antes de la primera nota, cada caja y cada tableta que cobró o tomó pedidos
durante el corte**, abierta en su navegador de siempre: la marca de arriba dice «en línea» (o «actualización lista») y,
al tocarla, «Todo lo que se tomó en este dispositivo está guardado en el sistema.». Si dice «sin conexión», «sin
sistema», «guardando N» (N es un número) o «… sin guardar todavía», espere; no borre los datos del navegador. Si un
aparato no aparece o su cola no se vacía, no empiece: avise al contador, que decide.

Por qué: una venta que una caja sube **después** de que su nota ya se registró cuenta dos veces, y nada lo detiene. La
página compara cada nota con las ventas que ya están en el sistema en ese momento; la caja, al subir, no mira las notas
(`0041_ventas_papel.sql`: la caja sigue entrando por la misma función de siempre).

1. Ventas → «Registrar las notas en papel». Elija su nombre y su PIN → «Abrir». A los 15 minutos la página pide el PIN
   otra vez (cada apertura queda en la bitácora).
2. «Abrir el día». Escriba los totales de la **hoja del día** (efectivo, tarjeta, SINPE).
3. Antes de cada nota, búsquela en «Ventas de este día que ya están en el sistema» y márquela si ya está: **no se registra**.
4. Una nota: número (la página pone «P24-»; escriba 001), hora, quién cobró (quien ya no está en el equipo sale marcado),
   forma de pago, productos con el precio de la nota («Agregar» cada uno) → «Registrar esta nota». Respuestas:
   - «Registrada · P24-001 · recibo N»: listo.
   - «Esta nota ya estaba registrada»: no pasó nada; la página limpia la nota para la siguiente.
   - «Ese número ya lo usa otra nota»: revise el papel. Si es esta misma nota mal registrada antes, anule primero la
     registrada y registre la corregida con una letra (P24-001B); si es otra nota con el mismo número, regístrela con una
     letra (la página mostrará la primera y pedirá confirmar).
   - «Esta nota ya se digitó en Caja con su número»: no se registra; avise al contador.
   - «Estas ventas se parecen a esta nota»: cada una dice por qué. Si alguna es esta misma nota (una caja la subió, se
     digitó en Caja o ya está registrada con otro número), **no la registre** (si es una nota en papel mal digitada, anule
     esa primero). Si es otra venta, «Es otra venta: registrarla».
   - «La caja de ese día sigue abierta»: ciérrela primero (forma 1).
5. Al terminar el día, «Notas registradas» por forma de pago debe coincidir con la hoja («coincide»). Si no, deténgase y
   revíselo con el contador.
6. Una nota mal registrada: «Anular», motivo, y regístrela de nuevo con una letra.
7. **Al terminar todas las notas**, y otra vez después de la última subida de cualquier caja (si alguna subió algo
   después), el dueño corre `supabase/tools/ventas-papel.sql` y el encargado revisa su sección «ventas de caja subidas
   después de registrar notas del mismo día» (`caja_subida_despues`): cada una se coteja contra las notas en papel de ese día. Si una es la
   misma venta que una nota, **no se toca nada**: se anota y lo decide el contador (por ejemplo «Anular» la nota, con el
   interruptor encendido, o «Devolver hoy» esa venta en Caja). Si es otra venta, se anota que se cotejó.

## 9. Verificar y asentar (el contador)

1. `supabase/tools/ventas-papel.sql` en el SQL Editor (solo lectura; dice `"solo_lectura": "on"`), corrido después de la
   última subida de cualquier caja (sección 8, paso 7).
2. Si noviembre está cerrado: **reabrirlo antes de asentar** (Libros › Períodos). Si se asienta con el mes cerrado, los
   asientos quedan en diciembre y reabrir después no los mueve (corregirlo es un asiento manual suyo).
3. Contabilidad › Ingresos › «Asentar desde (24/11) hasta (el último día)» → «Asentar estos días». Lea el resultado. Un
   «desde» anterior al primer día de los libros se niega y la página dice desde cuándo.
4. `ventas-papel.sql` otra vez: cada día con `"al_dia": true` (o `"antes_de_los_libros": true`); ningún «posible_doble»
   sin decidir.
5. Cerrar noviembre cuando corresponda. Apagar el interruptor.

## 10. Riesgos

- **Una nota que repite una venta que una caja subió** con otro total u otra hora: ningún informe la detecta sola; solo
  el cotejo contra el papel (paso 8.3) y el aviso de las parecidas.
- **Una venta que una caja sube después de registrar su nota** cuenta dos veces: la caja no mira las notas. Por eso
  cada caja y cada tableta del corte se deja «en línea» con la cola vacía antes de la primera nota, y `ventas-papel.sql`
  se corre otra vez después de la última subida (sección 8, antes del paso 1 y paso 7).
- **Una nota digitada en Caja (opción A) sin número y con otro total, otros productos u otra forma de pago,** o digitada
  después del día siguiente al último permitido: la página no la reconoce. Solo lo sabe quien la digitó (sección 4,
  punto 6).
- **Confirmar una parecida por costumbre:** cada confirmación queda en la bitácora con lo que se mostró, y el contador la
  ve en «parecidas_confirmadas».
- **Un día equivocado**: el número lleva el día y la página lo exige; un error se anula y se registra de nuevo.
- **Quién cobró** queda «sin verificar» (no hubo PIN en ese momento): es lo cierto.
- **El PIN del encargado** vive en la memoria de la página mientras está abierta: 10 minutos sin uso la bloquean y, aunque
  se use, a los 15 minutos de escribirlo pide el PIN otra vez. No deje la tableta abierta.
- **Un mes cerrado** lleva lo que falte al mes de hoy, sin vuelta atrás al reabrir (el control lo avisa antes).
- **Lo que un conteo ya encontró** queda en «conteos y ajustes» del día en que se registra la nota, no en el día del
  conteo.
- **La página de las notas necesita conexión.** `papel.html` no se guarda para abrirse sin internet (la versión 1 guarda
  solo Caja, Cocina, el Reloj y la página de contingencia: `website/sw.js`). Se usa después del corte, con el sistema
  en servicio. Si la conexión se corta al enviar una nota, envíela otra vez cuando vuelva: si ya había entrado, la
  página dice «Esta nota ya estaba registrada» y nada se registra dos veces («Nunca dos veces», sección 1). *Agregado el
  jueves 10 de diciembre (D-083).*
- **Lo no probado:** el SQL Editor real, Safari en iPad, la impresión, la red de Supabase. Todo se probó en Chromium
  contra una copia local.

## 11. Vuelta atrás

1. **Apagar el interruptor** (Contabilidad): nada más se registra, y Ventas deja de mostrar la línea. Lo registrado queda:
   son ventas reales.
2. **Volver a publicar la versión anterior** («Publish website» desde la etiqueta anterior, o el sitio guardado). Las
   páginas anteriores funcionan con la 0041 aplicada (no la usan).
3. Solo por una falla de una función, y después de 1 y 2: `supabase/tools/reversion-0041.sql` en el SQL Editor. Quita
   las 13 funciones y el disparador de la 0041 y deja el interruptor **apagado** (si seguía encendido, con una línea en la
   bitácora): si la 0041 se aplica otra vez, empieza apagada y hay que encenderla de nuevo con la aprobación del contador.
   **No borra nada** (las notas, sus ventas, sus movimientos y sus ajustes quedan). Si una migración posterior (de la 0042
   a la 0047) ya está aplicada, se niega sin cambiar nada: sus reversiones van antes, de la más nueva a la más vieja
   (pregunte primero). Después `release-check.sql` dice `migrations_missing` = `[41, 42, 43, 44, 45, 46, 47]`.
4. Una nota mal registrada **no** se corrige con la reversión: se anula en la página mientras esté encendida, o con una
   devolución de hoy si ya se apagó (lo decide el contador).

## 12. Lo que se probó (desarrollo)

Pruebas SQL `540_ventas_papel` (128: desde el 9 de diciembre también el límite de 92 días, un primer día de hace 93 días
se niega con `range_too_old` y uno de hace 92 se acepta), `545_reversion_0041` (25; 26 desde D-083),
`550_ventas_papel_herramienta` (41; 45 desde D-083, 53 desde su enmienda y 73 desde la segunda enmienda: la v4 de
`caja_subida_despues` y una cuenta pagada en partes), `concurrency-papel` (8, D-083) y las de
reversión anteriores encadenadas; navegador `425_ventas_papel` (4 pruebas: interruptor, PIN y su límite de 15 minutos,
una nota, «ya estaba», la parecida de otra nota, quien cobró ya no está en el equipo, caja abierta, parecida de una
caja, anular, «Asentar» y el primer día de los libros, mes cerrado, Ventas con su menú igual y la línea solo encendida,
Reloj en español) y las que tocan las mismas páginas. Las dos revisiones del 9 de diciembre se repitieron contra la
versión corregida.
