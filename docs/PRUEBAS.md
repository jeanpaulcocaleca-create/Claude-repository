# Ensayo en pruebas de Canopy OS (sin proyecto de pruebas)

**Para qué sirve:** ensayar, con una copia **anonimizada** de los datos reales, exactamente lo que usted hará en la
ventana del lanzamiento único (docs/LANZAMIENTO-UNICO.md, D-038): el reinicio operativo (solo en una copia de antes de la 0000) y las migraciones que falten
(hoy producción tiene 0000–0029; la versión a ensayar trae la 0030, la 0031 y la 0032), con los mismos archivos y en el mismo
orden, antes de tocar producción. Producción solo se **lee**.

**Decisión del dueño (2026-10-14):** el café se queda con su proyecto actual de Supabase y su sitio actual; **no se
crea un segundo proyecto de Supabase** ni se migra la base a otro lado. Por eso el ensayo corre, por defecto, en una
**base temporal dentro del trabajo de GitHub** (destino `desechable`): un PostgreSQL que el propio trabajo levanta,
se hace parecer a Supabase (`restore-stub.sql`: cuentas anon/authenticated/service_role, esquemas auth y storage,
permisos por defecto) y desaparece al terminar. No hay nada que crear, pagar ni pausar, y no queda ninguna copia.

| | Producción | Ensayo (destino `desechable`) |
|---|---|---|
| Sitio | hanginggardencafe.com (no cambia) | ninguno: las páginas se prueban en CI contra la misma clase de copia (`tests/rehearsal/reset-pages.sh`) |
| Base | proyecto actual de Supabase (no cambia) | base «pruebas» en el PostgreSQL temporal del trabajo; desaparece al terminar |
| Datos | los reales | anonimizados: "Persona N", huéspedes sin nombre ni teléfono, sin notas ni ingresos; PIN 2468 |
| Quién la toca | usted, en la ventana | el trabajo de GitHub, con el botón; nadie entra ni ve la copia |

Cómo se garantiza que el ensayo no toque producción:

- `ensayo.sh` lee producción solo con la cuenta de **solo lectura** `canopy_backup` (se niega con cualquier cuenta
  que pudiera escribir) y se niega si la dirección de destino contiene el proyecto de producción o si la base
  desechable fuera un proyecto de Supabase.
- La copia se anonimiza en el PostgreSQL del trabajo **antes** de cargarse en cualquier parte (`anonimizar.sql`) y los
  archivos con datos reales se borran al terminar, también cuando un paso falla. El registro muestra pasos, cantidades
  y tiempos: ni filas, ni el PIN, ni contraseñas.
- Los archivos SQL del repositorio público (reinicio, migraciones, revisiones) llegan a la base como texto, con
  `psql -c`: ningún comando de psql ni de la terminal escrito en ellos se ejecuta en el trabajo.

Qué datos entran en la copia: montos, cantidades, fechas, menú e inventario, tal cual. Nombres del personal,
huéspedes, proveedores, teléfonos, correos, notas, motivos, descripciones, referencias, nombres de los aparatos,
ingresos y llaves se reemplazan antes (`anonimizar.sql`). Si una versión nueva agrega una columna de texto que
`anonimizar.sql` no conoce, el ensayo se detiene antes de copiar nada y la nombra.

## Cuándo

- **Después del primer respaldo verificado** (E-03): usa el mismo repositorio privado y su cuenta de solo lectura.
- **Antes de la ventana del lanzamiento único**, obligatorio, con `reinicio = si` y la etiqueta que se va a lanzar.
  Si la versión a lanzar cambia, se repite: cuesta unos cinco minutos y no deja nada.

## Instalación (una sola vez, unos 10 minutos)

Requisito: el repositorio privado `canopy-respaldos` con su respaldo en verde (docs/RESPALDOS.md). **No hace falta
ningún secreto nuevo**: producción se lee con `CANOPY_DB_URL` y la variable `SUPABASE_URL`, que ya están.

1. Suba (reemplazando) al repositorio privado estos archivos de `ops/backup/repositorio-respaldos/`:
   `.github/workflows/ensayo-pruebas.yml`, `ensayo.sh`, `anonimizar.sql` y `restore-stub.sql`. El flujo y `ensayo.sh`
   cambiaron el **2026-10-14** (la opción `reinicio` y el destino `desechable`); `anonimizar.sql`, también el
   **2026-10-14** (las columnas de planilla de la 0026; la copia que usted subió esa noche, antes de la corrida #2, ya
   es esa); `restore-stub.sql`, el 2026-10-13 (si los subió después de esas fechas, ya están al día). `ensayo.sh` cambió otra vez
   la **noche del 2026-10-14**, después del primer ensayo con los datos reales: solo su registro (sin las líneas `grep:
   write error: Broken pipe` ni los avisos de la base auxiliar donde se anonimiza; los `NOTICE: … does not exist,
   skipping` de las migraciones siguen y son normales); el flujo no cambió. La comparación (`compare.py`) viene del
   repositorio público en la versión que usted elige: no hay que subirla.
2. Nada más. El secreto `STAGING_PIN` es opcional para este destino: sin él, todas las personas de la copia quedan con
   el PIN `2468` (en una base desechable nadie entra). `STAGING_DB_URL` solo existe para la última sección.

## Ensayo

`canopy-respaldos` → **Actions → Ensayo en pruebas → Run workflow** → versión: la etiqueta o rama a lanzar →
destino: `desechable` → vaciar: `no` → reinicio: `no` (desde el lanzamiento la copia ya está migrada; `si` solo valía
para una copia anterior al reinicio, D-038, y el guion se detiene si se elige con una copia migrada). Al terminar (unos
5 minutos) debe estar en **verde**.
(`vaciar` solo tiene sentido con un proyecto de pruebas: la base desechable nace vacía.)

Qué hace, en orden, dentro del trabajo:

1. Levanta un PostgreSQL 17 temporal, crea en él la base «pruebas» y la hace parecer a Supabase (`restore-stub.sql`;
   sin el depósito de fotos del menú, como un proyecto de pruebas).
2. Copia producción con la cuenta de solo lectura, la anonimiza en otra base del mismo servidor y carga la copia en
   «pruebas» con los permisos de producción (si quedaran distintos, se detiene). Toma la foto y la revisión de
   consistencia ANTES (`snapshot-before.json`, `consistency-before.json`).
3. Con reinicio = `si`, antes de las migraciones:
   - **cierra el café en la copia**: la copia se toma mientras el café trabaja, y el reinicio se niega con una venta o
     una marca del reloj de la última hora o una caja abierta (como hará en producción); en la copia, esas ventas y
     marcas se fechan dos horas antes y la caja abierta se cierra. El registro dice cuántas (`café cerrado en la copia:
     N venta(s)…, N caja(s)`);
   - guarda el **resumen del periodo para el contador** (`resumen-pruebas.sql` → `resumen.json`), como usted lo
     guardará con el respaldo antes del reinicio real;
   - ejecuta **`reinicio-operativo.sql` tal cual**, con la referencia `ensayo <fecha y hora UTC>` y la palabra
     `BORRAR PRUEBAS` en la última línea (lo mismo que usted escribirá a mano), enviado como una sola consulta; debe
     responder `reinicio hecho`, si no, el ensayo se detiene;
   - toma otra foto y revisión (`snapshot-after-reset.json`, `consistency-after-reset.json`).
4. Aplica las migraciones que falten (hoy 0030–0032; en la copia de antes del lanzamiento, 0000–0032) una por una, como un pegado en el SQL Editor, y anota cuánto tardó cada una
   (`timings.txt`); foto y revisión DESPUÉS; `release-check.sql` (`release-check.json`).
5. Compara (`compare.py`, modo `reset`): las 14 tablas que el reinicio borra deben quedar **vacías**, las 10 que conserva
   **idénticas** (huella por huella), las existencias en cero y la bitácora con una línea más; luego, lo que quedó
   **justo después del reinicio** debe ser idéntico a lo que hay **después de las migraciones** (ventas, caja, inventario
   en cero, horas, personal, bitácora), y la estructura, las reglas de filas, los permisos y los interruptores deben ser
   los esperados (todo lo regulado apagado y sin confirmaciones: la copia del reinicio es siempre de antes de la 0000).
   Una tabla que en producción **nunca tuvo filas** (por ejemplo `order_part_lines`
   si ninguna cuenta se dividió por platos, o `tab_adds`) no es un error: la comparación la nombra en su línea `reset:`
   («no rows in the copy of production, nothing to clear»), igual que las tres tablas de llaves de desbloqueo que
   `anonimizar.sql` vacía antes de que la copia salga del trabajo. Que el reinicio borre de verdad cada una de las 14
   tablas lo prueba CI sobre la copia sintética, donde todas tienen filas (`compare.py … reset fixture`). Con
   reinicio = `no` compara ANTES con DESPUÉS y exige `unchanged: … original tables`; sobre una copia de producción ya
   migrada conserva e informa los interruptores de producción («production's own switches, unchanged by the window: …»,
   los libros encendidos y el catálogo aprobado incluidos) y solo cuenta un cambio ocurrido en la ventana (D-058).
6. El trabajo termina y el PostgreSQL temporal desaparece con la copia.

Qué leer, en el registro del paso «Copiar, anonimizar, cargar…»:

- `reinicio hecho · respaldo ensayo …`;
- `borrado: …`: filas borradas por tabla (`orders`, `order_items`, `register_days`, `time_entries`, `stock_moves`,
  `purchase_orders`…) y `stock_items_a_cero` (cuántos insumos tenían existencias y quedaron en 0);
- `conservado idéntico: …`: menú, recetas, insumos, proveedores, personal, ingresos, ajustes, pizarra, habitaciones y
  bitácora, con huellas iguales antes y después del reinicio;
- el tiempo de cada migración (las líneas `NOTICE: … does not exist, skipping` entre una y otra son normales: cada
  migración quita antes lo que va a crear, y en una copia nueva no existe) y, en el paso siguiente, la comparación
  (también en el resumen del trabajo): `reset: 14
  tables cleared (N had rows; …), 10 kept byte for byte, N stock items at zero, N log lines (one new); then the
  migrations:` y debajo `unchanged: …`. El paréntesis dice cuántas tablas tenían filas y nombra las que no: las que el
  café nunca usó («no rows in the copy of production») y las tres de llaves que vacía `anonimizar.sql`.

En **Artifacts** (`ensayo-resultados-desechable`) quedan `resumen.json` (el resumen del periodo: cantidades y totales
por día y por medio de pago, sin nombres), `reinicio.txt` (la respuesta completa del reinicio), las fotos y revisiones
de antes, de después del reinicio y de después de las migraciones, `release-check.json` y `timings.txt`. Ninguno trae
datos de personas: solo cantidades, totales y huellas. Las cifras de `resumen.json` son las de la copia anonimizada
(los montos y las fechas son los reales; los nombres no viajan). Guarde `timings.txt`: es la referencia de cuánto
tardará cada pegado en la ventana.

Si queda en **rojo**: el mensaje en rojo dice el paso y nunca muestra datos; mándemelo tal cual. Si el paso rojo es la
comparación, cada línea `DIFFERENCE: …` es una diferencia concreta (una tabla que debía quedar vacía y no quedó, una
conservada que cambió, una migración que cambió algo): mándemelas todas. (El primer ensayo con los datos reales, el
2026-10-14, se detuvo aquí por una expectativa de la copia sintética, no por un fallo del reinicio: `order_part_lines`
no tenía filas en producción; desde esa noche eso se informa y no detiene.)
Con `el reinicio operativo se negó en PRUEBAS`, la línea `ERROR` de arriba dice el motivo, el mismo que daría en
producción (ya migrada, ya hecho, una venta reciente, una caja abierta, una tabla conservada que cambiaría): en la copia
no cambió nada. Con `la copia en PRUEBAS ya tiene migraciones`, producción ya pasó la ventana: corra el ensayo con
reinicio = `no`. Con `anonimizar.sql no sabe si estas columnas guardan datos de personas: …`, la versión trae una
columna de texto nueva: no se copió nada; es trabajo mío, no suyo.

## Qué prueba este ensayo y qué no

Lo que **sí** prueba, sobre la copia anonimizada de los datos reales (CI lo prueba además en cada cambio sobre una
copia sintética de cuatro meses y 14 534 ventas, `tests/rehearsal/run.sh`):

- que `reinicio-operativo.sql` acepta la base real tal como está hoy (o dice por qué no, con el mismo mensaje que daría
  en producción), borra lo que debe y conserva idénticos menú, recetas, insumos, proveedores, personal, ingresos,
  ajustes, pizarra, habitaciones y bitácora (que borra de verdad cada una de las 14 tablas, también las que en
  producción están vacías, lo prueba CI, donde la copia sintética las tiene todas con filas);
- que las 29 migraciones corren en orden sobre esa base, cuánto tarda cada una, y que después de ellas nada de lo que
  quedó cambió (`compare.py`, modo `reset`);
- la estructura resultante, las reglas de filas (RLS) y los permisos de `anon`, `authenticated`, `service_role` y
  `canopy_backup` después de las migraciones (`release-check.sql`: `anon_can_run`, `tables_without_rls`…), y que lo
  regulado llega apagado (la copia del reinicio es siempre de antes de la 0000; con reinicio = `no` sobre producción
  ya migrada, los interruptores de producción se conservan e informan, D-058);
- que la copia de producción se restaura con permisos idénticos a los de producción (si no, el ensayo se detiene),
  con la misma imitación de Supabase (`restore-stub.sql`) que verifica el respaldo nocturno.

Lo que un PostgreSQL local **no puede** probar; queda para la ventana y su verificación posterior
(docs/LANZAMIENTO-UNICO.md):

- **Supabase Auth** (GoTrue): los ingresos, la inscripción del código del teléfono (cierra las otras sesiones del
  mismo ingreso), el correo de recuperación, las sesiones reales de los iPads. La copia no trae `auth` (la cuenta de
  respaldo no lo lee).
- **Supabase Storage** por dentro (storage-api, los permisos `policy_grants` de supautils): en la base desechable las
  reglas de `storage.objects` las crea el superusuario del servidor temporal, que permite **más** que producción. Las
  sentencias de Storage de 0015 y 0025 son el riesgo residual; la consulta de seguimiento del 2026-10-13 confirmó que
  la cuenta de producción puede crear depósitos y reglas allí (`can_insert_buckets` y `policy_grants` verdaderos).
- La versión de **PostgREST** de Supabase y el tiempo que tarda en recargar su caché del esquema (las migraciones
  envían `notify pgrst`).
- El **SQL Editor**: cómo ejecuta un pegado y si corta por tiempo. Referencia: cada migración tardó menos de un segundo
  en el ensayo; el reinicio, unos 9 s sobre 14 534 ventas sintéticas y menos de un segundo con las 35 ventas reales
  (corrida del 2026-10-14); producción tiene cerca de una semana.
- Los permisos por defecto del rol `supabase_admin` (la copia restaura solo los de `postgres`).
- **GitHub Pages**: el dominio hanginggardencafe.com y la caché del CDN después de publicar (la verja de versión
  `canopy_schema_version` hace que una página vieja diga que necesita actualizarse, sin romper nada).
- La llave `anon` real (pública, en `website/config.js`; no cambia).
- PostgreSQL **17.6** en Supabase frente a 17 en el trabajo de GitHub (16 en la computadora de desarrollo).
- En la base desechable las migraciones corren como **superusuario** del servidor temporal. Que corren también como
  la cuenta del SQL Editor, que no lo es, lo prueba CI en cada cambio (`tests/rehearsal/as-supabase.sql`).

## Pruebas automáticas de los descuentos de Caja (0038, D-065)

No son parte del ensayo: corren con `tests/run.sh` (y en GitHub en cada cambio) sobre la base de prueba local, nunca
sobre producción. Una línea por archivo:

- `tests/sql/480_descuentos.test.sql`: las cuatro categorías con la tasa y el nombre que fija el servidor y la regla de
  la tabla que impide otra; la identificación solo por el código; Empleado con los dos códigos en una llamada, nunca
  para sí mismo ni para el dueño; Guía Turista apagada (y encendida solo en la prueba), solo con el código del dueño,
  que no abre las áreas del dueño ni toca ningún contador de PIN (ajuste 1); un código compartido no autoriza a nadie;
  la ventana anterior detrás de `pos_free_discount` y los motivos que se leen como una categoría; permisos; los datos
  viejos intactos.
- `tests/sql/481_descuentos_regla5.test.sql`: la regla 5 en sus dos mitades, caso por caso, con cada bloqueo hecho con
  5 PIN equivocados de verdad y cada cambio hecho en «Equipo»: un bloqueo temporal no detiene los descuentos (el código
  correcto de un encargado, del dueño o de un empleado bloqueado sigue sirviendo en las tres cajas, también con todos
  los encargados bloqueados a la vez, y la ventana no cuenta ni borra ningún contador de PIN); el código de una persona
  desactivada, un PIN cambiado (el anterior) o quitado, un puesto bajado, alguien sin el puesto o un código compartido
  nunca aprueba (contesta como cualquier código equivocado y cuenta solo en esa caja), tampoco una persona bloqueada y
  además revocada, ni con la fila vista un momento antes del cambio; las casillas con lista de nombres siguen la regla
  de la 0033; un PIN nuevo o quitado cierra las áreas del dueño que esa persona tenía abiertas en otras tabletas (y la
  tableta que vio el PIN ya no puede ponerle otro en «Equipo»), un bloqueo no cierra nada; una aprobación dada antes de
  desactivar a quien la dio queda registrada con su venta. Cada llamada queda anotada con los contadores de PIN y la
  huella de las aperturas antes y después.
- `tests/sql/482_descuentos_cupo.test.sql`: el descuento diario de Empleado (ajuste 3): la venta cobrada lo gasta y
  vuelve solo con una anulación válida; «Devolver el cupo del día» solo para uno que no cobró nada (y cada negativa);
  una autorización sin usar vence a los 30 minutos o se suelta (y si una venta marcada `discount_daily_twice` esperaba
  ese día, lo toma ella); cancelar o quitarlo de una cuenta sin pagos no lo devuelve por sí solo (espera «Devolver el
  cupo del día», también si la cuenta se anula después), con pagos o con un reembolso nunca vuelve; un error dentro del
  disparador no hace fallar una anulación, un pago, una cancelación ni la cocina (un error de candado sí: la anulación
  se deshace entera y se repite, `concurrency-descuentos.sh` 5).
- `tests/sql/484_descuentos_cuentas.test.sql`: el descuento en una cuenta abierta (toda la cuenta, solo antes de
  cualquier pago, nunca sobre un combo ni sobre otro descuento), el mismo pedido enviado dos veces, quitarlo sin pago y
  después de un pago (PIN de encargado), la × de la página anterior (W3), quitar un descuento tardío solo si la cuenta
  todavía lo lleva (no el que otra tableta puso después); en el ticket, una venta que no coincide queda registrada con
  una marca, nunca rechazada.
- `tests/sql/485_descuentos_cajas.test.sql`: el control de códigos equivocados («Cajas registradas en puestos», ajuste
  2): solo una caja registrada prueba códigos; tres puestos con su propia cuenta, las esperas y la detención con 12 en
  24 horas (también después de una primera detención: nunca más de 12 en 24 horas); reanudar con los topes; la llave
  del aparato después de cerrar sesión, también cuando se perdió la respuesta; los topes por persona; una persona
  bloqueada en las listas de nombres sigue autorizando en la ventana (regla 5); un texto larguísimo no cuesta más que
  uno corto (un límite de tiempo no distingue un código correcto de uno equivocado); ningún PIN, código ni llave en la
  bitácora (y quién comparte un código, solo para el dueño: un encargado no lo lee en la bitácora); una simulación de
  24 horas.
- `tests/sql/486_descuentos_informe.test.sql`: el informe `descuentos_informe`: quién lo puede leer (también el
  contador), el estado de cada descuento, lo cobrado y los productos cubiertos, los totales, las cortesías por tasa de
  IVA (solo información) y el bloque «Códigos equivocados»; el valor de lista según las líneas que quedan en la cuenta
  (una línea quitada lo baja); el descuento que conservó una cuenta al quitárselo después de un pago (valor de lista
  − descuento = cobrado); las ventas sin verificar con su estado, su caja y lo que de verdad cobraron; y que el
  informe busque las quitas después de un pago por su índice (nunca recorre todo el registro por cada aprobación).
- `tests/sql/490_descuentos_iva.test.sql`: el IVA y la contabilidad: la cortesía a ₡0 con su valor de lista (IVA 0,
  neto 0), la caja, los asientos, los reportes de IVA, la anulación y el reembolso; una venta sin verificar conserva su
  descuento real; la 0038 no toca ninguna regla fiscal.
- `tests/sql/500_reversion_0038.test.sql` (134 desde D-083): `reversion-0038.sql` (las tres funciones anteriores idénticas, ningún dato
  borrado, la 38 fuera del registro) y la 0038 aplicada otra vez (las cajas vuelven con sus puestos, llaves y cuentas).
  Desde D-083 comprueba también que el encabezado de `reversion-0038.sql` dice el `migrations_missing` que da
  `release-check.sql` (`[38 … 47]`); lo mismo la 450, la 470, la 520 y la 525 con los de la 0036, la 0037, la 0039 y
  la 0040 (41, 74, 59 y 28 comprobaciones). Con los encabezados de antes, las cinco fallan.
- `tests/sql/concurrency-descuentos.sh`: con dos conexiones a la vez, en una base propia: diez códigos equivocados
  simultáneos de una caja (se prueban exactamente tres); con los candados de los puestos ocupados, una caja detenida,
  un aparato sin registrar y otro puesto contestan igual; ningún bloqueo mutuo entre la ventana, `pin_lock_clear` y dos
  cajas; el único que queda (`tab_remove_item` contra un descuento en la misma cuenta, con el mismo código de
  encargado) termina una de las dos llamadas con 40P01, que se deshace entera, y el segundo intento pasa; una anulación
  toma el candado del empleado antes que el inventario; un PIN nuevo, un puesto bajado o una desactivación que se guarda
  en «Equipo» mientras se revisa el código de esa persona no deja aprobar nada (cuenta como código equivocado). Lo corre `tests/run-sql.sh` después de los archivos SQL cuando
  no se le da un patrón.
- `tests/e2e/specs/400_descuentos.spec.js`: la ventana «Aplicar descuento» en una caja registrada: su diseño fijo en
  cuatro tamaños de pantalla y en los dos idiomas, cada mensaje de su línea a 360 × 640, los códigos (solo puntos,
  nunca guardados ni enviados vacíos), los cuatro descuentos de punta a punta (el ticket, el total, la venta ligada en
  el servidor), Guía Turista apagada, nunca dos descuentos, las líneas fijas, una cuenta, una recarga, y el ajuste 1:
  el código del dueño para una cortesía no abre nada.
- `tests/e2e/specs/401_descuentos_cuentas.spec.js`: los descuentos en cuentas («Cobrar después»): toda la cuenta,
  quitarlo sin nada pagado y después de un pago, «Devolver el cupo del día», un encargado que es el beneficiado, una
  parte pagada en otro aparato, la cortesía a ₡0, una cuenta cobrada, anulada y cancelada, y respuestas perdidas o
  lentas; el cupo de Empleado sigue usado hasta una anulación válida o la devolución de un encargado (ajuste 3); y un
  interbloqueo (40P01) en una cuenta: autorizar, × y «quitar uno» se mandan una vez más tras una espera corta y pasan;
  dos seguidos muestran el error de siempre sin cambiar nada. También: después de Cancelar, el segundo intento va sin
  códigos; una cuenta cuya respuesta se perdió no recibe un intento nuevo mientras su repetición no tenga respuesta;
  una respuesta tardía en una tableta no quita el descuento que otra tableta puso en la misma cuenta; lo tocado para
  una cuenta que se cerró no se suma a un pedido con descuento; y «Devolver el cupo del día» sigue a mano con más de
  40 filas nuevas en la bitácora.
- `tests/e2e/specs/402_descuentos_cajas.spec.js`: las cajas registradas (ajuste 2): registrar un aparato en la
  Bitácora, la llave que lo trae de vuelta a su puesto sin PIN, la línea de «¿Qué dispositivo es este?», la cuenta de
  códigos equivocados de cada puesto (las esperas, la detención, reanudar), la regla 5, los topes por persona
  («Reemplazar con este dispositivo»), cada texto de estado y de espera a 360 × 640, que una persona en una tableta
  no pueda detener los descuentos de las demás cajas, la alerta del café con su propia hora y cuenta, y la respuesta
  perdida de la vuelta por la llave o de «Registrar este dispositivo»: la página lo marca pendiente (sin PIN ni
  llave), pregunta otra vez, guarda la llave nueva y el próximo ingreso vuelve al mismo puesto.
- `tests/e2e/specs/403_descuentos_informes.spec.js`: los descuentos en los informes, los libros y el inventario: lo
  escrito (la empresa del guía) queda como texto en Ventas, la bitácora y los CSV; «Descuentos por categoría» con sus
  resúmenes, la línea de las cortesías por tasa de IVA y cada estado; lo que ve el contador; los dos ajustes en Inicio
  (Guía Turista apagada, con su candado); una venta sin verificar con su caja y su día de Costa Rica (una venta a las
  18:30 no pasa al día siguiente), y lo que de verdad cobró una venta sin verificar anulada o cancelada (₡0); un
  informe que no responde a tiempo lo dice en Ventas y en el paquete del contador (`descuentos-NO-INCLUIDO.txt`); y
  una venta con descuento y una cortesía frente a la misma venta sin descuento: los mismos movimientos de inventario,
  el cierre de caja (la cortesía como «otro» en ₡0), el asiento diario todavía apagado (A-07) y el IVA sobre el monto
  con descuento.
- `tests/e2e/specs/404_descuentos_red.spec.js`: los descuentos con mala red, sin conexión y en carreras: sin conexión
  la ventana se niega y nada se aplica; una venta guardada sin conexión con su descuento sube ligada (también tras una
  recarga) y nunca se suelta; una respuesta perdida se pregunta otra vez con el mismo número de solicitud, y si se
  pierden las dos la aprobación se suelta por ese número; dos cajas a la vez con Empleado para la misma persona (una
  sola aprobada); una anulación en Pedidos devuelve el día; un intento mandado dos veces a la vez da la misma
  aprobación; una respuesta lenta que llega después de Cancelar nunca llega al ticket; y sin descuento la Caja vende
  con y sin conexión como antes, y el servidor nunca rechaza dinero cobrado. También: dos pestañas de la Caja en el
  mismo aparato nunca sueltan el descuento vivo de la otra, y un pedido «Cobrar después» cobrado en el aparato imprime
  el nombre de su categoría.

Las pruebas SQL corren en el servidor local con el idioma `C.UTF-8`; GitHub usa `postgres:17`, que ordena el texto en
`en_US.UTF-8` (otro orden para `_`). Para correrlas igual que GitHub, en un servidor propio de prueba:
`CANOPY_PG_DIR=/tmp/canopy-test-pg-en CANOPY_PG_PORT=55433 CANOPY_PG_LOCALE=en_US.UTF-8 tests/run-sql.sh` (las listas
que comparan las pruebas van en orden de bytes, `collate "C"`; `tests/lint.sh` regla 16 lo revisa en
`release-check.sql`).

En el ensayo de CI (`tests/rehearsal/after-window.sql`), el día después de la ventana con la 0038: la ventana anterior
con el ajuste encendido, un motivo que se lee como categoría rechazado, una caja registrada, un descuento de categoría
cobrado tarde (con su marca) y el ajuste apagado y encendido con las dos herramientas del dueño; `compare.py` espera
`pos_free_discount` encendido y `pos_discount_guia` apagado.

## Pruebas automáticas de Proveedores (0039–0040, D-067)

No son parte del ensayo: corren con `tests/run.sh` (y en GitHub en cada cambio) sobre la base de prueba local, nunca
sobre producción. Una línea por archivo (entre paréntesis, las comprobaciones de la última corrida completa, 2026-11-07):

- `tests/sql/510_proveedores_catalogo.test.sql` (70): los proveedores y el catálogo de cada uno: un proveedor elegido
  para un artículo, también desde la página de Inventario publicada, siempre tiene su fila en el catálogo y guardar el
  artículo nunca falla por eso; editar un proveedor por partes con el antes y el después en la bitácora; dos proveedores
  activos con el mismo nombre, no; el SINPE aparte, solo con puesto de dueño o la puerta de los libros, anotado; el precio
  habitual cambia solo por `proveedor_producto_guardar` (el precio del artículo se queda); un artículo nuevo con su primer
  proveedor; el preferido; un pedido repetido no duplica; los números solo como números.
- `tests/sql/511_proveedores_pedidos.test.sql` (76): los borradores (uno abierto por proveedor, con su versión: un
  segundo aparato nunca guarda encima del primero) y los pedidos creados con lo marcado (el servidor cuenta las unidades:
  2 cajas de 12 → 24), el precio por unidad guardado dos veces (el esperado y el del pedido), el borrador usado en la
  misma transacción; un pedido repetido o un borrador viejo nunca hacen un segundo pedido; editar antes y después de
  recibir con su versión y su historial; cancelar, cerrar lo pendiente, confirmar, asignar proveedor; lo que escribe
  directo la página publicada sigue funcionando, mueve la versión y nunca toca las columnas nuevas.
- `tests/sql/512_proveedores_recibir.test.sql` (73): recibir como encargado: lo que trajo cada entrega por línea, junto
  a su movimiento; 2 cajas de 12 suman 24; entregas completas y parciales (10 pedidas, 6 y después 4); una entrega nunca
  suma dos veces (un reintento, otro aparato con una versión vieja, la página publicada y la nueva sobre el mismo
  pedido); más de lo pedido solo si el encargado lo dice; un precio distinto se registra y se lista mientras el precio del
  catálogo se queda; el total de la entrega es lo que asentaron los movimientos; una entrega mal recibida se corrige con
  una nueva, nada se borra; una entrega después del cierre de la caja entra en el asiento del día; la bitácora de cada
  entrega guarda lo pedido, lo recibido antes, lo recibido ahora y lo que falta, y la línea del pedido sigue diciendo lo
  pedido.
- `tests/sql/513_proveedores_turnos.test.sql` (94): «Recibe en este aparato»: una persona en turno recibe sin PIN en la
  llamada de recibir, con una sesión que el servidor revisa cada vez (escribió su propio PIN, con «Estoy en turno aquí» o
  en «¿Quién cobra?» de la Caja del mismo aparato, en ese inicio de sesión, durante su turno abierto); deja de servir al
  marcar la salida, a las 16 horas, en otro ingreso, en otro inicio de sesión del aparato (hasta que `turno_estado` la
  mueve y cambia la llave), con un PIN nuevo o una desactivación; una sola persona por inicio de sesión; lo que puede
  hacer quien está en turno (recibir, nunca más de lo pendiente, sus precios nunca se registran; avisar lo que llegó de
  más y que no llega el resto) y nada más: no puede borrar ni cambiar la entrega que registró ni sus movimientos; y los
  15 minutos (§5, la corrección del dueño del 2026-11-07): el PIN vale hasta el minuto 15 (justo a los 15, «idle» con el
  nombre y sin llave en las listas, al abrir un pedido y al recibir; nada se registra; la sesión no termina, el mismo
  PIN la reemplaza), cada entrega lo extiende 15 minutos desde ella, «idle» se contesta antes que «moved» (un inicio de
  sesión nuevo no hereda una sesión vencida), y el PIN de «¿Quién cobra?» de la Caja cuenta solo dentro de esos 15
  minutos («confirm» con el nombre y sin sesión si es más viejo; la sesión que abre cuenta desde el PIN de la Caja).
- `tests/sql/514_proveedores_pagos.test.sql` (172): facturas y pagos: SINPE con su número obligatorio y una sola vez para
  todos los proveedores (también escrito de otra forma), tarjeta con referencia opcional y la pregunta por un pago casi
  igual; todo pago pasa por la 1160 y se aplica a las facturas (Dr 2101 / Cr 1160) solo en las llamadas explícitas;
  antes o después de recibir y de la factura, parcial o total: Pendiente / Parcialmente pagado / Pagado; más del saldo
  solo con puesto de dueño y motivo; la recepción con pago de la página publicada sigue funcionando con un pago sin
  aplicar; los retiros de la gaveta de esa página se documentan con la factura y cuentan como pagados; las anulaciones
  revierten y no borran; el libro cuadra (2101 y 1160); un pago, antes o después de recibir, no mueve el inventario; con
  la caja abierta, una entrega de quien está en turno, un SINPE, una tarjeta, una factura y una corrección no cambian la
  caja ni sus movimientos («No modificar cajas abiertas»); `consistency-check` cuenta una corrección o un pago que apunta
  a algo que no existe; la cuenta 1160 es de activo, activa, con sus dos mapeos, y no se ofrece como cuenta de una
  factura (§9); y las guardas del servidor en toda ruta de pago (§10, la corrección del dueño del 2026-11-07): el
  «Registrar pago» de Contabilidad después de un SINPE de Proveedores aplica primero ese SINPE y niega el total completo
  («más de lo que se debe», con lo aplicado), el resto pasa y el reintento es «repeat»; un número SINPE vivo de
  Proveedores se niega en un pago por banco de Contabilidad escrito de cualquier forma (no uno anulado, no una tarjeta,
  no una clave de menos de 4 letras) y en el pago por banco de un gasto; la ruta de la página de Inventario anterior
  (`po_receive_and_settle` → `po_receipt_settle` → `supplier_payment_save`) con un SINPE adelantado niega el total y no
  guarda nada (ni la entrega), o paga una sola vez lo que queda; los dos disparadores sobre filas directas (una
  asignación o una aplicación por más del total o del monto, también al editarla o al apuntarla a otro pago; una
  anulada deja lugar); el libro cuadra y la 1160 es lo no aplicado después de todo.
- `tests/sql/515_proveedores_alertas.test.sql` (17): las alertas usan la regla y los niveles de `inventory_stats(30)`
  (agotado, bajo, por acabarse; punto de reorden, nivel par, el uso en los días de entrega), apuntan al catálogo del
  proveedor preferido (la presentación más chica) y nunca vuelven a sugerir lo que ya está pedido a cualquier proveedor
  («Ya pedido» con sus números); solo para encargados; `inventory_alerts` no cambia.
- `tests/sql/516_proveedores_lecturas.test.sql` (67): quién puede llamar qué y qué lee cada uno: cada función nueva con
  los derechos del dueño y su ruta de búsqueda fija, ninguna para un visitante ni para PUBLIC, las internas para nadie;
  las tablas nuevas cerradas; una tableta sin áreas abiertas, quien está en turno frente a lo de encargados, y el
  contador frente a pedidos y catálogo reciben `locked`; lo que lee quien está en turno tiene exactamente las claves que
  necesita para recibir (sin montos, contactos ni SINPE); los encargados leen los montos, el SINPE (las notas de pago
  solo en la puerta de los libros) y el historial; una página no puede escribir ni borrar entregas ni movimientos (un
  visitante ni siquiera los lee); «Consultar historial»: la ficha lista primero lo abierto y después los 30 pedidos
  recibidos o cancelados más nuevos, y «Ver más» trae los demás, cada uno una vez, también con dos pedidos del mismo
  momento justo en el borde de una página; las 79 funciones nuevas (28 que llama una página, 51 internas);
  `turno_estado` dice hasta cuándo vale el PIN (`fresh_until`).
- `tests/sql/517_proveedores_saldo_favor.test.sql` (41): lo que corrigió la revisión independiente sobre permisos y
  dinero: cambiar el SINPE pide el PIN de alguien con puesto de dueño en la misma llamada (un PIN equivocado cuenta, uno
  bloqueado se niega, el que se anota es quien escribió el PIN); un «¿Quién cobra?» de antes de marcar la entrada, o de
  antes de un cambio de PIN, no abre «Recibe en este aparato»; nada deja dinero a favor del café sin el nivel de dueño
  (cancelar un pedido pagado, bajarle cantidades, cerrar lo pendiente, recibir y cerrar, corregir una entrega a menos):
  un encargado recibe `credit_needs_owner` con el monto y no cambia nada, el dueño sí puede.
- `tests/sql/518_proveedores_revision.test.sql` (104): el resto de la revisión, por secciones: quien está en turno nunca
  lee el correo del dueño («Dueño»); una línea muestra la presentación de un producto del catálogo solo si es de su mismo
  tamaño; una entrega con un número ya usado y la versión de ahora se niega («changed», `receipt_used`), el reintento de
  verdad es un «repeat»; un pedido nunca se abre otra vez por un número viejo mientras hay un borrador más nuevo
  (`stale_request`), ni se crea sin la versión del borrador abierto; una entrega de la página anterior se corrige por su
  única línea de ese artículo y una corrección a menos no pasa de lo que trajo esa entrega; una factura de Contabilidad
  lleva con su entrega la corrección de Proveedores sin factura; la bitácora de Proveedores en la Auditoría de
  Contabilidad; `consistency-check` cuenta solo un pago que podría ir ya a una factura abierta; una factura de dos pedidos
  no cuenta dos veces un pago; el saldo a favor no cuenta pedidos pagados sin entregar; un retiro de la gaveta de más se
  niega con su monto; las facturas en dólares se redondean antes de convertir; un SINPE ya usado en un gasto de
  Contabilidad tampoco se registra (y al revés, desde la corrección del dueño, el servidor niega en el «Registrar pago»
  de Contabilidad y en el pago por banco de un gasto un número SINPE vivo de Proveedores: 514 §10); una factura de una
  entrega nunca se lleva la corrección de otra entrega del mismo
  pedido (sin 5103 falso; esa entrega se sigue pudiendo corregir y su factura lleva su corrección); una factura de dos
  pedidos pagada por completo deja a los dos «pagado», también cuando el pago de uno pasaba su parte, y un encargado no
  puede pagar otra vez; una entrega de la página anterior se lee en las presentaciones de su línea.
- `tests/sql/520_reversion_0039.test.sql` (58; 59 desde D-083): `reversion-0040.sql` y después `reversion-0039.sql`: cada una se niega
  si su migración no está aplicada o si hay una posterior; juntas quitan las 79 funciones y los 9 disparadores nuevos,
  devuelven `supplier_invoice_save`, `supplier_payment_save` y `expense_pay` a sus textos exactos de la 0025, la 0029 y
  la 0035 y nada más, no borran datos (las siete tablas con sus
  filas, columnas, reglas, índices, los mapeos de la 1160 y la regla de pagos ampliada quedan) y sacan la 40 y la 39 del
  registro; la página de Inventario publicada funciona como antes; la
  0039 y la 0040 se aplican otra vez como la primera vez, sin tocar ninguna fila de las tablas de siempre (solo copian a
  las tablas nuevas lo que la página publicada hizo mientras tanto, y nunca una presentación que el dueño cambió). Dos
  veces.
- `tests/sql/525_reversion_0040.test.sql` (27; 28 desde D-083): `reversion-0040.sql` sola: quita las 23 funciones y los dos disparadores de la 0040,
  devuelve `supplier_invoice_save`, `supplier_payment_save` y `expense_pay` a sus textos de la 0025, la 0029 y la 0035 y
  nada más (las 56 de la 0039 siguen funcionando), no borra datos (los pagos registrados y aplicados, sus asientos, la cuenta
  1160, los mapeos y la regla ampliada quedan), Contabilidad sigue viendo los pagos aplicados; la 0040 se aplica otra vez
  igual. Dos veces.
- `tests/sql/530_recuperacion_interrupcion.test.sql` (44; 55 desde D-083): `supabase/tools/recuperacion-interrupcion.sql`, el informe de solo
  lectura del dueño para después de un corte del servicio (D-071). Con un corte armado (ventas normales, un silencio de más
  de 18 horas, tres ventas guardadas en dos cajas que suben después, la caja de ese día cerrada y asentada antes de la
  última, un turno sin salida, un respaldo fallido y uno bueno) devuelve una fila con una celda de JSON válido y sus ocho
  partes en orden; dice «solo_lectura: on» y v3; fecha el corte, lista las ventas guardadas con su recibo, marca el día
  asentado al que le falta una venta, el turno abierto y el respaldo fallido; no muestra PIN ni correos; después de sus
  tres líneas de ajuste toda escritura se rechaza (también `acct.post_day`); y no cambia ninguna tabla (conteo y md5 de
  todas, antes y después). Corre con la zona horaria y el formato de fechas de la sesión cambiados.
- `tests/sql/concurrency-proveedores.sh` (30): con dos conexiones a la vez, en una base propia: dos aparatos reciben la
  mitad del mismo pedido con la misma versión (una entrega se registra, la otra contesta «changed»; el inventario sube
  una vez); el mismo pago enviado dos veces a la vez (un solo pago); dos pagos con el mismo SINPE para dos proveedores
  (uno solo; el índice único es la última defensa); un pago y una entrega del mismo pedido, y una entrega y una venta de
  los mismos artículos, en los dos órdenes (los dos terminan, sin bloqueo mutuo); una factura y una corrección de su
  entrega, en los dos órdenes (la corrección espera y contesta «invoiced», o termina primero y entra en la factura); una
  entrega cuyos artículos tiene tomados una venta contesta «busy» sin registrar nada, la venta pasa, y la entrega pasa al
  intentarla otra vez; el «Registrar pago» por banco de Contabilidad del total de una factura y un SINPE de Proveedores
  para ese mismo pedido en el mismo instante (los dos terminan; la fila del proveedor los ordena: uno paga y el otro se
  niega, «más de lo que se debe» o «más del saldo»; la factura nunca recibe más de su total, el proveedor nunca cobra
  dos veces, nada queda sin aplicar, el libro cuadra, sin bloqueo mutuo). Una sincronización que nunca ocurrió cuenta como falla. Lo corre `tests/run-sql.sh` después de
  los archivos SQL cuando no se le da un patrón.
- `tests/e2e/specs/410_proveedores_centro.spec.js` (10): el centro en la tableta del café con el PIN de un encargado: las
  alertas arriba, los proveedores con sus avisos, la búsqueda y los filtros, añadir, editar, el SINPE, desactivar; las
  alertas de Inicio y de Inventario abren al proveedor preferido con el artículo marcado en dorado y sin la casilla
  marcada; «Asociar proveedor»; las pestañas viejas de Inventario llevan aquí; las seis alertas del centro son las más
  urgentes (un agotado nunca queda escondido detrás de «Ver todas»); «Editar» en cada tarjeta del centro abre la ficha
  con «Editar proveedor» abierto (allí está «Desactivar»; el contador ve solo el SINPE), sin volver a abrirse al recargar
  y sin tapar el nombre a 360 px.
- `tests/e2e/specs/411_proveedores_pedir.spec.js` (16): pedir con casillas (marcar, desmarcar, cantidades, el total en
  vivo, «+ Producto nuevo» sin perder lo marcado, «Crear pedido» con un toque doble hace un solo pedido, 2 cajas de 12
  son 24 unidades); el borrador que se guarda solo (vuelve al recargar, otro aparato abre el del servidor, un aparato
  viejo recibe «changed» y puede tomar el otro o unir); dos aparatos sobre el mismo borrador («Crear pedido» apagado
  mientras se ve el aviso); una respuesta perdida al crear (el pedido nuevo nunca abre el viejo); cambiar de aplicación
  y volver sin un conflicto falso; un producto retirado del catálogo sale del borrador con su aviso; la cantidad sugerida
  de una alerta se reemplaza con la primera tecla (también con el teclado de la tableta), nunca «62»; «Repetir último
  pedido» y «Duplicar»; un pedido solo con el teclado; un guardado del borrador cuya respuesta se perdió y un cambio
  más después: nunca «se cambió en otro aparato» ni vuelve lo que se desmarcó; cada fila con su presentación y su precio
  habitual, y una sin precio habitual que pide el precio; buscar por nombre, por el código del proveedor y por la
  presentación; la cantidad habitual y la del último pedido como sugerencia; el tiempo de un pedido habitual con
  «Repetir último pedido» (3 toques, unos 0,35 s de máquina) y marcando uno por uno (6 productos y 2 cantidades: 10
  toques y una tecla, menos de 1 s de máquina).
- `tests/e2e/specs/412_proveedores_documento.spec.js` (6): el documento del pedido: «Pedido Nº n» y sus estados;
  Copiar (proveedor, productos, cantidades, nota; sin precios, personal, SINPE ni datos internos), PDF (un PDF real: sus
  bytes, su texto, sus páginas) e Imprimir (A4: una página para un pedido corto, ninguna en blanco después de uno largo,
  nada de la página alrededor; el título del PDF se lee bien con tildes, «Ñ» y comillas); editar antes y después de una
  entrega parcial (el historial); «changed» desde otro aparato; cancelar; cerrar lo pendiente; Pedidos → Historial con
  los recibidos y los cancelados, y «Ver más» con más de 30 (sin repetir ni saltar ninguno).
- `tests/e2e/specs/413_proveedores_recibir.spec.js` (15): una persona en turno recibe sin otro PIN («Estoy en turno
  aquí» una vez, o «¿Quién cobra?» de la Caja en el mismo aparato, sin ningún PIN aquí); «Todo recibido correctamente» de
  un toque (2 cajas de 12 → +24); una entrega parcial (6 de 10, después las 4); el precio visto se anota y nunca se
  registra, el del catálogo se queda; lo que llegó de más se anota, no entra; sin sesión, solo la guía; el formulario
  viejo de otro aparato recibe «changed» (nada dos veces); una sola persona por aparato («¿No es usted? Cambiar»);
  «Salir de este aparato» (y no vuelve sola al recargar aunque la Caja siga con su cajero); una entrega guardada cuya
  respuesta se perdió («Su entrega anterior ya quedó guardada…»); un formulario escrito y dejado («Volver», «Salir de
  este aparato») no impide que la tableta se actualice; el contador nunca ve «Recibir»; «Recibe: el dueño» en español;
  un periodo de pago aprobado tiene su texto; lo que escribió una persona no pasa al formulario de otra (un encargado
  que abre las áreas después, otro empleado); corregir una entrega de la página anterior se lee en cajas («registrado
  1 × caja de 12») y −1 devuelve una caja; las correcciones de un encargado como registro nuevo; después de una entrega
  parcial, «Pedidos abiertos» con «Parcialmente recibido» y lo pendiente, y «Parcialmente recibidos: 1» en el centro; el
  tiempo de una entrega correcta (2 toques, unos 0,2 s de máquina); los 15 minutos (la corrección del dueño): pasados
  en el mostrador sin su PIN ni una entrega, «Recibir» se niega y se pide el PIN de la misma persona (su nombre ya
  elegido, solo el PIN; vuelve al pedido con la cantidad escrita y la barra con la hora nueva); un PIN de hace 10
  minutos dice en la barra hasta cuándo vale, y la entrega registrada lo corre 15 minutos desde ella; 15 minutos quietos
  después de esa entrega, la lista misma lleva a «¿Quién recibe?» con su nombre elegido.
- `tests/e2e/specs/414_proveedores_pagos.spec.js` (15): SINPE sin su número se rechaza, el mismo número dos veces
  también (con espacios o guiones); tarjeta con referencia opcional; parcial → «Parcialmente pagado», total → «Pagado»;
  un pago antes de recibir que la factura aplica («Registrar factura» con «13 %» y «Sin IVA»); más del saldo: rechazado
  para un encargado, el dueño lo registra a favor con un motivo; un pago con tarjeta igual al anterior pregunta primero;
  un pago anulado por la puerta de los libros; quien está en turno nunca ve dinero; lo entregado en otro aparato hace un
  momento aparece en Pagos y en las ventanas de pago y factura; una factura en dólares nunca toma el monto en colones
  (ni al cambiar de moneda ni al marcar entregas); una factura escrita vuelve con su número, sus entregas marcadas y
  sus montos después de un ingreso vencido; una corrección de Proveedores aparece dentro de la entrega que corrige y va
  en su factura; en Contabilidad, «Nueva factura» cuenta esa corrección con su entrega (sin diferencia falsa) y la
  tarjeta del proveedor nombra sus pagos en español; Contabilidad aplica primero lo pagado en Proveedores (en una
  factura y antes de un pago, que se vuelve a abrir con lo que falta), no registra nada si no puede revisarlo y lo dice,
  y sin la función de la 0040 registra pagos y facturas como antes; anular ahí un pago aplicado desde Proveedores
  pregunta primero; bajo el número SINPE, que no es una verificación del banco; y las guardas del servidor (la
  corrección del dueño): con un SINPE de Proveedores registrado y la factura guardada por SQL, el «Registrar pago» del
  total lo niega el servidor aunque la página no haya podido aplicar nada antes (como una página de antes de esta
  versión): se vuelve a abrir con lo que falta y el resto se registra una vez; un pago por banco cuya referencia es ese
  número SINPE (otras letras, un espacio) se niega y no se registra nada, con su propio número pasa; igual en el pago
  por banco de un gasto a crédito.
- `tests/e2e/specs/415_proveedores_aparatos.spec.js` (6): sin internet, «Sin conexión…» y nada se pierde (una entrega y
  un pedido salen cuando vuelve la conexión); un ingreso vencido muestra el ingreso y lo escrito vuelve después (nunca el
  PIN); al cerrarse las áreas de dueños todo lo de encargados sale de la pantalla; un teléfono (360×740), una tableta
  (820×1180) y una computadora (1280×860): sin desplazamiento lateral, botones de 44 px (también la «×» del editor del
  pedido); en la pantalla táctil, los toques reales (marcar, «+», el teclado numérico, «Todo recibido correctamente»);
  el PIN de la Caja (la corrección del dueño): en un aparato cuya Caja tiene a la cajera con su PIN en «¿Quién cobra?»
  de hace 15 minutos, Proveedores se lo vuelve a pedir con su nombre ya elegido; con el PIN de hace 5 minutos, sin PIN
  aquí y la barra dice hasta cuándo (ese PIN + 15 minutos); la entrega sin PIN corre sus 15 minutos desde ella.
- `tests/e2e/specs/160_purchasing.spec.js` y `290_receive.spec.js`: las compras y la recepción de antes (0012, 0029), ahora
  por Proveedores; `300_recipes` y `340_pin_autofill` ajustadas (la recepción en Existencias; las casillas de PIN nuevas).

En el ensayo de CI (`tests/rehearsal/after-window.sql`, paso 5b), el día después de la ventana con la 0039 y la 0040: la
página de Inventario publicada crea un pedido directo y lo recibe con `po_receive_and_settle` y un pago por banco mientras
el proveedor tiene un pago de Proveedores sin aplicar (el servidor aplica primero ese pago a la factura y niega el pago
del total completo sin guardar nada, ni la entrega; el encargado paga lo que se debe después); otro pedido de esa página pagado con un retiro de la gaveta, que
documenta la factura registrada en Proveedores (S/N); el camino nuevo: un segundo proveedor para un artículo, un pedido
de 2 cajas de 12, recibido por una persona en turno con «Recibe en este aparato» (+24), su factura y su pago por SINPE →
«Pagado»; y la salida de esa persona termina su sesión. `compare.py` exige las ocho revisiones de Proveedores de
`consistency-check.sql` en 0 ese día, y cuenta `work_sessions` entre las tablas de llaves que `anonimizar.sql` vacía.
Las páginas de la versión publicada hoy (la línea `live-build` de `tests/rehearsal/LIVE_PAGES`: el gh-pages `66cb289` de
`v2026.11.10-1`) se prueban sobre la copia con todas las migraciones (hoy de la 0000 a la 0047), y otra vez sobre la
copia del reinicio (`tests/rehearsal/reset-pages.sh`): 14 pruebas, de las que 10 aplican a esa versión (las 3 de la
ventana de descuentos vieja y la pestaña «Pedidos» dicen «nada que revisar»: esa versión ya usa Proveedores), con sus
páginas propias (Proveedores, Contabilidad, Pantallas, la de don Gabriel); y la página nueva sobre el café vacío
(`tests/rehearsal/reset-pages/`). A mano, con `LIVE_PAGES_BUILD=antes`, las de `77a5fb1` (v2026.11.04-1, de antes de las
reglas), donde la pestaña «Pedidos» sí aplica (11 de 14). Sin `LIVE_PAGES_SHA` ni `LIVE_PAGES_BUILD`, `live-pages.sh`
corre solo la línea `live-build` y se niega a correr otra versión; con `--dry-run` dice cuál correría, sin bajar ni
correr nada (lint 23; segunda enmienda a D-083). *Corregido en la enmienda a D-083 (jueves 10 de diciembre):* hasta
entonces el ensayo corría `77a5fb1`, que ya no está publicado desde `v2026.11.08-1`; las «páginas en vivo 14 y 14» de
las corridas anotadas abajo antes de esa enmienda son las de `77a5fb1`, salvo la revisión a mano contra `66cb289` de la
integración de las versiones 5 y 6. *Corregido en la segunda enmienda a D-083:* este párrafo decía «sobre la copia con
la 0040»; el ensayo aplica todas las migraciones antes de probar las páginas.

## Pruebas automáticas de las ventas en papel (versión 0 del plan del corte, 0041, D-072)

No son parte del ensayo: corren con `tests/run.sh` sobre la base de prueba local y la imitación local de Supabase (`tests/e2e/gateway.js`), nunca sobre producción. Una línea por archivo; entre paréntesis, las comprobaciones de la última corrida (2026-12-09).

- `tests/sql/540_ventas_papel.test.sql` (128): la migración 0041, ventas en papel con su fecha real (D-072). Todo es relativo a hoy: la ventana son los últimos cuatro días del mes anterior (un día con la caja abierta, uno con la caja cerrada y asentada, uno sin caja, uno con una venta de la caja). Comprueba:
  - El interruptor: sale apagado. Solo lo mueven el dueño con el código o el contador, con el nombre del contador, la fecha de la aprobación (no futura ni anterior al primer día permitido, tampoco 1900) y como mucho 28 días seguidos, todos antes de hoy (el primero a lo sumo 92 días antes de hoy: a los 93 se niega con `range_too_old`, a los 92 se acepta; prueba agregada el 9 de diciembre al integrar las versiones 1 y 4); cada cambio queda en la bitácora; la tableta del café lee «contador», sin correo ni dónde consta.
  - El PIN del encargado: un PIN equivocado cuenta; con 5, el PIN correcto también espera; alguien del equipo que no es encargado no aprueba.
  - Las negativas, sin escribir nada: hoy, un día futuro, fuera de la ventana, un número sin su día, un número no válido, una hora no válida, dólares, una línea en ₡0, sin productos, un total distinto y un día con la caja abierta.
  - Una nota del día cerrado: su día y hora reales; las marcas `late_sync`, `after_close`, `operator_unverified` y `paper_sale`; sin cocina; sin efectivo recibido; IVA 460 de 4000; su fila con quién cobró, digitó y aprobó; la bitácora.
  - El inventario: el café y la leche salen a la hora de la venta, con la receta y el costo de esa hora. Esto también vale con una receta y un costo cambiados después de la venta. La leche que un conteo posterior ya había encontrado vuelve con un ajuste de hoy, al costo del conteo.
  - Nunca dos veces: la misma nota, «p.. - 1» y el mismo número en otro día responden «ya estaba»; la nota no se cambia ni se borra.
  - Las parecidas, sin registrar nada mientras pregunta. Se pide confirmar:
    - con una venta de la caja con el mismo total y forma de pago a media hora (a dos horas, no);
    - con otra nota de ese día igual a 20 minutos;
    - con el mismo número y otra letra mientras la primera está en pie (confirmada, entra y queda en la bitácora con lo que se mostró);
    - con una venta de Caja del día siguiente con los mismos productos, total y forma de pago (con otros productos, no);
    - con «Nota P..-007» y «..-008» en «Nombre o mesa».
  - La opción A con el número exacto: se niega hasta que esa venta se anula.
  - Lo que lee la página: los días con su caja, sus asientos, `books_ok`, `before_ledger` y el papel aparte del sistema; la apertura en la bitácora.
  - Asentar la ventana: con el mes abierto, cada día en su fecha (ajuste tardío con efectivo, IVA, ingreso y costo del café y la leche en su día; el ajuste del conteo en «conteos y ajustes» de hoy). Con el mes cerrado, con fecha de hoy. Se puede reabrir.
  - Anular con motivo: la venta queda anulada; lo devuelto lleva la hora y el costo de la venta, y lo que el conteo ya había visto se compensa; el número queda usado y la nota corregida entra con letra; la existencia queda como se contó (también anulando después de un conteo y registrando la corregida).
  - Quien cobró puede haber dejado el equipo.
  - «Asentar desde … hasta …» (`papel_asentar`): niega un día anterior al primer día de los libros, nombrándolo; solo días pasados; el café no asienta.
  - Cada negativa con el PIN correcto queda en la bitácora con su motivo y en orden; las de PIN no.
  - Los permisos: nunca anon; las tablas con RLS y sin lectura directa.
- `tests/sql/545_reversion_0041.test.sql` (25; 26 desde D-083): `reversion-0041.sql` sola, dos veces. En el árbol integrado revierte antes la 0043 y la 0042.
  - Se niega con una migración posterior.
  - Deja el interruptor apagado, con su última aprobación y una línea en la bitácora.
  - Quita exactamente 13 funciones y el disparador del inventario.
  - No cambia ningún registro del negocio (las notas, sus ventas, el inventario), y las tablas siguen protegidas.
  - Con la 0041 revertida (la 0047, la 0046, la 0045, la 0044, la 0043 y la 0042 antes): `release-check.sql` da `migrations_missing` = `[41, 42, 43, 44, 45, 46, 47]`, las seis funciones de las páginas y las siete de la 0046; Caja trata la venta como cualquier venta de un día pasado; Contabilidad la asienta.
  - La 0041 se aplica otra vez igual: empieza apagada y no registra hasta encenderla, y sigue sabiendo la nota registrada.
- `tests/sql/550_ventas_papel_herramienta.test.sql` (41; 45 desde D-083; 53 desde su enmienda; 73 desde la segunda enmienda; 79 desde la revisión de su integración): `supabase/tools/ventas-papel.sql`, tal como se entrega, dentro de una transacción de solo lectura. El escenario: la ventana encendida, cuatro notas (una anulada, una confirmada como otra venta que una parecida), dos negadas y una parecida sin confirmar, un día asentado antes de la última nota, dos ventas de Caja con un número de nota en «Nombre o mesa», y ventas de Caja que subieron tarde, después de registrar notas de su día. Desde la enmienda a D-083, también: una nota anulada parecida a una de esas ventas, una nota registrada después de que la venta subió (confirmada como otra venta), y ventas que subieron tarde pero no cuentan (anulada, devuelta, cancelada, sin pagar). Desde la segunda enmienda, un tercer día: una venta y una nota de los mismos productos, total y forma de pago a cinco horas, que la página no muestra; trece ventas iguales y una nota, la página muestra 12 y el encargado confirma; una venta que llega entre la lista y la confirmación; una venta mostrada para una nota cuya hora el encargado corrige antes de registrarla; y una cuenta pagada en partes. Desde la revisión de su integración, en el mismo día: una venta confirmada para una nota y mostrada después para otra, cuya hora el encargado corrige antes de registrarla; y una venta mostrada para una nota cuyo número el encargado corrige antes de registrarla. Comprueba:
  - una fila con una celda de JSON válido y sus siete partes en orden (`info`, `dias`, `notas`, `caja_con_numero`, `caja_subida_despues`, `rechazadas`, `bitacora`);
  - «solo_lectura: on», la versión v4 (v3 hasta la segunda enmienda a D-083), la migración (la más nueva aplicada: la prueba la compara con la mayor de `canopy.migrations`) y el interruptor con su aprobación;
  - por día: la caja, el papel por forma de pago, lo que falta en los libros (₡1 300 en 1120) y `al_dia`;
  - cada nota con su recibo, sus marcas y las parecidas confirmadas con su porqué, y la anulada con cuándo y por qué;
  - `caja_con_numero`: la nota que sería cada venta de Caja y si también entró del papel (`posible_doble`);
  - `caja_subida_despues` (D-083): cada venta de Caja vigente de un día con notas que llegó al servidor después de la primera nota registrada de ese día, con su recibo y su marca «llegó tarde», cuándo se marcó y cuándo subió, y al lado las notas parecidas de ese día (mismo total y forma de pago a menos de una hora, o los mismos productos), con `posible_doble`; una venta subida antes de las notas no sale; una nota anulada no cuenta, y la prueba comprueba desde la enmienda a D-083 que no salen las ventas anuladas, devueltas, canceladas o sin pagar (antes ninguna prueba lo miraba); desde la segunda enmienda (v4), cuentan todas las notas parecidas vigentes del día, registradas antes o después de que la venta subiera, salvo una para la que la página le mostró al encargado **esa** venta y él la confirmó como otra (la nota negada «similar» con esa venta en su lista y la nota registrada con esa venta en sus parecidas: las dos en la bitácora): la venta que la página no mostró, la decimotercera que no cupo, la que llegó entre la lista y la confirmación y la que se mostró para otra hora salen con `posible_doble` true (desde la revisión de su integración, también la confirmada para una nota junto a otra nota para la que se mostró, y la mostrada con un número de nota que el encargado corrigió antes de registrarla); la venta confirmada de la enmienda sigue sin él; de una cuenta pagada en partes sale la cuenta y no su parte (la enmienda decía «solo las registradas **antes** de que la venta subiera»: esa regla escondía notas que la página nunca mostró);
  - las negadas con su motivo en español y la venta que ya la tiene;
  - el correo de quien encendió, tapado; sin PIN;
  - ninguna tabla cambia (conteo y md5), y toda escritura, también `acct.post_day`, se rechaza.

  Corre con otra zona horaria y otro formato de fechas. Otra vez con los libros empezando el segundo día: el primero dice «antes_de_los_libros».
- `tests/e2e/specs/425_ventas_papel.spec.js` (4):
  - Apagado: la página lo dice y dice quién lo enciende; el contador lo enciende en Contabilidad › Ingresos (el nombre es obligatorio).
  - Con el PIN de un encargado (uno equivocado se niega): una nota entra con su día y hora, sin cocina, con un cajero que ya no está en el equipo (marcado y no puede digitar); repetida responde «ya estaba» y limpia la nota; la misma nota con otro número se muestra como parecida; a los 15 minutos del PIN la página no envía nada y lo pide otra vez (también al tocarla); un día con la caja abierta no ofrece el formulario; en español.
  - Una venta parecida de una caja se muestra y pide «Es otra venta: registrarla»; una nota se anula con motivo y su número queda usado.
  - «Asentar desde … hasta …»:
    - niega un día anterior al primer día de los libros y dice desde cuándo;
    - dice cuántos asientos registró;
    - explica antes un mes cerrado, y se detiene o asienta con fecha de hoy según el mes.
  - Ventas: muestra la marca y la nota; el menú no cambia y queda en una fila a 1280 px; la línea a la página solo con el interruptor encendido.
  - Reloj › Horas y equipo › «Otra semana»: abre una semana de hace 15 días; la fecha va en la fila de pestañas; la bitácora nombra las acciones nuevas en inglés y en español; el título en español.
- Ajustadas por la 0041:
  - Las pruebas de reversión encadenadas (`340`, `360`, `370`, `400`, `420`, `450`, `470`, `480`, `500`, `520` y `525`) revierten antes la 0041 y esperan la 41 y sus seis funciones de las páginas en `release-check.sql` (con `papel_asentar`). Desde las integraciones revierten primero las posteriores, de la 0047 a la 0042 (la más nueva primero), y esperan también de la 42 a la 47.
  - El navegador `300_recipes` revierte también la 0043, la 0042 y la 0041.
  - En `340_pin_autofill` hay 23 casillas de PIN (la de «Ventas en papel»).

## Pruebas automáticas de las fotos (versiones 2 y 3 del plan del corte, 0042, D-073)

No son parte del ensayo. Corren con `tests/run.sh` sobre la base de prueba local y la imitación local de Supabase (`tests/e2e/gateway.js`), nunca sobre producción. Una línea por archivo; entre paréntesis, las comprobaciones de la última corrida (2026-12-09).

- `tests/sql/concurrency-papel.sh` (8, D-083): con dos conexiones a la vez, en una base propia, dos encargados
  registran la misma nota de papel: una queda, la otra contesta que ya estaba (la página dice «Esta nota ya estaba registrada. Nada se registró dos veces.») y queda anotada; en orden fijo, la
  segunda espera a la primera; dos notas distintas a la vez, las dos quedan, sin bloqueo mutuo.
- `tests/sql/560_fotos_tope.test.sql` (18):
  - La 0042 deja el depósito `menu-photos` público, con 1 MB por archivo y solo JPEG, PNG y JSON, y guarda lo que tenía antes.
  - No toca ninguna fila de `storage.objects` ni del café, y no crea el depósito donde no existe.
- `tests/sql/565_reversion_0042.test.sql` (18; 20 desde D-083):
  - `reversion-0042.sql` se niega cuando no corresponde y devuelve exactamente el tope y los tipos de antes.
  - La 0042 se vuelve a aplicar igual que la primera vez.
  - En el árbol integrado, la 560 y la 565 revierten primero la 0043: una reversión se niega con una migración posterior aplicada.
- `tests/rehearsal/run.sh`: con la 0042, `anonimizar.sql` conoce `canopy.deposito_fotos_antes`, y la copia de pruebas hecha con `restore-stub.sql` acepta la 0042.
- `tests/e2e/specs/440_fotos_livianas.spec.js` (8 pruebas):
  - R1: una foto de teléfono girada, con cámara y GPS, sube derecha, liviana y sin datos.
  - R2: la transparencia queda en PNG (≤ 700 KB y miniatura ≤ 120 KB), también un SVG (nunca sobre blanco). Un PNG pesado opaco pasa a JPEG.
  - R3: HEIC, un archivo que no es foto y uno de más de 25 MB se rechazan en español.
  - R4, el botón: una foto cambiada mientras tanto queda como está; una que falló se termina después.
  - R4, el registro: dice «no se aplicó» en lo que no ocurrió y sobrevive a recargar.
    Después de recargar, la prueba lee las líneas cuando ellas mismas ya están en español, no cuando lo está el título: la
    página dibuja el registro dos veces al abrir (carga el menú al empezar y otra vez con el aviso del ingreso, unos 30 a
    50 ms después), cada vez en inglés, y `lang.js` lo traduce en el cuadro siguiente. En la corrida completa del 9 de
    diciembre (revisión de la integración) la prueba leyó la segunda vez antes de su traducción: el título en español y
    las siete líneas en inglés. Sola pasó 3 de 3; con la espera nueva, 3 de 3 y la corrida completa.
  - R4, deshacer: nunca tapa una foto nueva (tampoco si llega durante el deshacer) e ignora una línea falsificada. Si otro aparato ya redujo la foto, lo dice. Nada se borra ni se sube dos veces.
  - R5: solo el dueño con el código ve el botón.
  - R6: menú QR, portada y habitaciones usan miniaturas, perezosas, con su tamaño.
  - R7: presupuesto de bytes que cada página pide a Supabase con todas sus fotos cargadas (el peor caso: cada foto se
    lleva a la vista, llegue o no hasta ahí la carga perezosa del navegador), con 6 favoritos:
    - cada foto se pide una vez y nada más, cada archivo dentro de su tope, y la página dentro de la suma de esos topes;
    - menú QR, portada y habitaciones: 34,2 → 2,27 MB cada una (37 miniaturas de 60 KB), al menos 8 veces menos;
    - con los 13 PNG transparentes: 3,07 MB (24 × 60 KB + 13 × 120 KB);
    - un teléfono 3x en el menú QR: las mismas miniaturas más la grande de los seis favoritos (350 KB cada una), 4,42 MB.
    - Antes medía la primera visita, que depende del navegador: en el menú QR, 13 de 37 fotos con Chromium 158 y 28 con
      el navegador sin ventana (en GitHub, 1,72 MB, más que el límite de 1,5 MB).
    - La primera visita se cuenta sin presupuesto: en el menú QR pide menos fotos de las que tiene la página (la carga
      perezosa), antes y después, también en el teléfono 3x.
  - R8: con el tope de la 0042 imitado, todo lo nuevo sube y se rechaza lo de más de 1 MB o WebP. Usa los mensajes en singular.
- `tests/e2e/specs/445_fotos_publicas.spec.js` (9 pruebas):
  - C1: el programa copia cada foto del menú y de las TV con sus bytes y SHA-256.
  - C2: con la copia publicada, seis páginas piden cero fotos a Supabase.
  - C3: una copia que falta no muestra foto ni pide a Supabase; una foto nueva sale de Supabase.
  - C4: las tres TV bajan cada foto una sola vez en 60–75 s, sin caché HTTP, con la CPU 4 veces más lenta y la copia en
    memoria del navegador borrada cada 10 s. Cada página guarda en memoria una copia de cada foto (las del sitio y una
    de Supabase más nueva que la publicación), y el tablero, las diapositivas y las zonas dibujan esa copia (antes, en
    GitHub, la TV vieja bajaba cada foto de 2 a 5 veces por minuto). Latte y Mocha salen del menú a mitad de la prueba,
    con sus diapositivas, y vuelven: no se bajan otra vez.
  - C8: una foto más lenta que el límite de la TV (aquí 2 s; 12 s en la TV) nunca se corta ni se vuelve a pedir. En la
    TV de promociones la diapositiva la espera y la muestra al llegar; una zona sigue con su respaldo y la muestra en
    cuanto llega; lo mismo en la zona de la TV del menú. Cada foto se baja una vez. Un Supabase que no deja leer los
    bytes (sin CORS): la TV vieja muestra la foto por su dirección y, desde entonces, las de ese servidor también.
  - C5: durante un corte se conservan las copias anteriores. Sin copias, no se escribe ninguna lista, queda la del repositorio (null), el resumen lo dice y la publicación sigue (código 0).
  - C6: el Gestor cuenta las fotos del menú y, para el dueño, las de las TV que esperan la publicación.
  - C7: solo se lista una descarga entera. Se rechazan:
    - una cortada con tamaño anunciado;
    - una por trozos;
    - una sin tamaño;
    - una redirección a otro servidor.
  - C7: una TV que no responde o está apagada conserva sus copias. El titular dice lo que pasó. Sin `--supabase`, o con `--produccion` fuera de GitHub, el programa se niega sin pedir nada.
  - C9 (de la versión 1, D-076; antes C8 en su rama): con el programa que guarda Caja, Cocina y Reloj para abrir sin internet (`website/sw.js`) instalado en el aparato, dos publicaciones del mismo commit que solo cambian la lista de fotos: una TV abierta y un menú QR nuevo toman la lista y la foto nuevas del sitio, nunca de esa copia; la Caja pasa a la versión nueva, guarda solo sus archivos y borra los viejos, y sigue abriendo sin internet.

## Pruebas automáticas del respaldo en dos partes y de la guardia del chat (0043, D-074)

**`tests/backup/test-backup-pipeline.sh`** (ampliada; con `CANOPY_BACKUP_TEST_SUFFIX` y `CANOPY_BACKUP_TEST_PORT` usa nombres de base y puertos propios).

Antes de la 0000, la base y las fotos van por separado:
- la copia de la base no trae fotos ni pregunta a Storage, aun con una foto que falta;
- la parte de fotos dice «completas (2 de 2)» y se restaura con las dos llaves;
- con una foto borrada dice «incompletas (1 de 2; faltan 1: HTTP 404)».

Sección 5, con un Storage simulado (`tests/backup/storage-stub.py`: huella ETag en cada respuesta, una huella fija por archivo, respuestas lentas y registro de cada pedido):
- **Copia incremental:**
  - la primera copia baja cada foto una vez, cifrada, comprobada por md5, sin escribir en la base;
  - la segunda no baja nada;
  - después baja solo la nueva y las dos cambiadas;
  - la fila de la base lleva el estado de las fotos y la base nunca pregunta a Storage.
- **Con un 402 en todo:**
  - las fotos se detienen tras tres pedidos y dicen «incompletas (0 de 4)»;
  - la base se copia igual: prueba aprobada, cifrada, anotada «ok» con «fotos: incompletas»;
  - una copia de menos de 7 días es «completas» sin pedir nada; una de 8 días, «incompletas».
- **Una foto que falta (404)** se nombra, y `restore-fotos.sh` la trae de su versión anterior. Sin un archivo de la cadena, lo nombra; con el archivo más nuevo incompleto, busca la foto en uno más viejo.
- **Nunca «completas»** con:
  - otra huella;
  - otros bytes del mismo tamaño, también bajo la misma huella que Storage anotó (el md5 decide);
  - un archivo más largo, una foto sin tamaño, otros bytes sin huella en la respuesta;
  - líneas de estado falsas o sin hora.
- **Depósito vacío** desde el principio: «completas (0 de 0; depósito vacío)» con su aviso.
- **Base rechazada:** las dos partes fallan en voz alta y el estado de fotos dice «omitidas» y conserva la lista anterior.
- **Una consulta que falla después de entrar**, antes y después del volcado: línea ERROR, fila «falló» con la línea de fotos, corrida en rojo. La lista de fotos ilegible: «omitidas».
- **Anotación:**
  - la fila se anota solo cuando el archivo quedó guardado; si no quedó guardado, fila «falló» y rojo;
  - sin resultado, rojo, con la línea de fotos y sin nombre de archivo;
  - con la anotación rechazada en la base (sin permiso sobre `backup_report`), rojo con la línea ERROR y sin fila, al anotar enseguida y al anotar después.
- **Estado de fotos viejo o futuro:** uno de hace 3 días pasa a la fila como «sin dato (el último estado tiene más de 36 horas: completas, del …)» con su aviso; uno con hora futura, «sin dato».
- **Facturas de gastos** (rclone simulado):
  - van en la lista de la copia con su sha256 y `restore-fotos.sh` las devuelve comprobadas («además 2 facturas restauradas y comprobadas»);
  - una noche sin llaves las conserva;
  - una copia fallida queda en rojo, sin media carpeta empaquetada.
- **Límite de tiempo** (`FOTOS_SEGUNDOS_MAX`): las que faltan dicen «no se intentó: tiempo agotado», el estado se escribe y la corrida queda en rojo.
- **Fotos que desaparecen de Storage:**
  - si desaparecen 3 de 4, «incompletas (1 de 4; faltan 3: ya no está en Storage)» y rojo; esa copia las restaura en su versión anterior;
  - la noche siguiente, «completas (1 de 1)»;
  - `--archivo` restaura la noche de antes; `--hasta` toma la copia de ese día o antes;
  - el depósito vaciado después de una copia con fotos queda en rojo.
- **Archivos dañados y llaves:**
  - un archivo más nuevo cortado se nombra como dañado (no como llave equivocada) y se usa la copia anterior, dicho en la línea OK;
  - una llave que no abre ninguno se nombra.
- **Computadora:** «Más nuevo» y la cuenta son solo de los respaldos de la base; los archivos de fotos van en su propia línea; con solo fotos, dice que todavía no hay respaldo de la base.

**`tests/sql/570_chat_guardia.test.sql`** (32): la guardia de la 0043 para todos los visitantes juntos.
- Las dos guardas, en orden, y nadie llama la función directamente.
- La hora la pone la base.
- 300 letras sí, 301 no; la respuesta usada, 64 sí, 65 no; la regla de 500 de la 0028 sigue primero.
- 20 por minuto entre visitas distintas, sin error; un minuto después, sí.
- 200 por hora; las de hace dos horas no cuentan.
- 20 000 en total, sin tocar las que ya estaban.
- El «too_many» por visita sigue; los visitantes solo pueden preguntar.
- Nuevo: 200 filas con hora futura (de antes de la 0043) no llenan ningún tope, y el tope del minuto sigue contando las de ahora.

**`tests/sql/575_reversion_0043.test.sql`** (19; 20 desde D-083):
- La reversión se niega con una migración posterior o con la 0043 ya quitada.
- Quita exactamente la función, el disparador y el índice, sin tocar filas.
- La 0028 sigue; `migrations_missing` = `[43, 44, 45, 46, 47]` (la 0047, la 0046, la 0045 y la 0044 se revierten antes).
- La 0043 se aplica otra vez igual, dos veces.

**`tests/e2e/specs/446_chat_guardia.spec.js`** (3; antes 445, número que usa otra versión), con el código del chat de la portada publicada:
- 25 preguntas de cinco visitas: la guía contesta todas, cada envío recibe 201 y se guardan 20.
- Con el registro lleno no se guarda nada nuevo.
- Un 400, un 402 o un envío sin respuesta no cambian nada de lo que ve el visitante.
- Se cuenta un resultado por cada POST de la página (su código, o «failed» si no tuvo respuesta) y que haya un POST por
  pregunta. Lo demás que se vea para esa dirección (como la petición fallida que el navegador de GitHub informó después de
  cada 201; no se sabe qué es) se guarda con su método, tipo, error y la respuesta que ya había tenido, se muestra en el
  mensaje y se escribe en el registro aunque la prueba pase, sin contarlo.

**`tests/sql/576_pausa_registro_chat.test.sql`** (55; D-084): la pausa del registro de preguntas del chat hasta la 0043 y su vuelta atrás.
- En la versión 47: la pausa rechaza la pregunta de un visitante, 30 filas en una sola petición y la de una sesión con
  ingreso; el dueño sigue leyendo; ninguna fila y ningún otro permiso cambian (tablas, columnas, funciones), solo el de
  agregar filas de esos dos; su fila dice «pausado», quién puede escribir, las preguntas guardadas, el tamaño del
  registro, la versión y los permisos de antes. Dos veces no cambia nada. Con más de 20 000 preguntas la fila dice «más
  de 20 000»: cuenta 20 001 como máximo, para que contar en un registro muy lleno no tarde tanto que deshaga la pausa.
- Volver a grabar devuelve el permiso de toda la tabla que se quitó (en una base construida con las migraciones, todo lo
  que se quitó), y la guardia de la 0043 sigue decidiendo. Con la guardia apagada a mano, o puesta para disparar solo en
  réplica, se niega con su mensaje y no cambia nada; con la línea marcada sin sus dos guiones y la guardia apagada o solo
  en réplica vuelve a grabar y su fila dice que falta la guardia; con la guardia puesta para disparar siempre, vuelve a
  grabar y la da por activa. Cada «no cambió nada» se mide antes de deshacer el punto de retorno de la prueba.
- Un permiso por columnas también se quita; uno dado por otra cuenta (a los visitantes en toda la tabla, a las sesiones
  con ingreso, o a los visitantes en una columna) detiene la pausa con su mensaje sin cambiar nada;
  volver a grabar desde una cuenta que no puede dar el permiso se detiene con su mensaje sin cambiar nada.
- En la versión 40 (camino c): la pausa sigue después de la 0041; volver a grabar antes de la 0043 se niega; con la línea
  marcada sin sus dos guiones vuelve a grabar y dice que falta la guardia; de la 0042 a la 0047 se aplican encima sin
  devolver el permiso.

**Pruebas de reversión anteriores:** con la 0044 (D-077), la 340, 360, 370, 400, 420, 450, 470, 480, 500, 520 y 525 revierten primero la 0044, la 0043, la 0042 y la 0041. La 310 mueve sus preguntas dos minutos atrás antes de la última visita.

## Pruebas automáticas de «La Caja sigue vendiendo» (versión 1, D-076)

No son parte del ensayo. Corren con `tests/run.sh` sobre la base de prueba local y el sustituto local de Supabase (`tests/e2e/gateway.js`), nunca sobre producción.

El sustituto puede negarse como Supabase del 24 al 29 de noviembre (`setFault`):
- un 402 legible con sus encabezados CORS, 429, 503, o una solicitud que nunca responde;
- negarse solo en el ingreso, solo en la base o solo en la renovación;
- negar también la verificación previa de CORS (un rechazo que el navegador no puede leer);
- hacer el trabajo y perder la respuesta (`lost`);
- quedar inalcanzable.

Las pruebas del 402 corren en un navegador sin ninguna ruta de Playwright (`lib.bareBrowser`, `bareProfile`, `barePage`). Playwright contesta él mismo la verificación previa de una página enrutada, y en ese navegador sin rutas los dominios de afuera no llevan a ningún lado.

Para el arranque sin conexión, el sustituto:
- sella las páginas y sus scripts con un número de versión, como la publicación real, y sirve una copia publicada por sus direcciones cortas (`/pos` → `pos.html`), como GitHub Pages;
- puede contestar un archivo del sitio con otro estado (`sw-off.txt`, `sw.js` ausente, un 503);
- puede demorar un archivo;
- puede no contestar nada.

Una línea por archivo; entre paréntesis, las comprobaciones de la corrida completa del 9 de diciembre en el árbol integrado:

- lint 17 (`tests/tools/vendor-check.js`): supabase-js 2.49.1 se sirve desde `website/vendor/supabase-js-2.49.1/`, byte por byte el paquete npm; ninguna página lo carga de internet (también `papel.html`, de la versión 0, desde la integración).
- `tests/e2e/specs/430_caja_continua.spec.js` (18):
  - un 402 legible del propio sustituto, sin enrutar la página (el sustituto contesta él mismo la verificación previa): el ingreso sobrevive a una renovación y a una recarga, la Caja vende con el aviso verdadero y cada venta sube una vez con su hora;
  - 429, 503, una solicitud que nunca responde, el sustituto inalcanzable y sin conexión: lo mismo;
  - el 402 con la página enrutada;
  - solo una revocación explícita cierra el ingreso (determinista);
  - reiniciar el navegador con el token vencido durante el 402;
  - tres días simulados, cada venta en su día;
  - la segunda copia en IndexedDB;
  - «Cerrar sesión» durante el corte pregunta y cierra; la pantalla de ingreso cuenta, imprime y descarga las ventas pendientes; contraseña equivocada rechazada con el sistema sano; la contraseña nunca se guarda;
  - lo que necesita el sistema lo dice en español; «Cobrar después»; la comanda imprimible;
  - supabase-js del propio sitio;
  - otra página (Inicio, dueño) con el sistema rechazando o sin responder: su «Cerrar sesión» y el cierre a los 30 minutos terminan el ingreso en el aparato y no se renueva al volver;
  - «Cerrar sesión» con el sistema sano y el token vencido: se renueva primero y el sistema lo termina con un token válido;
  - «Cerrar sesión» mientras la biblioteca renueva hacia un 402 y con todo colgado: cierra en pocos segundos, con «Cerrando sesión…»;
  - un rechazo ilegible: la barra, el indicador y la lista dicen que el sistema no responde, nunca «sin internet»;
  - la pantalla de ingreso cuenta también las ventas que solo quedaron en IndexedDB;
  - una base en solo lectura (SQLSTATE 25006, que PostgREST contesta con 405, mientras las lecturas siguen; un disco lleno o una pausa de Supabase): la venta queda en la caja con el error del sistema, la siguiente espera su turno, la lista dice «El sistema no responde en este momento» y nunca «rechazó», y cuando la base vuelve a aceptar cada venta sube una vez (desde la revisión de la integración; falla con el código anterior, que la daba por rechazada y pasaba a la siguiente);
  - solo el servicio de ingreso rechaza (402 y 503) con el token vencido: la Caja muestra la barra y nunca pide cerrar sesión, el Reloj la hoja de papel, la Cocina su aviso; al volver se renueva y cada venta sube una vez;
  - «Un día sin el sistema» abre en español en un navegador en inglés y advierte revisar la fecha y la hora.
- `tests/e2e/specs/431_cocina_reloj_continuos.spec.js` (8):
  - Cocina bajo un 402, sin enrutar: «Esta pantalla no está recibiendo pedidos.», la comanda pasa a rojo sin lecturas, y una recarga conserva el aviso y la comanda; vuelve sola;
  - Cocina con 429, 503, colgado, inalcanzable y sin conexión;
  - Reloj bajo un 402, sin enrutar: la marca va al papel y no guarda nada, los nombres tras una recarga, tocar un nombre no marca;
  - Reloj con 429, 503, colgado, inalcanzable y sin conexión; un error del servidor en una marca se lee en español;
  - Cocina y Reloj bajo un 402: una renovación forzada conserva el ingreso; «Cerrar sesión» pregunta y cierra en segundos; la Cocina olvida sus comandas guardadas; con el sistema sano, la contraseña equivocada se rechaza y la buena entra;
  - Cocina y Reloj: reinicio del navegador con el token vencido durante un 402: abren de inmediato, la Cocina con las comandas de su última lectura, el Reloj con los nombres y la hoja;
  - el 503 PGRST002 de PostgREST, una página 522 y un 402 que mencionan «status»: aviso y hoja de papel, nunca la pantalla de configuración; la Caja conserva su función de venta y sus estaciones;
  - una respuesta perdida (la base guardó, la respuesta no llegó): el Reloj dice que no se sabe si la marca se guardó (nunca «No se guardó») y la muestra al volver; el «Listo» de la Cocina lo mismo.
  - Desde la integración: la comanda de 20 minutos espera, solo entre las 23:55 y las 00:21 de Costa Rica, a que pase la medianoche del café (la Cocina muestra solo los pedidos del día); la línea «Última lectura a las…» se espera ya traducida.
- `tests/e2e/specs/432_arranque_sin_conexion.spec.js` (8):
  - reinicio sin internet: la Caja abre de la copia y vende; solo archivos del propio sitio;
  - wifi sin internet: una sola espera de 4 s y los scripts de la misma copia;
  - una versión nueva reemplaza al programa;
  - el interruptor `sw-off.txt`;
  - republicar sin `sw.js`;
  - sin service worker la Caja arranca como antes;
  - justo después de publicar, una página de la versión nueva nunca usa un script de la vieja: con un script lento espera el suyo (falla con el `sw.js` anterior);
  - el sitio contesta 5xx para la Caja (una caída de GitHub Pages): abre de la copia y vende.
- `tests/e2e/specs/445_fotos_publicas.spec.js` C9: el programa de la versión 1 y la lista de fotos publicada conviven (arriba, en las pruebas de las fotos).
- `tests/e2e/specs/050_device_hygiene.spec.js`: «horas sin guardar el PIN» ya no puede coincidir por azar (las horas del turno de prueba terminan en los dígitos del PIN, así que la coincidencia que antes fallaba a veces está en cada corrida) y pide que lo guardado sea exactamente id, hasta y filas, sin cambios del servidor.
- Ensayo, páginas del café vacío (`tests/rehearsal/reset-pages/010_empty_day.spec.js`): la Cocina dice «Cargando…» hasta su primera lectura; la prueba espera a que termine y pide el mismo texto exacto.
- Todo lo demás de `tests/run.sh` corre con esta versión: vea la corrida completa al final de la sección de la versión 4.

## Pruebas automáticas de los avisos y el respaldo a la vista (0044, versión 4, D-077)

No son parte del ensayo. Corren con `tests/run.sh` (y en GitHub en cada cambio) sobre bases de prueba locales, con dobles de Google y de psql. Nunca corren sobre producción ni contra Supabase, Google o GitHub.

Entre paréntesis, las comprobaciones de la corrida completa del 9 de diciembre en el árbol integrado. Cada arreglo de las dos revisiones tiene su prueba, y esa prueba falla con el código anterior (comprobado en su rama).

- **`tests/sql/580_avisos_consumo.test.sql` (86):** la lectura de consumo `canopy.consumo_tomar`.
  - Lo que mide y cómo estima contra los cupos del plan gratuito.
  - Nunca da un 0 por algo que no pudo medir. Queda una lectura «fallida» y la corrida en rojo en estos casos:
    - sin la extensión;
    - sin permiso;
    - sin ver el texto de las consultas;
    - contadores reiniciados o que bajan;
    - lectura anterior de más de 14 h;
    - Storage sin el tamaño de ningún archivo;
    - valores imposibles.
  - Las entradas descartadas por el servidor son solo una nota.
  - Los bordes: 50,0 / 75,0 / 90,0 % dan el nivel 50 / 75 / 90.
  - Lo sin calibrar también avisa (las fotos incluidas).
  - El peor día de los últimos 14 manda en la proyección y en los «días de cupo». Hoy nunca es un «día completo»: las
    lecturas que terminan hoy traen también horas de ayer (sección 26, revisión de la integración del 9 de diciembre,
    D-080; antes, la prueba fallaba de tarde en Costa Rica).
  - Una ventana corta dice «Posible AVISO», salvo 90 % con 6 h o más.
  - «Sigue el AVISO» cuando ya se avisó en las últimas 20 horas.
  - Después de una lectura fallida, una corrida mide de nuevo (hasta 3 lecturas en 20 minutos).
  - Una ventana de menos de una hora no calcula ritmo.
  - Los archivos sin tamaño dan un mínimo, con nota y con cuántos son.
- **`tests/sql/581_avisos_inicio.test.sql` (26):** `avisos_inicio`, solo el dueño.
  - La base, por su última copia verificada: ámbar después de 26 h, roja después de 50 h.
  - Las fotos, por su línea más nueva.
  - También: el respaldo de una parte y la última lectura.
- **`tests/sql/582_pantalla_sello.test.sql` (41):** `pantalla_sello` con la llave pública.
  - Devuelve sellos md5 y nada de ninguna tabla.
  - Cada sello cambia exactamente cuando cambia lo que lee esa página, también con un cambio que vuelve atrás (A-B-A): un precio, una categoría, una diapositiva, el tablero.
- **`tests/sql/583_consumo_cuenta.test.sql` (44):** la cuenta `canopy_consumo`.
  - Solo puede tomar la lectura.
  - La trampa de pg_temp ya no sirve: con vistas, dominios y una función temporales, la cuenta no corre nada como dueña.
  - El pegado se niega:
    - sin la 0044;
    - con una 0044 vieja (sin `pg_temp` al final);
    - si un ajuste anotaría la contraseña;
    - si la cuenta pudiera más.
  - Quitarla no deja nada.
  - Corre con el candado de la cuenta del servidor compartido (`-- cluster-lock`).
- **`tests/sql/585_reversion_0044.test.sql` (16; 17 desde D-083):** la reversión y la vuelta a aplicar; después `migrations_missing` = `[44, 45, 46, 47]` (la 0047, la 0046 y la 0045 se revierten antes), el mismo que dice el encabezado de `reversion-0044.sql`.
  Desde la integración de las versiones 5 y 6 revierte antes la 0046 y la 0045, y desde la de la versión 7 también,
  primero, la 0047: `[44, 45, 46, 47]` y las siete funciones de la 0046.
- **`tests/sql/440_pantallas.test.sql` (181):** acepta el `search_path` más seguro de `pantalla_sello`.
- **`tests/ops/test-vigia.js` (81):** el vigía, con dobles de Google.
  - Instalar y desinstalar.
  - Una caída 402 de 2 horas.
  - «No contestó a tiempo».
  - Un día que sube y baja: 3 avisos cortos y un «sube y baja».
  - Un 402 esa misma mañana o esa noche se avisa en 10 minutos.
  - Una caída corta retenida que llega a 30 minutos sale.
  - La escalada a URGENTE.
  - La reserva de 20 destinatarios para los 402.
  - El cupo de Google agotado.
  - El simulacro al lado del vigía real, con un 402 real durante el simulacro.
  - Las llaves:
    - una JWT `service_role` real, rechazada;
    - la `anon` del proyecto, aceptada;
    - la de otro proyecto, rechazada;
    - una que no es base64url, rechazada.
  - El correo semanal.
- **`tests/ops/test-consumo.sh` (230):** el trabajo «Lectura de consumo».
  - Con un doble de psql, cada respuesta posible.
  - La corrida en rojo si falla o hay un aviso nuevo, también repetida.
  - En verde con «Sigue el AVISO» o «Posible AVISO» y una anotación amarilla.
  - La hora de una «repetida» se revisa.
  - Los bordes de nivel.
  - Las columnas del peor día y de los 12 meses.
  - Ningún PGOPTIONS llega a la conexión.
  - De verdad, sobre una base local: después de una falla mide de nuevo, y la cuarta corrida en 20 minutos repite en rojo. Esta parte corre con candado.
- **Navegador `450_avisos_inicio` (7):**
  - Los casos de antes.
  - Una fila al 92 % sin calibrar pone el título en rojo aunque la lectura diga nivel 0.
  - Las filas dicen «peor día: el cupo dura N días (45 o más…)» y «en 12 meses: N % (80 % o menos…)».
  - Archivos en ámbar con «un mínimo: N archivos sin tamaño anotado».
  - La nota, con su etiqueta traducida como el resto de la tarjeta: «Note:» en inglés y «Nota:» en español (antes salía «Nota:» también en inglés); el texto de la nota no se traduce.
  - En inglés y en español.
- **Navegador `455_pantallas_sello` (9):**
  - S1 a S6: una pregunta pequeña por ciclo en vez de las bajadas (Pantalla A, Pantalla B y el tablero viejo), un cambio se ve al ciclo siguiente, la pregunta que falla o la función que falta hacen lo de antes, la regla de 2 y 10 minutos sigue.
  - S7: una foto que no cargó se vuelve a pedir pasado su tiempo de espera, sin bajar nada y no en cada ciclo, en las tres TV. Desde la integración, el tablero viejo guarda una sola copia de cada foto (versión 3, 445 C4) y la vuelve a pedir pasados sus 5 minutos; la prueba acorta ese tiempo a 1,5 s con un ajuste de prueba (`foto`).
  - S8: un precio cambiado y devuelto mientras la TV baja el menú no se queda en pantalla («al día» con un precio que la base ya no tiene).
  - S8 también en la Pantalla B (una diapositiva de producto) y en el tablero viejo: cada página tiene su propia copia de la regla, y cambiarla en cualquiera de las dos hace fallar la prueba (comprobado).
  - `370_pantalla_menu` (34), `380_pantalla_promos` (31), `390_pantallas_admin` (27) y `445_fotos_publicas` (9) siguen pasando con el sello y la copia de cada foto juntos.
- **lint 18** (`tests/tools/test-release-contains-live.sh`, 9 casos; 15 desde D-083, en repositorios de prueba desechables, sin red): la comprobación que el asistente corre antes de nombrar un commit para publicar (`tests/tools/release-contains-live.sh`) dice 0 solo si el commit contiene el de la versión publicada hoy, 1 si no (por ejemplo, la versión 0 sola después de publicada la versión 1) y 2 si no puede saberlo (sin `gh-pages`, un mensaje de publicación escrito a mano, un nombre que no es un commit), salvo que no contenga una versión anotada como publicada en `tests/rehearsal/LIVE_PAGES` (una línea `live-release <etiqueta> <commit>`, D-083): entonces 1, aun sin `gh-pages`.
- **lint 22** (`tests/pantallas/test-no-tocar.sh`, 10 casos, D-083; 11 desde su enmienda, en un repositorio de prueba
  desechable): la línea «ok» de `tests/pantallas/no-tocar.sh` dice si `pages.yml` cambió frente a la versión publicada,
  y nunca lo contrario, también cuando el cambio está solo en el índice.
- **lint 23** (`tests/rehearsal/test-live-build-check.sh`, 13 casos, enmienda a D-083; 19 desde la segunda enmienda, en
  repositorios de prueba desechables y con el `LIVE_PAGES` de este repositorio): `tests/rehearsal/live-build-check.sh` da
  la versión que el ensayo prueba (la línea `live-build`) y se niega si falta, si hay más de una o si no es la
  publicación de la última `live-release`. Desde la segunda enmienda, seis casos con `live-pages.sh --dry-run` (dice qué
  versión correría, sin bajar nada ni abrir base ni navegador): sin pedir nada, la línea `live-build`;
  `LIVE_PAGES_BUILD=antes`, la línea de 40 caracteres; `LIVE_PAGES_SHA`, ese commit; otro valor de `LIVE_PAGES_BUILD`,
  se niega; un `LIVE_PAGES` de antes de D-083 (sin `live-build`), se niega; otro `LIVE_PAGES`, su línea `live-build`. Con
  `live-pages.sh` devuelto a la línea de 40 caracteres, el lint falla.
- **lint 19:** la regla para volver al plan gratuito es un solo texto: el bloque entre `<!-- regla-volver` y `<!-- fin regla-volver -->` es idéntico en `docs/VOLVER-AL-PLAN-GRATUITO.md` (3.D) y `docs/ACTIVACION-AVISOS.md` (paso 6).
- **Ensayo:** pasa, con la 0044 en la cadena de migraciones (las páginas en vivo y las del reinicio).
- **Corrida completa** (`tests/run.sh`, 9 de diciembre, en el árbol integrado de las versiones 0 a 4, con Chromium
  completo):
  - lint, pasa;
  - pruebas SQL: 81 archivos, todos pasan;
  - respaldo en dos partes, pasa; vigía 81 y lectura de consumo 230, pasan;
  - ensayo de migraciones 0000–0044, pasa; páginas en vivo 14 y 14, páginas del café vacío 2;
  - navegador: 469 pasan y 2 fallan, `320_home_reviews` R2 y R3: abren las páginas de reseñas de Tripadvisor y Google,
    que desde esta máquina no se alcanzan (la dirección de la pestaña nueva queda vacía); fallan igual en la rama sin
    estos cambios y pasan en GitHub;
  - «no tocar», pasa.
  - Además, con el navegador sin pantalla de esta máquina (`chrome-headless-shell`, Chrome for Testing 158.0.8127.88),
    una a la vez: 050, 370, 380, 390, 430, 431, 432, 440, 445, 446, 450 y 455 pasan. GitHub usa el de Playwright
    1.56.1 (Chromium 141), que aquí no se puede correr; antes esta línea decía «el navegador de GitHub», y no lo era.
- **Corrida completa después de la revisión de la integración** (`tests/run.sh`, 9 de diciembre, con Chromium completo):
  - lint (con las reglas 18 y 19), pasa;
  - pruebas SQL: 81 archivos, todos pasan;
  - respaldo en dos partes, pasa; vigía 81 y lectura de consumo 230, pasan;
  - ensayo de migraciones 0000–0044, pasa; páginas en vivo 14 y 14, páginas del café vacío 2;
  - navegador: 471 pasan y 2 fallan, `320_home_reviews` R2 y R3, las mismas de arriba (las páginas de reseñas, que
    desde esta máquina no se alcanzan);
  - «no tocar», pasa.
  - Una primera corrida falló además en 440 R4: la carrera del registro después de recargar (sección de las fotos,
    arriba). Sola pasó 3 de 3; con la espera nueva, 3 de 3 sola y en la segunda corrida completa, que es la de arriba.
  - Además, con el navegador sin pantalla de esta máquina (Chrome for Testing 158.0.8127.88), una a la vez: 430 (18),
    440 (8), 450 (7) y 455 (9) pasan.

## Pruebas automáticas de «Menos consultas en cajas y cocina» (0045, versión 5, D-078)

No son parte del ensayo: corren con `tests/run.sh` sobre la base de prueba local, nunca sobre producción. Entre
paréntesis, las comprobaciones de la corrida completa del 9 de diciembre en el árbol integrado (versiones 0 a 6).

- **`tests/sql/590_consultas.test.sql` (227):**
  - Las cuatro funciones (`caja_en_vivo`, `cocina_en_vivo`, `consultas_horario`, `consultas_horario_cafe`) son de solo
    lectura, leen con los permisos de quien llama, tienen `search_path` fijo y no se pueden ejecutar sin ingreso.
  - Cada lista es, valor por valor, la lectura de referencia de `pos.html` y `kitchen.html` para cada ingreso. 27
    cambios seguidos cambian el sello justo donde la pantalla lo muestra, y el ajuste viaja en las dos respuestas.
  - «igual» pesa 110 bytes o menos aun con el café cerrado y una `xmax` de 10 cifras (a cualquier hora: antes decía
    «90 o menos» y con `nxip` habría fallado de noche), no trae lista y trae `abierto`, la `xmax` y la `nxip` de su
    lectura.
  - Horario, con el reloj del sistema:
    - 05:29:59 cerrado, abre en 1 s; 05:30 abierto; 19:29:59 abierto; 19:30 cerrado, abre en 36 000 s; segundos
      enteros hacia arriba.
    - La ventana de habitación 07:00–21:00 abre hasta las 21:29. Una ventana temprana (04:00) abre desde las 03:30.
    - Una ventana que pasa la medianoche nunca abre (como `_room_is_open`). Con la habitación apagada vale solo el
      horario del café.
    - Sin ninguna ventana: cerrado y sin hora de apertura, también para la contadora.
  - El apagado de la versión 5 (revisión de la integración, D-080): `consultas_en_vivo` sale en «on»; en «off» las dos
    lecturas contestan un error a propósito (las páginas vuelven a la lectura de hoy) y `consultas_horario` sigue
    contestando; la 0045 y la 0046 siguen aplicadas, con su índice y sus funciones; otra vez «on», las dos leen.
  - `nxip`: la cantidad de transacciones en curso de la foto de la lectura, la misma que da la base.
  - Desde la segunda revisión de la versión 7 (D-082): entre las 00:00 y las 00:11 de Costa Rica (06:00 a 06:11 UTC)
    los pedidos sembrados «hace unos minutos» caerían en el día anterior y fallaba (#10, #11, #28, #59-61, #70, #78 y
    #160, con cualquier orden de texto); ahora la prueba espera, a lo sumo 11 minutos y antes de su transacción, hasta
    las 00:11. Lo mismo `concurrency-consultas.sh`, cuyo caso 4 siembra una venta de hace 10 minutos.
- **`tests/sql/concurrency-consultas.sh` (23):** dos conexiones escriben a la vez mientras una tercera mira. Cada cambio
  que termina cambia el sello en la mirada siguiente. La `xmax` de las miradas nunca baja, y dos lecturas a un lado y
  otro de una venta pueden tenerla igual: entonces la de antes tiene más transacciones en curso (`nxip`), y con la regla
  de la caja (`xmax` menor, o igual con más en curso) ninguna mirada es más vieja que la anterior. Con un sello mal hecho («la hora del último pedido») fallan 10 de 16. Usa su
  propia base (`<base de prueba>_conc590`), construida y borrada en cada corrida.
- **`tests/sql/595_reversion_0045.test.sql` (22; 23 desde D-083):** la reversión se niega con una migración posterior o sin la 0045.
  Desde la integración revierte antes la 0046 (versión 6), y desde la de la versión 7, antes que ella, la 0047. Quita
  las cuatro funciones y el índice, no cambia ningún pedido, el ajuste queda, `release-check.sql` dice `[45, 46, 47]` y
  las siete funciones de la 0046, y aplicar la 0045 otra
  vez da las mismas respuestas.
- Las pruebas encadenadas de reversiones (340 … 575, la 583 y la 585 de la versión 4, `300_recipes.spec.js` y
  `450_avisos_inicio.spec.js`) revierten la 0047, la 0046, la 0045 y la 0044, de la más nueva a la más vieja, antes que
  las suyas.
- **Navegador `460_consultas` (13)**, con demora agregada a cada consulta:
  - Consultas por hora con y sin la función: las mismas miradas que hoy y del 91 al 95 % menos bytes de cuerpo sin
    comprimir.
  - Pestaña escondida, café cerrado y ajuste encendido: menos miradas por hora, comprobado.
  - Una renovación del ingreso no deshace el ritmo lento. El ajuste apagado o la 0045 revertida: cada 5 s otra vez
    desde la mirada siguiente.
  - Pedido de otro aparato tras un «Listo» propio; comanda cancelada, anulada o entregada en otro aparato.
  - La función ausente o fallando (500): lectura de hoy en la misma mirada.
  - Mismos datos que las lecturas de las páginas; el horario del sistema igual al publicado.
  - La 0045 revertida con las pantallas lentas (la 0046 antes): vuelven a 5 s y 4 s sin recargar.
  - La ventana de pedidos de habitación cuenta como abierta; cerrado, nunca espera más allá de la apertura.
  - Respuestas que llegan en otro orden: la leída después se muestra, la leída antes se descarta. Y con la misma `xmax`
    (10c, revisión de la integración): la leída antes, con una transacción más en curso, se descarta; el pedido nuevo
    sigue en pantalla y su sonido suena una sola vez (con la página de antes de la corrección, la lista vieja volvía y
    sonaba dos veces).
  - Comparación por pares con las páginas de hoy (`aa9837f`) en momentos al azar: diferencia mediana de 0,4 s como
    mucho (medido: de 0 a 5 ms). En una copia del repositorio sin ese commit (GitHub copia uno solo), la prueba lo trae
    por su número; si no puede, en GitHub (`CI`) la prueba falla, y en una copia local dice «11 NOT RUN (counted as
    passed, nothing compared)» y no compara nada.
  - El apagado del dueño (12, revisión de la integración): en Inicio, «Cajas y cocina: lectura de una llamada» en
    «Apagada»; la caja y la cocina, lentas, vuelven a 5 s y 4 s y a la lectura de hoy desde su mirada siguiente (medido:
    59,4 y 58,8 s), un pedido llega en una mirada, ninguna pide la función en 20 s, la 0045 y la 0046 siguen aplicadas y
    el reloj sigue apagado; otra vez «Encendida», vuelven a la función.
  - La prueba 9 espera a lo sumo 8 minutos lejos de la medianoche de Costa Rica (antes, hasta 75: en GitHub el trabajo
    se cancelaba a ciertas horas).
- `430_caja_continua`, `431_cocina_reloj_continuos` y `432_arranque_sin_conexion` (versión 1) pasan sin cambios.
- **Ensayo** (`tests/rehearsal/`): corrido por primera vez con la 0045 en la integración. Se negó a aceptar
  `consultas_quieto`, un ajuste sin valor seguro declarado; ahora `compare.py` lo declara en «off», el valor con que
  sale, y el ensayo falla si una migración lo creara encendido.

## Pruebas automáticas de las marcas guardadas en la tableta (0046, versión 6, D-079)

No son parte del ensayo: corren con `tests/run.sh` sobre la base de prueba local y la imitación local de Supabase
(`tests/e2e/gateway.js`), nunca sobre producción. Entre paréntesis, las comprobaciones de la corrida completa del 9 de
diciembre en el árbol integrado. Los números de estas pruebas cambiaron en la integración: la versión 4 ya usaba la 580,
la 585 y la 450 (la 580 de esta versión es ahora la 600, la 585 la 605 y la 450 del navegador la 470).

- **`tests/sql/600_marcas_guardadas.test.sql` (262):** la migración 0046. Una sección por garantía y una por cada
  familia de defectos: las del prototipo (D1 aprobada sin revisión, D2 aprobada dos veces, D3 cruce con una marca del
  sistema, D4 apagado no bloquea nada, D5 apagado no guarda nada, D6 la misma marca dos veces, D7 el tope, D8 el reloj
  de la tableta) y las dos que encontró la revisión (D9, D10). Todo es relativo a ahora y al día de Costa Rica.
  Comprueba:
  - **El interruptor.** Sale apagado. Lo mueve solo el dueño con el código (el café, el contador y el dueño sin código
    reciben `owner_only`). Encenderlo se niega hasta registrar la confirmación del contador; una confirmación sin fecha
    lo deja funcionando como apagado; con la fecha, «hours». Apagarlo se puede siempre y queda en la bitácora.
  - **D5, apagado.** No se guarda nada; `reloj_marcar` es `clock_punch`.
  - **Encendido.** La marca guardada queda aparte, con la hora de la tableta, la de llegada y la diferencia; no es un
    turno y no está en `timesheet` (D1).
  - **D6.** Enviada otra vez responde «ya estaba», también con el mismo número y otros datos (`igual` = false).
  - **D8 y lo que se niega.** `reloj` con una tableta 20 minutos atrasada o sin reloj; `futura` y `antigua`; no se
    guardan una de 70 días, alguien que no es del equipo ni una sin número; el contador no envía marcas y un visitante
    no puede enviar ni leer.
  - **El PIN de la persona.** Un PIN equivocado no confirma; cada uno confirma solo las suyas; «no es mía» queda anotada.
  - **D1, una aprobación, D2, D3.** Sin PIN de encargado, las propias de un encargado, lo no confirmado o con alerta no
    se aprueba; la pareja aprobada crea un turno una sola vez; aprobar otra vez responde «revisada»; una marca sobre un
    turno del sistema queda `traslape` o `duplicada`.
  - **D4.** Las pendientes nunca impiden aprobar el período. Apagado, aprobar se niega («apagado»).
  - **Modo nota.** Aprobada queda como nota.
  - **El reloj pregunta.** Después de una entrada guardada sin confirmar, la marca con PIN responde «por_confirmar» y no
    registra nada. Con «es mía», la salida queda guardada con ella y confirmada.
  - **Lecturas e inmutables.** Lo que lee cada uno; las marcas y sus revisiones no se cambian ni se borran.
  - **D9.** Una marca con alerta en medio de una secuencia corta la pareja y nunca se salta. Aprobar en bloque aprueba
    solo lo que cada una hacía antes de aprobar: 'aprobada traslape traslape marcada marcada sin_pareja', 4.00 h y no
    22.50 h.
  - **D10.** Una marca guardada no retiene las marcas con PIN: una salida guardada vieja deja marcas normales; con un
    turno abierto y su salida guardada, la marca con PIN queda guardada como entrada (nunca un segundo turno abierto), y
    el viejo se cierra al aprobar; una entrada falsa se pregunta y,
    con «no es mía», la marca es normal; a lo sumo una marca con PIN queda guardada; en «nota», lo marcado con PIN suma
    horas.
  - **D7 con PIN.** El tope nunca toca las marcas con PIN; la 13.ª de la tableta, sí.
  - **Turno abierto con su salida guardada.** La planilla lo nombra y el período no se aprueba hasta cerrarlo; con
    «horas», aprobar la salida lo cierra; con «nota», queda como nota y se cierra a mano; apagado, aprobar se niega.
  - **Alertas y avisos.** «persona no activa» nunca se aprueba; una pareja de 13 horas se aprueba con el aviso
    «mas_de_12h».
  - **Revisión de la integración (sección 25, D-080).** Encendido, una marca con PIN mientras el turno abierto espera
    su salida guardada queda guardada: un solo turno abierto, ninguno cruzado; «También marcar salida» en la Caja cierra
    ese único turno y las marcas guardadas ya no pueden sumar esas horas otra vez; rechazar la salida guardada de un
    turno abierto lo dice («abierto»: la salida se pone a mano); una entrada guardada sin salida nombra el turno abierto
    que espera; apagado, `clock_punch` cierra el único turno abierto y nada guardado se aprueba como horas. Aprobar
    lleva lo que la lista mostró (`p_vistos`): sin eso se niega («sin_vista»); si otro aparato rechazó algo entretanto,
    «cambio» y nada aprobado (antes, una entrada mostrada como turno de 4 horas se aprobaba como uno de 8); con una lista
    nueva, se aprueba exactamente lo que muestra.
- **`tests/sql/concurrency-marcas.sh` (18):** con dos conexiones a la vez, en una base propia construida y borrada en
  cada corrida: la misma marca subida por dos pestañas (una fila); dos confirmaciones a la vez; una aprobación del
  encargado y otra del dueño (un turno y un «revisada»); aprobar y rechazar a la vez (sin bloqueo mutuo). Y la
  migración: aplicada dos veces se niega con «La migración 46 (marcas_guardadas) ya estaba aplicada: no se cambió
  nada.»; sobre una base cuya última migración es la 0044 (la 0045 revertida) se niega con «Falta aplicar antes la
  migración 45. Esta es la 46; la última aplicada es 44. No se cambió nada.» sin cambiar nada (desde la integración: el
  inicio de la 0046 es `canopy.migration_begin(46, …)`, que pide la 0045).
- **`tests/sql/605_reversion_0046.test.sql` (30; 31 desde D-083):** `reversion-0046.sql`, con marcas confirmadas, aprobadas y
  rechazadas. Se niega con una migración posterior. Quita exactamente 16 funciones; solo cambian `audit_log` y
  `settings` (el interruptor apagado con su línea); las marcas y revisiones siguen ahí, inmutables, con el ajuste y la
  confirmación. `release-check.sql` da `[46, 47]` y las siete funciones de las páginas (desde la integración de la
  versión 7 revierte antes la 0047). La 0046 se aplica otra vez idéntica;
  con la versión revertida, el dueño pone «hours», y al volver a aplicar la 0046 el interruptor queda apagado con la
  línea «clock_offline: hours → off (al aplicar la 0046)».
- **Navegador `470_marcas_guardadas` (12):**
  - **Inicio.** La fecha se pide solo para `clock_offline_rules`; sin fecha no se registra.
  - **Apagado** (también «hours» sin confirmación): el reloj es la versión 1 y la tableta no guarda nada.
  - **Encendido, con 402:** guardada en las dos copias, sigue después de recargar y sube sola.
  - **Subida repetida** («ya estaba»).
  - **Confirmación con PIN.** Nada viene marcado («Marque al menos una.»); «No es mía»; un PIN equivocado no anota
    nada. Después de una entrada confirmada, la salida con PIN queda guardada.
  - **Respuesta perdida de una marca con PIN.** La copia de la tableta lleva el mismo número y otra marca a los segundos
    es la misma: una sola salida, confirmada una vez.
  - **El reloj pregunta «¿Es suya?».** Cancelar no anota nada; «No es mía» da una entrada normal; «OK» guarda la salida.
  - **La bitácora apagada.** Sin «Aprobar» y sin «Aprobar las seleccionadas»; rechazar, sí. Encendida, un turno de 13
    horas se aprueba con el aviso «más de 12 horas: verifíquelo con la persona».
  - **Revisión del encargado.** Una selección que no se puede aprobar no se envía; se aprueba una pareja y el resto se
    rechaza en bloque.
  - **Revertida.** Las páginas son la versión 1.
  - **Contabilidad › Planilla.** Muestra las aprobadas y las pendientes y nombra el turno abierto con su salida
    guardada. Aprobar el período se niega hasta cerrarlo a mano; después se aprueba («Ana 8.00, Marta 8.00»).
  - **Revisión de la integración (D-080).** Con el turno abierto esperando su salida guardada, la marca con PIN queda
    guardada y nunca abre un segundo turno; rechazar esa salida avisa que el turno se cierra a mano en Horas; aprobar
    con una lista vieja (otro aparato rechazó entretanto) dice «cambió» y no aprueba nada.
- Ajustadas por la 0046: las pruebas de reversión encadenadas, `300_recipes`, `release-check.sql` (de la 0 a la 46, con
  las siete funciones de las páginas), `anonimizar.sql` (las marcas son datos del personal: nombres «Persona», aparato
  «Aparato N», motivos como texto libre, el ingreso vacío) y `production-snapshot.sql` (regenerado con la 0044, la 0045
  y la 0046 aplicadas: `0046` = 17).
- **Ensayo** (`tests/rehearsal/`): corrido por primera vez con la 0046 en la integración; `compare.py` declara
  `clock_offline` en «off», el valor con que sale, y el ensayo falla si una migración lo creara encendido.

- **Corrida completa** (`tests/run.sh`, 9 de diciembre, en el árbol integrado de las versiones 0 a 6, con Chromium
  completo):
  - lint, pasa;
  - pruebas SQL: 87 archivos, todos pasan (590 217, 595 22, `concurrency-consultas` 20; 600 230, 605 30,
    `concurrency-marcas` 18);
  - respaldo en dos partes, pasa; vigía 81 y lectura de consumo 230, pasan;
  - ensayo de migraciones 0000–0046, pasa; páginas en vivo 14 y 14, páginas del café vacío 2;
  - navegador: 494 pasan y 2 fallan, `320_home_reviews` R2 y R3, las mismas de la versión 4 (las páginas de reseñas,
    que desde esta máquina no se alcanzan: la pestaña nueva queda con la dirección vacía; las versiones 5 y 6 no tocan
    esos archivos);
  - «no tocar», pasa.
  - Una primera corrida completa falló además en el ensayo: `consultas_quieto` y `clock_offline` no tenían valor seguro
    declarado (arriba). Con los dos declarados en «off», el ensayo pasó solo y en la segunda corrida completa, que es la
    de arriba.
  - Además, con el navegador sin pantalla de esta máquina (Chrome for Testing 158.0.8127.88), una a la vez: 460 (12),
    470 (11), 430 (18), 431 (8), 432 (8), 450 (7), 455 (9), 010 (3), 020 (4), 070 (10), 100 (6), 280 (1) y 300 (7)
    pasan. En esta copia, que tiene la historia, la prueba 11 de la 460 comparó con `aa9837f` sin tener que traerlo.
  - Después de los documentos, el lint, «no tocar» y `lang-check.js` pasan solos.

- **Corrida completa después de la revisión de la integración** (`tests/run.sh`, 9 de diciembre, D-080, el árbol de
  0b40198, con Chromium completo):
  - lint, pasa (con la regla 20: ningún enlace simbólico guardado en el repositorio);
  - pruebas SQL: 87 archivos, todos pasan (580 86, 590 227, 595 22, `concurrency-consultas` 23; 600 262, 605 30,
    `concurrency-marcas` 18);
  - respaldo en dos partes, pasa; vigía 81 y lectura de consumo 230, pasan;
  - ensayo de migraciones 0000–0046, pasa; páginas en vivo 14 y 14, páginas del café vacío 2;
  - navegador: 496 pasan y 2 fallan, `320_home_reviews` R2 y R3, las mismas de siempre (las páginas de reseñas no se
    alcanzan desde esta máquina; corrida sola, fallan igual);
  - «no tocar», pasa.
  - Además, con el navegador sin pantalla de GitHub (Chrome for Testing 158.0.8127.88, con `CI`), una a la vez: 460
    (13; la 11 comparó con `aa9837f`), 470 (12), 403 (9), 430 (18), 431 (8), 432 (8), 450 (7), 455 (9), 010 (3), 020
    (4), 070 (10), 100 (6), 280 (1) y 300 (7) pasan.
  - Y la revisión de las páginas en vivo contra la versión que sirve hoy la rama del sitio (`gh-pages` 66cb289, la
    v2026.11.10-1), sobre la copia del ensayo con la 0046: 14 de 14.

## Pruebas automáticas del sitio público separado (0047 y el contrato, versión 7, D-081)

No son parte del ensayo: corren con `tests/run.sh` sobre bases de prueba locales y no tocan producción, Supabase,
GitHub ni Cloudflare. En lugar del lugar publicado se usa uno de prueba, que la pasarela de pruebas
(`tests/e2e/gateway.js`) sirve en el puerto del sitio + 2000. Entre paréntesis, las comprobaciones de la corrida
completa del 9 de diciembre en el árbol integrado (versiones 0 a 7). El contrato está en `supabase/contrato/` con el
número provisional 48: ninguna prueba lo espera como migración del repositorio.

**Pruebas de la base**

- **`tests/sql/620_sitio_publico.test.sql` (84; 131 desde la revisión del 10 de diciembre, D-082; 146 desde la segunda
  revisión, el mismo día):** las funciones
  `sitio_menu`, `sitio_tablero`, `sitio_pantalla`, `sitio_menu_habitacion`, `sitio_vivo` y `sitio_publicacion`.
  - Su forma es fija y no traen ninguna columna interna ni nombres del personal.
  - Cada sello es el SHA-256 del texto exacto que guarda el publicador. Cambia exactamente cuando cambia lo que muestra
    cada página; lo agotado va aparte.
  - Lo que se baja de una función trae el sello de su propia lectura: un cambio que vuelve atrás (A→B→A) baja con el
    sello de B.
  - El menú de la habitación sale solo con un código válido.
  - Las lecturas tienen límites (EXPLAIN).
  - La llave pública puede ejecutar las funciones, y ningún permiso de tabla cambia.
  - Agregado en la revisión (D-082): cada página recibe solo sus columnas (`p_forma`: portada, habitación, QR,
    pantalla, tablero) con los mismos precios; con `p_tengo` igual al sello de ahora la respuesta es diminuta (el
    sello y lo agotado), y con otro sello trae el menú; `sitio_vivo` con el «h» de la respuesta anterior contesta solo
    «igual», y esa respuesta pesa menos que `pantalla_sello` para el menú, las promociones y el tablero; la pregunta
    del publicador (`p_pagina` = `publicador`) da el mismo sello que `sitio_publicacion` y cambia con lo agotado, con
    los datos de una TV y con los ajustes del tablero; un producto sin categoría (que no está en ningún menú) no entra
    en lo agotado ni en los conteos, y agotarlo no cambia ni la lectura viva, ni el sello del publicador, ni la
    Pantalla A.
  - Agregado en la segunda revisión (sección 13): cada respuesta de las seis funciones sale en JSON compacto (ningún
    espacio entre sus partes; los espacios, comas y dos puntos dentro de un nombre o una descripción quedan intactos, y
    se lee como el mismo jsonb) y pesa menos que el mismo contenido con los espacios de jsonb; una forma desconocida
    contesta `{ok: false, error: unknown_form}` (también en la habitación, con un código válido); un «tengo» o un «h»
    que no son 64 letras hexadecimales en minúscula (en mayúsculas, uno de más, un texto enorme) cuentan como ninguno.
- **`tests/sql/625_reversion_0047.test.sql` (17; 18 desde la segunda revisión; 19 desde D-083):** la reversión de las quince funciones
  y la vuelta a aplicar. En el árbol integrado revierte solo la 0047: la base queda en la 46. La lista de las quince se
  ordena byte a byte
  (`collate "C"`), como hacen la 595 y la 605 desde `a210cb2`: en una base con otro orden (en GitHub, `en_US.utf8`;
  aquí se probó con ICU `en-US`) salía en otro orden y fallaba. Agregado en la revisión: sin la 0046, la 0047 se
  niega con su mensaje y no cambia nada (la base queda en la 45, sin ninguna función `sitio_`). Desde la segunda
  revisión, además: la primera sentencia de la 0047 es `migration_begin` (la cuenta de funciones después de deshacer
  no podía mostrar por sí sola que nada corre antes de la negativa; movida al final, la prueba falla).
- **`tests/sql/630_sitio_contrato.test.sql` (44; 48 desde la segunda revisión):** el contrato.
  - Anota lo que cierra.
  - Quita a `anon` la lectura de cada tabla, también de las tablas nuevas.
  - Toda regla que dejaba listar las fotos sin sesión (también una «to public») queda solo para el personal. La regla
    de otro depósito no se toca.
  - Se niega sin la 0047, o si queda una tabla, una columna o una regla de fotos legible.
  - Las funciones siguen funcionando con la llave pública.
  - Agregado en la integración: el contrato renumerado a 49, con otra 48 en medio, se aplica; con una 47 que no se
    llama `sitio_publico`, se niega. Su guardia exige la 0047 por número y por nombre (la guía, «Renumerar el
    contrato»).
  - Agregado en la segunda revisión: con el contrato y la llave pública, las formas nuevas: `sitio_menu('qr', sello)`
    da la respuesta diminuta, `sitio_vivo` con «h» contesta «igual», la pregunta del publicador también, y
    `sitio_menu_habitacion` con «tengo» da la respuesta diminuta con `ok`.
- **`tests/sql/635_reversion_0048.test.sql` (17; 21 desde la segunda revisión):** devuelve exactamente lo anotado,
  también cada regla de fotos.
  - Se niega sin el contrato.
  - Se niega si hay una migración posterior.
  - Agregado en la segunda revisión: después de revertir el contrato, las mismas cuatro preguntas que la 630.
- **`tests/sql/240_release_check.test.sql` (21):** `anon_reads_tables` (también por columnas), `anon_reads_new_tables`
  y `anon_lists_menu_photos`. La excepción de la rama para las migraciones 45 y 46 ya no está: la serie llega a la 47.
- **Otras pruebas de la base:** las reversiones en cadena (340 a 585) revierten la 0047, la 0046 y la 0045 antes de la
  suya; la 595 y la 605 revierten primero la 0047; `concurrency-marcas.sh` también. Sus valores de
  `migrations_missing` suman la 47.

**Pruebas del publicador, del vigía y del respaldo**

- **`tests/ops/test-publicador.py` (113; 137 desde la revisión, D-082; 146 desde la segunda revisión; 206 desde D-083; 253 desde su enmienda; 268 desde su segunda enmienda):** el
  publicador, con una base de Supabase de
  prueba dentro del mismo programa (solo la biblioteca estándar de Python).
  - Rechaza la llave secreta.
  - Rechaza una lectura con forma o conteos equivocados, o más vieja.
  - Rechaza un menú con menos de 3 productos, también la primera vez.
  - Rechaza una baja frente a la copia más grande de 14 días, aunque venga de a poco en varias corridas, salvo con
    «aceptar baja».
  - Guarda el texto con su sello, y SHA-256(texto) = sello.
  - Pide cada foto a Supabase una sola vez: ninguna en una corrida sin cambios, solo las nuevas cuando las hay, a lo
    sumo 40 y 2 minutos por corrida, y los datos se publican igual.
  - Si nada cambió, no escribe nada, salvo el latido. Sale con 3 si rechaza.
  - En el flujo de GitHub, la rama `gh-pages` que no se puede leer deja la corrida en rojo, sin escribir nada, y el
    latido semanal corre aunque se rechace la lectura.
  - Agregado en la revisión: primero la pregunta diminuta (`sitio_vivo` con el sello de lo publicado); sin cambios, no
    lee nada más. Una foto que no pudo copiar (que no es una foto, un AVIF, más de 15 MB según su `Content-Length`, que
    se rechaza sin bajarla, una redirección a otro servidor) queda anotada y no se vuelve a pedir en las corridas
    siguientes, sino al día siguiente; tras un error 5xx, a los 10, 20, 40 y 80 minutos. Cada corrida dice cuántas fotos
    pidió, también sin cambios. Un manifiesto sin su sello (de un publicador anterior) se lee entero una vez.
  - Agregado en la segunda revisión: P17 comprueba las líneas «Fotos pedidas…: 0.» y «Bytes de fotos bajados…: 0.» y el
    orden de las preguntas cuando la lectura completa no encuentra cambios; P21, que un «igual» con una hora anterior a
    la última lectura lleva a leer todo; P22 (una foto de 5 MB servida como `application/octet-stream` y un AVIF de
    2 MB): el primer día baja solo las otras fotos y 16 bytes, guarda la fecha de cada rechazo, y los días 2 a 4 pide
    «si cambió desde entonces» y recibe 304 con 0 bytes; un servidor sin fechas cuesta 16 bytes; después de volver a
    subirla, se copia; P23: un 401, un 402 y un 403 se vuelven a pedir a los 10 minutos, un 404 al día.
- **`tests/ops/test-copiar-fotos.py` (52, D-083; 60 desde su enmienda):** la copia de fotos de «Publish website», con una imitación de
  Supabase dentro del mismo programa: la primera publicación baja todo y anota la fecha de cada foto; la segunda, sin
  cambios, pregunta «¿cambió desde esa fecha?», recibe 304 y baja 0 bytes; solo se bajan las fotos nuevas o cambiadas;
  una copia que no coincide con su huella o sin fecha se baja entera; el corte y una foto que falla siguen igual. Desde
  la enmienda (F8): una fecha que no es fecha o que está en el futuro no se guarda, y esa foto se baja entera la próxima
  vez.
- **`tests/ops/test-publicador.py`, P24 (D-083):** Supabase sin responder, con un reloj simulado: en rojo solo la
  primera corrida del corte, la que pasa de 8 horas (14 con `--latido 12`) y una por día; en verde las demás, con
  «Supabase no responde: se mantiene la copia publicada de <hora>»; las fallas propias, en rojo cada vez. Desde la
  enmienda: un 500 con un código de la función del café (XX000; desde la segunda enmienda también P0002 y PGRST300) en
  rojo cada vez; un 500 con 08006 y un 503 PGRST002, caída; un corte corto que vuelve (14:10 → 14:30) y otro al día
  siguiente, sin «hace más de un día»; un corte nuevo dentro del día dice «Sin respuesta desde algún momento después…»;
  y una tabla de `es_caida` (nombre que no existe, certificado inválido, conexión cortada en el saludo TLS, respuesta
  incompleta, 520 a 530). Desde la segunda enmienda: un 500 con 57014 (una consulta cortada por su tiempo límite:
  Supabase sobrecargado) o con 58030 (un error de lectura de la base) es caída, en verde entre avisos (en la enmienda
  57014 era falla propia, en rojo cada vez); el corte nuevo dentro del día dice «Sin respuesta desde algún momento
  después del <hora>, cuando todavía respondía», con la más tarde entre la hora en que volvió a responder y la de
  lectura de la copia publicada (un caso nuevo: volvió a las 08:30, la copia se escribió otra vez a las 09:00 y el corte
  siguiente dice 09:00; antes decía «después de que volvió a responder, el <hora>»); un corte un día o más después de un
  corte cerrado ya olvidado empieza de nuevo, sin esa frase, y la corrida en verde siguiente da su hora exacta; la tabla
  de `es_caida` tiene 32 casos (29 en la enmienda: 57014 pasa a caída y se agregan 58030, 58000 y 58P01, caída).
- **`tests/ops/test-vigia.js` (106):** además de lo de la versión 4, la copia publicada.
  - Avisa una vez si la copia está quieta 8 horas o no se puede leer dos veces, y una vez a la vuelta.
  - Una dirección mal escrita nunca detiene la vigilancia de la base.
- **`tests/backup/test-backup-pipeline.sh`, sección 2c:** una copia con el contrato, restaurada con `restore.sh`, sigue
  cerrada. `anon` no lee `menu_items` ni una tabla creada después; el personal con sesión sí.
- **El ensayo (`tests/rehearsal/`):** aplica 0000 a 0047. Su lista revisada de funciones que la llave pública puede
  ejecutar suma las seis `sitio_*` (D-081): la primera corrida con la 0047 se negó por ellas, como debe.

**Pruebas en el navegador**

- **`tests/e2e/specs/480_sitio_publico.spec.js` (5):**
  - las seis páginas públicas leen la copia y ninguna tabla, con una sola pregunta (`sitio_menu` en las páginas del menú,
    `sitio_vivo` en las TV);
  - con el publicador detenido, un precio nuevo se ve en seguida desde las funciones;
  - lo agotado se oculta en seguida;
  - las fotos salen primero de la copia propia del sitio, después de la del publicador, y nada de Supabase Storage;
  - con «publico» vacío, todo lee como antes.
- **`tests/e2e/specs/481_sitio_caidas.spec.js` (4):**
  - Con Supabase sin respuesta:
    - el menú QR muestra la copia con su nota y su hora;
    - la portada, la habitación, la Pantalla B y el tablero viejo nunca la muestran;
    - la Pantalla A recién encendida muestra solo nombres;
    - ninguna página lee tablas.
  - La regla de frescura en las dos TV: al día → por confirmar → sin verificar.
  - Con la 0047 revertida, todo lee como antes y el publicador se niega.
  - La página de la habitación funciona con su código.
- **`tests/e2e/specs/482_sitio_contrato.spec.js` (3):**
  - con el contrato y el lugar vacío, la lectura de tablas es rechazada y cada página usa su función; con el lugar
    puesto, cero lecturas de tablas;
  - el chat de la habitación, la copia de fotos de la versión 3 y el publicador siguen funcionando;
  - las páginas viejas en caché se rompen como dice la guía, y se arreglan al recargar. Desde la integración, esas
    páginas viejas son las de `b2165f8` (las seis páginas públicas, idénticas byte por byte a las de antes de
    `sitio.js`), que la prueba trae por su SHA cuando la copia del repositorio es de un solo commit, como en GitHub; si
    no puede leerlas, falla y dice por qué.
- **`tests/e2e/specs/483_sitio_revision.spec.js` (5; 9 desde la revisión de la integración, D-082; R7 y R9 reescritas
  en la segunda revisión):** lo que agregaron
  las revisiones.
  - R1: una parte cambiada en el lugar bajo su propio sello se rechaza. El menú QR y la Pantalla A leen la función y
    muestran el nombre y el precio de la base. Durante una caída, esa parte tampoco se muestra.
  - R2: un precio cambiado y devuelto mientras una TV baja de una función (A→B→A) nunca queda «al día» en la Pantalla A,
    la Pantalla B ni el tablero viejo.
  - R3: los errores 402, 429 y 401 no son una tarjeta mala.
    - La página de la habitación muestra su aviso de caída («no pudimos comprobar su tarjeta»), con el lugar vacío y
      puesto. Un código desconocido sigue diciendo «no válida».
    - Con 402, el menú QR muestra la copia con fecha y la Pantalla A solo nombres.
  - R4 (reescrita en la revisión de la integración): con la copia atrasada, la portada, el menú QR y la habitación hacen
    **una** pregunta (con el sello de su copia y sus columnas) cuya respuesta es el menú de la base: ninguna segunda
    petición, nada de la copia vieja, ninguna tabla; el código de la habitación va solo en el cuerpo de un POST.
  - R5: la copia sin confirmar:
    - nunca se muestra si tiene más de 3 días;
    - un menú abierto hace rato usa el manifiesto más nuevo;
    - cuál copia es más nueva se decide con la hora del servidor, aunque el reloj del teléfono vaya 10 horas
      adelantado.
  - R6: un navegador sin SHA-256 (`crypto.subtle`) nunca usa la copia: el menú QR, la portada, la habitación y la
    Pantalla A leen la función, no bajan ninguna parte publicada y no leen tablas.
  - R7: un lugar aparte que se cuelga (acepta y nunca contesta), entero o solo sus partes, no deja ninguna página en
    blanco: el menú de la base en pocos segundos (a lo sumo 6 y 8 en la prueba; antes, 12 o más), y la Pantalla A al día.
    Desde la segunda revisión: cada página hace una sola pregunta, sin «tengo»; con el manifiesto esperado hasta 5 s, la
    Pantalla A queda al día en menos de 8 s (esperarlo dos veces tarda 10 o más); con solo la lista de fotos colgada, el
    menú QR usa su copia, pregunta una vez con el sello del manifiesto y se dibuja en menos de 6 s (el manifiesto no
    espera la lista de fotos).
  - R8: un producto agotado sin categoría: el publicador publica, y la Pantalla A y el tablero viejo bajan el menú una
    vez y lo sostienen (antes lo bajaban en cada vuelta).
  - R9 (reescrita en la segunda revisión): el costo, medido en el mismo navegador contra la lectura de tablas de hoy de
    cada página (portada, menú QR, habitación). En cada estado (la copia al día; su parte tarda, falta o está cambiada;
    la copia atrasada), cada página hace exactamente una pregunta (la habitación, `room_lookup` y
    `sitio_menu_habitacion`), ninguna lectura de tablas; con la copia al día la respuesta pesa a lo sumo 400 bytes
    (medido: 136 a 147), y cada respuesta completa pesa menos que la lectura de hoy (medido: 11 212 frente a 12 091,
    6 704 frente a 7 215, 8 738 frente a 9 331). Un menú QR que queda abierto: tras una respuesta completa vuelve a mirar
    el manifiesto y, publicado el cambio, su siguiente actualización lleva el sello nuevo y recibe la respuesta
    diminuta. La lectura viva de una TV sin cambios pesa menos que `pantalla_sello`.
- **Las pruebas del navegador que revierten migraciones:** la 300 y la 450 revierten la 0047, la 0046 y la 0045 antes
  de la suya; la 460 (`revert0045()`) y la 470 revierten primero la 0047.

- **Corrida completa en el árbol integrado** (`tests/run.sh`, 9 de diciembre, D-081, versiones 0 a 7, con Chromium
  completo; 82 min 27 s en esta máquina):
  - lint, pasa;
  - pruebas SQL: 91 archivos, todos pasan (620 84, 625 16, 630 44, 635 17, 240 21; 590 227, 595 22, 600 262, 605 30,
    `concurrency-consultas` 23, `concurrency-marcas` 18);
  - respaldo en dos partes (con la sección 2c), pasa; vigía 106, lectura de consumo 230 y publicador 113, pasan;
  - ensayo de migraciones 0000–0047, pasa; páginas en vivo 14 y 14, páginas del café vacío 2;
  - navegador: 513 pasan y 2 fallan, `320_home_reviews` R2 y R3, las mismas de siempre (las páginas de reseñas no se
    alcanzan desde esta máquina; corrida sola, fallan igual). Entre las que pasan: 480 (5), 481 (4), 482 (3), 483 (5),
    450 (7), 455 (9), 460 (13), 470 (12) y 300 (7);
  - «no tocar», pasa.
  - Una primera corrida del ensayo con la 0047 se negó: su lista revisada de funciones que la llave pública puede
    ejecutar no tenía las seis `sitio_*` (arriba). Con ellas, el ensayo pasó solo y en la corrida completa.
  - Después de la corrida, la 625 se probó también en una base ICU `en-US` (arriba): falló por el orden y, con
    `collate "C"`, pasa allí y aquí. En esa base, la 620, la 630, la 635 y la 240 pasan sin cambios; la 595 falla
    como en GitHub sin `a210cb2`, que se unió después a esta rama (054aa94): con él, la 595 pasa también allí.
  - Después de los documentos, el lint, «no tocar» y `lang-check.js` pasan solos.
  - Las pruebas con el navegador sin cabeza de GitHub no se anotaron en la integración (quedó una marca sin llenar, que
    encontró su revisión): se hicieron en la revisión, con el árbol corregido (abajo, D-082).

- **Revisión de la integración** (10 de diciembre, D-082, con el árbol corregido):
  - solas, antes: la 620 (131) y la 625 (17) en una base `C.UTF-8` y en una ICU `en-US`; el publicador (137); 480 (5),
    481 (4), 482 (3) y 483 (9) con Chromium completo;
  - corrida completa (`tests/run.sh`, Chromium completo, 77 min 15 s): lint; SQL 91 de 91; respaldo; vigía 106,
    consumo 230 y publicador 137; ensayo 0000–0047 (páginas en vivo 14 y 14, café vacío 2); navegador 516 pasan y 3
    fallan: `320_home_reviews` R2 y R3 (las de siempre) y la prueba de reversión de la 470, que leyó `#keptLeftList`
    una sola vez, antes de que lang.js lo tradujera («Luis · Clock-in at 20:47 · the switch is off»). Con
    `requestAnimationFrame` retrasado 400 ms, la prueba como estaba falla siempre así y la corregida (lee hasta que la
    lista esté en español) pasa; «no tocar», pasa;
  - el navegador sin cabeza que usa GitHub (Chrome for Testing 158.0.8127.88, con `CI`), un archivo a la vez, ya con
    la 470 corregida: 480 (5), 481 (4), 482 (3), 483 (9), 470 (12), 450 (7), 455 (9), 460 (13), 300 (7), 010 (3), 110
    (5), 330 (1), 440 (8), 445 (9) y 446 (3), todas pasan (34 min);
  - corrida completa otra vez, con la 470 corregida (78 min 30 s): lint; SQL 91 de 91; respaldo; vigía 106, consumo
    230 y publicador 137; ensayo (14 y 14, 2); navegador 517 pasan y 2 fallan, solo `320_home_reviews` R2 y R3 (la
    470, 12 de 12); «no tocar», pasa;
  - después de los documentos, el lint, «no tocar» y `lang-check.js` pasan solos.

- **Segunda revisión** (10 de diciembre, D-082, sobre f8ae3ff):
  - cada falla, reproducida antes de corregirla, y cada prueba nueva, comprobada contra el código de antes: la 470 a las
    06:24 UTC (dos pruebas fallan con el día en el texto; corregida, 12 de 12 a las 06:27); el publicador de f8ae3ff
    falla 6 (P17, P22 cuatro veces, P23); sin la línea de fotos en la lectura completa sin cambios falla P17, sin la
    guarda del reloj falla P21; el `sitio.js` de f8ae3ff falla R7 y R9 (dos preguntas), sin `revisar` falla R9 (la
    página abierta), sin la guarda `!manPend` falla R7 («al día» a los 10 386 ms), con el manifiesto esperando la lista
    de fotos falla R7 (ninguna copia usada); con la 0047 de f8ae3ff falla R9 («12181 B» no es menos que «12091 B»);
    con `migration_begin` al final de la 0047 falla la 625;
  - solas, en una base ICU `en-US` (`tests/build-db.sh` cambiado un momento y devuelto con `git checkout`): 620 (146),
    625 (18), 630 (48), 635 (21), 590 (227), 595 (22), 600 (262), 605 (30) y `concurrency-consultas` (23), todas pasan;
  - la espera de la 590 y de `concurrency-consultas`: su cuenta da 660, 360, 1, 0, 0 y 0 segundos a las 06:00, 06:05,
    06:10:59, 06:11:01, 05:59 y 18:00 UTC; no se corrió dentro de esa ventana;
  - corrida completa (`tests/run.sh`, Chromium completo, 80 min 43 s): lint; SQL 91 de 91 (620 146, 625 18, 630 48,
    635 21, 590 227, `concurrency-consultas` 23); respaldo; vigía 106, consumo 230 y publicador 146; ensayo 0000–0047
    (páginas en vivo 14 y 14, café vacío 2); navegador 517 pasan y 2 fallan, solo `320_home_reviews` R2 y R3 (las de
    siempre); 480 a 483 tardaron 274 s (220 en la primera revisión: R7 38 s y R9 55 s); «no tocar», pasa;
  - el navegador sin cabeza que usa GitHub (Chrome for Testing 158.0.8127.88, con `CI`), un archivo a la vez: 470 (12),
    480 (5), 481 (4), 482 (3) y 483 (9), todas pasan (6 min 27 s);
  - después de los documentos, el lint, «no tocar» y `lang-check.js` pasan solos.

- **Cierre de las brechas de la auditoría (D-083)** (jueves 10 de diciembre, el árbol integrado de las tres ramas de
  D-083 con los documentos; ninguna migración cambió, la 0041 sigue igual byte a byte a la de `64b7a52`):
  - cada prueba nueva, comprobada contra el código de antes: `test-copiar-fotos.py` con el `copiar-fotos.py` de
    `8b5469a` falla 21 de 52; el publicador con los archivos de `8b5469a` falla 35 de 206; la 550 sin la sección
    `caja_subida_despues` falla 5; la 530 con 14 días en la herramienta falla 6; `concurrency-papel` sin el candado de
    `_papel_registrar` falla 4; con los encabezados viejos de `reversion-0041` a `0046` fallan 6 pruebas, y con los de
    `reversion-0036` a `0040` fallan las cinco (450, 470, 500, 520 y 525); lint 18 sin la guarda de la versión publicada
    falla 3; lint 22 con la línea vieja de «no tocar» falla 10;
  - corrida completa (`tests/run.sh`, Chromium completo, 78 min 57 s): lint; SQL 92 de 92 (450 41, 470 74, 500 134,
    520 59, 525 28, 530 55, 545 26, 550 45, 565 20, 575 20, 585 17, 595 23, 605 31, 625 19, `concurrency-papel` 8);
    respaldo; vigía 106, consumo 230, publicador 206 y copia de fotos 52; ensayo 0000–0047 (páginas en vivo 14 y 14,
    café vacío 2); navegador 517 pasan y 2 fallan, solo `320_home_reviews` R2 y R3 (las de siempre: corrida sola
    después, fallan igual, porque las páginas de reseñas no se alcanzan desde esta máquina); «no tocar», pasa, frente a
    `v2026.11.10-1` (`cb1d740`);
  - ninguna prueba del navegador cambió: siguen siendo 519.
  - el navegador sin cabeza que usa GitHub (Chrome for Testing 158.0.8127.88, con `CI`), un archivo a la vez, las que
    usan lo que cambió (el publicador, la copia de fotos, los encabezados de las reversiones): 300 (7), 445 (9), 480 (5),
    481 (4), 482 (3) y 483 (9), todas pasan (10 min 2 s);
  - solas, en una base ICU `en-US` (`tests/build-db.sh` cambiado un momento y devuelto con `git checkout`): 450 (41),
    470 (74), 500 (134), 520 (59), 525 (28), 530 (55), 540 (128), 545 (26), 550 (45), 565 (20), 575 (20), 585 (17),
    595 (23), 605 (31), 625 (19) y `concurrency-papel` (8), todas pasan;
  - después de los documentos, el lint, «no tocar» y `lang-check.js` pasan solos.
  - **Enmienda** (jueves 10 de diciembre, la revisión de esta ronda sobre `ddc807a`; D-083, «Amendment»; ninguna
    migración cambió):
    - cada prueba nueva, comprobada contra el código de antes: la 550 con la herramienta de `ddc807a` falla 1 de 53 (la
      41: la nota registrada después de que llegó la venta salía como posible doble; en una base local, antes
      `True ['P07-002']`, ahora `False []`); siete mutantes de la herramienta (la regla de `entered_at`, la nota
      anulada, un `where true` y las ventas anuladas, sin pagar, reembolsadas y canceladas) hacen fallar la 550 cada
      uno; el publicador con la regla vieja de los 5xx falla 9 de 253 y con el `publicar.py` de `ddc807a` falla 18; sin
      olvidar el corte cerrado avisado hace un día o más falla 1, sin `tras` fallan 2, sin las dos guardas `not volvio`
      fallan 6; la copia de fotos con el `copiar-fotos.py` de `ddc807a` falla 4 de 60; el lint 23 falla sin la línea
      `live-build` y con `live-build` en `77a5fb1`; con una guarda que se salta la versión publicada que falta, la
      prueba vieja del lint 18 pasaba y la nueva falla; con «no tocar» mirando solo el árbol, falla el caso nuevo del
      índice;
    - corrida completa (`tests/run.sh`, Chromium completo, 80 min 47 s): lint; SQL 92 de 92 (550 53, `concurrency-papel`
      8); respaldo; vigía 106, consumo 230, publicador 253 y copia de fotos 60; ensayo 0000–0047 (páginas en vivo de
      `66cb289`, la última que publicó «Publish website», según GitHub; 14 y 14: en cada corrida 10 se aplican y 4 dicen
      «nothing to check»; café vacío 2); navegador 517 pasan y 2 fallan, solo `320_home_reviews` R2 y R3 (corrida sola
      después, fallan igual: las páginas de reseñas no se alcanzan desde esta máquina); «no tocar», pasa, frente a
      `v2026.11.10-1` (`cb1d740`);
    - ninguna prueba de `tests/e2e` cambió: siguen siendo 519. Solo cambió la del ensayo de las páginas en vivo;
    - el navegador sin cabeza que usa GitHub (Chrome for Testing 158.0.8127.88, con `CI`): el ensayo de las páginas en
      vivo con `66cb289`, 14 de 14 (1 min 37 s), y a mano con `LIVE_PAGES_BUILD=antes` (`77a5fb1`), 14 de 14 (1 min
      33 s);
    - sola, en una base ICU `en-US` (`tests/build-db.sh` cambiado un momento y devuelto con `git checkout`): 550 (53),
      pasa;
    - después de los documentos, el lint, «no tocar» y `lang-check.js` pasan solos.
  - **Enmienda 2** (jueves 10 de diciembre, la revisión de `0b69928`, los arreglos de la enmienda; D-083, «Segunda
    enmienda (revisión de 0b69928)»; ninguna migración cambió, la 0041 sigue igual byte a byte a la de `64b7a52` y la
    0047 no se tocó):
    - cada prueba nueva, comprobada contra el código de antes: la 550 (73) con la regla de la enmienda (la nota
      registrada antes de que la venta subiera) falla 2 (#71 y #72); con la regla del revisor (solo la nota registrada
      con esa venta entre sus parecidas) falla 1 (#71: la venta que llegó entre la lista y la confirmación salía sin
      `posible_doble`); solo con la nota negada, falla 1 (#71: la venta mostrada para otra hora); sin ninguna exclusión,
      fallan 3 (#41, #71 y #72); sin `o.part_of is null`, fallan 2 (#71 y #73); sin las dos condiciones de devolución
      redundantes juntas, `o.refunded_at is null` y la de la fila de devolución (`not exists (… x.refund_of = o.id …)`),
      falla 1 (#41), y sin una sola de ellas pasa: son redundantes a propósito, como en la 0041 (`manager_refund_order`
      escribe las dos en la misma transacción). La tercera, `o.refund_of is null` (una devolución listada como venta
      subida tarde), queda como en la 0041 y sin prueba: una devolución entra el mismo día en que se hace, antes de que
      se pueda registrar una nota de ese día; sin ella, sola o con `o.refunded_at is null`, pasa (*corregido en la
      revisión de la integración: aquí decía «las dos condiciones de devolución» sin nombrarlas, y la segunda enmienda
      nombraba `refund_of` y `refunded_at`, sin las que la 550 pasa*). El publicador (268) sin 57014 en las caídas
      falla 2, sin la clase 58 falla 4, sin la hora más tarde de «tras» falla 3 y sin olvidar «tras» con el corte
      olvidado falla 3. El lint 23 (19 casos) con `live-pages.sh` devuelto a la línea de 40 caracteres falla (2 casos;
      3 si además se quita la guarda) y sin la guarda sola falla 1. Las de la 550 (#71, #72 y #73), la del 57014 y la
      del lint 23 se repitieron en la integración;
    - corridas del arreglo del código (`wip/fx2-codigo`): SQL 92 de 92 (550 73, `concurrency-papel` 8); la 550 sola en
      una base ICU `en-US` (`tests/build-db.sh` cambiado un momento y devuelto con `git checkout`), 73, pasa; vigía 106,
      consumo 230, publicador 268 y copia de fotos 60; ensayo (`tests/rehearsal/run.sh`) en verde, páginas en vivo de
      `66cb289` 14 de 14 sobre la copia migrada y 14 de 14 más 2 sobre la del reinicio; `live-pages.sh --dry-run` da
      `66cb289` sin pedir nada y `77a5fb1` con `LIVE_PAGES_BUILD=antes`; ninguna prueba del navegador cambió (nada de
      `website/` ni de `tests/e2e` cambió), así que no se corrieron;
    - en la integración, después de unir las dos ramas y de los documentos: lint (con el 23 en 19 casos), «no tocar»
      (frente a `v2026.11.10-1`, `cb1d740`), `lang-check.js` y `git diff --check` pasan; SQL 92 de 92 (540 128, 550 73,
      `concurrency-papel` 8); respaldo; vigía 106, consumo 230, publicador 268 y copia de fotos 60; ensayo 0000–0047 con
      las páginas en vivo de `66cb289`, 14 de 14 sobre la copia migrada y 14 de 14 más 2 sobre la del reinicio;
      `tests/build-db.sh` y `supabase/migrations/` iguales a los de `0b69928`. El navegador (`tests/e2e`) no se volvió a
      correr: nada de `website/` ni de `tests/e2e` cambió desde `0b69928` (517 pasan y 2 fallan, solo `320_home_reviews`
      R2 y R3, en la enmienda);
    - en la revisión de la integración (`f0908de`; D-083, «Check of the integration»): la 550 pasa de 73 a 79 con los
      casos 5 y 6 del tercer día, comprobados después de la cuenta en partes para que #1 a #73 sigan con su número (caso
      5: una venta confirmada para una nota y mostrada después para otra, cuya hora el encargado corrige antes de
      registrarla, sigue con `posible_doble` junto a esa otra, #76; caso 6: una venta mostrada para la nota 009 y
      registrada como 010, con el número corregido, sigue con `posible_doble` junto a la 010, #79). Contra el código de
      antes, con una copia cambiada y devuelta: sin exigir que el registro sea el de ESA nota (el `papel_venta` de
      cualquier nota) falla 1 (#76); sin exigir que la nota negada lleve ESE número (la de cualquier número) falla 1
      (#79); sin `error = 'similar'` pasa, y no puede fallar: solo la nota negada «similar» guarda una lista. Con los
      casos nuevos, la regla de la enmienda falla 4 (#71, #72, #76 y #79), la del revisor 2 (#71 y #79), solo la nota
      negada 2 (#71 y #76), sin ninguna exclusión 4 (#41, #71, #72 y #76) y sin `o.part_of is null` siguen 2 (#71 y
      #73). Las condiciones de devolución, como arriba. Corridas: lint, «no tocar» (frente a `v2026.11.10-1`,
      `cb1d740`), `lang-check.js` y `git diff --check` pasan; SQL 92 de 92 (540 128, 550 79, `concurrency-papel` 8); la
      550 sola en una base ICU `en-US` (`tests/build-db.sh` cambiado un momento y devuelto como estaba), 79, pasa;
      `supabase/migrations/` y `tests/build-db.sh` iguales a los de `f0908de`, y la 0041 igual byte a byte a la de
      `64b7a52`. El respaldo, las operaciones, el ensayo y el navegador no se volvieron a correr: nada de lo que corren
      cambió (de `ventas-papel.sql` solo cambió un comentario de la cabecera).

## Si algún día quiere un proyecto de pruebas permanente

El dueño decidió el 2026-10-14 **no** crear un segundo proyecto de Supabase (la experiencia de cambiar de base en otro
proyecto pesó más que la comodidad). Esta sección queda por si cambia de idea: con un proyecto de pruebas, el mismo
ensayo corre con destino `proyecto-pruebas`, y además se puede navegar la copia desde un sitio de pruebas.

### 1 · Proyecto de pruebas en Supabase (gratis)

1. Vea el plan de la organización del café (Supabase → la organización → **Billing**; E-10):
   - **Free**: el plan gratis da **dos proyectos gratis activos**, sumando todas las organizaciones donde usted es
     Owner o Administrator (los pausados no cuentan). Pruebas es el segundo: si ya tiene otro proyecto gratis
     activo (que no sea el del café), páuselo antes o Supabase no deja crear este. **Nunca pause el proyecto del café**:
     la caja dejaría de guardar ventas en el sistema.
   - **Pro** (u otro de pago): cada proyecto de esa organización se cobra aparte (unos US$10 al mes). Cree primero
     una organización nueva en plan **Free** (por ejemplo `canopy-pruebas`) y el proyecto dentro de ella.
2. **New project** → nombre `canopy-pruebas`, la **misma región** que producción (la muestra el proyecto de
   producción en **Project Settings → General**).
3. Contraseña de la base: use **Generate a password** (solo letras y números; una propia con `@ # / ? %` rompe la
   dirección del paso 2) y guárdela en su gestor de contraseñas. No la comparta.
4. **Security**: compruebe que **Enable Data API** y **Automatically expose new tables** estén marcados (márquelos si
   no lo están) y **Enable automatic RLS** desmarcado, como producción (que se creó antes de estas opciones). La RLS
   automática agrega una función que producción no tiene y el ensayo se detendría: "PRUEBAS quedó con permisos
   distintos de producción".
5. En el proyecto nuevo: **Authentication → Sign In / Providers** → apague **Allow new users to sign up** y deje
   apagado **Allow anonymous sign-ins**.

(El plan gratuito pausa un proyecto después de una semana sin uso: se reactiva con **Restore** en el panel.)

### 2 · Secretos del ensayo (repositorio privado `canopy-respaldos`)

**Settings → Secrets and variables → Actions → New repository secret**:

- `STAGING_DB_URL`: proyecto de **PRUEBAS** → **Connect** → **Connection String** → **Session pooler** → copie la
  dirección (empieza con `postgresql://postgres.<ref-de-pruebas>:` y termina en `pooler.supabase.com:5432/postgres`),
  cambie `[YOUR-PASSWORD]` por la contraseña del punto 1.3 y agregue al final `?sslmode=require` (si ya trae un `?`:
  `&sslmode=require`). No la "Direct connection": GitHub no la alcanza (docs/RESPALDOS.md, paso 3.4).
- `STAGING_PIN`: un número de 4 a 8 dígitos que solo se usa en pruebas, distinto de todo PIN real (todas las
  personas lo tendrán allí). Con un proyecto de pruebas es obligatorio.

Primera copia: **Ensayo en pruebas** → destino `proyecto-pruebas` → vaciar `no` → reinicio `no`; debe quedar en verde
con **unchanged: … original tables**. Para repetir desde cero más adelante: vaciar = `si` (solo vacía **pruebas**).
Para el ensayo del lanzamiento: vaciar `si`, reinicio `si` (las dos opciones son independientes).

### 3 · Ingresos de pruebas

1. Proyecto de **PRUEBAS** → **Authentication → Users → Add user → Create new user**, marcando
   **Auto Confirm User**:
   - `cafe.pruebas@hanginggardencafe.com`
   - `dueno.pruebas@hanginggardencafe.com`
   (contraseñas nuevas, solo suyas)
2. Proyecto de **PRUEBAS** → **SQL Editor** → pegue todo `supabase/tools/staging-logins.sql` → Run.
   Si por error lo pega en producción, se niega (producción tiene nombres reales e ingresos que no son de pruebas).
   Cada copia llega sin ingresos: repítalo después de cada ensayo con ese destino.

### 4 · Sitio de pruebas

1. GitHub → **New repository** → `canopy-pruebas` → **Public** (GitHub Pages gratis lo pide; solo contiene
   código que ya es público).
2. Suba el contenido de `ops/staging/repositorio-pruebas/` (incluida la carpeta `.github`).
3. **Settings → Secrets and variables → Actions**:
   - pestaña **Variables** → `STAGING_SUPABASE_URL`: proyecto de PRUEBAS → **Connect** → *Project URL*
     (`https://<ref-de-pruebas>.supabase.co`).
   - pestaña **Secrets** → `STAGING_SUPABASE_ANON_KEY`: proyecto de PRUEBAS → **Project Settings → API Keys**,
     pestaña *Legacy* → **anon public** (empieza con `eyJ`). Nunca la *service_role* ni una *secret*
     (`sb_secret_…`). Va como secreto aunque es pública: así no aparece en el registro, que aquí ve cualquiera.
4. **Actions → Publicar el sitio de PRUEBAS → Run workflow** (versión: la rama de desarrollo): crea `gh-pages`.
5. **Settings → Pages** → Source: **Deploy from a branch** → `gh-pages` / `(root)` → Save.
6. Corra el paso 4 **otra vez**: la primera publicación con la llave de GitHub no enciende el sitio.
7. Abra `https://jeanpaulcocaleca-create.github.io/canopy-pruebas/pos`: abajo a la izquierda debe verse la
   etiqueta naranja **PRUEBAS · no es la caja real**. Entre con `cafe.pruebas@…`.

Garantías de ese sitio: `website/config.js` decide la base por la dirección del sitio y la dirección de pruebas
**solo** puede usar el proyecto de pruebas (si alguien pusiera ahí la dirección o la llave de producción, la página se
bloquea; `tests/tools/config-check.js`); el publicador de pruebas (`poner-pruebas.py`) se niega con la dirección de
producción, una llave que no sea la pública `anon` o la llave de otro proyecto. Las fotos del menú y los videos no se
copian: el menú de pruebas muestra las fotos públicas de producción y subir una foto allí no funciona. Pruebas no envía
nada a Hacienda. Con el sitio, la lista de verificación de docs/LANZAMIENTO.md se puede recorrer sobre el **café
vacío** que deja el reinicio: abrir la caja, una venta completa, un conteo de inventario, el reloj. La prueba de
restauración trimestral (docs/RESPALDOS.md) carga datos **reales** en pruebas: al terminarla, corra el ensayo con ese
destino y vaciar = `si`, y `staging-logins.sql`, para volver a la copia anonimizada.
