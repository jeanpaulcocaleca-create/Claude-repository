# Ventas en papel con su fecha real

Para el dueño y el contador. Propuesta del lunes 30 de noviembre de 2026; **construida el 8 de diciembre** (versión 0 del
plan del corte) y **corregida el 9 de diciembre** tras dos revisiones independientes (al final, «Lo que cambió en la
revisión»).

**Estado: construida y probada en desarrollo; no aplicada ni publicada.** El dueño autorizó construirla el 8 de diciembre
(desarrollo, pruebas y documentación; registro D-072). Aplicarla, publicarla y usarla son pasos suyos: `docs/ACTIVACION-VENTAS-PAPEL.md`.
Usarla en producción requiere el visto bueno del contador, que se registra al encender el interruptor.

## Por qué hace falta

Ninguna pantalla registraba una venta con fecha pasada: Caja usa siempre la hora del momento. Si las notas del corte se
digitan en Caja, quedan con la fecha del día en que se digitan, y esa fecha ya no se puede cambiar. El dueño pidió
respetar las fechas reales.

## Lo que el servidor ya hacía (y se aprovecha)

- Acepta una venta con hora pasada y la cuenta en su día: Ventas, IVA de ventas, dinero e ingresos van a ese día, y la
  marca como «llegó tarde» si llega más de 12 horas después de su hora (y «llegó después del cierre» si la caja de ese día
  ya se cerró).
- Calcula el IVA de cada línea con la tarifa del producto; guarda el precio de cada línea tal como llega.
- Descuenta el inventario con la receta y el costo vigentes a la hora que trae cada línea (la Caja manda la suya; una
  línea sin hora toma la del momento en que llega: por eso la 0041 manda la hora de la nota en cada línea).
- Solo el dueño con el código del teléfono, o el contador, puede asentar; al asentar se agrega solo lo que falta, nunca
  dos veces.

## Lo que se construyó (migración 0041 y páginas)

1. **Un interruptor, apagado.** Lo encienden solo el dueño con el código del teléfono o el contador, en Contabilidad ›
   Ingresos, con el nombre del contador que aprobó, la fecha de su aprobación, dónde consta y los días permitidos (hasta
   28 seguidos, todos antes de hoy). Apagado, la página no registra nada y dice quién la enciende. Cada cambio queda en la
   bitácora. *Cambio frente a la propuesta:* la propuesta limitaba los días en el código; ahora los fija quien aprueba.
2. **Una página aparte, «Ventas en papel»** (`papel.html`), con el ingreso del café y el **PIN de un encargado** (los
   intentos fallidos cuentan y el bloqueo de 5 intentos se respeta; la página olvida el PIN a los 10 minutos sin uso y
   siempre a los 15 minutos de escribirlo). Se llega desde Ventas, por una línea que aparece solo mientras el interruptor
   está encendido (el menú de Ventas no cambia). Cada apertura con el PIN queda en la bitácora.
3. **Una nota a la vez:** número (P24-001), hora, quién cobró según la nota (queda «sin verificar»; puede ser alguien que
   ya no está en el equipo), quién la digita, forma de pago (efectivo en colones, tarjeta o SINPE), productos del menú con
   el precio de la nota.
4. **Nunca dos veces.** *Cambio frente a la propuesta:* la llave es el número normalizado (mayúsculas, sin espacios,
   consecutivo de tres cifras: «p24 - 1» es P24-001), no el día y el número. Así la misma nota no entra dos veces aunque se
   escriba con otro día o en otro aparato. El servidor responde «ya estaba» con el recibo que la tiene y dice si los datos
   coinciden. El número debe llevar el día de la nota (P24 solo vale para el 24).
5. **Se niega** hoy, días futuros y días fuera de los permitidos; un día cuya **caja sigue abierta** (*nuevo:* su cierre
   contaría el efectivo de las notas como esperado; primero se cierra con la forma 1, con noviembre ya abierto: con el
   asiento automático encendido ese cierre asienta el día en el momento); una nota cuyo número exacto está en
   «Nombre o mesa» de una venta de Caja en pie (*nuevo:* la opción A de la guía con el número). **Pide confirmar** (*nuevo*),
   mostrando cuáles y por qué, si hay una venta parecida: del sistema ese día con el mismo total y forma de pago a menos de
   una hora; otra nota en papel de ese día igual a menos de una hora (un número mal escrito) o con el mismo número y otra
   letra; una venta de Caja digitada después, hasta el día siguiente al último permitido, con los mismos productos, total y
   forma de pago (la opción A sin número); una venta de Caja que menciona el número de otra forma. La guía del 29 de
   noviembre **no pedía** escribir el número en «Nombre o mesa»: una venta de la opción A sin número y con otro contenido no
   se reconoce (la decide el contador antes de encender). Cada nota negada con el PIN correcto queda en la bitácora con su
   motivo; cada parecida confirmada, con lo que se mostró.
6. **La venta entra por `pos_record_sale`**, la función de la Caja, con su día y hora reales, sin cocina, sin número de
   retiro, aparato «Papel», la marca nueva «paper_sale» y la nota interna «Venta en papel · P24-001 · registró … · aprobó …».
7. **Inventario con la fecha, la receta y el costo de la venta** (*resuelve la opción (b) de la propuesta, solo para las
   ventas en papel*): cada línea va con la hora de la nota, así que sus movimientos llevan esa fecha y hora, la receta y
   el costo de ese momento, y el costo de ventas cae en el mismo día que la venta. Si un **conteo físico guardado después**
   de esa hora ya había encontrado el ingrediente gastado (*nuevo*), el movimiento queda en su día y un ajuste con la fecha
   en que se registra la nota, al costo del conteo, lo devuelve al inventario («conteos y ajustes», donde compensa el
   faltante del conteo): la existencia no baja dos veces. Las ventas que subieron las cajas no cambian (su costo sigue en
   el día en que llegaron).
8. **Anular** (*nuevo*): la «Anular» de Caja no sirve en un día pasado sin caja ni en uno con la caja cerrada (comprobado:
   el servidor responde «closed_day»), así que la 0041 trae una propia para notas en papel: PIN del encargado y motivo; la
   venta queda anulada y su día deja de contarla; lo que devuelve al inventario lleva la hora y el costo de la venta, y si
   un conteo posterior ya lo había contado, un ajuste de hoy lo compensa (la existencia queda como se contó). El número
   queda usado (la nota corregida va con una letra: P24-001B).
9. **Comparación a la vista:** cada día permitido con lo del sistema aparte de lo del papel, la caja y si está asentado;
   las ventas del día para marcarlas contra el papel; la hoja del día (efectivo, tarjeta, SINPE) contra las notas.
10. **Contabilidad › Ingresos › «Asentar desde … hasta …»** (dueño con código o contador), por `papel_asentar` sobre
    `acct_post_days`: cada día recibe solo lo que le falta («Ventas y movimientos del (día)» si no tenía asiento, «Ajuste
    tardío del (día)» si ya lo tenía); **nunca asienta un día anterior al primer día de los libros** (*nuevo:* ese día va en
    el asiento de apertura); avisa antes si un mes del rango está cerrado y explica cuándo se detiene.
11. **Reloj de marcas › Horas y equipo › «Otra semana»** (*nuevo*): un encargado abre cualquier semana anterior; desde el 7
    de diciembre los días 24–29 de noviembre no salían en ninguna vista.
12. **`supabase/tools/ventas-papel.sql`**: informe de solo lectura para el dueño y el contador (los días, las notas con
    sus parecidas confirmadas y sus ajustes por conteo, las ventas de Caja con un número de nota en «Nombre o mesa», las
    negadas, la bitácora).

## Implicaciones contables (comprobadas el 8 de diciembre)

Están en `docs/ACTIVACION-VENTAS-PAPEL.md` §2. En resumen: la venta va a su día; el cierre de caja de ese día no cambia;
lo que falta en los libros se asienta con «Asentar desde … hasta …» («Ventas y movimientos del (día)» en un día sin asiento,
«Ajuste tardío del (día)» en uno ya asentado), nunca antes del primer día de los libros; con noviembre cerrado ese asiento
lleva la fecha del día en que se asienta (diciembre) y reabrir después no lo mueve, por eso noviembre se mantiene abierto
hasta asentar o se reabre antes, y antes de cerrar la caja del día del corte (con el asiento automático encendido, ese
cierre asienta en el momento); el costo de las ventas en papel queda en su día, con la receta y el costo de su hora; lo
que un conteo posterior ya había encontrado vuelve al inventario con un ajuste del día en que se registra la nota (no sale
dos veces); una nota digitada en Caja con su número exacto no entra otra vez y una parecida pide confirmar, pero una
digitada sin número y con otro contenido no se reconoce; el efectivo recibido y el vuelto no se guardan (no hacen falta);
los recibos se numeran al registrar.

## Costo de ventas

*Escrita el 10 de diciembre: `docs/ACTIVACION-CAJA-CONTINUA.md` (sección 7) remitía a esta sección, que no existía.*

- **Ventas en papel (versión 0, la 0041):** el movimiento de inventario de cada nota lleva la fecha y la hora de la
  nota, con la receta y el costo de esa hora. El costo de ventas cae en el mismo día que la venta (punto 7 de arriba;
  prueba 540, secciones 4 y 11).
- **Ventas que una caja sube tarde** (guardadas en el aparato durante un corte): la venta cuenta en su día, pero su
  movimiento de inventario queda con la fecha del día en que sube, y el costo de ventas cae ese día, no el de la venta
  (ensayado el 8 de diciembre: `docs/ACTIVACION-VENTAS-PAPEL.md`, sección 2, punto 6). Una venta de noviembre que sube
  en diciembre queda en noviembre y su costo en diciembre.
- **Qué se puede hacer:** (a) si es material, el contador lo corrige con un asiento manual suyo (A-22); (b) fechar en el
  día de la venta el inventario de todas las ventas que llegan tarde, también las de las cajas: no está construido,
  cambiaría la Caja publicada y su efecto en días ya asentados, y queda para una decisión aparte («Descartado», abajo).
  Ninguna de las dos cambia lo ya registrado: una corrección es un registro nuevo.

## Aprobación del contador, en tres momentos

1. **Antes.** Aprueba por escrito la hoja de cada día y decide las notas apartadas (dólares, descuentos, cortesías). Su
   nombre y la fecha se escriben al encender el interruptor.
2. **Durante.** Un encargado registra un día a la vez, en un solo aparato. Al terminar el día, los totales de la página
   deben coincidir con la hoja; si no, se detiene y se revisa con el contador.
3. **Después.** Revisa `ventas-papel.sql`, asienta los días con «Asentar desde … hasta …», comprueba que cada día está «al
   día» y apaga el interruptor.

## Lo que sigue sin resolver aquí

- **Quién cobró:** «sin verificar», porque en ese momento no hubo PIN.
- **Dólares, descuentos y cortesías:** fuera de esta versión; decide el contador.
- **Las ventas que subieron las cajas:** su costo sigue en el día en que llegaron (ajuste manual del contador si es material).
- **Hacienda:** la página no emite ni cambia comprobantes.
- **La declaración de IVA de noviembre:** pone el plazo, no «hasta cuándo puede quedar abierto noviembre». Se cree que
  vence el 15 de diciembre. El contador confirma la fecha, si incluye estas notas (de las hojas aprobadas) y, si se
  declara antes de registrarlas, si registrarlas después con su fecha real cuadra con lo declarado (A-20; D-075).
- **Una nota que repite una venta subida por una caja con otro total u otra hora:** solo el cotejo contra el papel.
- **Una nota digitada en Caja (opción A) sin número y con otro contenido, o después del día siguiente a los permitidos:**
  solo lo sabe quien la digitó; el contador la decide antes de encender.
- **Asentar con el mes cerrado** deja los asientos en el mes de hoy aunque después se reabra: se reabre antes.
- **El número de la migración:** la 0041 va después de la 0040. Si producción no tiene aplicadas la 0039 y la 0040
  (Proveedores, E-43), hay que aplicarlas antes (decisión del dueño). La 0042 (fotos) y la 0043 (guardia del chat) van
  después: en la misma ventana solo si la versión 2 ya está publicada y su botón presionado (E-64, camino a); si no,
  juntas en una ventana posterior (camino c).

## Descartado

- **Cambiar la fecha de una tableta.** Ensayado: la venta queda en el día falso, la Caja deja de mostrar las ventas de hoy,
  nada queda anotado y toda venta real de ese rato también queda con fecha falsa.
- **Pegar ventas en el SQL Editor.** La función de ventas exige la cuenta del café; escribir directo en las tablas se salta
  las reglas del sistema y cambia datos de producción por fuera.
- **Un asiento manual por día (opción C de la guía).** Solo libros: Ventas, el inventario y el informe de IVA no lo ven.
- **Fechar en el día de la venta el inventario de todas las ventas que llegan tarde** (también las de las cajas): cambiaría
  la Caja publicada y su efecto en días ya asentados; queda para una decisión aparte.

## Lo que cambió en la revisión (9 de diciembre)

Dos revisiones independientes atacaron la versión del 8 de diciembre. Lo corregido, cada punto con su prueba:
- La receta y el costo eran los del día en que se digitaba la nota, aunque el movimiento llevara la fecha de la venta:
  ahora cada línea lleva la hora de la nota (prueba 540 §11, con una receta y un costo cambiados después de la venta).
- Anular una nota (o registrar su corrección) después de un conteo inflaba la existencia: ahora un ajuste lo compensa y
  la existencia queda como se contó (540 §9 y §12).
- La opción A solo se reconocía con el número exacto en «Nombre o mesa», que la guía nunca pidió: ahora también el número
  escrito de otra forma y los mismos productos, total y forma de pago digitados después piden confirmar (540 §13); el
  informe lista las ventas de Caja con un número de nota (550); los documentos ya no dicen que todas se detectan.
- La misma nota con otro número (mal escrito) o con letra mientras la primera seguía en pie entraba sin aviso: ahora pide
  confirmar (540 §13; navegador 425).
- «Asentar desde … hasta …» podía asentar días anteriores al primer día de los libros: ahora se niega (540 §16, 425).
- La fecha de aprobación del contador podía ser de 1900: ya no puede ser anterior al primer día permitido (540 §14).
- La tableta del café leía el correo de quien cambió el interruptor: ahora lee «contador» o «dueño» (540 §14).
- Quien cobró y ya no está en el equipo no se podía nombrar: ahora sí, marcado (540 §15, 425).
- La reversión dejaba el interruptor encendido para una nueva aplicación: ahora lo deja apagado, con una línea en la
  bitácora (545).
- El PIN aprobaba notas sin límite mientras se usara la página: ahora a los 15 minutos pide el PIN otra vez (425).
- El enlace en el menú de Ventas lo partía en dos filas: el menú queda igual y una línea aparece solo encendido (425).
- Reloj: el título de «Otra semana» y las acciones nuevas de la bitácora salen en español; la fecha va en la fila de las
  pestañas (425).
