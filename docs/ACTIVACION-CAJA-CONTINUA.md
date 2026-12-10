# La Caja sigue vendiendo · versión 1 (D-071) · cómo activarla

Para el dueño y el personal. Martes 8 de diciembre de 2026. Registro D-076; sus pasos: E-66 (y A-22, el contador, para
las ventas que una caja sube tarde).

**Estado: construida y probada en copias locales. No está publicada.** Publicarla es un permiso suyo (docs/PUBLICAR.md).
No lleva cambio de base de datos: no hay nada que pegar en el SQL Editor. Lo que dice esta guía se comprobó en pruebas
automáticas con un navegador de computadora (Chromium) contra un sustituto local de Supabase; **no se ha probado en un
iPad, en un iPhone, en Safari, con la impresora del café ni con el Supabase real** (un 402 real no se puede ensayar).

## 1. Qué cambia, en una página

Del 24 al 29 de noviembre Supabase rechazó todo (código 402). Cada caja perdió su ingreso y no pudo vender, la cocina
mostró «Nada que preparar» y el reloj no guardó marcas. Con esta versión:

| Antes | Ahora |
|---|---|
| Un rechazo del sistema borraba el ingreso del aparato | El aparato **conserva su ingreso**. Solo lo termina un «este ingreso ya no vale» del propio servicio de ingreso, «Cerrar sesión» o el cierre automático del dueño tras 30 minutos sin uso (en cualquier página, también durante un corte: ver sección 7) |
| Sin ingreso, la Caja mostraba el formulario de correo y contraseña | La Caja **abre la pantalla de venta con lo que tiene el aparato** (su ingreso, aunque esté vencido; el menú, los números y el modo guardados), también tras recargar o reiniciar el navegador |
| «El sistema rechazó esta venta» (invitaba a marcarla otra vez) | «El sistema no responde. Las ventas se guardan en este aparato y se envían solas cuando vuelva.» |
| Las ventas pendientes vivían en un solo lugar del navegador | **Segunda copia** en otro almacenamiento del navegador (IndexedDB); si la primera se pierde, la copia las devuelve. Ninguna sube dos veces |
| Nada avisaba en la pantalla de ingreso | La pantalla de ingreso dice «N ventas de este aparato todavía no están en el sistema» y deja **imprimir o descargar la lista** |
| Un pedido de cocina que no llegaba se perdía de vista | La Caja ofrece **«Imprimir comanda»** para cada pedido que no llegó a la pantalla de cocina |
| Cocina: «Nada que preparar por ahora» aunque no leía nada; colores congelados | Cocina: «Esta pantalla no está recibiendo pedidos.» Las comandas que tenía siguen (también tras recargar o reiniciar: quedan guardadas en la tableta, solo las del día), y su color cambia con el tiempo de espera |
| Reloj: la frase de Supabase en inglés; sin nombres tras recargar | Reloj: los nombres de la última lectura y «Ahora no se pueden guardar marcas. Anote en la hoja de papel…». Todo en español |
| Las páginas dependían de un servidor externo (jsDelivr) para abrir | La biblioteca de Supabase se sirve desde el propio sitio, idéntica byte por byte |
| — | Página nueva **«Un día sin el sistema»** (`contingencia.html`), el procedimiento en papel, enlazada desde los avisos |
| Sin internet, una caja que se reiniciaba no abría | **Arranque sin conexión**: el navegador guarda los archivos de la Caja, la Cocina, el Reloj y «Un día sin el sistema», y los abre sin internet (solo con https, sección 8) |

Lo que **no** hace (a propósito):

- No guarda marcas del reloj en la tableta: eso es la versión 6, apagada hasta que el contador la apruebe.
- No deja empezar a vender sin un ingreso guardado («Empezar sin el sistema» quedó fuera: en las pruebas se vendía sin
  contraseña). Un aparato que nunca ingresó, o que cerró sesión, necesita el sistema para volver a ingresar.
- No hace funcionar lo que necesita el sistema: descuentos con código, anulaciones, ventas anteriores, «Hoy» (abrir y
  cerrar la caja), las cuentas que ya estaban en el sistema. Cada botón lo dice en español y no abre nada.
- No cambia precios, recetas, el cierre de caja ni ninguna regla de impuestos. No toca la base de datos.

## 2. Qué significa cada mensaje

| Dónde | Mensaje | Qué hacer |
|---|---|---|
| Caja, bajo la barra de arriba | «El sistema no responde. Las ventas se guardan en este aparato y se envían solas cuando vuelva.» | Seguir cobrando. No marcar dos veces. El enlace «Qué hacer en papel» abre el procedimiento |
| Caja, bajo la barra de arriba | «Este aparato no tiene internet. Las ventas se guardan…» | Igual. Revisar el wifi del aparato |
| Caja, aviso de conexión | «sin sistema · N en este dispositivo» / «sin conexión · N en este dispositivo» | N ventas esperan en el aparato. Tocarlo muestra la lista y los botones «Imprimir la lista» y «Descargar la lista» |
| Caja, bajo la barra | «#12 · no está en la pantalla de cocina» con «Imprimir comanda» | Imprimirla y llevarla a cocina. Después dice «comanda impresa» y «Imprimir otra vez» |
| Caja, al tocar Descuento, Órdenes u Hoy | «Los descuentos necesitan el sistema…», «Las órdenes de hoy y las anulaciones necesitan el sistema…», «Abrir o cerrar la caja necesita el sistema…» | Precio completo; anulaciones, fondo y conteo en papel (contingencia.html) |
| Caja, al tocar «Cerrar sesión» sin sistema | «El sistema no responde: si cierra la sesión, este aparato no podrá volver a ingresar ni vender hasta que responda. ¿Cerrar la sesión de todos modos?» | Normalmente: **Cancelar** |
| Pantalla de ingreso de la Caja | «N ventas de este aparato todavía no están en el sistema.» | No limpiar el navegador. Ingresar cuando el sistema responda: suben solas. Un encargado puede imprimir o descargar la lista |
| Pantalla de ingreso (todas) | «El sistema está rechazando todas las solicitudes en este momento (no es su contraseña). Intente de nuevo cuando responda.» | Esperar. La contraseña escrita se borra de la casilla y no se guarda en ningún lado |
| Cocina | «Esta pantalla no está recibiendo pedidos.» + «El sistema no responde. Los pedidos nuevos llegan desde la caja en una comanda de papel.» y «Última lectura a las HH:MM.» | Trabajar con las comandas de papel. Al volver el sistema, quitar con «Listo» lo ya entregado |
| Reloj | «El sistema no responde» · «Ahora no se pueden guardar marcas. Anote en la hoja de papel…» | Anotar nombre, fecha y hora en la hoja; un encargado lo pasa después a «Horas y equipo» |
| Reloj, al marcar | «No se guardó: el sistema no responde. Anote su hora en la hoja de papel; un encargado la pasa después.» | Igual |
| Reloj, al marcar | «No se sabe si la marca se guardó: el sistema no contestó. Anote su hora en la hoja de papel con un «?»…» | La marca salió pero la respuesta no volvió (30 segundos sin contestar): **puede estar guardada**. Anotarla con «?»; el encargado revisa Horas antes de pasarla. Cuando el sistema responda, mirar el nombre (verde = en turno) antes de marcar otra vez |
| Cocina, al tocar «Listo» | «No se guardó: el sistema no responde. Avise en la caja…» o «No se sabe si se guardó: el sistema no contestó…» | Avisar en la caja que el pedido está listo. La pantalla muestra el estado real cuando el sistema responda |
| Caja, lista de ventas pendientes | «El sistema no puede renovar el ingreso ahora. Se guarda solo cuando responda: no cierre la sesión ni marque la venta otra vez.» | Solo el servicio de ingreso rechaza (la base de datos responde): seguir cobrando, **no** cerrar sesión |
| Caja, Cocina, Reloj, al tocar «Cerrar sesión» | «Cerrando sesión…» en el botón | Esperar: con el sistema caído tarda unos 3 segundos |

Cuando solo falla el servicio de ingreso (la base de datos contesta, pero el ingreso vencido no se puede renovar), la
Caja, la Cocina y el Reloj muestran los mismos avisos de «El sistema no responde»: el aparato pregunta cada 30 segundos al
servicio de ingreso si ya contesta, y en cuanto contesta renueva el ingreso y sube lo guardado.

Cuando el sistema vuelve, los avisos se van solos: la Caja sube lo guardado (cada venta una vez, con su hora y su día
reales), la cocina vuelve a leer, el reloj vuelve a la vista normal. No hay que recargar.

## 3. Antes de publicar

1. Las pruebas automáticas en verde en la etiqueta que va a publicar (docs/PUBLICAR.md, «Antes de publicar»).
2. Leer y aprobar los textos de la sección 2 (son los que verá el personal) y la página «Un día sin el sistema».
3. Elegir el momento: fuera de horario, con **todas las cajas en «en línea»** y sin ventas pendientes (docs/PUBLICAR.md,
   punto 6).
4. Imprimir la página «Un día sin el sistema» (una vez publicada) y dejarla junto a cada caja con la hoja de marcas.
5. Activar **«Enforce HTTPS»** en GitHub Pages (sección 8). Es un ajuste que solo usted cambia.

## 4. Publicar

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

Esta guía es el paso 2.

Como cualquier versión: docs/PUBLICAR.md («Publicar»). No hay migración. Guarde antes el sitio de hoy como
`sitio-AAAA-MM-DD` (para volver atrás exacto). Etiquete **solo el commit que el asistente le nombre para esta
versión**: un commit de la rama `claude/proveedores` en GitHub (PR #8) trae también las demás versiones de esa rama
(hoy de la 0 a la 7; vea `docs/CHECKLIST.md`), que tienen su propio paso en el orden (por ejemplo, la versión 2 reduce las fotos nuevas al subirlas: su decisión 6, E-61). Y desde aquí, cada
publicación posterior debe traer esta versión: un commit sin ella (por ejemplo la rama `wip/v0-ventas-papel`, 64b7a52,
que no tiene `sw.js` ni `vendor/`) la quitaría de las cajas (secciones 8 y 9). Revise con el asistente la lista de lo que trae
la etiqueta antes de publicar.

## 5. Después de publicar: abrir la versión nueva en CADA aparato con el sistema sano

**Esto es lo más importante.** Un aparato queda protegido solo después de cargar una vez la versión nueva, con el sistema
funcionando: ahí guarda el menú, los números, el modo de cobro y la lista del equipo, y empieza la segunda copia. Un
aparato que no se abrió desde la publicación sigue con la versión vieja y, ante un rechazo como el de noviembre,
**perdería su ingreso otra vez**.

En cada caja, iPad, tableta de cocina y tableta del reloj, el mismo día:

1. Abra la página de siempre (Caja, Cocina o Reloj) con el navegador y el ícono de siempre.
2. Si no se actualizó sola, recárguela entre ventas (o espere: la Caja se recarga sola entre ventas al ver «actualización
   lista»).
3. Caja: el aviso dice «en línea». Toque el menú una vez (que se vean los productos) y, si usa números de retiro, que
   aparezcan al cobrar.
4. Reloj: que se vean los nombres del equipo.
5. Con «Enforce HTTPS» activo (sección 8), deje la página abierta un minuto: en ese tiempo el navegador guarda también la
   copia para abrir sin internet.
6. Anote en una lista qué aparatos ya cargaron la versión nueva.

## 6. Cómo comprobar cada caja (sin hacer ventas de prueba)

Con el café cerrado o en un momento tranquilo, en cada caja, después de la sección 5, **sin recargar la página**:

1. Apague el wifi del aparato (o el modo avión).
2. En segundos debe verse, bajo la barra de arriba, «Este aparato no tiene internet. Las ventas se guardan en este aparato
   y se envían solas cuando vuelva.», y «sin conexión» en el aviso de conexión.
3. Ponga un producto en el pedido y toque «Descuento»: debe decir que necesita internet. Quite el producto con «Limpiar
   pedido». **No cobre**: una venta de prueba sería una venta real.
4. Encienda el wifi: en menos de un minuto el aviso se va y dice «en línea».
5. Revise la fecha y la hora del aparato (deben ser automáticas): cada venta guardada sin sistema toma la fecha y la hora
   del aparato.

En la tableta del reloj, con el wifi apagado: tocar «Reloj de marcas» otra vez (o esperar un minuto) muestra los nombres y
«Anote en la hoja de papel». En cocina, con el wifi apagado: «Esta pantalla no está recibiendo pedidos.»

Después, la prueba del arranque sin conexión (con «Enforce HTTPS» activo y la caja abierta una vez desde la publicación):

1. Con la Caja abierta y el wifi encendido, espere un minuto.
2. Apague el wifi. **Recargue** la página de la Caja (o cierre el navegador del todo y vuelva a abrir la Caja).
3. Debe abrir la pantalla de venta con el menú y el aviso «Este aparato no tiene internet…». Antes de cobrar en una caja
   que arrancó así, revise que su fecha y su hora estén bien: sin internet nada las corrige, y cada venta queda con la
   fecha que muestra el aparato. Si en cambio el navegador
   muestra su propia página de «sin conexión»: encienda el wifi, abra la Caja una vez más, espere un minuto y repita;
   si sigue igual, anótelo (ese aparato no admite el arranque sin conexión: Safari muy viejo, o la dirección no es https).
4. Encienda el wifi.

Un rechazo como el de noviembre (402) no se puede provocar desde el café: se probó en las pruebas automáticas.

## 7. Riesgos

- **Safari (iPad, iPhone) borra lo guardado por una página tras 7 días sin usarla.** Una caja iPad que no se abre en una
  semana pierde su ingreso, su menú guardado y sus ventas pendientes (si las tuviera). Ábrala al menos una vez por semana
  con el sistema sano, y nunca deje ventas pendientes en un iPad que no se usará.
- **iPads, iPhones, Safari y la impresora no se probaron.** Las pruebas son en Chromium de computadora. La comanda y la
  lista se imprimen con la misma impresión que el recibo; el papel y el corte dependen del controlador de la impresora.
- **Solo protege a los aparatos que cargaron la versión nueva** (sección 5).
- **Un aparato que cierra sesión durante un corte no puede volver a ingresar** hasta que el sistema responda. La Caja, la
  Cocina y el Reloj lo preguntan antes, y el botón dice «Cerrando sesión…» unos 3 segundos. Si se cierra sesión sin
  sistema, el ingreso se olvida solo en ese aparato; **en el servidor sigue válido hasta que alguien lo revoque** (los
  ingresos de Supabase no vencen solos), pero nadie lo puede usar: no queda guardado en ningún lado. Con el sistema sano,
  «Cerrar sesión» primero renueva un ingreso vencido y así el sistema sí lo termina.
- **Las demás páginas (Inicio, Ventas, Inventario, Contabilidad, Administración…)**: su «Cerrar sesión» y el cierre
  automático del dueño tras 30 minutos sin uso **terminan el ingreso en el aparato aunque el sistema rechace o no
  conteste** (402, 429, 5xx o 15 segundos sin respuesta), y ese ingreso no se renueva cuando el sistema vuelve. **Sin
  ninguna conexión**, esas páginas siguen como antes (D-053): el ingreso queda hasta que haya internet y se cierre otra
  vez. Si el dueño prefiere que también se cierre sin conexión, es un cambio pequeño: dígalo.
- **Fecha y hora del aparato.** Sin sistema, cada venta toma la fecha y la hora del aparato. Una caja que arranca sin
  internet con el reloj mal puesto (por ejemplo tras quedarse sin batería) guardaría sus ventas en otro día. Revísela
  antes de cobrar (sección 6 y «Un día sin el sistema»).
- **Ventas con su fecha real después de un corte largo.** Cada venta sube con su hora y cuenta en su día. Si la caja de
  ese día ya se cerró, la venta queda marcada «después del cierre» y el contador la revisa (guía de recuperación,
  sección 5). El costo de ventas de una venta que llega tarde queda en el día en que sube (igual que antes; ver
  `docs/VENTAS-PAPEL-FECHA-REAL.md`, sección «Costo de ventas», y `docs/ACTIVACION-VENTAS-PAPEL.md`, sección 2, punto 6).
  Un corte largo hace que pase más seguido.
- **El efectivo de una venta de más de 14 días** no guarda lo recibido ni el vuelto (el total sí). Los 14 días se cuentan
  desde la hora de la venta en la caja (`0010_fx_cash.sql`). Sin ese detalle, una venta en efectivo cuenta por su total
  en colones: si se cobró en dólares, se pierde que fueron dólares. Una caja no debería quedar tanto tiempo sin subir.
- **Un servicio que responde «no» de una forma desconocida al renovar el ingreso** deja el ingreso guardado sin poder
  renovarse: la Caja sigue guardando ventas y muestra el aviso. Si dura con internet y el sistema funcionando en los demás
  aparatos: «Cerrar sesión» y volver a ingresar (las ventas guardadas no se pierden).
- **El primer arranque durante un corte puede tardar unos 25 segundos en mostrar el aviso de las cajas en segundo plano**
  (la biblioteca de Supabase reintenta la renovación): la pantalla de venta abre de inmediato y se puede cobrar; lo que
  necesita el sistema espera.
- **Cuando solo falla el servicio de ingreso**, la pregunta «¿ya contesta?» va a `/auth/v1/health` de Supabase (no se
  probó contra el Supabase real). Si esa dirección no existiera, cualquier respuesta propia del servicio cuenta como «ya
  contesta», así que el aparato no queda trabado.
- **Una marca o un «Listo» cuya respuesta se pierde** (la red se corta después de enviar, o 30 segundos sin respuesta)
  puede haberse guardado: el aviso dice «No se sabe si se guardó». Con la marca anotada con «?», el encargado revisa
  Horas antes de pasarla, para no duplicar el turno.
- **Mientras el sistema rechaza, cada aparato pregunta cada 15 a 20 segundos** si ya volvió (antes, cada 4 a 5). Supabase
  puede contar esas preguntas.
- **Arranque sin conexión:** un aparato que no abrió la Caja desde la última publicación abre, sin internet, la versión
  que guardó la última vez (que puede ser la anterior). Con internet siempre carga la del sitio, y una página de la
  versión nueva **nunca** usa un archivo guardado de la vieja: si el sitio tarda, espera el suyo. Si una versión guardada
  diera problemas, el interruptor de apagado la quita (sección 8).
- La lista de ventas pendientes se imprime o descarga sin PIN: muestra horas, productos, totales y el nombre que se
  escribió en el pedido, lo mismo que ya muestra la Caja.

## 8. El arranque sin conexión (service worker) y «Enforce HTTPS»

**Qué es.** Un pequeño programa del navegador (`sw.js`) que guarda una copia de los archivos del propio sitio que la Caja,
la Cocina, el Reloj y «Un día sin el sistema» necesitan para abrir. Con internet, todo sigue llegando del sitio como hoy
(la copia solo se usa si la red falla, tarda más de 4 segundos o el sitio contesta con un error del servidor, como en una
caída de GitHub Pages: con el wifi conectado pero sin internet, la Caja abre desde la copia después de esa espera). Cada
archivo se guarda con su número de versión, así que una página nueva nunca toma un archivo guardado de una versión vieja. **Nunca guarda respuestas del sistema** (ventas, menú, equipo: eso lo guarda la
página como se explica arriba), ni fotos, ni otras páginas.

**Se renueva solo.** Cada publicación tiene su número de versión; al abrir la página nueva, el navegador cambia la copia
vieja por la nueva y borra la vieja. Desde las fotos públicas (docs/ACTIVACION-FOTOS.md) el número cambia también al
publicar otra vez la misma versión con fotos nuevas, así que las cajas se actualizan entre ventas también entonces. Las
fotos y su lista nunca pasan por esta copia: las pantallas y el menú QR las toman siempre del sitio, también en un aparato
que tiene el arranque sin conexión (prueba `445_fotos_publicas` C9).

**Solo funciona con https.** Los navegadores no lo permiten en una dirección `http://`. Para que todas las cajas usen
https:

1. GitHub → el repositorio del sitio → **Settings → Pages**.
2. Marque **«Enforce HTTPS»** (si la casilla está gris, GitHub todavía prepara el certificado del dominio: vuelva a
   intentar más tarde).
3. En cada caja, abra la Caja con `https://hanginggardencafe.com/pos` (el ícono guardado en la pantalla de inicio puede
   tener la dirección vieja con `http://`: bórrelo y vuelva a crearlo desde la dirección con https).

Sin https (o en un navegador viejo) no pasa nada malo: la Caja funciona como el resto de esta guía, pero un aparato
reiniciado sin internet no abre.

**Interruptor de apagado.** Si el arranque sin conexión diera problemas (por ejemplo, una caja que muestra una versión
vieja sin internet), se apaga sin tocar lo demás:

1. Quien prepara las versiones (o un asistente) agrega el archivo `website/sw-off.txt` (cualquier contenido, por ejemplo
   «apagado») y lo anota en la lista de archivos nuevos de `tests/pantallas/no-tocar.sh`, para que las pruebas pasen.
2. Usted publica esa versión como cualquier otra (docs/PUBLICAR.md).
3. En la siguiente apertura de cada página con internet, el navegador borra la copia y quita el programa. Las ventas
   pendientes, el ingreso y el menú guardados no se tocan (no están en esa copia). Para volver a encenderlo: se borra
   el archivo y se publica.

Nunca borre «los datos del sitio» en el navegador de una caja para quitarlo: eso borra también las ventas que no se han
enviado.

Publicar una versión anterior a esta (que no tiene `sw.js`) también lo quita, en la siguiente apertura con internet.

## 9. Vuelta atrás

No hay cambio de base de datos: volver atrás es publicar la versión anterior.

1. GitHub → Actions → «Publish website (PRODUCTION · manual only)» desde la etiqueta anterior (docs/PUBLICAR.md,
   «Volver a la versión anterior»), o el sitio guardado `sitio-AAAA-MM-DD`.
2. Las ventas que un aparato tenga pendientes **no se pierden**: la versión anterior lee la misma lista
   (`hg-pos-queue`) y las sube igual. La segunda copia queda guardada sin uso.
3. El arranque sin conexión se quita solo en cada aparato en la siguiente apertura con internet (sección 8). Si solo
   quiere quitar eso y conservar lo demás, use el interruptor de apagado.
4. Con la versión anterior, un rechazo como el de noviembre vuelve a borrar el ingreso de los aparatos.
