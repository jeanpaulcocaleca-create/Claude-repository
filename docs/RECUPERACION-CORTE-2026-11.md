# Guía de recuperación tras el corte · Hanging Garden Café

Domingo 29 de noviembre de 2026. El servicio volvió a las 15:26. El corte empezó entre el martes 24 a las 14:41 y hoy a las 11:40: duró entre unas horas y cinco días.

Actualizada el lunes 30 de noviembre: a pedido del dueño, las notas en papel se registrarán con su fecha real (4.2) y no se digitan en Caja.

Día del corte: el día cuya caja quedó abierta. Los textos entre «» se vieron en pantalla en ensayos con una base de prueba, en computadora, no en iPad. Nada se borra: se corrige.

## Estado al jueves 10 de diciembre (léalo primero)

Esta guía se escribió el 29 y el 30 de noviembre. Se actualizó el martes 8, el miércoles 9 y el jueves 10 de diciembre.
Lo que cambió:

**Urgente, con fecha: estos días se borran las copias de respaldo de antes del corte y se pierde el detalle del
efectivo de las ventas que siguen en una caja**

*Las copias de respaldo.* GitHub guarda cada copia del «Respaldo nocturno» 14 días, y la corrida de cada noche empieza
a las 02:17 de Costa Rica (`retention-days: 14` y la hora, leídas en la copia de `respaldo.yml` de este repositorio;
nadie lo miró en GitHub). Cada copia se borra 14 días después de su corrida, hacia esa hora:
- la del martes 24 de noviembre se borró el martes 8 de diciembre, y la del miércoles 25, el miércoles 9 (si aún
  aparecen, descárguelas);
- la del jueves 26 de noviembre: el jueves 10 de diciembre, hoy, hacia las 02:17 (puede que ya no esté);
- la del viernes 27: el viernes 11 de diciembre, hacia las 02:17;
- la del sábado 28: el sábado 12 de diciembre, hacia las 02:17;
- la del domingo 29: el domingo 13 de diciembre, hacia las 02:17.

*El efectivo recibido y el vuelto de las ventas que siguen en una caja.* El servidor guarda ese detalle solo si la
venta sube antes de 14 días, contados desde la hora en que se marcó en la caja (leído en el código: `0010_fx_cash.sql`;
esa hora la pone el aparato). La venta sube igual y cuenta en efectivo por su total; se pierde solo lo recibido y el
vuelto (en una venta en dólares, cuántos dólares entraron). Cada una lo pierde a la misma hora en que se marcó:
- la del martes 24 de noviembre lo perdió el martes 8 de diciembre, y la del miércoles 25, el miércoles 9;
- la del jueves 26 de noviembre: el jueves 10 de diciembre, hoy (una marcada más tarde que la hora de ahora todavía
  lo tiene);
- la del viernes 27: el viernes 11 de diciembre;
- la del sábado 28: el sábado 12 de diciembre;
- la del domingo 29: el domingo 13 de diciembre.

**Hoy:** si alguna corrida del 26 al 29 de noviembre está en verde, descargue su archivo antes de esa hora: si el corte
empezó después del 24, es la última copia anterior al corte. Además, descargue el último respaldo en verde, pruebe su
llave y guarde una copia fuera de GitHub (6.1). La base de hoy sigue siendo la fuente. Y si alguna caja o tableta
todavía dice «N sin guardar todavía», ingrese en ella hoy (2.1): una venta del 27 pierde el efectivo recibido y el
vuelto el viernes 11 a la hora en que se marcó, la del 28 el sábado 12, la del 29 el domingo 13.

**Plazos que ya pasaron**
- **Lunes 30 de noviembre, mediodía:** las decisiones con el contador (sección 7). Las que falten se toman ahora, con la
  versión 0 (A-19 en `docs/DEPENDENCIES.md`).
- **Entre el martes 1 y el domingo 6 de diciembre:** vencieron los registros de Supabase de los días del corte (Pro los
  guarda 7 días). Ya no se pueden leer.
- **Domingo 6 de diciembre:** último día en que «Horas y equipo» mostraba los días del corte (24–29 nov). Desde el lunes
  7 no salen en ninguna vista. La versión 0 trae «Otra semana» para que un encargado abra cualquier semana anterior (al
  publicarla). Hasta entonces, no agregue turnos de esos días «a ciegas»: se duplican sin aviso.
- **Lunes 7 de diciembre:** la meta para registrar las notas en papel. No se cumplió (la página no estaba construida).
  **A una venta en papel no le hace falta** el efectivo recibido ni el vuelto.
- **Martes 8 y miércoles 9 de diciembre:** GitHub borró las copias de respaldo del 24 y del 25 de noviembre (deducido,
  nadie lo miró), y una venta del 24 o del 25 que seguía en una caja perdió el efectivo recibido y el vuelto (las
  siguientes, arriba, en «Urgente»).
- **Miércoles 9 de diciembre:** el informe `recuperacion-interrupcion.sql` de antes miraba 14 días hacia atrás. Desde
  ese día sus partes por día (`b_ventas`, `d_contabilidad`) ya no mostraban el 24 de noviembre; su parte `a_corte` sí
  seguía encontrando el corte. **El informe de la rama `claude/proveedores` en GitHub (PR #8) ya mira 45 días:** ve
  el 24 de noviembre hasta el viernes 8 de enero de 2027, sin que usted cambie nada. Su primera línea marcada ▶,
  `select 45 … as dias`, dice `45`; si dice `14`, es una copia vieja, como la del commit de la versión 0, `64b7a52`
  (6.2).

**El límite que queda: la declaración de IVA de noviembre.** Se cree que vence el martes 15 de diciembre. Su contador
confirma la fecha y si la declaración incluye las notas en papel de las hojas aprobadas (A-20). Si se declara antes de
registrarlas, que diga si registrarlas después con su fecha real cuadra con lo declarado.

**Aguinaldo y planilla de noviembre.** Las horas del 24 al 29 de noviembre esperan a «Otra semana» (versión 0). Si el
aguinaldo o los reportes de noviembre para la CCSS y el INS salen del sistema antes, pueden quedar cortos. La ley pide
pagar el aguinaldo en los primeros 20 días de diciembre: a más tardar el domingo 20 de diciembre (su contador lo
confirma). El contador decide: pagar a tiempo y corregir después, o registrar antes esas horas (A-23 en
`docs/DEPENDENCIES.md`). Mientras la planilla de ese periodo no esté asentada o pagada, el sistema no deja asentar el
aguinaldo (dice «pending_payrolls»: falta una planilla del año; `0026_payroll_cr.sql`). Si la versión 0 no está a tiempo
para el domingo 20 de diciembre, el contador calcula y paga el aguinaldo fuera del sistema, y se registra después.

**Reglas del personal (sección 1).** La regla 3 sigue hasta que la versión 0 termine. De la regla 7 siguen: nadie toca
«Eliminar» en un turno, nadie usa «Asentar» y nadie cierra noviembre. Las horas de planilla se aprueban como siempre,
salvo el periodo que incluye del 24 al 29 de noviembre: ese espera a que un encargado corrija esos turnos con «Otra
semana» (paso 8 de «El orden desde hoy»; sección 3). La regla 8 ya no hace falta técnicamente con la versión 0 (usa la
receta y el costo de la hora de cada venta, y compensa un conteo posterior): usted decide si la levanta. Las reglas 1,
2, 4, 5 y 6 las levanta usted cuando quiera. La regla 1 tiene un costo si la caja del día del corte sigue abierta (vea
«Si la caja del día del corte sigue abierta», abajo).

**Qué revisar primero (solo lectura: nada de esto cambia la base)**
1. `supabase/tools/recuperacion-interrupcion.sql` (6.2), tal como está en la rama `claude/proveedores` en GitHub
   (PR #8), no en el commit de la versión 0, `64b7a52` (su primera línea marcada ▶, `select 45 … as dias`, dice
   `45`), una vez, y guarde la celda. Lea en ella:
   `f_operacion_pendiente` › `cajas_de_dias_anteriores_sin_cerrar` (¿sigue abierta la caja del día del corte?);
   `d_contabilidad` › `meses` (¿dice «CERRADO» el mes 202611?), `asiento_automatico_al_cerrar_caja` (se espera "true") y
   `contabilidad_empieza_el`.
2. ¿Se cerró la caja del día del corte? Contabilidad › Ingresos, columna ESTADO: ese día dice «abierto» si sigue
   abierta. **No la cierre todavía:** antes va el punto 4 y, si sigue abierta, el bloque «Si la caja del día del corte
   sigue abierta», abajo. La página de las notas no acepta notas de un día con la caja abierta.
3. ¿Se digitaron notas en Caja con la opción A (el 29 desde las 15:26 o el 30 de noviembre)? Esta guía **no pedía**
   escribir el número de la nota en «Nombre o mesa»: pregunte a quien las digitó qué días, a qué hora y en qué aparato,
   y ubíquelas en Ventas. La página nueva niega una nota cuyo número exacto está en una venta de Caja, y pide confirmar
   si encuentra una parecida (el número escrito de otra forma, o los mismos productos, total y forma de pago digitada
   después); **no reconoce** una digitada sin número y con otro contenido. Cada una la decide el contador antes de
   encender.
4. ¿Está **cerrado noviembre** en Contabilidad › Libros › Períodos? Si está cerrado, todo lo que se asiente de noviembre
   desde ahora (también el cierre de la caja del día del corte, que se asienta solo) quedaría en diciembre, y reabrir
   después no lo mueve. Si está cerrado, el contador (o usted con el código) lo reabre **antes** de cerrar la caja del
   día del corte o cualquier caja de un día de noviembre, y antes de cualquier «Asentar» (paso 2 de «El orden desde
   hoy»). La caja de un día de diciembre, una vez abierta, se cierra cada noche como siempre: se asienta en diciembre,
   donde corresponde.
5. ¿Se guardó un **conteo de inventario** después del 24? La página nueva no descuenta dos veces lo que ese conteo ya
   encontró gastado (un ajuste con la fecha en que se registra la nota lo devuelve), pero el contador lo debe saber.
6. ¿En qué migración está producción? `release-check.sql`, la de la rama `claude/proveedores` en GitHub (PR #8): su
   línea `with expected as (select generate_series(0, 47) as v)` dice `47` (si dice `41`, es la copia vieja de
   `64b7a52`). Si faltan la 39 y la 40, la 0041 no se puede aplicar sin ellas.
7. ¿Cuál es el **primer día de los libros** (el que se eligió al encender los asientos automáticos)? Si fuera posterior
   al 24 de noviembre, los días anteriores no se asientan: van en el asiento de apertura.

**El asiento automático está encendido (según lo leído el 26 de octubre).** Así lo mostraron las lecturas del dueño de
ese día (D-058 y D-059 en `docs/DECISIONS.md`); nadie lo ha vuelto a mirar: el informe lo dice (punto 1). Encendido,
**cada cierre de caja asienta su día en ese momento** (leído en el código, `0013_ledger.sql`). Con noviembre abierto, el
asiento lleva la fecha del día de esa caja. Con noviembre cerrado, lleva la fecha del día en que se cierra (diciembre;
prueba 540, sección 8), y reabrir noviembre después no lo mueve: nada cambia un asiento ya hecho. Por eso: **noviembre
abierto (o reabierto) antes de cerrar la caja del día del corte.**

**Si la caja del día del corte sigue abierta**
- *Qué significa.* Mientras esa caja siga abierta, el sistema no deja abrir la caja de ningún día posterior: «Hoy» dice
  «La caja del (día) sigue abierta. Ciérrela primero.» y «Abrir caja» se niega (leído en el código). Entonces cada día
  desde el corte hasta hoy quedó «sin caja»: sin cierre, sin conteo de gaveta ni «Esperado» guardados, y sin asiento
  automático (sale solo al cerrar una caja). Sus ventas sí cuentan en su día (Ventas, IVA, «Efectivo por día»). Solo en
  diciembre serían diez días, del 1 al 10, y uno más cada día que pase.
- *Qué revisar (solo lectura).* Contabilidad › Ingresos, columna ESTADO: el día del corte «abierto» y cada día siguiente
  «sin caja». En el informe: `cajas_de_dias_anteriores_sin_cerrar` y, en `b_ventas`, la caja de cada día. Para cada día,
  lo que se anotó en papel: gaveta, datáfono, depósitos.
- *Qué hacer, en este orden.* (1) Noviembre abierto, confirmado o reabierto (punto 4). (2) Cada aparato que cobró, «en
  línea» y sin nada pendiente (2.1); repetidas revisadas (2.2); la forma, decidida por escrito (2.3). (3) Cerrar esa
  caja una sola vez, con la forma 1 (2.3): con el asiento automático encendido, ese día se asienta en ese momento. (4)
  Enseguida, «Abrir caja» del día, con el fondo contado (2.4). Desde ahí cada noche se cierra como siempre (2.6) y la
  regla 1 se puede levantar. (5) Los días «sin caja» ya no se pueden cerrar (ninguna pantalla abre la caja de un día
  pasado): entran a los libros con «Asentar desde … hasta …» de la versión 0 (el contador, o usted con el código); hasta
  entonces esperan, como dice la regla 7. Su efectivo nunca se contó en el sistema: el contador lo cuadra con lo anotado
  y los depósitos de cada día.
- *Quién decide.* Usted y el contador: la forma y quién cierra (sección 7, decisión 1; A-16). Usted: cuándo se levanta
  la regla 1. El contador: cómo se asientan y se cuadran los días «sin caja».

**Implicaciones contables comprobadas hoy** (detalle en `docs/ACTIVACION-VENTAS-PAPEL.md` §2): la venta en papel cuenta
en su día real y lleva la marca «llegó tarde» (llega más de 12 horas después); el cierre de caja de ese día no cambia
(el efectivo de las notas queda en los sobres); lo que falta en los libros se asienta con «Asentar desde … hasta …»,
nunca dos veces: un día sin asiento recibe «Ventas y movimientos del (día)» y uno ya asentado un «Ajuste tardío del
(día)»; con noviembre cerrado ese asiento iría con fecha de diciembre y **reabrir después no lo mueve** (reabrir antes:
dueño con código o contador; un mes bloqueado no se reabre), y lo mismo el asiento que sale solo al cerrar la caja del
día del corte; el costo de ventas de las notas queda en su día, con la receta y el costo de su hora; lo que un conteo
posterior ya había encontrado vuelve al inventario con un ajuste del día en que se registra la nota («conteos y
ajustes»), no sale dos veces; una nota digitada en Caja con su número exacto no entra otra vez, una parecida pide
confirmar y una sin número con otro contenido no se reconoce; los recibos se numeran al registrar; la «Anular» de Caja
no sirve en esos días (la página trae la suya).

**El orden desde hoy**
1. Respaldo verde y descargado; las revisiones de solo lectura de arriba.
2. **Antes de cerrar la caja del día del corte (o cualquier caja de un día de noviembre) y antes de cualquier
   «Asentar»:** el contador confirma que noviembre está abierto, o lo reabre (él, o usted con el código). Aprueba además
   la hoja de cada día, las notas apartadas y las ventas de la opción A, si las hubo (punto 3). La caja de un día de
   diciembre, una vez abierta, se cierra cada noche como siempre.
3. Si la caja del día del corte sigue abierta: se cierra una sola vez con la forma 1 y se abre la del día (bloque de
   arriba; 2.3 y 2.4).
4. El dueño aplica la 0041 (y antes la 0039 y la 0040, si faltan) y publica la versión 0
   (`docs/ACTIVACION-VENTAS-PAPEL.md`). Si la 0041 va sola, la 0042 y la 0043 (la guardia del chat) van juntas en una
   ventana posterior; si la versión 0 puede esperar a la versión 2, las tres van juntas (E-64).
5. El contador (o el dueño con el código) enciende «Ventas en papel» con su nombre, la fecha y los días 24–29 de
   noviembre.
6. Antes de la primera nota: cada caja y cada tableta que vendió durante el corte dice «en línea» y, al tocarlo, «Todo
   lo que se tomó en este dispositivo está guardado en el sistema.» (2.1). Después, un encargado registra las notas, un
   día a la vez, cotejando contra lo que subieron las cajas.
7. Después de la última subida de cualquier caja: `supabase/tools/ventas-papel.sql` otra vez, la v4 de la rama
   `claude/proveedores` en GitHub (PR #8; su línea 2 termina en «· v4»: `docs/ACTIVACION-VENTAS-PAPEL.md`, sección 6).
   Un encargado revisa con el contador su parte «ventas de caja subidas después de registrar notas del mismo día»
   (`caja_subida_despues`). El contador revisa el resto, asienta con «Asentar desde 24/11 hasta 29/11» (y los días «sin
   caja», si los hay) y apaga el interruptor; después cierra noviembre.
8. Un encargado corrige las horas del corte con «Otra semana» (sección 3).

Desde aquí, donde la guía dice que la página «Ventas en papel» «no existe»: ya está construida y probada, falta aplicarla
y publicarla.

## 0. En una página

Hoy
1. Dueño: respaldo en verde, descargado y con su llave probada (6.1); otro esta noche.
2. Todas las cajas «en línea» (2.1); anote cuáles faltan.
3. La caja del día del corte no se cierra hoy; hoy queda «sin caja». Esta noche: efectivo de las notas en papel, a un sobre por día; gaveta contada sin los sobres; cierre del datáfono anotado.
4. Reloj: un encargado corrige las horas hoy (sección 3), o nadie marca y se corrige mañana.
5. Notas en papel: ordenar y numerar (4.1), no digitar.
6. Dueño: decisiones de la sección 7 al contador; respuesta, lunes al mediodía.

Lunes 30, último día de noviembre, en orden: repetidas (2.2), cierre de la caja vieja (2.3), apertura (2.4), «Órdenes abiertas» (2.5), cierre de la noche (2.6), respaldo. Las notas en papel no se digitan en Caja (4.2).

Plazos
- Noviembre sigue abierto en Contabilidad hasta que el contador asiente las notas en papel con su fecha real (4.2).
- Antes del lunes 7 de diciembre: registrar las notas en papel. Desde el 8, una venta en efectivo del 24 ya no guarda el efectivo recibido ni el vuelto. *Pasó: vea «Estado al jueves 10 de diciembre».*
- Domingo 6 de diciembre: último día en que la pantalla de horas muestra los días del corte. *Pasó: la versión 0 trae «Otra semana».*

## 1. Reglas para todo el personal

Hasta que el dueño avise, nadie:
1. Toca «Cerrar caja» ni «Abrir caja»: aceptan el PIN de cualquiera, en cualquier aparato. Si «Hoy en el mostrador» se abre sola: «Cerrar» (gris, abajo).
2. Cobra ni cancela en «Órdenes abiertas».
3. Digita ventas del papel ni marca otra vez una venta que una tableta ya tiene.
4. Toca «Guardar» si la tableta pregunta «¿Qué dispositivo es este?»: es otro navegador o dirección. Cierre la pestaña y abra Caja como siempre.
5. Borra datos del navegador, usa ventana privada ni cambia la fecha de una tableta que fue caja.
6. Toca su nombre en el reloj, menos aún si su tarjeta dice «En turno desde» con un día viejo; anota sus horas en papel. Si Caja exige «Marcar entrada y empezar» para cobrar, lo toca y avisa al encargado.
7. Toca «Eliminar» en un turno ni «Asentar»; nadie cierra noviembre ni aprueba horas de planilla.
8. Cambia precios o recetas ni guarda un conteo de inventario antes de registrar las ventas en papel (deducido).

Cocina: ingrese; nada que limpiar. Si el corte empezó hoy, las comandas de esta mañana se quitan con «Listo».

## 2. Cajas

### 2.1 Cada aparato subió sus ventas

Abra cada aparato que cobró con el ícono y el navegador de siempre e ingrese, aunque parezca vacío; los iPad y iPhone, hoy o mañana (deducido: Safari puede borrar lo guardado). Debe decir «en línea» y, al tocarlo, «Todo lo que se tomó en este dispositivo está guardado en el sistema.». Si sigue en «N sin guardar todavía», toque el aviso, que reintenta; no marque la venta otra vez. En otro navegador o dirección dice «en línea» aunque las ventas sigan en el de siempre.

Luego toque «Hoy», lea y toque «Cerrar»:
- «La caja del (día) sigue abierta. Ciérrela primero.»: lo previsto.
- «La caja no se ha abierto hoy.»: no quedó caja vieja abierta, o alguien ya la cerró. Avise al dueño.
- «Abierta a las HH:MM por (nombre) · fondo ₡…»: la caja de HOY está abierta. Avise al dueño: tras la medianoche será una caja vieja, de un solo cierre y sin «Esperado»; él decide si la cierra esta noche (2.6; deducido).

### 2.2 Ventas repetidas, antes de cerrar esa caja

En el corte, un pedido enviado desde un iPad no llegaba a la caja principal; si se marcó otra vez, subieron los dos.
1. Dueño: en Ventas, «Últimos 30 días», busque en el día del corte la misma venta dos veces: mismos productos y total, minutos de diferencia; cada fila trae el nombre del aparato. La pantalla lista 200 ventas; «Descargar CSV» las trae todas, pero ahí una venta desde las 18:00 sale con fecha del día siguiente. El informe de 6.2 lista candidatas.
2. Copia sin pagar: 2.5. Copia pagada: en Caja, «Pedidos», «Buscar ventas anteriores · reimprimir · devolver», el número de recibo (o ese día, con el PIN de un encargado) y «Anular».
3. Con esa caja ya cerrada solo queda «Devolver hoy»: una venta negativa con fecha de hoy.

### 2.3 Cerrar la caja del día del corte: una sola vez

Ninguna pantalla corrige ese cierre. Antes, las cinco:
1. Decisión escrita del dueño y el contador sobre la forma.
2. Cada aparato que cobró ese día pasó 2.1: la caja solo detiene el cierre por sus propias ventas.
3. Repetidas corregidas (2.2).
4. Después, el dueño leyó lo que el sistema espera. Efectivo: Contabilidad, «Banco y efectivo», «Efectivo por día», columna ESPERADO. Tarjeta: Contabilidad, Ingresos, fila «abierto», «Tarjeta ₡…». Sumar a mano no sirve: no ve las entradas y salidas de dinero.
5. *Agregado el jueves 10 de diciembre:* noviembre abierto, confirmado en Contabilidad › Libros › Períodos, o reabierto por el contador. Con el asiento automático encendido, este cierre asienta ese día en el momento; con noviembre cerrado, quedaría en diciembre sin vuelta atrás («Estado al jueves 10 de diciembre»).

Si falta un aparato, no cierre: así sus ventas aún entran en el cierre y en los libros. Costo: mientras tanto ningún día abre caja; cada uno queda «sin caja» y entra a los libros solo con «Asentar» (vea «Si la caja del día del corte sigue abierta», al principio).

La gaveta mezcla fondo, ventas del sistema y ventas en papel. Tres formas, a decidir enteras:
1. Cierre con lo que el sistema espera; fondo, la gaveta sin el efectivo de las notas; notas registradas después (con su fecha real, 4.2). Sin diferencias. Es la forma que se recomienda.
2. Igual cierre; fondo, toda la gaveta; las notas las registra el contador. Sin diferencias; libros con menos efectivo que la gaveta.
3. Cierre con todo lo contado; fondo, toda la gaveta. «sobra» ese día; si las notas se digitan, «falta» igual el día de digitar; si no, queda sin explicar.

Nunca: forma 2 y digitar las notas («falta» falsa), ni forma 3 con el 50000 que trae la pantalla como fondo (sobrante dos veces). Mañana la gaveta tendrá además el efectivo de las ventas de hoy: en la forma 3 entraría dos veces a los libros (deducido).

Pasos: el dueño o la única persona que él nombre, en la caja principal.
1. Anote antes tres cifras: efectivo y datáfono de este cierre, fondo de apertura.
2. «Hoy», «Cerrar caja». «Total del datáfono de hoy (₡)»: el datáfono del día del corte, no el de hoy; si las notas se registrarán después, menos sus tarjetas de ese día (debe dar «Tarjeta»). «Efectivo en la caja, con el fondo incluido (₡)»: el monto decidido. «Notas (opcional)»: qué es ese monto. Dólares: no ensayado.
3. La diferencia guardada solo se ve en Contabilidad, Ingresos, columna DIFERENCIA; con el asiento automático encendido (según los documentos), entra a los libros al cerrar: con la fecha de ese día si noviembre está abierto, con la de hoy si está cerrado.

### 2.4 Abrir la caja del día

Enseguida, antes de medianoche: «Abrir caja». En «Fondo de caja recibido (₡)» borre el 50000 y escriba el fondo decidido, contado antes de las ventas de hoy: el sistema le suma el efectivo de las ya marcadas.

### 2.5 «Órdenes abiertas»

Con todos los aparatos «en línea», la caja del día abierta, el dueño presente y las notas a mano:
- Se cobró en el corte y consta solo en papel: toque la cuenta y la forma de pago real. El dinero queda con fecha de hoy; su nota no se digita, pero en el cierre de esa noche cuenta como digitada.
- No se cobró y el cliente se fue: «Cancelar pedido».
- Llegó de una tableta en el corte (trae el nombre del aparato) y su dinero ya está en otra venta o se digitará del papel: «Cancelar pedido»; cobrarla lo registraría dos veces.
- Si duda, déjela y pregunte al dueño.

### 2.6 El cierre de cada noche

1. Si «Hoy» dice «Abierta a las HH:MM…»: «Cerrar caja»; si nombra un día anterior, no cierre (2.3). Antes recargue la página: los campos traen lo del cierre anterior.
2. Si ese día se digitaron notas: datáfono = cierre de hoy + tarjetas de esas notas; efectivo = gaveta + efectivo de esas notas. Si ese efectivo ya se depositó, registre antes la salida en «Entrada o salida de dinero de la caja».
3. Nada se digita ni se devuelve después de «Cerrar caja». Si pasa, ese mismo día: «Cerrar de nuevo (venta tardía)» y los montos otra vez. Al día siguiente ninguna pantalla mete esa venta en los libros, aunque Contabilidad diga «asentado».

## 3. Reloj de marcas

Lo corrige un encargado o el dueño, con la hoja de papel, en la tableta del café: un aparato con hora de otro país guarda las horas corridas, sin aviso.

Corregir con «Editar» es la corrección que la aplicación ya tiene: la hace un encargado o el dueño, y en la bitácora quedan la hora de antes y la nueva, quién la aprobó y el motivo; el periodo de pago marca esos turnos «cambiados a mano». La versión 6 del plan, cuando se construya, corregirá con registros nuevos.

1. Anote cada tarjeta de «Entrada · salida»:
   - Con un día («En turno desde mar 24 nov 06:00») y una línea roja: turno que el corte dejó abierto. Paso 3.
   - Solo con hora («En turno desde 06:00»): en turno hoy. Si la hora es real, no toque nada de esa persona; si marcó después de las 15:26, paso 6.
   - «Fuera» y está trabajando: paso 5.
2. «Horas y equipo»: su nombre, su PIN, «Ver horas». Desde el lunes 30 toque primero «Semana pasada»: «Esta semana» sale con todos «sin turnos».
3. Turno viejo: en la fila que termina en «never clocked out», «Editar». Cambie solo «Salida (déjelo vacío si sigue trabajando)»: ese mismo día, a la hora real. Motivo, «Aprobado por», PIN, «Guardar».
   - No cambie «Entrada»: el día del corte desaparecería de la pantalla. No toque «Eliminar», junto a «Guardar».
   - Lea las horas de la fila: un día de salida equivocado se ve como «31 h 00 m».
   - «Aprobado por» vuelve al primer nombre en cada ventana: elija el suyo cada vez. Con otro nombre, su PIN cuenta como error de esa persona y al quinto la bloquea; otro encargado lo quita en «Equipo», «Editar».
4. Turnos del papel: «+ Agregar turno» en el bloque de la persona; cambie fecha y hora en «Entrada» y «Salida». La fila nueva solo se ve si su fecha cae en la vista en pantalla: si no la ve, no la escriba otra vez; búsquela en «Semana pasada» o «Este mes». Se aceptan sin aviso turnos repetidos, cruzados y cualquier fecha.
5. Quien trabaja ahora con tarjeta «Fuera», solo después del paso 3: «+ Agregar turno», «Entrada» hoy a la hora real, «Salida» vacía. Nunca a quien ya tiene «En turno desde (hora)» de hoy: quedarían dos turnos abiertos.
6. Quien ya marcó hoy con hora equivocada, en el reloj o con «Marcar entrada y empezar»: «Editar», solo «Entrada». Antes toque otra vez el botón de la vista y confirme que la persona no está marcando su salida: al guardar se borraría.
7. Compare filas, total y «N turnos» de cada persona con el papel. Toque «Bloquear» y avise al personal que ya puede marcar.

Si algo sale mal
- Turno de muchísimas horas (unas 24 por día de corte): marcó antes del arreglo. «Editar» y «Salida» al día y la hora reales.
- Tarjeta sin línea roja y con horas imposibles («26 h 12 m hoy»): dos turnos abiertos. Cierre el viejo con «Editar» antes de que la persona marque otra vez.
- El mismo turno dos veces: con «Editar», conviértalo en otro turno del papel que falte. Si no falta ninguno, anótelo y decide el dueño. «Eliminar» borra la fila: no lo use.

Periodo de pago, si se usa: un turno larguísimo ya cerrado por una marca no impide aprobar las horas. El dueño no aprueba el periodo del corte antes del paso 7.

## 4. Ventas anotadas en papel

Cambiar la fecha de una tableta no sirve: las ventas reales de ese rato quedarían con fecha falsa.

### 4.1 Hoy, en papel (consejo no ensayado)

Numere cada nota por día (P24-001…) y aparte las de descuento, cortesía o dólares. Por día, una hoja con el total por forma de pago, el cierre del datáfono y el efectivo de las notas: cuánto, quién lo contó, dónde está.

### 4.2 Opciones: deciden el dueño y el contador

Ninguna pantalla registra una venta con fecha pasada.
- A. Digitarlas en Caja. Cuentan el día en que se digitan, sin cambio posterior. Digitadas todas en noviembre y antes del cierre de caja de ese día, los totales del mes en el sistema (ventas, IVA, costo, formas de pago) salen iguales a los de las fechas reales (ensayado); los días no. Descuenta inventario; lleva el precio y el IVA de hoy (leído en el código). Si esa fecha vale, lo dice el contador.
- B. Registrarlas con su fecha real en una página nueva, «Ventas en papel», con la aprobación del contador: `docs/VENTAS-PAPEL-FECHA-REAL.md`. Hay que construirla y publicarla; no existe ni está autorizada.
- C. El contador asienta a mano un resumen por día. Solo libros: no lo ven Ventas, el inventario ni el informe de IVA por el lado de ventas; si después se digitan las notas, se cuenta doble.

Propuesta, a pedido del dueño (30 de noviembre): B, si el contador la aprueba. Mientras se construye: nadie digita notas en Caja (quedarían con la fecha del día en que se digitan, sin vuelta atrás); noviembre sigue abierto; no se cuenta inventario; las notas se cotejan (4.3). La caja del día del corte se puede cerrar con la forma 1 de 2.3. Si el contador prefiere A, vale lo ensayado: todas digitadas en noviembre y antes del cierre de caja de ese día, un día por tanda, sin clientes, avisando a cocina; hoy lunes 30 es el último día. Digitada dos veces: «Pedidos», «Anular».

### 4.3 Antes de digitar: nada dos veces

Con todos los aparatos «en línea» y su cola vacía (al tocar la marca: «Todo lo que se tomó en este dispositivo está guardado en el sistema.»; una venta que un aparato sube después de digitar su nota cuenta dos veces), en Ventas, «Últimos 30 días» (o el CSV de 2.2), compare cada fila de los días del corte con las notas. Las que dicen «Llegó tarde (guardada en un aparato) · cuenta en su propio día» las subieron las cajas; el informe de 6.2 las lista con su recibo. Selle "YA EN SISTEMA" la nota que ya está: no se digita. Por día: tarjetas en notas + tarjetas en el sistema = cierre del datáfono; igual SINPE contra el banco. Ningún informe detecta una nota digitada que repite una venta subida por una caja: solo este cotejo.

## 5. Contabilidad

Orden: noviembre abierto (confirmado o reabierto), aparatos subidos, caja del día del corte cerrada y, al final, «Asentar» con el contador. Con el registro con fecha real (4.2), el contador asienta los días del corte al final, con «Asentar desde … hasta …» (control nuevo de esa misma versión). Con noviembre cerrado, la caja cierra igual y los libros no rechazan ese día: con el asiento automático encendido, el cierre lo asienta en el momento con la fecha de hoy (diciembre), y reabrir noviembre después no lo mueve (leído en el código, `0013_ledger.sql`; prueba 540, sección 8). *Corregido el 10 de diciembre: esta línea decía que los libros rechazaban ese día y que quedaba «por asentar».*

1. Dueño: Contabilidad, Ingresos, columna ESTADO. El día del corte dice «abierto»; los días con ventas y sin caja, «sin caja», y esperan a «Asentar», que agrega solo lo que falta.
2. Un aparato que ingresa después de cerrada la caja del día del corte: su fila en Ventas dice «Llegó después del cierre de caja de ese día · revisar con el encargado». El cierre no cambia, a los libros de ese día les falta esa venta e Ingresos sigue en «asentado». Anótela; no la arregle en Caja. Ninguna pantalla hace ese ajuste: es un paso técnico que el dueño autoriza y el contador acepta.
3. Para el contador: «asentado» no basta; use el informe de 6.2. Si esa caja se cerró con un conteo real, el efectivo de la venta tardía ya está en la «sobra»: el ajuste lo contaría dos veces. Leído en el código: «Asentar» no reconoce un asiento manual por esa venta, y una venta con descuento guardada en una tableta puede llegar sin su aprobación.

## 6. Comprobaciones del dueño, de solo lectura

### 6.1 Respaldo

Sin segunda revisión; pantallas de GitHub y Supabase no vistas.
1. GitHub, canopy-respaldos, Actions, «Respaldo nocturno», Run workflow. Solo escribe una línea en la bitácora de respaldos.
2. En verde: Artifacts, respaldo-cifrado. Guárdelo en su computadora y pruebe que su llave lo abre (docs/RESPALDOS.md): GitHub lo borra a los 14 días. La llave nunca va en un chat ni en un correo.
3. Repítalo al terminar la recuperación.
4. En rojo, no lo repita: envíe la línea «ERROR en el paso…».

No borre ni repita las corridas rojas: fechan el corte. En Supabase no restaure nada: según su documentación, eso reemplaza la base por la de un día anterior; se perderían las ventas subidas desde las 15:26.

Corra también consistency-check.sql (supabase/tools), ahora y al terminar: puede marcar, sin ser daño, la caja vieja, los turnos sin salida y 1 por cada «Devolver».

### 6.2 Informe nuevo: recuperacion-interrupcion.sql

Está en el repositorio: `supabase/tools/recuperacion-interrupcion.sql`, en la rama `claude/proveedores` en GitHub (PR #8). El commit de la versión 0, `64b7a52`, trae una copia vieja que mira 14 días: no la use. Solo lee y no detiene a las cajas (comprobado en bases locales). Sin probar, porque solo existe en producción: el SQL Editor, las tablas reales de cuentas de acceso y de fotos, y la versión, el tamaño y el formato de fechas de esa base.
1. Abra el archivo, seleccione todo (de "-- ====" a "sec;") y copie.
2. Supabase (producción), SQL Editor, New query, con la ventana vacía, nada seleccionado y el rol postgres. Pegue y Run.
3. Verá una celda, «recuperacion». Clic derecho, Copy cell; péguela en un archivo.
4. Arriba debe decir "solo_lectura": "on". Si dice "off", igual solo leyó: avise. Si sale un error, nada cambió: copie el mensaje. También dice "v3", pero la copia vieja dice lo mismo: lo que las distingue es "dias", que debe empezar antes del 2026-11-24 (con la copia buena, 45 días antes de hoy). Si empieza después del 24, es la copia vieja de 14 días: tome la de la rama `claude/proveedores` en GitHub (PR #8) y córrala otra vez.
5. No cambie nada, salvo las líneas ▶ si se lo piden. Antes de pegar, mire la primera línea marcada ▶,
   `select 45 … as dias`: dice `45`, y el informe mira 45 días hacia atrás y ve el 24 de noviembre hasta el viernes 8
   de enero de 2027; después, pregunte. Si esa línea dice `14`, es una copia anterior del informe (como la de
   `64b7a52`): tome la de la rama `claude/proveedores` en GitHub (PR #8).
   Busca solo el corte (el silencio con ventas guardadas en los aparatos); si toma otro silencio, fíjelo a mano en las
   dos líneas ▶ de «corte».
6. Trae montos y nombres del equipo: solo para el contador y el asistente.

Córralo ahora; con todas las cajas «en línea», antes de 2.2; y tras cerrar la caja del día del corte. Lista ventas iguales casi seguidas (candidatas, no prueba), las que ya subieron de los aparatos y días asentados a los que ahora les falta algo. No encuentra solo un corte de menos de 18 horas, ni ve las ventas en papel o lo que guarda un aparato que no ha ingresado.

## 7. Decisiones del dueño y del contador

Dueño y contador, antes del lunes al mediodía:
1. Cómo y quién cierra la caja del día del corte, y si se cierra aunque falte un aparato (2.3).
2. Ventas en papel: el dueño pidió B, con su fecha real; el contador la aprueba o elige A o C; el costo de ventas, opción (a) o (b) de `docs/VENTAS-PAPEL-FECHA-REAL.md`; hasta cuándo queda abierto noviembre; si Hacienda pide algo por esos días (el sistema no lo dice).
3. Contador: noviembre sigue abierto.

Dueño, hoy:
4. Qué aparatos cobraron el día del corte y con qué navegador; si alguien cerró o abrió una caja desde las 15:26; si la caja de hoy, de estar abierta, se cierra esta noche (2.1).
5. Por día: datáfono, conteo de gaveta, SINPE y efectivo que salió; notas con descuento, cortesía o dólares.

Dueño, después:
6. Antes del domingo 6 de diciembre: quién corrige las horas; si un encargado aprueba las suyas (el sistema lo acepta); qué hacer con un turno duplicado que no se pueda convertir.
7. Antes de cerrar noviembre, con el contador: el paso técnico para una venta que llegó tras el cierre.
8. Esta semana: copia de los respaldos fuera de GitHub (las copias del 24 al 29 de noviembre se borran del martes 8 al domingo 13 de diciembre, hacia las 02:17, una por día; deducido: vea «Urgente, con fecha», al principio); plan de Supabase, Pro o gratuito (al volver se pierden sus copias diarias, según su documentación).

*Al miércoles 9 de diciembre:* los plazos de 1 a 7 pasaron; lo que falta va con la versión 0 (A-19) y la declaración de IVA de noviembre (A-20). *Al jueves 10 de diciembre:* las copias del 24 y del 25 de noviembre ya se borraron, y la del 26 se borra hoy hacia las 02:17 (deducido). Si alguna corrida del 27 al 29 de noviembre está en verde, descargue hoy su archivo: si el corte empezó después del 24, es la última anterior al corte, y GitHub la borra el viernes 11, el sábado 12 o el domingo 13 de diciembre, hacia las 02:17 («Urgente, con fecha», al principio). Guarde además el último respaldo en verde fuera de GitHub. Volver al plan gratuito sigue la regla de `docs/VOLVER-AL-PLAN-GRATUITO.md`.
