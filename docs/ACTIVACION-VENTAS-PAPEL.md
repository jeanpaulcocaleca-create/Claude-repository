# Activar «Ventas en papel» con su fecha real (versión 0 · migración 0041)

Para el dueño y el contador. Martes 8 de diciembre de 2026.

**Estado:** construida y probada en desarrollo, en una base de pruebas local. **No se aplicó nada en producción ni se
publicó nada.** Cada paso que cambia producción lo hace usted. Usarla en producción necesita además el **visto bueno del
contador**: sin él el interruptor no se enciende (la página pide su nombre y la fecha de su aprobación).

El diseño y sus razones: `docs/VENTAS-PAPEL-FECHA-REAL.md`. El contexto del corte: `docs/RECUPERACION-CORTE-2026-11.md`.

## 1. Qué es, en una página

- **Una página aparte, «Ventas en papel»** (`papel.html`). La Caja no cambia. Se abre con el ingreso del café y el **PIN
  de un encargado**; la página olvida el PIN a los 10 minutos sin uso o con «Bloquear ahora». Se llega desde Ventas.
- **Un interruptor, apagado.** Solo lo encienden **el dueño con el código del teléfono o el contador**, en Contabilidad ›
  Ingresos › «Ventas en papel y días tardíos», escribiendo **el nombre del contador que aprobó, la fecha de su aprobación**
  y **los días permitidos** (como mucho 28 seguidos, todos antes de hoy). Cada cambio queda en la bitácora.
- **Una nota a la vez:** número (P24-001: la P, el día del mes, el consecutivo), hora de la nota, quién cobró según la
  nota, forma de pago (efectivo en colones, tarjeta o SINPE) y los productos del menú con el precio de la nota.
- **Nunca dos veces:** el número normalizado es la llave de la nota. La misma nota, escrita otro día, en otro aparato o
  como «p24-1», responde **«Esta nota ya estaba registrada. Nada se registró dos veces.»** con el recibo que la tiene.
- **Con su día y su hora reales:** la venta entra por la misma función del servidor que usa la Caja. El servidor la marca
  «llegó tarde» y, si la caja de ese día ya se cerró, «llegó después del cierre»; además lleva la marca nueva **«Venta en
  papel»** (Ventas la muestra con su número y quién la registró y aprobó). **No va a la cocina.**
- **Se niega:** hoy y días futuros; días fuera de los permitidos; un número que no lleva el día de la nota; un día cuya
  **caja sigue abierta** (primero se cierra, forma 1 de la guía); una nota que **ya se digitó en Caja** con su número en
  «Nombre o mesa» (la opción A del 29 de noviembre: su dinero ya cuenta el día en que se digitó). Si el sistema ya tiene una
  venta de ese día con el **mismo total y forma de pago a menos de una hora**, la página la muestra y pide confirmar.
  Cada nota negada (con el PIN correcto) queda en la bitácora con su motivo.
- **Inventario:** se descuenta con la receta y el costo de la hora de la venta, **con la fecha y hora de la venta**; lo
  que un **conteo físico guardado después** ya encontró gastado **no se descuenta otra vez** (queda anotado con su costo).
- **Anular una nota mal registrada:** botón «Anular» con el PIN del encargado y el motivo. La venta queda, anulada; su día
  deja de contarla. El número queda usado: la nota corregida va con una letra (P24-001B).
- **En Contabilidad › Ingresos, «Asentar desde … hasta …»:** asienta lo que falta en cada día del rango; un día ya
  asentado recibe solo un «Ajuste tardío del (día)». Avisa antes si un mes del rango está cerrado.
- **Reloj de marcas › Horas y equipo › «Otra semana»:** un encargado abre cualquier semana anterior (desde el 7 de
  diciembre los días 24–29 de noviembre no salían en ninguna vista), con el mismo PIN y motivo de siempre.
- **Informe del dueño, de solo lectura:** `supabase/tools/ventas-papel.sql` (una celda: los días, las notas, las negadas,
  lo que falta en los libros).

**No hace:** dólares, descuentos ni cortesías (el contador decide cada nota así); comprobantes de Hacienda; ventas de
hoy (van por Caja); cambiar el cierre de caja del día del corte; cambiar una venta que ya subió una caja.

## 2. Lo que se comprobó el 8 de diciembre (implicaciones contables)

Ensayado en una base local con las migraciones publicadas (hasta la 0040) y repetido por las pruebas de la 0041. No
probado en producción.

1. **Venta con fecha pasada de un día cuya caja se cerró y se asentó** (asiento automático encendido): cuenta en su día
   (Ventas, IVA de ventas, cobros por forma de pago); el cierre guardado **no cambia** (sus totales, su esperado, su
   diferencia); la bitácora anota «llegó después del cierre de caja»; a los libros de ese día les falta hasta que alguien
   asienta: entonces sale un **«Ajuste tardío del (día)»** con la diferencia, nunca dos veces.
2. **Día sin caja** («sin caja»): cuenta en su día; mientras ese día no tenga ningún asiento aparece en «por asentar»; si
   ya tenía uno (por las ventas que subieron las cajas), **ya no aparece como pendiente**: solo «Asentar desde … hasta …»
   lo completa.
3. **Día cuya caja sigue abierta:** el cierre posterior la contaría en el efectivo esperado; si la gaveta se cuenta sin
   los sobres, saldría una **falta falsa**. Por eso la 0041 **niega** notas de un día con la caja abierta.
4. **Noviembre abierto:** cada asiento queda con la fecha del día. **Noviembre cerrado:** «Asentar» no se niega: asienta con
   la **fecha del día en que se asienta** (diciembre), con el texto del día real («Ajuste tardío del 24/11/2026»); Ventas y
   el informe de IVA siguen poniendo esas ventas en noviembre, los libros en diciembre. **Reabrir:** Contabilidad › Libros ›
   Períodos › «Reabrir», el dueño con código o el contador; se niega si un mes posterior está **bloqueado**, y un mes
   bloqueado nunca se reabre. Si el mes de hoy también estuviera cerrado, «Asentar» se detiene y lo dice.
5. **IVA y efectivo por día:** el informe de IVA y «Efectivo por día» usan el día de cada venta: las notas salen en su día.
   En un día con caja cerrada, «Efectivo por día» muestra las ventas en efectivo con las notas incluidas, y el esperado, el
   contado y la diferencia **tal como se guardaron en el cierre** (el efectivo de las notas está en los sobres).
6. **Inventario y costo de ventas:** sin la 0041, el movimiento de inventario de una venta que llega tarde queda con la
   fecha del día en que llega: **el costo de ventas cae en diciembre** y la venta en noviembre (ensayado). Con la 0041, el de
   una venta en papel queda con su fecha y hora reales: costo y venta en el mismo día. Las ventas que subieron las cajas
   siguen como siempre (su costo en el día en que llegaron): eso lo ajusta el contador a mano si es material.
7. **Conteo físico guardado después del día de la venta y antes de registrarla:** sin cuidado, el ingrediente sale dos
   veces (ensayado: el conteo deja la existencia real; la venta la baja otra vez) y el costo se cuenta dos veces (faltante
   del conteo + costo de ventas). Con la 0041 **no sale dos veces**: lo que el conteo ya encontró gastado no se descuenta y
   queda anotado con su costo. El contador puede reclasificar ese monto del faltante («conteos y ajustes») al costo de
   ventas con un asiento manual; el informe `ventas-papel.sql` lo muestra por día («inventario_ya_contado_crc»).
8. **Notas digitadas en Caja el 30 de noviembre (opción A anterior):** llevan el número en «Nombre o mesa»
   (por ejemplo «P24-001»). Cuentan el día en que se digitaron. La 0041 las detecta por ese número y **niega** registrarlas
   otra vez; si el contador decide pasarlas a su fecha real, primero se devuelve esa venta en Caja («Devolver hoy») y
   después se registra la nota.
9. **Efectivo recibido y vuelto:** el servidor guarda ese detalle solo si la venta tiene menos de 14 días; la venta se
   guarda igual. Una venta en papel no lo necesita: no lo envía, y el día la cuenta como efectivo por su total.
10. **Números de recibo:** se dan al registrar, en ese orden (rango de diciembre); un hueco no es una venta borrada.
11. **«Anular» de Caja no sirve en esos días:** el servidor no deja anular una venta de un día pasado sin caja ni de un día
    con la caja cerrada (ensayado: «closed_day»). Por eso la 0041 trae su propio «Anular» solo para notas en papel.

## 3. Lo que el contador revisa y aprueba

Antes de encender:
1. La **hoja de cada día** (totales por forma de pago; efectivo de las notas contado; cierre del datáfono; SINPE según el
   banco) y la lista de notas apartadas (dólares, descuentos, cortesías), con su decisión para cada una.
2. **Noviembre abierto** hasta asentar (o acepta, por escrito, que lo que falte se asiente en diciembre).
3. Que el costo de las **ventas que subieron las cajas** quede en el día en que llegaron, o un ajuste manual suyo.
4. Qué hacer con las notas ya digitadas en Caja (punto 8 de la sección 2), si las hay.
5. Si Hacienda pide algo por esos días (el sistema no emite ni cambia comprobantes).

Su aprobación se registra al encender: su nombre, la fecha y dónde consta (un correo, una hoja firmada).

Después de registrar:
6. `ventas-papel.sql`: por día, papel contra hoja; notas anuladas y negadas con su motivo; quién digitó y quién aprobó.
7. Asienta con «Asentar desde (primer día) hasta (último día)» y confirma que cada día dice «al_dia»: true en el informe.
8. Revisa «inventario_ya_contado_crc» y decide si reclasifica.
9. Apaga el interruptor.

## 4. Antes (dueño), sin tocar producción

1. **Respaldo** («Respaldo nocturno» o «Respaldo inmediato») en verde, descargado, con su llave probada (`docs/RESPALDOS.md`).
2. **¿En qué migración está producción?** SQL Editor → `supabase/tools/release-check.sql`:
   - `migrations_missing` = `[41]`: siga.
   - `migrations_missing` = `[39, 40, 41]`: la 0041 **no se puede aplicar sola** (las migraciones van en orden: diría
     «Falta aplicar antes la migración 40»). Hay que aplicar antes la 0039 y la 0040 (Proveedores, `docs/ACTIVACION-PROVEEDORES.md`,
     etapa 3; las páginas publicadas siguen funcionando con ellas, probado en D-067). Eso es **su decisión** (E-43): avíseme
     antes.
3. `supabase/tools/recuperacion-interrupcion.sql`: ¿se cerró la caja del día del corte? (si no, ciérrela con la forma 1
   antes de registrar sus notas) ¿hay ventas con el número de una nota en «Nombre o mesa»? ¿está cerrado noviembre? ¿se
   guardó un conteo de inventario después del 24?
4. Si usa el «Ensayo en pruebas»: suba antes el `anonimizar.sql` de esta versión a `canopy-respaldos` (conoce las tablas
   nuevas: sin él el ensayo se detiene).
5. `supabase/tools/production-snapshot.sql` y guarde la celda.

## 5. Aplicar la 0041 (fuera del horario de atención)

1. Supabase → SQL Editor → New query. Pegue **todo** `supabase/migrations/0041_ventas_papel.sql` → Run. Debe decir
   *Success*. Si dice «ya estaba aplicada», no pasó nada. Cualquier otro error: no se aplicó nada; copie el mensaje.
2. `release-check.sql`: `migrations_missing` = `[]` (serie hasta la 41), `functions_missing` = `[]`, `anon_can_run` igual
   que antes, `tables_without_rls` vacío.
3. `production-snapshot.sql`: `0041` = 12 funciones; `functions_total` + 12; `functions_changed` y `functions_unknown`
   vacíos; tres tablas nuevas (`paper_sales_switch`, `paper_notes`, `paper_note_stock_skips`); `data_fingerprint` de las
   tablas existentes igual.
4. No cambia nada para el personal: el interruptor queda apagado.

## 6. Publicar

Con «Tests» en verde, la etiqueta y «Publish website» como siempre (`docs/PUBLICAR.md`), **después** de guardar el sitio
de hoy. La versión publicada trae también lo que esté sin publicar en la rama (por ejemplo D-069 y D-070): revise la lista.
Comprobar: Ventas muestra el enlace «Ventas en papel»; la página abre y dice «Apagado».

## 7. Encender (el contador, o usted con el código)

Contabilidad › Ingresos › «Ventas en papel y días tardíos»: primer y último día permitido (los del corte), nombre del
contador, fecha de su aprobación, dónde consta → «Encender». Debe decir «Encendido · Días permitidos: …».

## 8. Registrar (un encargado, un día a la vez, en un solo aparato)

1. Ventas → «Ventas en papel». Elija su nombre y su PIN → «Abrir».
2. «Abrir el día». Escriba los totales de la **hoja del día** (efectivo, tarjeta, SINPE).
3. Antes de cada nota, búsquela en «Ventas de este día que ya están en el sistema» y márquela si ya está: **no se registra**.
4. Una nota: número (la página pone «P24-»; escriba 001), hora, quién cobró, forma de pago, productos con el precio de la
   nota («Agregar» cada uno) → «Registrar esta nota». Respuestas:
   - «Registrada · P24-001 · recibo N»: listo.
   - «Esta nota ya estaba registrada»: no pasó nada, no la registre otra vez.
   - «Ese número ya lo usa otra nota»: revise el papel; si es otra nota, dele otra letra (P24-001B).
   - «Esta nota ya se digitó en Caja»: no se registra; avise al contador.
   - «El sistema ya tiene una venta… a menos de una hora»: si es la misma, no; si es otra, «Es otra venta: registrarla».
   - «La caja de ese día sigue abierta»: ciérrela primero (forma 1).
5. Al terminar el día, «Notas registradas» por forma de pago debe coincidir con la hoja («coincide»). Si no, deténgase y
   revíselo con el contador.
6. Una nota mal registrada: «Anular», motivo, y regístrela de nuevo con una letra.

## 9. Verificar y asentar (el contador)

1. `supabase/tools/ventas-papel.sql` en el SQL Editor (solo lectura; dice `"solo_lectura": "on"`).
2. Si noviembre está cerrado y quiere los asientos en noviembre: «Reabrir» noviembre (Libros › Períodos).
3. Contabilidad › Ingresos › «Asentar desde (24/11) hasta (el último día)» → «Asentar estos días». Lea el resultado.
4. `ventas-papel.sql` otra vez: cada día con `"al_dia": true`.
5. Cerrar noviembre cuando corresponda. Apagar el interruptor.

## 10. Riesgos

- **Una nota que repite una venta que una caja subió** con otro total u otra hora: ningún informe la detecta sola; solo
  el cotejo contra el papel (paso 8.3) y el aviso de «misma venta a menos de una hora».
- **Un día equivocado**: el número lleva el día y la página lo exige; un error se anula y se registra de nuevo.
- **Quién cobró** queda «sin verificar» (no hubo PIN en ese momento): es lo cierto.
- **El PIN del encargado** vive en la memoria de la página mientras está abierta (10 minutos sin uso la bloquean):
  no deje la tableta abierta.
- **Un mes cerrado** lleva lo que falte al mes de hoy (el control lo avisa).
- **Lo no probado:** el SQL Editor real, Safari en iPad, la impresión, la red de Supabase. Todo se probó en Chromium
  contra una copia local.

## 11. Vuelta atrás

1. **Apagar el interruptor** (Contabilidad): nada más se registra. Lo registrado queda: son ventas reales.
2. **Volver a publicar la versión anterior** («Publish website» desde la etiqueta anterior, o el sitio guardado). Las
   páginas anteriores funcionan con la 0041 aplicada (no la usan).
3. Solo por una falla de una función, y después de 1 y 2: `supabase/tools/reversion-0041.sql` en el SQL Editor. Quita
   las funciones y el disparador de la 0041; **no borra nada** (las notas, sus ventas y sus movimientos quedan).
   Después `release-check.sql` dice `migrations_missing` = `[41]`.
4. Una nota mal registrada **no** se corrige con la reversión: se anula en la página mientras esté encendida, o con una
   devolución de hoy si ya se apagó (lo decide el contador).

## 12. Lo que se probó (desarrollo)

Pruebas SQL `540_ventas_papel` (95), `545_reversion_0041` (20), `550_ventas_papel_herramienta` (35) y las de reversión
anteriores encadenadas; navegador `430_ventas_papel` (4 pruebas: interruptor, PIN, una nota, «ya estaba», caja abierta,
parecida, anular, «Asentar», mes cerrado, Ventas, Reloj) y las que tocan las mismas páginas.
