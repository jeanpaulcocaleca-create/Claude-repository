# Menos consultas en cajas y cocina · versión 5 (D-078 y D-080) · cómo activarla

Para el dueño. Miércoles 9 de diciembre de 2026.

**Estado: construida y probada en copias locales. No está publicada y la migración 0045 no está aplicada.** Aplicarla y
publicar son permisos suyos (`docs/MIGRACIONES.md`, `docs/PUBLICAR.md`). Todo lo medido aquí se midió con un navegador
de computadora (Chromium) contra un sustituto local de Supabase, con 300 ms de demora agregados a cada consulta donde se
dice; **no se ha probado en las cajas del café, en un iPad, en Safari ni contra el Supabase real**, y nada de lo que dice
sobre «Logs Ingest» está medido (sección 3).

## 1. Qué cambia, en una página

Hoy cada caja pide la lista completa de pedidos cada 5 segundos y la pantalla de cocina sus comandas cada 4, aunque nada
haya cambiado. Son unas 37 500 consultas automáticas al día (plan del corte de noviembre).

| Hoy | Con la versión 5 |
|---|---|
| Cada mirada baja la lista entera (en la prueba, unos 1 400 bytes por mirada en una caja; más con más pedidos abiertos) | Cada mirada es **una sola consulta** que manda el «sello» de la respuesta anterior. Si nada cambió, el sistema contesta **«igual»** (unos 80 bytes; unos 100 con el café cerrado, porque dice también cuánto falta para abrir); si algo cambió, contesta en esa misma respuesta la lista completa y un sello nuevo |
| Caja cada 5 s, cocina cada 4 s, siempre | **Lo mismo con la pantalla a la vista durante el horario del café**: la misma demora que hoy (sección 2) |
| Igual con la pestaña escondida o de noche | Más lento solo en dos casos: **pestaña escondida** (otra pestaña al frente, pantalla bloqueada): cada 30 s; **con el café cerrado** y 10 minutos sin nada nuevo ni nadie tocando la pantalla: cada 60 s, y nunca más allá de la hora en que abre. «Cerrado» lo dice el sistema con su propio reloj (hora de Costa Rica): fuera del horario publicado del café (6:00 a 19:00) **y** fuera de la ventana de pedidos de habitación que usted pone en el Gestor (la de fábrica es 7:00 a 16:00), cada uno con media hora antes y después. Con esos horarios: antes de las 5:30 y después de las 19:30 |
| — | Vuelve a su ritmo **enseguida**: al tocar la pantalla o una tecla, al volver a mostrar la pestaña, con cualquier venta, cobro o «Listo» hecho en ese aparato, o en cuanto una mirada trae algo nuevo |
| — | Un ajuste nuevo en Inicio → Ajustes, **«Cajas y cocina con el café quieto», apagado**. Encendido: después de 10 minutos sin nada nuevo, cajas y cocina miran cada 15 s (el primer pedido después de un rato quieto puede tardar hasta 15 s). Se decide después de leer «Logs Ingest» (E-50) |
| — | Otro ajuste en Inicio → Ajustes, **«Cajas y cocina: lectura de una llamada (versión 5)», encendido**: es el apagado de la versión 5. Apagado, cajas y cocina vuelven solas a la lectura y al ritmo de hoy desde su mirada siguiente, sin revertir nada ni volver a publicar, y la versión 6 sigue como está (sección 7; D-080) |

Una renovación del ingreso que el sistema hace solo (más o menos una vez por hora) **no** cuenta como «alguien tocó la
caja»: no deshace el ritmo lento.

Lo que **no** cambia: lo que muestran la Caja y la Cocina, el sonido de pedido nuevo y de pedido listo, los colores, los
botones, el cobro, las ventas guardadas en el aparato durante un corte (versión 1, «La Caja sigue vendiendo»: sus
pruebas 430, 431 y 432 pasan sin cambios), el Reloj, las TV (versión 4), los precios, las reglas de impuestos.

**No es el prototipo descartado.** Aquel preguntaba primero «¿cambió algo?» y después, en otra consulta, bajaba la lista:
una cuenta nueva tardó 7,8 s en aparecer (hoy 2,5) y una comanda anulada quedó 63 s en cocina. Aquí la lista viaja en la
misma respuesta que el «igual»: una consulta por mirada, como hoy.

**Sin la 0045, o si falla, las páginas hacen exactamente lo de hoy, también en el ritmo.** Si la función no existe (no
aplicada, revertida) o falla por sí misma, la pantalla lee como hoy en esa misma mirada y no vuelve a preguntarle a la
función durante 10 minutos. Si el sistema no contesta (corte, 402, sin internet), la pantalla hace lo que hace hoy cuando
su lectura no recibe respuesta (versión 1: la cocina dice «Esta pantalla no está recibiendo pedidos.» y conserva sus
comandas). **Solo una respuesta de la función puede hacer que una pantalla mire más despacio**: en todos esos casos la
caja mira cada 5 s y la cocina cada 4, también con la pestaña escondida, de noche o con el ajuste encendido. Por eso el
apagado de Inicio y la vuelta atrás de la base (sección 7) devuelven el ritmo de hoy a las pantallas ya abiertas, desde
su mirada siguiente, sin recargarlas ni volver a publicar (prueba 460, números 12 y 8).

**Una respuesta vieja no tapa una nueva.** Cada respuesta trae la posición de su lectura en la base: `xmax` (una lectura
posterior nunca tiene un número menor) y `nxip` (cuántas transacciones seguían en curso). Dos lecturas a un lado y otro
de la venta de una transacción que empezó antes pueden tener el mismo `xmax` (medido en
`tests/sql/concurrency-consultas.sh`); entonces la posterior tiene menos transacciones en curso (con el mismo `xmax`
ninguna transacción puede empezar después por debajo de él), y el mismo número es la misma vista. Si dos miradas se
cruzan en el camino, la Caja muestra la lista leída después apenas llega, y descarta la leída antes si llega tarde: con un
`xmax` menor, o con el mismo y más transacciones en curso (prueba 460, números 10 y 10c; revisión de la integración del
9 de diciembre: con el mismo `xmax` la lista vieja volvía una mirada y el sonido sonaba dos veces).

**Por qué el sello no se equivoca.** El sello es la huella (md5) del texto exacto de la lista que la pantalla muestra.
Cambia con cualquier cambio visible: un pedido nuevo de otro aparato, una línea agregada, una anulación, una
cancelación, un pago, un «Listo», un pedido de habitación, el orden de las líneas; también dos cambios en el mismo
segundo y dos ventas cuyas transacciones terminan en otro orden que el de su hora. Esto último se probó con dos
conexiones que escriben a la vez mientras una tercera lee (`tests/sql/concurrency-consultas.sh`): con un sello hecho
de «la hora del último pedido», 10 de las 16 comprobaciones fallan; con el sello de esta versión, ninguna.

## 2. Lo medido

Medido con Chromium contra el sustituto local, con 2 comandas en cocina, 1 cuenta abierta y la caja abierta. Las
consultas «de permiso» (OPTIONS) que el navegador hace antes de algunas consultas se cuentan aparte: no se sabe si
Supabase las anota (pregunta abierta).

**Consultas por hora, por pantalla, en horario y a la vista**

| Pantalla | Hoy: consultas | Hoy: permisos (OPTIONS) | Hoy: bytes de respuesta* | Versión 5: consultas | Versión 5: permisos | Versión 5: bytes de respuesta* |
|---|---|---|---|---|---|---|
| Caja sin cuenta abierta | 720 | 420 | 1 022 400 | 720 | 360–400 | 55 440 (77 por mirada) |
| Caja con una cuenta abierta | 720 | 390 | 1 022 400 | igual que la anterior | | |
| Cocina | 900 | 450 | 834 300 | 920 (23 en 90 s; una cada 4 s son 900) | 450–480 | 70 840 (77 por mirada) |
| TV antigua (`tv.html`) | 180 | 180 | 625 320 | sin cambio (versión 4) | | |
| Pantalla A (menú) | 240 | 240 | 952 080 | sin cambio (versión 4) | | |
| Pantalla B (promociones) | 120 | 120 | 66 690 | sin cambio (versión 4) | | |

Más una renovación del ingreso por hora y por aparato, igual antes y después.

\* Bytes del **cuerpo** de cada respuesta **sin comprimir y sin encabezados**, como los cuenta el sustituto local. En
Supabase las respuestas grandes viajan comprimidas y cada respuesta lleva además sus encabezados (unos cientos de bytes,
iguales antes y después; no medidos aquí). Por eso los bytes que de verdad viajan bajan **bastante menos** que lo que
muestra el cuadro: el cuadro sirve para comparar las listas, no para calcular la factura de transferencia. Las cifras
de la versión 5 son de la corrida del 9 de diciembre, después de la revisión de la integración: cada respuesta trae
además `nxip` (11 bytes más por mirada; antes, 47 520 y 60 720).

**Cuando la pantalla va más lenta (versión 5; solo con la 0045 contestando)**

| Caso | Ritmo | Medido (consultas por hora) |
|---|---|---|
| Pestaña escondida | cada 30 s, caja y cocina | caja: 120 |
| Café cerrado (reloj del servidor; el horario de pedidos a la habitación cuenta como abierto), después de 10 minutos quietos | cada 60 s, caja y cocina (nunca más allá de la hora en que abre) | caja: 48, cocina: 48 (2 miradas en 150 s; una cada 60 s son 60) |
| Ajuste «café quieto» encendido, después de 10 minutos quietos | cada 15 s, caja y cocina | caja: 240 |

En los tres casos, al mostrar la pestaña, al tocar una tecla o con un pedido nuevo, la mirada siguiente es inmediata y
el ritmo vuelve a 5 s (caja) y 4 s (cocina): comprobado en la prueba 460. La renovación automática del ingreso (una vez
por hora) no cuenta como una acción: después de ella las dos pantallas siguieron cada 60 s (prueba 460, punto 2). Con la
0045 quitada mientras las pantallas iban lentas, volvieron a 5 s y 4 s desde su mirada siguiente (la caja escondida a los
30 s, la caja y la cocina cerradas a los 60 s), sin recargar; una caja abierta después sobre la base sin la 0045 nunca
fue más lenta (prueba 460, punto 8).

**La demora, con 300 ms agregados a cada consulta** (tiempo hasta que el pedido aparece en la otra pantalla)

| Prueba | Versión 5 | La página nueva sin la función |
|---|---|---|
| Pedido de otro aparato justo después de un «Listo» propio (5 veces, la caja) | mediana 4,2 s (de 4,1 a 4,3; cuatro corridas) | mediana 4,2 s (de 3,8 a 4,2; cuatro corridas) |
| Comanda cancelada en otro aparato entre dos miradas: desaparece de cocina / de la caja | 2,9 s / 3,5 a 3,6 s (cuatro corridas) | — |
| Pedido anulado en otro aparato: cocina / caja | 0,7 a 0,8 s / 2,4 s | — |
| Pedido entregado en otro aparato: cocina / caja | 2,4 a 2,5 s / 1,1 s | — |
| Primer pedido después de un rato quieto: cocina fuera de horario / caja con el ajuste encendido | 21, 21, 51, 57 y 57 s en cinco corridas (como mucho 60) / 7,8, 15,0 y 15,0 s (como mucho 15) | — |
| Pedido de habitación con el café cerrado, dentro del horario de pedidos a la habitación: caja / cocina | 4,5 s / 1,9 s, dos corridas (ritmo normal: ese rato cuenta como abierto) | — |
| Café cerrado que abre en 45 s: la espera más larga / pedido 1 s después de abrir, caja y cocina | 35 s y 40 s (nunca pasa la hora de apertura) / 3,9 a 4,0 s y 3,3 s, dos corridas | — |
| Dos respuestas que llegan en otro orden que el de su lectura (la caja) | la leída después aparece al llegar (0,05 s); la leída antes, que llega tarde, se descarta: el pedido nuevo sigue en pantalla | — |
| Las mismas dos con el mismo `xmax` (la leída antes, con una transacción más en curso; prueba 460, número 10c) | la leída antes se descarta: el pedido nuevo sigue en pantalla y su sonido suena una sola vez | — |
| El apagado en Inicio con las pantallas lentas (prueba 460, número 12) | caja y cocina a 5 s y 4 s desde su mirada siguiente (a lo sumo 60 s); un pedido de otro aparato, después, en una mirada | — |

Con una mirada cada 4 o 5 s, lo esperable es entre 0 y 5 s más la demora de la red.

**Comparada con las páginas de hoy** (las de antes de la versión 5, `aa9837f`, abiertas al mismo tiempo en el mismo
sustituto; las cuatro pantallas empiezan a mirar en el mismo momento y el cambio llega en un momento al azar de la vuelta;
300 ms agregados a cada consulta; prueba 460, punto 11, dos corridas):

| Cambio en otro aparato | Caja versión 5 / hoy | Cocina versión 5 / hoy | Diferencia por par (mediana; la mayor) |
|---|---|---|---|
| Pedido nuevo (8 veces por corrida) | mediana 2,8 y 4,0 s / 2,8 y 4,0 s | mediana 2,4 y 3,0 s / 2,4 y 3,0 s | 0 ms; 47 ms |
| Comanda cancelada (6 veces por corrida) | mediana 3,8 y 1,5 s / 3,8 y 1,5 s | mediana 2,8 y 2,4 s / 2,8 y 2,4 s | 0 a 5 ms; 43 ms |

Las medianas cambian de una corrida a otra porque el momento del cambio es al azar; la diferencia entre la página nueva
y la de hoy, en el mismo momento, queda en milisegundos. La prueba exige una diferencia mediana de 0,4 s como mucho.
La columna «La página nueva sin la función» del cuadro anterior es otra cosa: la página de la versión 5 sobre una base
sin la 0045.

**La base de datos** (copia local con 54 756 pedidos, un año a 150 ventas diarias, leída como el ingreso del café):

| Lectura | Sin el índice nuevo | Con `orders_en_vivo_idx` |
|---|---|---|
| La lectura de la Caja de hoy | recorre toda la tabla (54 750 filas descartadas), 74 ms | índice, 3,2 ms |
| `caja_en_vivo` | recorre toda la tabla, 13 ms | índice, 3,3 ms |
| Cocina (hoy y `cocina_en_vivo`) | índice existente `orders_open_idx`, 0,5–0,7 ms | igual (no necesita índice nuevo) |

El índice también acelera la lectura de las páginas de hoy (una caja que todavía no se actualizó).

## 3. Lo que esto hace con «Logs Ingest» (estimación, no medida)

Supabase anunció para el plan gratuito un cupo de 1 GB al mes de registros («Logs Ingest»). El plan de noviembre
estima los de hoy en **1,9 a 3,6 GB al mes** para unos 1,05 millones de consultas automáticas, es decir, unos 1,8 a 3,4
KB por consulta (deducido de lo que cuentan otros usuarios; nunca se leyó la cifra real, E-50).

Lo que la versión 5 cambia en eso:

1. **El número de consultas con la pantalla a la vista en horario no cambia.** Es a propósito: la demora debía quedar
   igual que hoy.
2. **Cada consulta es más corta.** La dirección de cada mirada pasa de unos 560 caracteres (caja) y 470 (cocina) a 25
   y 27. Si Supabase anota la dirección completa en cada línea (es lo probable, no está confirmado), cada línea de cajas
   y cocina pesa unos 0,5 KB menos. Si no la anota, no hay ahorro por este lado.
3. **De noche y con la pestaña escondida, muchas menos**: de noche, 12 veces menos por hora en cajas y 15 en cocina;
   con la pestaña escondida, 6 y 7,5 veces menos. Esto solo ahorra si hoy esos aparatos quedan encendidos de noche o
   escondidos (no se sabe).
4. **Con el ajuste «café quieto» encendido**, en los ratos quietos 3 veces menos en cajas y casi 4 en cocina.

Cuentas para 30 días, dos cajas y una cocina abiertas 13 horas al día, TV como hoy:

| Caso | Registros al mes (estimado) |
|---|---|
| Hoy (cifra del plan) | 1,9 – 3,6 GB |
| Versión 5, ajuste apagado | 1,5 – 3,6 GB |
| Versión 5, ajuste encendido, suponiendo medio horario quieto | 1,1 – 2,6 GB |
| Si hoy cajas y cocina quedan encendidas de noche | hoy unos 1,2 – 2,2 GB más; con la versión 5 casi todo eso se va |

**Conclusión honesta:** la versión 5 baja mucho el cuerpo de las respuestas de cajas y cocina (sin comprimir y
sin encabezados, del 91 al 95 % menos; lo que de verdad viaja baja bastante menos, ver la nota del punto 2) y muy poco
los registros. Si la cifra de 1,9 a 3,6 GB es cierta, **la versión 5 sola no deja «Logs Ingest» bajo
1 GB**, ni siquiera con el ajuste encendido. Para saber cuánto falta hay que leer «Logs Ingest» en Supabase (E-50) una
semana después de publicar: si con la versión 5 sigue alto, la decisión es suya (E-53, punto 8): encender el ajuste,
mirar más lento también con el café abierto (más demora para la cocina), o quedarse en Pro.

## 4. El orden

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

Esta guía es el paso 7: la 0045 después de la 0044, y después la publicación.

1. **Fuera del horario de atención.** «Respaldo inmediato», como lo dice `docs/RESPALDOS.md` («Uso diario»): en
   GitHub, repositorio `canopy-respaldos` → Actions → «Respaldo nocturno» → **Run workflow**, y espere la marca verde
   (y en Inicio la tarjeta Respaldos en verde). No hay un botón «Respaldo inmediato» en Inicio.
2. **Aplicar la 0045.** Supabase → SQL Editor → New query → pegue **todo**
   `supabase/migrations/0045_menos_consultas.sql` → **Run**. Debe decir *Success*. Es una sola transacción: si sale un
   error, no se aplicó nada; copie el mensaje en el chat. Necesita la 0044 aplicada antes (si no, se detiene y lo dice).
   Espera a lo sumo 8 s para crear el índice; si la tabla de pedidos está ocupada, se detiene entera sin cambiar nada
   y se vuelve a intentar.
3. **Comprobar** (solo lectura):
   - `supabase/tools/release-check.sql`: `migrations_missing` = `[46, 47]` (la 0046, versión 6, y la 0047, versión 7, van
     después: pasos 8 y 9 del orden) y `functions_missing` = las siete de la 0046 (`reloj_…`); con la 0046 ya aplicada,
     `functions_missing` vacía y `migrations_missing` = `[47]` hasta el paso 9 (versión 7); después, las dos vacías.
   - `supabase/tools/production-snapshot.sql`, comparado con el que guardó antes: `0045` = 4 en
     `functions_by_version` (`caja_en_vivo`, `cocina_en_vivo`, `consultas_horario`, `consultas_horario_cafe`),
     `functions_total` cuatro más, `functions_changed` y
     `functions_unknown` vacíos, `orders_en_vivo_idx` en `indexes` → `orders`, `data_fingerprint` igual.
   - `select public.setting('consultas_quieto');` = `"off"` y `select public.setting('consultas_en_vivo');` = `"on"`.
   - Las cajas y la cocina que ya están abiertas (páginas de hoy) siguen igual: no usan la función.
4. **Publicar** la versión 5 (`docs/PUBLICAR.md`). Primero la 0045 y después las páginas: así cada aparato ahorra desde
   su primera mirada. Al revés no se rompe nada (las páginas nuevas sin la 0045 leen como hoy), pero no ahorra.
5. **Abrir la versión nueva en cada aparato** (recargar la Caja y la Cocina), y las comprobaciones de la sección 5.

## 5. Comprobaciones en los aparatos del café

Sin hacer ventas de prueba; con pedidos reales, en un rato tranquilo:

1. En una caja, marque un pedido normal que va a cocina. Debe aparecer en la cocina en unos 4 segundos, como hoy.
2. En la cocina, «Listo». Debe sonar y aparecer listo en la caja en unos 5 segundos, como hoy.
3. Con una cuenta abierta en una caja, agregue algo desde la otra caja: la primera lo muestra en unos 5 segundos.
4. Una anulación (con su PIN, como siempre): el pedido desaparece de la cocina en unos 4 segundos.
5. Esconda la pestaña de una caja (otra pestaña al frente) un minuto y vuelva: la lista se pone al día enseguida.
6. Después del cierre (después de las 19:30, o media hora después del cierre de pedidos de habitación si es más tarde),
   una caja que se queda abierta sin que nadie la toque: al tocarla, se pone al día enseguida.
7. Si algo de esto falla: copie lo que ve en el chat y apague la versión 5 desde Inicio (sección 7, primer punto): vale
   en la mirada siguiente de cada pantalla, sin revertir ni volver a publicar, y la versión 6 sigue como está.

## 6. Riesgos

- **Toca las páginas de venta.** La Caja y la Cocina cambian (la forma de leer, no lo que muestran). Una falla aquí la
  ve el personal enseguida. Mitigación: sin la función, o si la función falla, la página lee como hoy en la misma
  mirada; el apagado es un ajuste de Inicio que vale para las páginas ya abiertas, sin revertir ni publicar, y no toca
  la versión 6. La reversión de la 0045 es otra cosa: con la 0046 aplicada (paso 8) exige antes quitar la versión 6
  (sección 7).
- **El primer pedido después de un rato quieto.** Con el café cerrado (fuera del horario y de la ventana de pedidos de
  habitación), si nadie toca la pantalla durante 10 minutos, la cocina y las cajas miran cada 60 s: un pedido de otro
  aparato a esa hora puede tardar hasta un minuto en aparecer. Un pedido de habitación dentro de la ventana que usted
  pone en el Gestor no espera: esa ventana cuenta como abierta (prueba 460, número 9). Si usted alarga la ventana de
  habitación hasta las 21:00, las cajas y la cocina miran como de día hasta las 21:30. Pero si enciende o alarga los
  pedidos de habitación de noche, con las pantallas ya lentas, se enteran en su mirada siguiente: el primer pedido de
  habitación puede tardar hasta 60 s (revisión de la integración del 9 de diciembre, medido 58,8 s). Con el ajuste
  encendido, en horario, hasta 15 s. Tocar la pantalla la pone al día enseguida.
- **Pestaña escondida.** Una caja con otra pestaña al frente, o con la pantalla bloqueada, mira cada 30 s: el sonido de
  un pedido nuevo puede llegar hasta 30 s tarde. Al volver a mostrarla, se pone al día enseguida.
- **El horario del café está en la base**, en `consultas_horario_cafe` (0045): de 6:00 a 19:00 todos los días (el de la
  portada), con media hora de margen; una prueba compara los dos. Si el horario del café cambia, hace falta una migración
  pequeña (no volver a publicar las páginas). La ventana de pedidos de habitación la cambia usted en el Gestor y vale en
  la mirada siguiente (a lo sumo 60 s con las pantallas lentas; al tocar la caja, enseguida). El reloj que cuenta es el del sistema, no el de cada aparato: una caja con la hora mal puesta no
  se pone lenta antes de tiempo.
- **Las consultas «de permiso» (OPTIONS)**: no se sabe si Supabase las anota en «Logs Ingest». Con la versión 5 su
  número no cambia de forma medible (en la prueba: 360 a 400 por hora en una caja y 450 a 480 en cocina, antes y
  después): la consulta nueva también las necesita.
- **Una lista de más de 1 000 pedidos vivos** (imposible en el café: hoy son unos pocos) se corta en 1 000, como la
  lectura de hoy.
- **El ahorro de registros es pequeño** (sección 3): esta versión sola probablemente no alcanza el cupo de 1 GB.

## 7. Vuelta atrás

- **Apagar la versión 5 (durante el servicio, lo primero):** Inicio → Ajustes → «Cajas y cocina: lectura de una llamada
  (versión 5)» → «Apagada: como antes de la versión 5». Solo el dueño, con el código del teléfono. Las cajas y la
  cocina abiertas lo notan en su mirada siguiente (a lo sumo 60 s si estaban en el ritmo lento; al tocarlas, enseguida)
  y desde ahí leen como hoy y miran cada 5 y 4 s, sin recargar y sin mensaje (prueba 460, número 12). No se revierte
  ninguna migración, no se publica nada y la versión 6 (0046) sigue como está. Para volver a encenderla, el mismo ajuste
  en «Encendida»: cada pantalla la vuelve a usar a lo sumo 10 minutos después. Una pantalla abierta con el ajuste
  apagado pregunta una vez cada 10 minutos (una consulta que contesta un error a propósito) y lee como hoy.
- **Base de datos:** SQL Editor → pegue **todo** `supabase/tools/reversion-0045.sql` → Run. Debe decir `listo: la 0045
  se quitó; las cajas y la cocina vuelven a la lectura y al ritmo de hoy, ningún pedido cambió`. Quita las cuatro
  funciones y el índice; no cambia ningún pedido; el ajuste queda (no hace nada sin las páginas nuevas). Se niega si hay una migración
  posterior aplicada, y si la 0045 no está aplicada. **Después del paso 8 (0046 aplicada) eso quita también la versión
  6** (y la 7, si su 0047 está aplicada: antes la 0047 (`reversion-0047.sql`, con su contrato revertido antes si está aplicado: `docs/ACTIVACION-SITIO-PUBLICO.md`, «Vuelta atrás»)): luego `reversion-0046.sql` (`docs/ACTIVACION-MARCAS-GUARDADAS.md` §8: apagar las marcas guardadas, revisar las
  pendientes, volver a publicar las páginas anteriores, fuera del horario), y solo después la 0045; la versión 6 no
  puede volver hasta que la 0045 se aplique otra vez (la 0046 la necesita). Por eso, para un problema de cajas o cocina
  durante el servicio, use el apagado de arriba. Después, `release-check.sql` dice `migrations_missing` = `[45, 46, 47]`.
  Las cajas y la cocina abiertas lo notan en su mirada siguiente (a lo sumo 60 s después, si estaban en el ritmo lento)
  y desde ahí leen como hoy y miran cada 5 y 4 s como hoy, también con la pestaña escondida, de noche o con el ajuste
  encendido; sin mensaje y sin recargar (prueba 460, números 2 y 8).
- **Páginas:** volver a publicar la versión anterior (`docs/PUBLICAR.md`). No hace falta para volver a la lectura ni al
  ritmo de hoy: basta el apagado (o la reversión de la base).
- **Solo el ajuste:** Inicio → Ajustes → «Cajas y cocina con el café quieto» → Apagado. Vale desde la mirada siguiente
  de cada caja y de la cocina (a lo sumo 15 s), sin recargar. El ritmo de la pestaña escondida y del café cerrado no
  tiene ajuste: se quita con la reversión de la base.

## 8. Lo que usted decide

1. Cuándo aplicar la 0045 y cuándo publicar (después de la versión 4; paso 7 del orden, E-69).
2. Después de leer «Logs Ingest» una semana después (E-50): si enciende el ajuste «café quieto», o si hace falta mirar
   más lento también con el café abierto (E-53, punto 8; E-70).
3. Si 30 s es aceptable para el sonido de una caja con la pestaña escondida.
4. Si el horario (6:00 a 19:00 y la ventana de pedidos de habitación del Gestor, con media hora de margen) es el
   correcto, y si las cajas y la cocina quedan encendidas de noche.

## 9. La integración (versiones 4, 5 y 6; 9 de diciembre)

- La 0045 dice `Requiere: 0044`, y `canopy.migration_begin(45, …)` se niega si la última migración anotada no es la 44.
  La 0045 no usa ningún objeto de la 0044: el control es solo de orden. La 0046 (versión 6) dice `Requiere: 0045` y
  `canopy.migration_begin(46, …)` se niega sin ella: el orden es 0044 → 0045 → 0046.
- Se construyó cuando la 0044 todavía no estaba en su rama, con una fila de relleno 44 en las bases de prueba. En la
  rama integrada la 0044 es la real: el relleno (`tests/db/hueco-0044.sql`, `tests/db/hueco-0044-quitar.sql`) y sus
  ganchos en `tests/build-db.sh` y `tests/tools/snapshot-known.sh` se borraron.
- Las reversiones van de la más nueva a la más vieja (cada una se niega con una posterior aplicada): las pruebas
  encadenadas (`tests/sql/` 340 … 575, la 583 y la 585 de la versión 4, y `tests/e2e/specs/300_recipes.spec.js` y
  `450_avisos_inicio.spec.js`) revierten la 0047, la 0046, la 0045 y la 0044 antes que las suyas; la 595 revierte
  antes la 0047 y la 0046, y la 460 también (`revert0045()`).
- `supabase/tools/release-check.sql` llega a la 47; su lista `functions_missing` no tiene las funciones de la 0044, de
  la 0045 ni de la 0047 (las páginas siguen sin ellas, leyendo como antes; `migrations_missing` dice si están aplicadas). Lo dice
  su encabezado (revisión de la integración del 9 de diciembre). `supabase/tools/production-snapshot.sql` se regeneró con las tres aplicadas (`tests/tools/snapshot-known.sh`:
  `0045` = 4, `0044` = 9, `0046` = 17). La 0045 no agrega tablas ni columnas: `anonimizar.sql` no cambia por ella.
- El ensayo de migraciones (`tests/rehearsal/`, dentro de `tests/run.sh`) no se había corrido con la 0045. En su
  primera corrida se negó a aceptar `consultas_quieto` (y el `clock_offline` de la versión 6) porque no tenían un valor
  seguro declarado. Ahora `tests/rehearsal/compare.py` declara los dos en «off», el valor con que salen: el ensayo
  sigue fallando si una migración los creara encendidos. El apagado `consultas_en_vivo` se declara en «on», como sale.
- La prueba 460, número 11, compara con las páginas de `aa9837f` (servidas en `/antes/`). En una copia sin ese commit
  (GitHub copia uno solo) lo trae por su número, como `tests/pantallas/no-tocar.sh` trae la versión publicada. Si no
  puede: en GitHub (`CI`) la prueba falla, para que nunca pase sin comparar; en una copia local dice «11 NOT RUN
  (counted as passed, nothing compared)» (revisión de la integración del 9 de diciembre).
- Las pruebas de esta versión: `tests/sql/590_consultas.test.sql`, `tests/sql/595_reversion_0045.test.sql`,
  `tests/sql/concurrency-consultas.sh` (en `tests/run-sql.sh`), `tests/e2e/specs/460_consultas.spec.js`. La 460 usa la
  demora y el registro de consultas de `tests/e2e/gateway.js` (`setDelay`, `requests()`). Después de la revisión de la
  integración (D-080): 590 (227), 595 (22), `concurrency-consultas.sh` (23) y la 460 (13: la 10c, dos lecturas con el
  mismo `xmax`; la 12, el apagado en Inicio; la 9 espera a lo sumo 8 minutos lejos de la medianoche, antes hasta 75).
- El ritmo vive al final de `website/login.js` (`HG_CONSULTAS`), no en un archivo nuevo: el arranque sin conexión de la
  versión 1 (`sw.js`, prueba 432) guarda una lista fija de archivos, y `login.js` ya está en ella; `sw.js` nunca guarda
  una respuesta de la API, tampoco las de `caja_en_vivo` y `cocina_en_vivo`. Si una página no encuentra el ritmo (una
  copia vieja de `login.js`), mira con el reloj de hoy. El ritmo solo se hace lento con una respuesta de la función
  (`respuesta()`): la reversión de la 0045 devuelve el ritmo de hoy sin publicar.
