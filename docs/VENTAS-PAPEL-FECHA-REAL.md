# Ventas en papel con su fecha real · propuesta

Para el dueño y el contador. Lunes 30 de noviembre de 2026.

**Estado: propuesta.** No está construida, publicada ni autorizada. Antes de construirla hacen falta el visto bueno del dueño y del contador; después, la publicación del dueño. No lleva cambio de base de datos, salvo la opción del punto «Costo de ventas».

Base de lo que sigue: el comportamiento del servidor se ensayó en una copia local con la versión publicada, y un segundo revisor lo repitió (D-071). La página nueva está solo diseñada.

## Por qué hace falta

Ninguna pantalla registra hoy una venta con fecha pasada: Caja usa siempre la hora del momento. Si las notas del corte se digitan en Caja, quedan con la fecha del día en que se digitan, y esa fecha ya no se puede cambiar. El dueño pidió respetar las fechas reales.

## Lo que el servidor ya hace

- Acepta una venta con hora pasada y la cuenta en su día. Ventas, IVA de ventas, dinero e ingresos van a ese día, y la marca como «llegó tarde».
- Guarda cada venta una sola vez por su identificador. Si llega otra con el mismo, responde «ya estaba» e indica si traía otros productos.
- Descuenta el inventario con la receta y el costo vigentes a la hora de la venta.
- Guarda el efectivo recibido y el vuelto solo si la venta tiene menos de 14 días. La venta se guarda igual.
- Guarda el precio de cada línea tal como llega y una nota interna de hasta 200 letras.
- Solo el dueño con el código del teléfono, o el contador, puede asentar. Al asentar se agrega solo lo que falta, nunca dos veces. Asentar un rango de días elegido ya es posible por dentro, pero ninguna pantalla lo ofrece.

## Cómo funcionaría

1. **Una página aparte, «Ventas en papel».** No es la pantalla de venta de Caja, que no cambia. La abre un encargado con su PIN, y queda anotado en la bitácora.
2. **Una nota a la vez.** Se registran: número de nota (obligatorio, por ejemplo P24-001), día y hora de la nota, quién cobró según la nota, forma de pago (efectivo en colones, tarjeta o SINPE), y los productos con el precio que dice la nota.
3. **Solo los días del corte.** La página acepta únicamente los días del corte, del 24 al 29 de noviembre o lo que muestre el informe de recuperación. No acepta hoy, días futuros ni días anteriores. El número de nota debe corresponder al día: P24 solo vale para el 24.
4. **Nunca dos veces la misma nota.** El identificador de cada venta se calcula a partir del día y del número de nota. Si alguien registra la misma nota otra vez, en este aparato o en otro, el servidor responde «ya estaba» y no la duplica. La página lo informa y avisa si los productos no coinciden.
5. **Sin comanda.** No pasa por la cocina y no lleva número de retiro: entra como entregada.
6. **Marcada como venta en papel.** La nota interna dice «Venta en papel · P24-001 · registró (encargado)». Así el contador y el informe de solo lectura distinguen estas ventas de las que subieron las cajas.
7. **Comparación a la vista.** Al lado, la página muestra las ventas que ya están en el sistema ese día (hora, total, forma de pago, aparato) y los totales del día por forma de pago. Así se compara con la hoja de ese día.
8. **En Contabilidad, un control nuevo: «Asentar desde … hasta …».** Solo lo usan el dueño con su código o el contador. Asienta lo que falta en cada día, también en un día ya asentado como el del corte. Mientras el mes esté abierto, la diferencia queda como «Ajuste tardío del (día)», con la fecha de ese día (ensayado).

## Aprobación del contador, en tres momentos

1. **Antes.** El contador aprueba por escrito la hoja de cada día: totales por forma de pago, efectivo de las notas contado, cierre del datáfono y SINPE según el banco. También aprueba la lista de notas apartadas (descuentos, cortesías, dólares) y decide cada una.
2. **Durante.** Un encargado registra un día a la vez, en un solo aparato. Al terminar el día, los totales de la página deben coincidir con la hoja aprobada; si no, se detiene y se revisa con el contador.
3. **Después.** El contador revisa el informe de solo lectura y asienta él mismo los días del corte con «Asentar desde … hasta …». Con el orden propuesto, nada de estas ventas entra a los libros antes de ese paso.

## Lo que esta página no resuelve sola

**Costo de ventas.** El inventario se descuenta bien, pero el costo de ventas en los libros queda en el día en que se registra la nota (diciembre), no en el día de la venta (ensayado). El contador elige:
- (a) moverlo a noviembre con un asiento manual; o
- (b) un cambio de base pequeño, que solo agrega, para que el movimiento de inventario de toda venta que llega tarde (también las de las cajas) quede con la hora de la venta. Este es una migración: necesita su autorización y la aplica usted.

**Otros límites:**
- **Quién cobró.** Queda «sin verificar», porque en ese momento no hubo PIN. Es lo cierto.
- **La caja del día del corte**, cerrada antes, no cambia. Sus notas aparecen como «llegó después del cierre», y su efectivo está en los sobres, fuera de ese cierre (forma 1 de la guía). El contador lo asienta con el rango.
- **Números de recibo.** Se asignan al registrar y en ese orden. Un reenvío gasta un número: un hueco no es una venta borrada.
- **Dólares, descuentos y cortesías.** Quedan fuera de esta primera versión; el contador decide cada caso.
- **Corregir un error.** Una nota registrada con un error se corrige con el PIN del encargado («Anular») si ese día no tiene caja cerrada, y se registra de nuevo con el número seguido de una letra (P24-001b): el número original ya quedó usado. Si la tiene, decide el contador: una devolución queda con fecha de hoy. Que «Anular» aparezca en los días sin caja se comprobará al construir.
- **Hacienda.** La página no emite ni cambia comprobantes. Si esas ventas requieren algún trámite, lo decide el contador.

## Qué cambia en la guía de recuperación

- **Las notas no se digitan en Caja.** Una vez digitadas quedan con la fecha de ese día.
- **La caja del día del corte sí puede cerrarse** con la forma 1 (sección 2.3), después de los pasos 2.1 y 2.2: se cierra con lo que el sistema espera; el datáfono es el de ese día menos las tarjetas de sus notas; el efectivo de las notas se queda en sus sobres. Así se puede abrir la caja del día.
- **Noviembre sigue abierto** hasta que el contador asiente los días del corte.
- **Ningún conteo físico de inventario** hasta registrar las notas.
- **«Asentar» los días del corte**, mejor después de registrar las notas. Hacerlo antes no duplica nada (solo agrega lo que falta), pero deja el orden confuso.

## Esfuerzo, costo y calendario

- **Construir y probar**: unos 2 a 3 días de trabajo (estimación). Incluye una página nueva, el control de Contabilidad, sus pruebas de navegador y de base, un ensayo con la versión publicada en copia local y la suite completa. Caja, cocina y reloj no cambian.
- **Costo**: US$0 al mes. Sin migración, salvo la opción (b).
- **Usted publica.** Después, un encargado registra las notas; cuánto tarda depende de cuántas notas haya.
- **Fecha meta**: terminar de registrar antes del lunes 7 de diciembre. Desde el 8, las ventas en efectivo del 24 ya no guardan el efectivo recibido ni el vuelto; el total sí.
- **Un solo uso.** Limitada a los días del corte; la versión siguiente la retira. Una herramienta general para cortes futuros sería otra decisión.

## Descartado

- **Cambiar la fecha de una tableta.** Ensayado: la venta queda en el día falso, la Caja deja de mostrar las ventas de hoy, nada queda anotado y toda venta real de ese rato también queda con fecha falsa.
- **Pegar ventas en el SQL Editor.** La función de ventas exige la cuenta del café. Escribir directo en las tablas se salta las reglas del sistema y cambia datos de producción por fuera.
- **Un asiento manual por día (opción C de la guía).** Pone ingresos e IVA en el día correcto, pero solo en los libros: Ventas, el inventario y el informe de IVA de ventas no lo ven.

## Lo que deben decidir

1. **Dueño y contador**: construir esta página. Si se construye, las notas no se digitan en Caja.
2. **Contador**: (a) o (b) para el costo de ventas.
3. **Contador**: hasta cuándo puede quedar abierto noviembre. Eso fija el calendario.
4. **Dueño**: quién registra (un encargado) y en qué aparato.
