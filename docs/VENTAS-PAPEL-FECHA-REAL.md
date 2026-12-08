# Ventas en papel con su fecha real

Para el dueño y el contador. Propuesta del lunes 30 de noviembre de 2026; **construida el 8 de diciembre** (versión 0 del
plan del corte).

**Estado: construida y probada en desarrollo; no aplicada ni publicada.** El dueño autorizó construirla el 8 de diciembre
(desarrollo, pruebas y documentación). Aplicarla, publicarla y usarla son pasos suyos: `docs/ACTIVACION-VENTAS-PAPEL.md`.
Usarla en producción requiere el visto bueno del contador, que se registra al encender el interruptor.

## Por qué hace falta

Ninguna pantalla registraba una venta con fecha pasada: Caja usa siempre la hora del momento. Si las notas del corte se
digitan en Caja, quedan con la fecha del día en que se digitan, y esa fecha ya no se puede cambiar. El dueño pidió
respetar las fechas reales.

## Lo que el servidor ya hacía (y se aprovecha)

- Acepta una venta con hora pasada y la cuenta en su día: Ventas, IVA de ventas, dinero e ingresos van a ese día, y la
  marca como «llegó tarde» (y «llegó después del cierre» si la caja de ese día ya se cerró).
- Calcula el IVA de cada línea con la tarifa del producto; guarda el precio de cada línea tal como llega.
- Descuenta el inventario con la receta y el costo vigentes a la hora de la venta.
- Solo el dueño con el código del teléfono, o el contador, puede asentar; al asentar se agrega solo lo que falta, nunca
  dos veces.

## Lo que se construyó (migración 0041 y páginas)

1. **Un interruptor, apagado.** Lo encienden solo el dueño con el código del teléfono o el contador, en Contabilidad ›
   Ingresos, con el nombre del contador que aprobó, la fecha de su aprobación, dónde consta y los días permitidos (hasta
   28 seguidos, todos antes de hoy). Apagado, la página no registra nada y dice quién la enciende. Cada cambio queda en la
   bitácora. *Cambio frente a la propuesta:* la propuesta limitaba los días en el código; ahora los fija quien aprueba.
2. **Una página aparte, «Ventas en papel»** (`papel.html`), con el ingreso del café y el **PIN de un encargado** (los
   intentos fallidos cuentan y el bloqueo de 5 intentos se respeta; la página olvida el PIN a los 10 minutos sin uso). Se
   llega desde Ventas. Abrirla queda en la bitácora.
3. **Una nota a la vez:** número (P24-001), hora, quién cobró según la nota (queda «sin verificar»), quién la digita, forma
   de pago (efectivo en colones, tarjeta o SINPE), productos del menú con el precio de la nota.
4. **Nunca dos veces.** *Cambio frente a la propuesta:* la llave es el número normalizado (mayúsculas, sin espacios,
   consecutivo de tres cifras: «p24 - 1» es P24-001), no el día y el número. Así la misma nota no entra dos veces aunque se
   escriba con otro día o en otro aparato. El servidor responde «ya estaba» con el recibo que la tiene y dice si los datos
   coinciden. El número debe llevar el día de la nota (P24 solo vale para el 24).
5. **Se niega** hoy, días futuros y días fuera de los permitidos; un día cuya **caja sigue abierta** (*nuevo:* su cierre
   contaría el efectivo de las notas como esperado; primero se cierra con la forma 1); una nota que **ya se digitó en Caja**
   con su número en «Nombre o mesa» (*nuevo:* la opción A del 29 de noviembre, mientras esa venta de Caja esté en pie);
   una venta del sistema de ese día con el **mismo total y forma de pago a menos de una hora** pide confirmar (*nuevo*).
   Cada nota negada con el PIN correcto queda en la bitácora con su motivo.
6. **La venta entra por `pos_record_sale`**, la función de la Caja, con su día y hora reales, sin cocina, sin número de
   retiro, aparato «Papel», la marca nueva «paper_sale» y la nota interna «Venta en papel · P24-001 · registró … · aprobó …».
7. **Inventario con la fecha de la venta** (*resuelve la opción (b) de la propuesta, solo para las ventas en papel*): sus
   movimientos llevan la fecha y hora de la venta, así que el costo de ventas cae en el mismo día que la venta. Lo que un
   **conteo físico guardado después** de esa hora ya encontró gastado no se descuenta otra vez (*nuevo*): queda anotado con
   su costo para el contador. Las ventas que subieron las cajas no cambian (su costo sigue en el día en que llegaron).
8. **Anular** (*nuevo*): la «Anular» de Caja no sirve en un día pasado sin caja ni en uno con la caja cerrada (comprobado:
   el servidor responde «closed_day»), así que la 0041 trae una propia para notas en papel: PIN del encargado y motivo; la
   venta queda anulada y su día deja de contarla; lo que devuelve al inventario lleva la hora de la venta. El número queda
   usado (la nota corregida va con una letra: P24-001B).
9. **Comparación a la vista:** cada día permitido con lo del sistema aparte de lo del papel, la caja y si está asentado;
   las ventas del día para marcarlas contra el papel; la hoja del día (efectivo, tarjeta, SINPE) contra las notas.
10. **Contabilidad › Ingresos › «Asentar desde … hasta …»** (dueño con código o contador), sobre `acct_post_days`: cada día
    recibe solo lo que le falta; avisa antes si un mes del rango está cerrado y explica cuándo se detiene.
11. **Reloj de marcas › Horas y equipo › «Otra semana»** (*nuevo*): un encargado abre cualquier semana anterior; desde el 7
    de diciembre los días 24–29 de noviembre no salían en ninguna vista.
12. **`supabase/tools/ventas-papel.sql`**: informe de solo lectura para el dueño y el contador.

## Implicaciones contables (comprobadas el 8 de diciembre)

Están en `docs/ACTIVACION-VENTAS-PAPEL.md` §2. En resumen: la venta va a su día; el cierre de caja de ese día no cambia;
lo que falta en los libros se asienta con «Asentar desde … hasta …» como «Ajuste tardío del (día)»; con noviembre cerrado
ese asiento lleva la fecha del día en que se asienta (diciembre), por eso noviembre se mantiene abierto hasta asentar o se
reabre; el costo de las ventas en papel queda en su día; un conteo posterior no las descuenta dos veces; una nota ya
digitada en Caja no entra otra vez; el efectivo recibido y el vuelto no se guardan (no hacen falta); los recibos se numeran
al registrar.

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
- **Una nota que repite una venta subida por una caja con otro total u otra hora:** solo el cotejo contra el papel.
- **El número de la migración:** la 0041 va después de la 0040. Si producción no tiene aplicadas la 0039 y la 0040
  (Proveedores, E-43), hay que aplicarlas antes (decisión del dueño).

## Descartado

- **Cambiar la fecha de una tableta.** Ensayado: la venta queda en el día falso, la Caja deja de mostrar las ventas de hoy,
  nada queda anotado y toda venta real de ese rato también queda con fecha falsa.
- **Pegar ventas en el SQL Editor.** La función de ventas exige la cuenta del café; escribir directo en las tablas se salta
  las reglas del sistema y cambia datos de producción por fuera.
- **Un asiento manual por día (opción C de la guía).** Solo libros: Ventas, el inventario y el informe de IVA no lo ven.
- **Fechar en el día de la venta el inventario de todas las ventas que llegan tarde** (también las de las cajas): cambiaría
  la Caja publicada y su efecto en días ya asentados; queda para una decisión aparte.
