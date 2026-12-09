# Menos consultas en cajas y cocina · versión 5 (D-0XX) · cómo activarla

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
| Cada mirada baja la lista entera (en la prueba, unos 1 400 bytes por mirada en una caja; más con más pedidos abiertos) | Cada mirada es **una sola consulta** que manda el «sello» de la respuesta anterior. Si nada cambió, el sistema contesta **«igual»** (32 bytes); si algo cambió, contesta en esa misma respuesta la lista completa y un sello nuevo |
| Caja cada 5 s, cocina cada 4 s, siempre | **Lo mismo con la pantalla a la vista durante el horario del café**: la misma demora que hoy (sección 2) |
| Igual con la pestaña escondida o de noche | Más lento solo en dos casos: **pestaña escondida** (otra pestaña al frente, pantalla bloqueada): cada 30 s; **fuera de horario** (antes de las 5:30 o después de las 19:30, hora de Costa Rica) y con 10 minutos sin nada nuevo ni nadie tocando la pantalla: cada 60 s |
| — | Vuelve a su ritmo **enseguida**: al tocar la pantalla o una tecla, al volver a mostrar la pestaña, con cualquier venta, cobro o «Listo» hecho en ese aparato, o en cuanto una mirada trae algo nuevo |
| — | Un ajuste nuevo en Inicio → Ajustes, **«Cajas y cocina con el café quieto», apagado**. Encendido: después de 10 minutos sin nada nuevo, cajas y cocina miran cada 15 s (el primer pedido después de un rato quieto puede tardar hasta 15 s). Se decide después de leer «Logs Ingest» (E-50) |

Lo que **no** cambia: lo que muestran la Caja y la Cocina, el sonido de pedido nuevo y de pedido listo, los colores, los
botones, el cobro, las ventas guardadas en el aparato durante un corte (versión 1, «La Caja sigue vendiendo»: sus
pruebas 430, 431 y 432 pasan sin cambios), el Reloj, las TV (versión 4), los precios, las reglas de impuestos.

**No es el prototipo descartado.** Aquel preguntaba primero «¿cambió algo?» y después, en otra consulta, bajaba la lista:
una cuenta nueva tardó 7,8 s en aparecer (hoy 2,5) y una comanda anulada quedó 63 s en cocina. Aquí la lista viaja en la
misma respuesta que el «igual»: una consulta por mirada, como hoy.

**Sin la 0045, o si falla, las páginas hacen exactamente lo de hoy.** Si la función no existe (no aplicada, revertida)
o falla por sí misma, la pantalla lee como hoy en esa misma mirada y no vuelve a preguntarle a la función durante 10
minutos. Si el sistema no contesta (corte, 402, sin internet), la pantalla hace lo que hace hoy cuando su lectura no
recibe respuesta (versión 1: la cocina dice «Esta pantalla no está recibiendo pedidos.» y conserva sus comandas).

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

| Pantalla | Hoy: consultas | Hoy: permisos (OPTIONS) | Hoy: bytes de respuesta | Versión 5: consultas | Versión 5: permisos | Versión 5: bytes de respuesta |
|---|---|---|---|---|---|---|
| Caja sin cuenta abierta | 720 | 420 | 1 022 400 | 720 | 360–400 | 23 040 (32 por mirada) |
| Caja con una cuenta abierta | 720 | 390 | 1 022 400 | igual que la anterior | | |
| Cocina | 900 | 450 | 834 300 | 920 (23 en 90 s; una cada 4 s son 900) | 480 | 29 440 |
| TV antigua (`tv.html`) | 180 | 180 | 625 320 | sin cambio (versión 4) | | |
| Pantalla A (menú) | 240 | 240 | 952 080 | sin cambio (versión 4) | | |
| Pantalla B (promociones) | 120 | 120 | 66 690 | sin cambio (versión 4) | | |

Más una renovación del ingreso por hora y por aparato, igual antes y después.

**Cuando la pantalla va más lenta (versión 5)**

| Caso | Ritmo | Medido (consultas por hora) |
|---|---|---|
| Pestaña escondida | cada 30 s, caja y cocina | caja: 120 |
| Fuera de horario, después de 10 minutos quietos | cada 60 s, caja y cocina | caja: 48, cocina: 48 (2 miradas en 150 s; una cada 60 s son 60) |
| Ajuste «café quieto» encendido, después de 10 minutos quietos | cada 15 s, caja y cocina | caja: 240 |

En los tres casos, al mostrar la pestaña, al tocar una tecla o con un pedido nuevo, la mirada siguiente es inmediata y
el ritmo vuelve a 5 s (caja) y 4 s (cocina): comprobado en la prueba 460.

**La demora, con 300 ms agregados a cada consulta** (tiempo hasta que el pedido aparece en la otra pantalla)

| Prueba | Versión 5 | Sin la función (como hoy) |
|---|---|---|
| Pedido de otro aparato justo después de un «Listo» propio (5 veces, la caja) | mediana 4,2 s (de 4,1 a 4,3; dos corridas) | mediana 4,2 s (de 3,9 a 4,2; dos corridas) |
| Comanda cancelada en otro aparato entre dos miradas: desaparece de cocina / de la caja | 2,9 s / 3,6 s (las dos corridas) | — |
| Pedido anulado en otro aparato: cocina / caja | 0,7 s / 2,4 s | — |
| Pedido entregado en otro aparato: cocina / caja | 2,4 s / 1,1 s | — |
| Primer pedido después de un rato quieto: cocina fuera de horario / caja con el ajuste encendido | 21, 21 y 51 s en tres corridas (como mucho 60) / 7,8 s (como mucho 15) | — |

Con una mirada cada 4 o 5 s, lo esperable es entre 0 y 5 s más la demora de la red: esta versión queda igual que hoy.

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

**Conclusión honesta:** la versión 5 baja mucho el tráfico de cajas y cocina (los bytes de respuesta, del 96 al 98 %
menos) y muy poco los registros. Si la cifra de 1,9 a 3,6 GB es cierta, **la versión 5 sola no deja «Logs Ingest» bajo
1 GB**, ni siquiera con el ajuste encendido. Para saber cuánto falta hay que leer «Logs Ingest» en Supabase (E-50) una
semana después de publicar: si con la versión 5 sigue alto, la decisión es suya (E-53, punto 8): encender el ajuste,
mirar más lento también con el café abierto (más demora para la cocina), o quedarse en Pro.

## 4. El orden

1. **Fuera del horario de atención.** En Inicio, «Respaldo inmediato», y espere el verde.
2. **Aplicar la 0045.** Supabase → SQL Editor → New query → pegue **todo**
   `supabase/migrations/0045_menos_consultas.sql` → **Run**. Debe decir *Success*. Es una sola transacción: si sale un
   error, no se aplicó nada; copie el mensaje en el chat. Necesita la 0044 aplicada antes (si no, se detiene y lo dice).
   Espera a lo sumo 8 s para crear el índice; si la tabla de pedidos está ocupada, se detiene entera sin cambiar nada
   y se vuelve a intentar.
3. **Comprobar** (solo lectura):
   - `supabase/tools/release-check.sql`: `migrations_missing` = `[]`.
   - `supabase/tools/production-snapshot.sql`, comparado con el que guardó antes: `0045` = 2 en
     `functions_by_version` (`caja_en_vivo`, `cocina_en_vivo`), `functions_total` dos más, `functions_changed` y
     `functions_unknown` vacíos, `orders_en_vivo_idx` en `indexes` → `orders`, `data_fingerprint` igual.
   - `select public.setting('consultas_quieto');` = `"off"`.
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
6. Después del cierre (después de las 19:30), una caja que se queda abierta sin que nadie la toque: al tocarla, se
   pone al día enseguida.
7. Si algo de esto falla: copie lo que ve en el chat y haga la vuelta atrás (sección 7). No hace falta volver a publicar.

## 6. Riesgos

- **Toca las páginas de venta.** La Caja y la Cocina cambian (la forma de leer, no lo que muestran). Una falla aquí la
  ve el personal enseguida. Mitigación: sin la función, o si la función falla, la página lee como hoy en la misma
  mirada; la vuelta atrás es solo de base de datos y vale para las páginas ya abiertas.
- **El primer pedido después de un rato quieto.** Fuera de horario, si nadie toca la pantalla durante 10 minutos, la
  cocina y las cajas miran cada 60 s: un pedido de habitación o de otro aparato a esa hora puede tardar hasta un minuto
  en aparecer (medido en la cocina: 21, 21 y 51 s en tres corridas). Con el ajuste encendido, en horario, hasta 15 s
  (medido: 7,8 s en la caja). Tocar la pantalla la pone al día enseguida. Si el café atiende pedidos de habitación de
  noche, dígalo: se ajusta el horario.
- **Pestaña escondida.** Una caja con otra pestaña al frente, o con la pantalla bloqueada, mira cada 30 s: el sonido de
  un pedido nuevo puede llegar hasta 30 s tarde. Al volver a mostrarla, se pone al día enseguida.
- **El horario está escrito en el código**: de 6:00 a 19:00 todos los días (el de la portada), con media hora de margen.
  Si el horario cambia, hay que cambiar `login.js` (una prueba compara los dos).
- **Las consultas «de permiso» (OPTIONS)**: no se sabe si Supabase las anota en «Logs Ingest». Con la versión 5 la
  dirección es siempre la misma y el navegador las repite menos.
- **Una lista de más de 1 000 pedidos vivos** (imposible en el café: hoy son unos pocos) se corta en 1 000, como la
  lectura de hoy.
- **El ahorro de registros es pequeño** (sección 3): esta versión sola probablemente no alcanza el cupo de 1 GB.

## 7. Vuelta atrás

- **Base de datos:** SQL Editor → pegue **todo** `supabase/tools/reversion-0045.sql` → Run. Debe decir `listo: la 0045
  se quitó; las cajas y la cocina vuelven a la lectura de hoy, ningún pedido cambió`. Quita las dos funciones y el
  índice; no cambia ningún pedido; el ajuste queda (no hace nada sin las páginas nuevas). Se niega si hay una migración
  posterior aplicada, y si la 0045 no está aplicada. Después, `release-check.sql` dice `migrations_missing` = `[45]`.
  Las cajas y la cocina abiertas lo notan en su mirada siguiente y leen como hoy, sin mensaje y sin recargar.
- **Páginas:** volver a publicar la versión anterior (`docs/PUBLICAR.md`). No hace falta para volver a la lectura de
  hoy: basta la reversión de la base.
- **Solo el ajuste:** Inicio → Ajustes → «Cajas y cocina con el café quieto» → Apagado.

## 8. Lo que usted decide

1. Cuándo aplicar la 0045 y cuándo publicar (después de la versión 4).
2. Después de leer «Logs Ingest» una semana después (E-50): si enciende el ajuste «café quieto», o si hace falta mirar
   más lento también con el café abierto (E-53, punto 8).
3. Si 30 s es aceptable para el sonido de una caja con la pestaña escondida.
4. Si el horario (6:00 a 19:00, con media hora de margen) es el correcto, y si hay pedidos de habitación de noche.

## 9. Para quien integra (versiones 4 y 5)

- La 0045 dice `Requiere: 0044`, y `canopy.migration_begin(45, …)` se niega si la última migración anotada no es la 44
  (`select max(version) from canopy.migrations` debe ser 44). La 0045 no usa ningún objeto de la 0044: sobre la 0043 se
  aplicaría igual, salvo por ese control de orden. En esta rama la 0044 (versión 4, rama `wip/v4-avisos`) no existe: las
  bases de prueba anotan una fila de relleno 44 (`tests/db/hueco-0044.sql`; `tests/build-db.sh` y
  `tests/tools/snapshot-known.sh` la usan solo cuando falta el archivo de la migración anterior, sin crear nada de la
  0044), y las pruebas encadenadas la quitan después de revertir la 0045 (`tests/db/hueco-0044-quitar.sql`).
- **Si la versión 4 se junta primero (lo previsto):**
  1. borrar `tests/db/hueco-0044.sql` y `tests/db/hueco-0044-quitar.sql` (el gancho de `tests/build-db.sh` y
     `tests/tools/snapshot-known.sh` es general y queda: con el archivo de la 0044 presente no hace nada);
  2. en las pruebas encadenadas (`tests/sql/` 340, 360, 370, 400, 420, 450, 470, 480, 500, 520, 525, 545, 560, 565 y
     575, y `tests/e2e/specs/300_recipes.spec.js`), cambiar cada `\ir ../db/hueco-0044-quitar.sql` por
     `\ir ../../supabase/tools/reversion-0044.sql`, que queda justo después de `reversion-0045.sql` (en 300, la entrada
     `'../../tests/db/hueco-0044-quitar.sql'` por `'reversion-0044.sql'`); la 575 pide `[43, 44, 45]`, que sigue valiendo;
  3. `supabase/tools/release-check.sql`: `generate_series(0, 45)` queda; agregar a su lista de funciones necesarias las
     que la versión 4 agregue (la 0045 no agrega ninguna: las páginas funcionan sin ella);
     `supabase/tools/production-snapshot.sql`: regenerarlo con las dos aplicadas (`tests/tools/snapshot-known.sh`);
  4. `docs/MIGRACIONES.md`: la fila de la 0044 antes de la de la 0045; `tests/pantallas/no-tocar.sh`: las listas de las
     dos versiones; `website/lang.js` y `website/home.html`: las dos agregan textos y etiquetas de ajustes, cerca uno del
     otro (conflicto de texto, no de fondo); las listas de faltantes de las pruebas encadenadas ya incluyen la 44.
- **Si la versión 5 se publicara antes que la 4:** renumerar esta migración a 0044 (archivo, `migration_begin(44, …)`,
  `migration_end(44)`, la reversión y sus mensajes, las pruebas 590/595 y las listas `[..45]`) y la de la versión 4 a
  0045. No recomendado: el plan pone la versión 4 primero.
- Las pruebas de esta versión: `tests/sql/590_consultas.test.sql`, `tests/sql/595_reversion_0045.test.sql`,
  `tests/sql/concurrency-consultas.sh` (en `tests/run-sql.sh`), `tests/e2e/specs/460_consultas.spec.js`. La 460 usa la
  demora y el registro de consultas de `tests/e2e/gateway.js` (`setDelay`, `requests()`).
- El ritmo vive al final de `website/login.js` (`HG_CONSULTAS`), no en un archivo nuevo: el arranque sin conexión de la
  versión 1 (`sw.js`, prueba 432) guarda una lista fija de archivos. Si una página no lo encuentra (una copia vieja de
  `login.js`), mira con el reloj de hoy.
