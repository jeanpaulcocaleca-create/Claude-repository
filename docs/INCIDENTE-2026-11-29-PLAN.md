# Plan consolidado tras el corte del 29 de noviembre de 2026

Para el dueño del café y su contador.

**Estado al jueves 10 de diciembre de 2026.**

- El 8 de diciembre usted autorizó construir, probar y documentar las versiones 0 a 7. Publicar, aplicar cambios de base fuera de una base de prueba local y tocar datos de producción siguen siendo permisos suyos, aparte.
- Ya construidas y probadas en copias locales, sin publicar ni aplicar: las versiones 0 a 7, el respaldo en dos partes y la guardia del chat (registro D-072 a D-082). El jueves 10 de diciembre las pruebas completas de GitHub («Tests») pasaron en verde sobre todas juntas (`6c02d43`, corrida #265). Nada de eso corrió en producción ni en sus aparatos.
- El sitio en uso es `v2026.11.10-1` (`cb1d740`): se publicó el martes 10 de noviembre a las 15:26 (la tarjeta de don Gabriel, D-069). La etiqueta `v2026.11.11-1` (las correcciones de la familia, D-070) existe y nunca se publicó. Todo commit que se le nombre en este plan la trae: apruébela o pida uno sin ella (E-46).
- Una revisión independiente (8 y 9 de diciembre, D-075) corrigió este plan, sobre todo la sección 5. La regla para volver al plan gratuito está en `docs/VOLVER-AL-PLAN-GRATUITO.md`.

Base de cada dato: **[medido]** en producción, solo lectura, el 29 de noviembre (esas lecturas iban contra la regla del repositorio: D-075; las próximas las hace usted); **[reproducido]** en copia local (×2: repetido por un segundo revisor); **[documentado]** por el proveedor; **[deducido]** sin comprobar. Los prototipos del 29 y 30 de noviembre se perdieron: lo que solo ellos mostraron dice **[reportado el 29–30 nov; se repite al construir]**. El detalle y las fuentes están en las entradas D-071 a D-075 del registro de decisiones.

## 1. Para decidir

**Qué pasó.** Entre el martes 24 de noviembre (14:41) y el domingo 29 (11:41), Supabase empezó a rechazar todas las solicitudes del café (código 402, «cuota excedida»). Las cajas perdieron su sesión (el ingreso a la caja), el Reloj no guardó marcas y el respaldo nocturno no podía completarse. Usted contrató Pro como emergencia y a las 15:26 del 29 todo respondía. Las ventas ya cobradas quedan guardadas en cada caja **[reportado el 29–30 nov; ningún aparato del café se ha revisado]**.

**La causa.** El detonante está medido: 13 fotos PNG de 2,0 a 2,7 MB, subidas por el Gestor del menú, son 29,9 de los 34,2 MB de fotos. Con ese peso, unas 146 descargas completas agotan los 5 GB mensuales de fotos del plan gratuito. Que bastara el tráfico normal es probable, no está demostrado: nadie ha leído aún «Usage», la página de consumo de Supabase.

**Por qué el diseño lo permitió.** Desde la primera versión el sitio público y las cajas usan un solo proyecto de Supabase. Supabase cuenta el consumo por organización y, al pasarse un cupo, rechaza todo. Este asistente nunca escribió ese riesgo. Además cometió tres errores. Estimó el consumo sin contar las fotos y sin saber qué plan tenía el café. Vio que el Gestor subía fotos sin reducir y lo trató solo como lentitud. Probó el caso «sin internet», nunca el rechazo del servicio entero. Ese rechazo es peor: borra el ingreso de cada aparato, y la Caja no vende sin ingreso.

**Qué se propone.** Primero, una versión 0 urgente y de un solo uso: registrar las ventas anotadas en papel con su fecha real. Después, siete versiones, en este orden: caja que sigue vendiendo; fotos livianas; fotos públicas fuera de la cuota de las cajas; avisos y respaldo; menos consultas; marcas sin conexión, apagadas hasta el visto bueno del contador; sitio público separado. Después, volver al plan gratuito cuando las mediciones lo muestren (sección 5), no en una fecha fija.

**Cuánto cuesta.** Meta: US$0 al mes. Todo lo propuesto usa servicios gratuitos; sus límites se nombran en cada versión. Gasto seguro: Pro como puente, US$25 por cada renovación, más impuesto si lo hay, hasta que la hoja de mediciones pase (sección 5). Ya no se estiman «3 o 4 ciclos»: era un calendario de obra, no un requisito técnico. No se escribe una fecha ni un total hasta leer «Billing» (la página de cobros) y medir 14 días (E-65). Lo más pronto que se podría medir es del 21 de diciembre al 3 de enero, si antes del 20 de diciembre están en uso las versiones 1 y 2 (con su botón), la guardia del chat (con la 0041 y la 0042, y la 0039 y la 0040 si faltan: E-60) y el respaldo en dos partes. Antes de bajar se cumplen además las otras condiciones de la sección 5: el respaldo 14 noches en verde con una restauración de prueba y una copia fuera de GitHub, el vigía probado y una segunda persona con rol Owner o Administrator. Pero el plan estima los registros («Logs Ingest») en 1,9 a 3,6 GB al mes contra 1 GB gratis: si la medición lo confirma, hace falta la versión 5 y otros 14 días. Otros costos posibles, y cómo dejarlos en cero: sección 5. El plan gratuito tampoco es eterno: la sección 5 dice cuándo dejaría de alcanzar.

**Lo autorizado el 8 de diciembre.** Construir, probar y documentar las versiones 0 a 7, la versión 0 primero. No incluye publicar, aplicar cambios de base en producción ni tocar datos de producción: cada uno es otro permiso, suyo.

1. Construidos, sin publicar ni aplicar: la versión 0 (D-072), las versiones 2 y 3 (D-073), el respaldo en dos partes y la guardia del chat (D-074), la versión 1 (D-076), la versión 4 con el vigía de caída (D-077), las versiones 5 y 6 (D-078, D-079, D-080) y la versión 7 con su contrato (D-081).
2. Nada creado fuera de este repositorio: ningún repositorio aparte, sitio de GitHub Pages, proyecto de Cloudflare ni horario.

Los pasos de la sección 4 son suyos y no cambian programas.

## 2. El incidente

**Línea de tiempo (hora de Costa Rica)**

- **29 oct a 5 nov:** se suben las 13 fotos PNG **[medido]**.
- **24 nov, 14:41:** última foto que producción aceptó **[medido]**.
- **Entre esa hora y el 29 nov, 11:41:** empieza el rechazo. Se midió 1 h 50 min; pudo durar hasta 5 días.
- **29 nov, 15:26:** con Pro contratado (entre 13:31 y 15:26), todo responde.

**Cadena de causas**

**Detonante:** 13 fotos sin reducir, 87 % del peso.

**Amplificadores:** cada página descarga el original entero. Al abrir, la portada pide 35 de las 37 fotos, el menú QR 20 y la TV de promociones 28 a 30 MB **[reportado el 29–30 nov, en Chromium; en copia local, la primera visita del menú QR mide 11,75 MB sin la versión 2 y 0,80 MB con ella, D-073]**. El respaldo baja todas las fotos cada noche: hasta un 15 % del cupo.

**Acoplamiento:** un cupo para toda la organización y, al excederlo, rechazo de todo **[documentado]**.

**Salvaguardas que faltaban:** tope de peso al subir; alguien vigilando el consumo; un ingreso que sobreviva al rechazo (el programa de Supabase lo borra al renovarlo **[leído en el código, comprobado de nuevo el 9 dic]**); venta sin ingreso; marcas guardadas en la tableta; respaldo de la base que no dependa de las fotos; mensajes veraces.

**Decisiones y supuestos que contribuyeron**

**Un solo proyecto** desde el 31 de agosto, sin registro escrito. Ningún documento nombró el riesgo de cuotas.

**Estimación equivocada** (31 de octubre, con las pantallas). El asistente escribió «unos 150 MB al mes, dentro del plan». Dejó fuera las fotos y no conocía el plan. Anotó «vigilar el uso» sin responsable ni fecha.

**Fotos sin reducir** (2 de noviembre). El asistente vio que el Gestor sube sin reducir, lo evaluó solo como lentitud y dejó una regla manual. Nueve de las 13 fotos llegaron después. Esa misma versión puso la TV de promociones a usar las fotos del menú. La reducción automática existía solo para Pantallas.

**Plan sin confirmar.** El 12 de octubre el asistente anotó que faltaba saber el plan de Supabase. Aun así preparó el lanzamiento y cada versión sin ese dato. Sus documentos nombraban la pausa por inactividad como único riesgo del plan gratuito.

**Pruebas.** El asistente probó rechazos sueltos y «sin internet», nunca el rechazo del servicio entero. Sus pruebas cuentan fotos pedidas, no su peso.

**Lo que funcionó según el diseño [reportado el 29–30 nov; se repite al construir].** Las ventas quedan en cada caja y suben una sola vez. Las pantallas nuevas ocultan precios sin confirmar. Los datos privados siguieron cerrados **[medido]**.

**Lo que no se sabe hasta que usted lea «Usage».** Quién gastó el cupo y cuándo (no se descartan otro proyecto ni descargas de terceros); el inicio exacto del corte; el plan anterior (gratuito es deducción); el día de facturación; el uso del segundo cupo (estimado 1,2 a 4,5 de 5 GB); si Supabase avisó y a qué correo. Tampoco cuántas noches falló el respaldo (0 a 5) ni cuántas marcas se perdieron.

## 3. Lo investigado

**1. Consumo real.** Todo es estimación: no hay dato por proyecto ni de visitas. Por módulo, al mes, sin contar encabezados: dos cajas 0,50 GB, cocina 0,21, TV de promociones 0,31, TV de menú 0,12, Reloj 0,02. Son 37 500 consultas automáticas al día y 1,16 GB al mes **[deducido de los intervalos del código (las TV nuevas cada 30 s; la `tv.html` vieja, cada 45 s), comprobados de nuevo el 9 dic]**; como tope, 2,80 si Supabase cuenta los encabezados. El respaldo baja 1,04 GB al mes en fotos y 0,3 a 0,6 GB de la base, que crece con cada venta. En fotos, abrir el menú QR pedía 18,5 MB y visitar la portada, 19 a 29 **[reportado el 29–30 nov]**; en copia local, la primera visita del menú QR mide 11,75 MB (cuánto pide depende del navegador: D-073). *Recomendación:* leer «Usage» antes de construir.

**2. Compresión de fotos.** En el navegador de prueba, la más pesada baja de 2,73 a 0,31 MB **[reportado el 29–30 nov; la versión 2 construida lo repite]**; su aparato parece producir archivos 1,6 veces más pesados **[deducido]**. Con la versión 2 construida, la primera visita al menú QR pide a Supabase 0,80 MB en vez de 11,75, y con todas sus fotos cargadas, a lo sumo 2,27 MB en vez de 34,2 **[reproducido en copia local, D-073]**. Reducir solo las 13 cuadruplica el margen, no quita el límite. *Recomendación:* reducir al subir, botón para las guardadas, tope en el depósito. El prototipo no se firmaba: «Deshacer» repuso una foto vieja sobre una nueva y una foto conservó su ubicación GPS. La versión 2 construida corrige las dos cosas (D-073). *Sin verificar:* iPhone, tabletas y TV.

**3. Imágenes públicas sin costo.** Copiar las fotos al propio sitio (GitHub Pages) da cero pedidos de fotos a Supabase en seis páginas **[reproducido en copia local con la versión 3 construida, D-073]**. Si una copia falla, no se muestra foto: no vuelve a Supabase. GitHub Pages no cobra. Su límite es blando, 100 GB al mes; el video de la portada lo alcanzaría hacia 6 300 visitas de computadora **[deducido; visitas sin medir]**. *Recomendación:* copias en el sitio primero, copia automática después. Descartados: Cloudflare R2 (cobra pasado el límite), jsDelivr (prohíbe imágenes), las funciones de fotos de Supabase (solo en Pro). *Sin verificar:* sus aparatos y las TV.

**4. Separar el sitio público.** Con la llave pública, que es pública por diseño, alguien de afuera podría agotar la organización también sin tocar las fotos **[reportado el 29–30 nov, en copias locales; nunca en producción]**. El detalle no va en este repositorio público. *Recomendación:* la guardia del chat en la primera tanda de cambios de base que su número permita (ya construida, D-074; E-64); páginas públicas que lean archivos; luego quitar las lecturas sin sesión. Los pedidos diminutos en masa no se pueden impedir: las cajas deben sobrevivir un rechazo. *Considerado:* un proyecto en otra organización gratuita no compartiría la cuota del café y costaría US$0 dentro del límite de dos proyectos gratuitos. Pero se pausa tras una semana sin uso y es otra cuenta que cuidar: se prefirió el publicador de archivos (versión 7).

**5. Consultas y caché.** Preguntar «¿cambió algo?» antes de bajar la lista ahorra 90 % en cajas y cocina y 97 a 99 % en TV **[reportado el 29–30 nov; se repite al construir]**. Baja el peso, no el número de consultas. Los registros de consultas («Logs Ingest») ya se cuentan y se ven en «Usage»; se cobran desde inicios de 2027 **[documentado]**. El cupo gratuito es 1 GB al mes, contra 1,9 a 3,6 estimados hoy **[deducido]**: se mide (sección 5). El prototipo de cajas y cocina no se firma: una cuenta nueva tardó 7,8 s (hoy 2,5) y una comanda anulada quedó 63 s en cocina. *Recomendación:* primero las TV; cajas y cocina rehechas, aparte.

**6. Cajas sin Supabase.** Prototipo sin cambio de base: la caja conservó el ingreso ante cinco tipos de corte, reiniciada abrió la venta en menos de 1 s y luego subió cada venta una vez **[reportado el 29–30 nov; se repite al construir]**. *Recomendación:* versión 1, sin «Empezar sin el sistema» (en modo avión se vendió sin contraseña) ni ventas por archivo (uno escrito a mano entró como venta). *Sin verificar:* iPad, Safari, impresora, Supabase real.

**7. Marcas sin conexión.** Un PIN no se puede comprobar sin servidor: la marca guardada va sin PIN, y con el wifi apagado cualquiera marca por otro. Se reprodujeron seis defectos que tocan planilla. *Recomendación:* primero nombres, mensaje y hoja de papel; después las marcas guardadas, apagadas. *Sin verificar:* validez laboral (el patrono debe probar la jornada).

**8. Respaldo independiente.** Hoy una foto rechazada anula todo el respaldo **[leído en el código; la prueba del respaldo nuevo lo repite]**. El respaldo en dos partes ya está construido y probado en copia local (D-074): la base se copia, se prueba y se guarda aunque Supabase rechace todas las fotos. Baja solo las fotos nuevas o cambiadas, y renueva cada copia a los 7 días: unos 150 MB al mes, no 1,04 GB. Los seis cambios que pedía la revisión están hechos. Además, el respaldo de hoy ocupa unos 520 MB en GitHub, que da 500 gratis **[deducido; lea Settings → Billing en GitHub]**; en dos partes ocuparía menos. Si se pasó y no hay tarjeta registrada, GitHub no guarda copias nuevas: la corrida queda en rojo en el paso «Guardar la copia cifrada…», aunque la tarjeta de Inicio diga que el respaldo está al día (el respaldo de hoy anota la fila antes de ese paso). Por eso, cada mañana: sección 4, paso 1. Las facturas de gastos se copiarán enteras cada noche cuando existan sus llaves (E-17): se mide antes de cambiarlo (sección 5). *Sin verificar:* nada corrió en GitHub. La parte de la base **nunca se ha probado contra una restricción real**: la prueba del respaldo simula el rechazo («402») solo en las fotos, y nadie sabe si Supabase deja copiar la base durante un corte. Qué hacer si la copia de la base falla durante un corte: `docs/RESPALDOS.md`, «Uso diario».

**9. Alertas.** Supabase no avisa por porcentaje: escribe al correo de facturación con el cupo ya pasado. Supabase documenta que, gastado el plazo de gracia, el próximo exceso corta sin plazo **[documentado]**; que el del café ya se gastó es lo más probable **[deducido]**: «Billing» lo dice («Your grace period is over»). *Recomendación:* vigía de caída cada 5 minutos; durante una caída repite el aviso a lo sumo una vez por hora (Google limita una cuenta personal a 100 destinatarios de correo al día). Una lectura estimada una vez al día, contada en días de cupo contra el plan gratuito, no en porcentajes (sección 5). No se firma que esa lectura «habría avisado días antes»: puede fallar en silencio; la protección real es sacar las fotos. *Sin verificar:* ninguno se ha ejecutado.

**10. Volver al plan gratuito.** Viable cuando las mediciones lo muestren (sección 5 y `docs/VOLVER-AL-PLAN-GRATUITO.md`); bajar ya repetiría el corte.

## 4. Plan consolidado

Cada versión: pruebas completas en verde, copia de recuperación del sitio y publicación suya. Una semana después usted relee «Usage» y se compara con lo previsto. Cada cambio de base de datos es un archivo numerado, con reversión y ensayo; lo aplica usted tras un respaldo. Todos agregan. Solo dos restringen, y llegan con sus páginas ya publicadas: el tope del depósito (versión 2) y el cierre de lecturas (versión 7). Vuelta atrás, salvo otra indicación: publicar de nuevo la copia de recuperación.

Varios ensayos piden un proyecto de pruebas de Supabase, que hoy no existe: es la decisión 4.

**Sus pasos, sin tocar programas**

1. *Pasó el 8 de diciembre:* según lo previsto, GitHub borró la copia del 24 de noviembre (guarda cada copia 14 días; deducido, nadie lo miró). Si aún aparece, descárguela. Si alguna corrida del 26 al 29 de noviembre está en verde, descargue hoy su archivo: si el corte empezó después del 24, es la última copia anterior al corte, y GitHub la borra entre el 10 y el 13 de diciembre. Además: descargue el último respaldo en verde, pruebe su llave y guarde una copia fuera de GitHub. Lea, si aún aparece, el paso en rojo de las corridas del 25 al 29. Mire en GitHub → Settings → Billing cuánto ocupan los archivos de las corridas: si pasan de 500 MB y no hay tarjeta, GitHub deja de guardar copias nuevas. Desde hoy, cada mañana: «Respaldo nocturno» de anoche en verde y con «respaldo-cifrado» en «Artifacts». Si está en rojo o falta el archivo, avise ese mismo día: lo arregla instalar el respaldo en dos partes (E-55), que ocupa menos.
2. Lea «Billing» (la página de cobros) primero: fechas del ciclo, cobros y créditos desde el 29 de noviembre, impuesto, y si aparece «Your grace period is over». Después «Usage»: tráfico por día y proyecto, consultas, «Logs Ingest», tamaños. Los registros de los días del corte ya vencieron (Pro guarda 7 días); lo demás sigue sirviendo (E-65).
3. Dirija el correo de facturación de Supabase a un buzón que le suene en el teléfono. Busque el aviso que Supabase debió enviar en noviembre («grace period») **[deducido]**. Active los avisos de GitHub.
4. En Supabase: tope de gasto («Spend Cap») encendido; apague Realtime (ninguna página lo usa). No active límites de sesión ni cambie la contraseña del café con ventas pendientes.
5. Nombre a una segunda persona que reciba alertas y pueda reactivar Pro (con rol Owner o Administrator en Supabase).

No hace falta volver a subir fotos a mano: en Pro no urge y una regla manual ya falló.

**En paralelo, sin publicar el sitio**

**Vigía de caída:** un programa corto en su cuenta de Google revisa cada 5 minutos y escribe a dos personas: un correo por caída y otro cuando vuelve (no uno por hora: así cuida los destinatarios diarios de Google). Un 402 sale siempre, con «URGENTE»; las caídas cortas, a lo sumo 3 al día y luego un «sube y baja». Cada semana avisa que sigue vigilando. También distingue un proyecto pausado u otro error de un 402. *Estado:* rehecho y probado con dobles de Google (`ops/vigia/vigia.gs` y su guía `ops/vigia/INSTALAR.md`, con la versión 4: D-077); nunca corrió en una cuenta real. Lo instala usted, con su simulacro (E-54).

**Respaldo en dos partes:** construido y probado en copia local (D-074). Usted cambia tres archivos y agrega uno en su repositorio privado (E-55). Debe estar en verde antes del botón de la versión 2 y antes de empezar a medir para volver al plan gratuito.

**Guardia del chat:** un cambio de base (0043) que limita el registro de preguntas; construido y probado (D-074). La revisión la pide en la primera tanda de cambios de base que usted aplique. Hoy los números van en orden: la 0043 necesita la 0042 (versión 2) y la 0041 (versión 0), y la 0042 se aplica después de publicar la versión 2 y de presionar su botón, que espera al respaldo en dos partes en verde. Tres caminos (E-64): a) aplicar las tres en la misma ventana, después de instalar el respaldo en dos partes (en verde), publicar la versión 2 y presionar su botón; la 0041 se puede aplicar sin el visto bueno del contador (su interruptor sigue apagado); b) pedir que la guardia lleve otro número y vaya antes que la 0041 (entonces solo necesita la 0040; si faltan la 0039 y la 0040, van antes: E-60); c) si la versión 0 no puede esperar a la declaración de IVA de noviembre, la 0041 sola ahora y la 0042 y la 0043 juntas después: la guardia queda en la segunda tanda. La otra opción, dejar de grabar el registro, saldría con la siguiente publicación.

**El orden de sus pasos** (el mismo en cada guía y en `docs/MIGRACIONES.md`; D-075, D-076, D-077, D-078, D-079, D-081):

1. **Versión 0, con el contador** (`docs/ACTIVACION-VENTAS-PAPEL.md`; A-19), con fecha: la declaración de IVA de noviembre (A-20). El contador revisa y aprueba; aplicar la 0041 no lo necesita (su interruptor queda apagado hasta su visto bueno). Antes de cerrar la caja del día del corte o cualquier caja de un día de noviembre, y antes de cualquier «Asentar», noviembre abierto (o reabierto por el contador): el asiento automático está encendido (según lo leído el lunes 26 de octubre, D-058/D-059), y un cierre con noviembre cerrado queda en diciembre aunque después se reabra (`docs/RECUPERACION-CORTE-2026-11.md`, «El orden desde hoy», paso 2). La caja de un día de diciembre, una vez abierta, se cierra cada noche como siempre: se asienta en diciembre, donde corresponde. La 0041 va en la ventana del paso 5 o, si la versión 0 no puede esperar, sola antes (E-64, camino c); sus páginas se publican después de la 0041. Antes del primer cambio de base: el nivel de migraciones (E-60; la 0039 y la 0040 si faltan). *Calendario (agregado el jueves 10 de diciembre):* la declaración vence, se cree, el martes 15 de diciembre; no está confirmado (A-20). El commit de este paso, `64b7a52`, todavía no está en GitHub: hoy ninguna rama de GitHub termina en él. Antes de etiquetarlo, pídale al asistente que suba a GitHub la rama `wip/v0-ventas-papel` (termina en `64b7a52`); necesita su permiso, porque hoy el asistente solo sube a `claude/proveedores`; espere a que «Tests» salga verde sobre esa rama (unos 30 minutos). Después etiquete esa rama, nunca `claude/proveedores`, y compruebe en Tags que la etiqueta muestra `64b7a52`. Ese commit nunca corrió en GitHub: sus primeras pruebas completas («Tests») empiezan al subir la rama, y la etiqueta corre otras sobre el mismo commit, unos 30 minutos cada una según lo estimado, sin medir (su límite es 60). Publique solo con ellas en verde; ni la rama ni la etiqueta publican nada, así que pueden ir antes de la ventana de la 0041. Ese commit trae todo lo publicado: el sitio en uso, `v2026.11.10-1`, con Proveedores (la 0039 y la 0040 antes de la 0041 si faltan, E-60). Trae también la página de don Gabriel de D-070, nunca publicada (E-46). Y su publicación baja 14 archivos de un servidor ajeno: si uno falla, no se publica nada (E-57). **Los tres archivos que usted pega en el SQL Editor y no se toman de ese commit:** `release-check.sql`, `recuperacion-interrupcion.sql` y `ventas-papel.sql`. `64b7a52` trae copias viejas de los tres (`release-check.sql` conoce solo hasta la 0041; `recuperacion-interrupcion.sql` mira 14 días; `ventas-papel.sql` es la v2, sin la sección «caja_subida_despues»). Tómelos de la rama `claude/proveedores` en GitHub (PR #8). Antes de pegar cada uno, compruebe: en `release-check.sql`, la línea `with expected as (select generate_series(0, 47) as v)` dice `47` (si dice `41`, es la copia vieja); en `recuperacion-interrupcion.sql`, la primera línea marcada ▶, `select 45 … as dias`, dice `45` (si dice `14`, es la copia vieja); en `ventas-papel.sql`, la línea 2 termina en «· v4» (la v3 y las anteriores son viejas; la v4 llega a GitHub cuando el asistente suba esta ronda). Estos archivos no se publican: pegar la copia buena no cambia lo que `64b7a52` publica. Detalle: `docs/ACTIVACION-VENTAS-PAPEL.md`, sección 6.
2. **Versión 1 publicada** (`docs/ACTIVACION-CAJA-CONTINUA.md`; E-66), con «Enforce HTTPS» encendido antes, y abierta una vez en cada aparato con el sistema sano.
3. **El respaldo en dos partes** instalado y en verde (`docs/ACTIVACION-RESPALDO-Y-CHAT.md`, parte A; E-55).
4. **El vigía de caída** (`ops/vigia/INSTALAR.md`, paso 1 de `docs/ACTIVACION-AVISOS.md`; E-54). No depende de nada: puede ir antes, hoy mismo.
5. **Versión 2 publicada y su botón presionado** (`docs/ACTIVACION-FOTOS.md`; E-61; el botón solo con el paso 3 en verde). Luego, en una ventana fuera del horario de atención y después de «Respaldo inmediato» en verde: **la 0041, la 0042 y la 0043**, en ese orden (E-64, camino a; la 0043 es la guardia del chat, parte B de `docs/ACTIVACION-RESPALDO-Y-CHAT.md`). Por el camino c, aquí van solo la 0042 y la 0043. La versión 3 se publica después de la versión 2 (E-62).
6. **La 0044 y la versión 4** (`docs/ACTIVACION-AVISOS.md`, pasos 2 a 5; E-67): la 0044 necesita la 0043 aplicada (sin ella se niega sin cambiar nada) y un «Respaldo inmediato» en verde justo antes; después, su cuenta de lectura y su trabajo. La versión 4 se publica antes o después de la 0044 (sus páginas funcionan sin ella). Una semana después, la calibración (E-68).
7. **La 0045 y la versión 5** (`docs/ACTIVACION-CONSULTAS.md`; E-69): opcional. La 0045 solo agrega cuatro funciones de solo lectura, un índice y dos ajustes: «Cajas y cocina con el café quieto», apagado, y el apagado propio de la versión 5, «Cajas y cocina: lectura de una llamada», encendido. Sin ella las páginas de la versión 5 leen como hoy; para volver atrás durante el servicio, ese ajuste en «Apagada» (Inicio): cajas y cocina vuelven a la lectura y al ritmo de hoy sin revertir nada ni publicar, y la versión 6 sigue como está (D-080). Revertir la 0045 después del paso 8 exige quitar antes la versión 6 (`reversion-0046.sql`), que no vuelve hasta que la 0045 se aplique otra vez. Necesita la 0044 aplicada (sin ella se niega sin cambiar nada), un «Respaldo inmediato» en verde y una hora fuera del horario de atención (mientras se crea el índice, unos segundos, las ventas esperan o quedan en la cola sin conexión y se reenvían solas); la 0046 del paso 8, a su vez, la necesita. Primero la 0045, después publicar la versión 5. Una semana después, «Logs Ingest» y el ajuste «Cajas y cocina con el café quieto» (E-50, E-70).
8. **La 0046 y la versión 6** (`docs/ACTIVACION-MARCAS-GUARDADAS.md`; E-71): la 0046 necesita la 0045 aplicada (sin ella se niega sin cambiar nada), un «Respaldo inmediato» en verde y una hora fuera del horario de atención. Mejor con una semana de la versión 5 sin problemas: después, volver atrás la 0045 quita también la versión 6. Sus tablas y funciones quedan **apagadas**: aplicarla deja el interruptor en «apagado», y apagado el reloj es la versión 1 (la hoja de papel). La versión 6 se publica después de la 0046 (sin ella sus páginas son la versión 1). Encenderla, solo cuando el contador haya respondido por escrito (A-17) y usted lo registre en Inicio.
9. **La 0047 y la versión 7, el sitio público aparte** (`docs/ACTIVACION-SITIO-PUBLICO.md`, pasos 0 a 6; E-72): primero su decisión, la excepción a D-001 (un repositorio público aparte, que publica solo lo que las páginas públicas ya muestran, sin ningún secreto) y dónde publicar (GitHub Pages o Cloudflare Pages). La 0047 necesita la 0046 aplicada (sin ella se niega sin cambiar nada) y un «Respaldo inmediato» en verde; sola no cambia nada visible: son quince funciones de solo lectura (seis públicas y nueve ayudantes internos), y ninguna página las usa mientras «publico» esté vacío en `website/config.js`. Después, el repositorio aparte con su primera corrida en verde (la necesita: lee con la 0047), el vigía de la copia (recomendado, E-73) y, al final, «publico» en el sitio publicado y cada TV recargada. Para volver atrás, «publico» vacío y publicar, primero.
10. **El contrato** (`supabase/contrato/`, guía de la versión 7, pasos 7 a 9; E-74): al menos dos semanas después de la 0047 y de la versión 7 en uso, cuando el diagnóstico de la Pantalla A y de la Pantalla B diga «Copia publicada: en uso» (el tablero viejo no tiene esa línea: se recarga solo cuando se publica una versión nueva del sitio; una TV que diga «no puede comprobarla (SHA-256)» lee siempre de la base y no detiene este paso), con las corridas del publicador en verde y cada TV recargada justo antes. Quita a los visitantes la lectura de las tablas y la lista de las fotos. Su número, 48, es provisional: si antes se aplica otra migración, se renumera al siguiente libre (la guía, «Renumerar el contrato»).
11. **La medición para volver al plan gratuito** (`docs/VOLVER-AL-PLAN-GRATUITO.md`; E-65): 14 días seguidos que empiezan después del último cambio que mueve el consumo. La vuelve a empezar cualquier cambio de consumo: una publicación posterior de la Caja, la Cocina, el Reloj, las TV, las fotos o las páginas públicas (la versión 7 con su «publico»); encender o apagar «Cajas y cocina con el café quieto» o «Cajas y cocina: lectura de una llamada»; aplicar o revertir la 0045; las primeras corridas del publicador, que copian las fotos una vez. El contrato (paso 10) no la reinicia: las páginas de la versión 7 leen lo mismo con él.

Cada publicación: etiquete **solo el commit que el asistente le nombre para ese paso**. El último commit de la rama `claude/proveedores` en GitHub (PR #8) trae juntas las versiones 0 a 7: publicarlo pondría en uso versiones antes de su paso (por ejemplo, las fotos livianas antes de su decisión 6). Y al revés: el commit de cada paso trae **todo lo ya publicado**. Uno al que le falte una versión ya en uso la quitaría al publicarse: por ejemplo, después del paso 2, una versión 0 sin la versión 1 dejaría las cajas sin su arranque sin conexión y sin el ingreso que aguanta un rechazo como el de noviembre. El asistente lo comprueba antes de nombrar el commit (`tests/tools/release-contains-live.sh`: el commit debe contener el de la versión publicada hoy). Revise con el asistente la lista de lo que trae la etiqueta antes de publicar.

**Versión 0 · Ventas en papel con su fecha real (urgente, un solo uso)**

*Contiene:* una página aparte, «Ventas en papel», que abre un encargado con su PIN y que solo acepta los días del corte. Se registra una nota a la vez, con su número, día y hora, quién cobró, forma de pago y los precios de la nota. El identificador de cada venta sale del día y del número de nota: la misma nota nunca entra dos veces. No pasa por cocina. En Contabilidad, un control «Asentar desde … hasta …» para usted con su código o el contador. Un cambio de base (0041). Construida y probada en copia local (D-072): faltan el visto bueno del contador, aplicar y publicar (`docs/ACTIVACION-VENTAS-PAPEL.md`). Diseño: `docs/VENTAS-PAPEL-FECHA-REAL.md`. Atiende: las ventas del corte quedan en su día, en Ventas, inventario y libros.

*Antes:* visto bueno del contador; hoja de cada día aprobada; noviembre confirmado abierto, o reabierto por el contador, antes de cerrar la caja del día del corte (con el asiento automático encendido ese cierre asienta en el momento; *agregado el 10 de diciembre*); cada caja y cada tableta que vendió durante el corte «en línea» y con su cola vacía antes de la primera nota (una venta que una caja sube después de registrar su nota cuenta dos veces), y `ventas-papel.sql` otra vez después de la última subida; notas cotejadas contra lo que subieron las cajas; comprobar que «Anular» funciona en un día sin caja.

*De usted:* autorizar; publicar; nombrar al encargado que registra. Del contador: aprobar las hojas y asentar los días del corte; aceptar el costo de ventas: el de las notas queda en su día (la 0041 lo hace); el de las ventas que las cajas subieron tarde queda en el día en que llegaron, o se mueve a mano.

*Riesgos:* una nota con día equivocado sería otra venta (el número lleva el día y la página lo exige); una nota que repite una venta ya subida por una caja solo la evita el cotejo. La meta del 7 de diciembre pasó: una venta en efectivo que sigue en una caja pierde el efectivo recibido y el vuelto a los 14 días de su hora: la del 24 desde el martes 8 de diciembre, la del 25 desde el miércoles 9, la del 26 desde el jueves 10, la del 27 desde el viernes 11, la del 28 desde el sábado 12 y la del 29 desde el domingo 13 (la venta sí queda; una nota en papel no lo necesita). El nuevo límite es la declaración de IVA de noviembre: su contador dice la fecha (se cree que el 15 de diciembre) y si incluye estas notas (A-20). Vuelta atrás: la página se retira; lo registrado se corrige como cualquier venta.

**Versión 1 · La caja sigue vendiendo**

*Contiene:* el aparato conserva su ingreso aunque Supabase rechace o calle; la Caja abre la venta con lo guardado, también tras reiniciar, y sube sola después; segunda copia de las ventas pendientes; comanda de papel; mensajes veraces en Caja, Cocina y Reloj; el Reloj muestra los nombres y remite a la hoja de papel; la biblioteca de Supabase servida por el propio sitio; la página «Un día sin el sistema»; el arranque sin internet de Caja, Cocina y Reloj (solo con «https»). Sin cambio de base. Atiende: el ingreso borrado y la venta que no abre sin él.

*Estado:* construida, revisada dos veces y probada en copia local (D-076; guía `docs/ACTIVACION-CAJA-CONTINUA.md`). Falta el ensayo en sus cajas, iPad, impresora y con «https» (E-66).

*¿Habría bastado en este corte?* Para vender, sí en las pruebas: tres días simulados con reinicio cada noche, y cada venta subió una vez **[reportado el 29–30 nov; el segundo revisor repitió los reinicios, no los tres días; se repite al construir]**. No está probado en sus aparatos ni con Supabase real. No habría salvado las marcas (papel), los descuentos, las anulaciones ni el cierre de caja.

*Antes:* imprimir la comanda cuando falla su envío; aviso en Cocina (decía «Nada que preparar»); que una contraseña escrita no quede retenida y la caja siempre pueda volver a ingresar; pruebas al día, una por tipo de corte. Supabase también puede pasar la base a «solo lectura» o pausar el proyecto, no solo responder 402: la caja guarda la venta y la sube después, y el vigía avisa de un proyecto pausado. Ensayo en sus cajas e impresora (un 402 real no se puede ensayar: se desconecta el internet).

*De usted:* aprobar los textos; encender «Enforce HTTPS»; publicar; abrir la versión nueva una vez en cada aparato con el sistema sano; revisar la fecha y la hora de cada caja (E-66).

*Riesgos:* Safari borra lo guardado tras 7 días sin uso; cada caja queda protegida solo después de esa primera apertura.

**Versión 2 · Fotos livianas**

*Contiene:* el Gestor reduce cada foto al subirla y guarda una miniatura para QR, portada y habitaciones; botón suyo «Reducir las fotos guardadas» (nada se borra); tope de peso en el depósito (cambio de base); límite de peso por página en las pruebas. Atiende: el detonante.

*Estado:* construida y probada en copia local (D-073). Los diez cambios que pidió la revisión están hechos: «Deshacer» seguro; borrar datos de cámara y ubicación; peso máximo por foto, no calidad fija; no aplanar fotos con transparencia; textos en español. Falta el ensayo desde su aparato (E-63).

*De usted:* publicar; presionar el botón (cambia 37 direcciones en producción) solo con el respaldo en dos partes en verde; aplicar el tope; aceptar que de las fotos nuevas no se guarda el original (E-61).

*Riesgos:* las fotos siguen en la cuota de las cajas. Vuelta atrás: «Deshacer»; lo reducido sobrevive.

**Versión 3 · Fotos públicas fuera de la cuota de las cajas**

*Contiene:* al publicar, cada foto se copia al propio sitio y las páginas públicas y de TV usan la copia; también el logo y las diez fotos alojadas en un servidor ajeno. El Gestor dice cuántas fotos esperan copia. Atiende el acoplamiento: un pico de visitas sería «faltan fotos», no «café cerrado».

*Estado:* construida y probada en copia local (D-073): si una copia falla, no se muestra foto; las copias no se vacían tras una lectura fallida; la guía nombra la etiqueta por publicar. Falta el ensayo en un iPhone y ambas TV (E-63).

*De usted:* publicar, y volver a publicar tras subir fotos.

*Riesgos:* una foto nueva sale de Supabase hasta la siguiente publicación (13 en 19 días); volver a una versión anterior devuelve todas las fotos a Supabase; GitHub Pages sostiene también las páginas de las cajas y sus condiciones no contemplan operar un negocio (riesgo ya existente). No es la solución definitiva.

**Versión 4 · Avisos y respaldo a la vista**

*Contiene:* el vigía de caída (arriba); una lectura estimada del consumo cada 6 horas desde la base (tamaños, archivos y el conteo de consultas; no consulta los registros de Supabase), contra cada cupo del plan gratuito, con tarjeta en Inicio: ámbar al 50 %, y al 75 % y al 90 % la corrida en rojo y un correo de GitHub. La tarjeta y cada corrida muestran también las dos cifras de la sección 5: días de cupo al peor día (45 o más) y cada tamaño en 12 meses (80 % o menos). Tarjeta de respaldo con base y fotos por separado; las TV preguntan «¿cambió algo?». Un cambio de base (0044). Atiende: «nadie vigilaba».

*Estado:* construida, revisada dos veces y probada en copia local (D-077; guía `docs/ACTIVACION-AVISOS.md`). La lectura falla en voz alta (nunca un 0), la tarjeta no deja que una línea verde de fotos tape una copia vieja de la base, y avisa aun sin calibrar (lo dice). Falta calibrarla una semana contra «Usage» (E-68).

*De usted:* instalar el vigía con su simulacro (E-54); aplicar la 0044; crear la cuenta de lectura, guardar su dirección solo como secreto de su repositorio privado y copiar el trabajo; publicar; anotar las horas de las TV (E-67); calibrar (E-68).

*Riesgos:* exactitud desconocida hasta calibrar (un aviso sin calibrar puede ser de más); si el trabajo se detiene no llega correo (la tarjeta lo dice a las 14 horas). No es condición para volver al plan gratuito, salvo su vigía (condición 4): acorta el tiempo entre dos miradas.

**Versión 5 · Menos consultas en cajas y cocina**

*Contiene:* una sola consulta por pantalla que responde «igual» o la lista; ritmo lento con la pestaña oculta, fuera de horario y, si «Logs Ingest» lo exige, con el café quieto. Un cambio de base. Atiende: el segundo cupo y el de registros («Logs Ingest»).

*Antes:* no publicar el prototipo; rehacerlo y probar sus dos fallas con demora de red.

*Estado:* construida, revisada, corregida y probada en copia local (D-078; guía `docs/ACTIVACION-CONSULTAS.md`). El prototipo no se publicó. Con el café abierto, la Caja mira cada 5 s y la Cocina cada 4 s, como hoy; más despacio solo con la respuesta de la función nueva: pestaña escondida, café cerrado según el reloj del servidor (con la ventana de pedidos de habitación) o el ajuste «Cajas y cocina con el café quieto», que sale apagado. Medido en pruebas locales, por hora y en pantalla con el café abierto: los cuerpos de las respuestas, sin comprimir y sin encabezados, bajan de 1 022 400 a 55 440 bytes en una caja y de 834 300 a 70 840 en la cocina (91 a 95 % menos); el número de consultas es el de hoy, a propósito. Lo que cambia en «Logs Ingest» no se midió: se lee en «Usage» una semana después de publicar (E-50, E-70).

*De usted:* decidir la demora aceptable; aplicar; publicar.

*Riesgos:* toca las páginas de venta; tras un rato quieto, la primera orden tarda hasta 15 s con el ajuste encendido y hasta 60 s con el café cerrado (nunca después de la hora de apertura); con la pestaña escondida, el aviso de un pedido nuevo en la Caja, hasta 30 s.

**Versión 6 · Marcas guardadas en la tableta (sale apagada)**

*Contiene:* la marca que no llega queda en la tableta y sube después, marcada para revisión; cada persona la confirma luego con su PIN; tope diario por persona; cada corrección es un registro nuevo, nunca una marca cambiada en su lugar. Un cambio de base. Se enciende solo con el visto bueno del contador. Atiende: las marcas perdidas.

*Antes:* corregir los seis defectos, cada uno con su prueba (tres dejaron aprobar horas dobles o sin revisar; «apagada» no era cierto).

*Estado:* construida, revisada dos veces, corregida y probada en copia local (D-079; guía `docs/ACTIVACION-MARCAS-GUARDADAS.md`). Sale apagada y con candado: aplicar la 0046 deja el interruptor apagado, y solo se enciende con la confirmación del contador registrada con su fecha (A-17). Los seis defectos del prototipo y las dos familias que encontró la revisión tienen cada uno su prueba.

*De usted y del contador:* decidir entre apagado (la hoja de papel), solo nota, u horas que cuentan solo después de que un encargado las aprueba (lo construido: `clock_offline` en `off`, `note` o `hours`; una marca que cuente de inmediato no está construida y necesitaría su propia decisión y versión); aplicar; publicar; activar.

*Riesgos:* validez laboral no establecida; apagar el wifi basta, cualquier día, para marcar por otro. Vuelta atrás: apagar el interruptor.

**Versión 7 · Sitio público separado**

*Contiene, en tres pasos:* un publicador automático solo de datos y fotos, que publica solo cuando algo cambió, hacia un lugar aparte (Cloudflare Pages gratis da 500 publicaciones al mes; cada 5 a 10 minutos serían 4 320 a 8 640); páginas públicas y TV que leen esos archivos más una lectura mínima en vivo; dos semanas después, quitar las lecturas sin sesión. Tres cambios de base. Atiende: el acoplamiento completo.

*Antes:* nunca publicar una lectura vacía; respetar su regla de precios de las TV (2 y 10 minutos); que Habitaciones lea su menú con el código de habitación; aviso si el publicador se detiene (en un repositorio público, GitHub apaga los trabajos programados tras 60 días sin actividad); contar las publicaciones; nada urgente puede depender de un horario de GitHub (puede retrasar o saltarse un trabajo); ensayo con teléfonos y ambas TV.

*De usted:* permitir esa publicación automática (excepción a «solo publica el dueño»); elegir el lugar; aplicar; publicar; recargar las TV.

*Riesgos (del diseño original, antes de construirla):* sus cambios de menú tardarían 10 a 30 minutos en verse, o más; sin la lectura mínima, también un «agotado». El cierre rompe páginas viejas abiertas. (Lo construido no tiene la demora: ver *Estado*; el riesgo que queda es el cierre.) Cerrar además el depósito de fotos exige que el publicador entre con una cuenta: un secreto que solo usted guardaría.

*Estado:* construida, revisada, corregida y probada en copia local (D-081; guía `docs/ACTIVACION-SITIO-PUBLICO.md`). Dos cambios de base, no tres: la 0047 (quince funciones de solo lectura; sola no cambia nada visible) y el contrato, que espera fuera de `supabase/migrations/` con el número provisional 48. Las páginas usan la copia publicada solo si su huella (SHA-256) es la que da la base en ese momento: un cambio de menú se ve en seguida, leído de la base, mientras la copia se pone al día. Cada visita hace una sola pregunta a la base; con la copia al día su respuesta es diminuta, y con la copia atrasada cuesta algo menos que la lectura de hoy (revisión del 10 de diciembre y su segunda revisión, D-082). Nada creado: ni el repositorio aparte, ni GitHub Pages, ni Cloudflare, ni el horario (E-72, E-73, E-74).

**Para después:** cierre de caja tardío (contador); comprobantes reducidos; llave pública nueva antes de 2027. (Abrir la Caja sin internet lo trae la versión 1.)

| Versión | Costo al mes / único | Esfuerzo | Riesgo principal | Necesita de usted |
|---|---|---|---|---|
| 0 Ventas en papel | US$0 / 0 | Pequeño a medio | Nota con día equivocado | Contador; cambio de base; publicar |
| 1 Caja | US$0 / 0 | Medio | iPad y Safari sin probar | «Enforce HTTPS»; publicar; abrir en cada aparato |
| 2 Fotos livianas | US$0 / 0 | Pequeño a medio | Aparatos reales sin probar | Publicar; botón; cambio de base |
| 3 Fotos fuera | US$0 / 0 | Medio | Fotos nuevas siguen en Supabase | Publicar |
| 4 Avisos | US$0 / 0 | Medio | Estimación sin calibrar | Vigía; cuenta de lectura y su secreto; un cambio de base (0044); publicar; calibrar |
| 5 Consultas | US$0 / 0 | Medio | Toca las páginas de venta | Cambio de base; publicar |
| 6 Reloj | US$0 / 0 | Medio a grande | Planilla | Contador; cambio de base; publicar |
| 7 Separación | US$0 / 0 | Medio | Páginas guardadas desde antes de la versión 7 dejan de leer el menú con el contrato (recargar las TV) | Repositorio o cuenta; dos cambios; publicar |

**Lo que usted y el personal verán cambiar, versión por versión** (agregado el jueves 10 de diciembre; el detalle, en la guía de cada una). Probado solo en copias locales.

- **En todas:** cada publicación trae también la página de don Gabriel con las correcciones de la familia (D-070), mientras no se publique antes o se pida un commit sin ella (E-46).
- **Versión 0:** en el Reloj, «Horas y equipo» tiene la pestaña «Otra semana» para los encargados (semanas anteriores). En Contabilidad › Ingresos aparece la tarjeta «Ventas en papel y días tardíos» (para usted o el contador). La página «Ventas en papel» dice «Apagado» mientras el interruptor esté apagado; su enlace en Ventas aparece solo con el interruptor encendido.
- **Versión 1:** con el sistema sano, casi nada: mensajes más claros en Caja, Cocina y Reloj. Se nota durante una falla: la Caja sigue vendiendo con lo guardado, la comanda sale en papel y el Reloj remite a la hoja de papel. Caja, Cocina y Reloj abren sin internet (solo con «https»), después de abrirlos una vez con el sistema sano.
- **Versión 2:** el Gestor reduce cada foto al subirla. **De las fotos nuevas ya no se guarda el original** (E-61): guarde usted la foto original si la quiere. Aparece la tarjeta «Fotos del menú» con su botón. **El botón cambia, en la base de producción, la dirección de la foto de unos 37 productos.** Publicar después una versión anterior no lo deshace: solo «Deshacer la reducción» devuelve los originales, y solo en los productos cuya foto nadie cambió después. El menú QR, la portada y la página de habitaciones muestran una miniatura; en Pantallas, la foto de una diapositiva se sube de a lo sumo 900 KB.
- **Versión 3:** las fotos de las páginas públicas y de las TV salen del propio sitio. El Gestor dice cuántas fotos esperan copia: una foto nueva sale de Supabase hasta la siguiente publicación.
- **Versión 4:** en Inicio, la tarjeta del respaldo muestra la base y las fotos en dos líneas, y aparece la tarjeta «Consumo del plan gratuito».
- **Versión 5 (con la 0045):** con el café abierto, Caja y Cocina miran tan seguido como hoy. **Con la pestaña escondida (otra pestaña al frente o la pantalla bloqueada), miran cada 30 s: el sonido de un pedido nuevo en la Caja o la Cocina puede llegar hasta 30 s tarde.** Con el café cerrado y 10 minutos sin nada nuevo, cada 60 s. En Inicio, dos ajustes nuevos: «Cajas y cocina con el café quieto» (apagado) y «Cajas y cocina: lectura de una llamada» (encendido).
- **Versión 6:** sale apagada: el Reloj se ve como con la versión 1. En Inicio, el ajuste «Marcas guardadas en la tableta», que solo se enciende con la decisión del contador (A-17).
- **Versión 7:** cuando no logra comunicarse con el café, la página de la habitación muestra un texto nuevo («No logramos comunicarnos con el café en este momento…»), **aunque «publico» esté vacío** (E-72). Con «publico» lleno, el menú, las TV y las fotos públicas salen de la copia publicada.

## 5. Volver al plan gratuito

*Reescrita el 9 de diciembre después de la revisión independiente (D-075). La versión anterior pedía «un ciclo completo en Pro bajo el 50 %», estimaba «3 o 4 ciclos» y proponía trasladar el proyecto a otra organización. Las tres cosas se retiran: no tenían base técnica o tenían trampas.*

**Respuesta corta.** Sí se puede, pero no ahora. Se baja cuando se cumplen cuatro condiciones y 14 días seguidos de mediciones muestran que cada cupo gratuito alcanza. No hay un número fijo de ciclos. La regla completa, la hoja para llenar y los pasos para bajar están en `docs/VOLVER-AL-PLAN-GRATUITO.md`.

**Las cuatro condiciones** (todas):

1. La versión 1 está en todas las cajas, y cada una se abrió una vez con ella.
2. Toda entrada pública que guarda algo tiene tope: la guardia del chat (0043) aplicada.
3. Respaldo propio en dos partes: en verde 14 noches seguidas, una restauración de prueba y una copia fuera de GitHub.
4. El vigía probado con simulacro (`ops/vigia/INSTALAR.md`, E-54); una segunda persona con rol Owner o Administrator en Supabase; la tarjeta vigente.

Las cuatro se cumplen antes de bajar. Para empezar a medir basta que lo que mueve el consumo ya esté en uso (las versiones 1 y 2, la guardia, el respaldo en dos partes): las 14 noches en verde, la restauración de prueba, la copia fuera de GitHub y el simulacro del vigía pueden completarse durante la medición.

Las versiones 3 a 7 no son condición, salvo que la hoja lo pida (de la versión 4, solo su vigía, que es la condición 4). Sin la versión 7, un abuso desde afuera terminaría en un corte que la caja aguanta y que se quita volviendo a Pro. Si usted no acepta ese riesgo, la versión 7 va antes (E-65).

**Las mediciones.** 14 días seguidos, que empiezan después del último cambio que mueve el consumo. Sin días de corte.

- Tráfico sin caché, tráfico con caché y registros («Logs Ingest»): el cupo gratuito debe alcanzar para 45 días o más al ritmo del peor día, multiplicado por el factor de temporada. Si usted mira «Usage» dos veces por semana, basta con 38.
- Base de datos y archivos: lo de hoy más 12 meses de crecimiento, a lo sumo el 80 % del cupo. Disco usado: 1 GB o menos.
- El respaldo nocturno crece con cada venta: el tráfico se revisa también con 12 meses de ese crecimiento.

**Cuándo y cómo bajar.** En el mismo lugar, nunca trasladando el proyecto. Dos noches antes de la renovación, después de cerrar, con un respaldo manual en verde. Solo si lo acumulado en el ciclo está bajo el 80 % de cada cupo gratuito. Si no, la primera noche después de la renovación. Lo pagado y no usado de Pro vuelve como crédito.

**Lo que Supabase cuenta en el plan gratuito** (al mes y por organización, salvo el disco: fijo, por proyecto):

| Lo que Supabase mide | Cupo gratuito | Hoy (estimado) | Tras los cambios (estimado) | Renglón de la hoja |
|---|---|---|---|---|
| Fotos desde su copia rápida («Cached Egress») | 5 GB | Agotado en noviembre | Cerca de 0 con la versión 3 | 2 y 2b |
| Resto del tráfico («Egress») | 5 GB | 1,2–4,5 GB | 0,3–1,8 GB, sin contar que el respaldo crece | 1, 4 y 4b |
| Base de datos | 500 MB, promedio diario del ciclo, sumando todos los proyectos | Sin leer | Crece 77–115 MB al año | 5 |
| Disco | 2 GB fijos. Al 95 %, solo lectura. Lleno, la base se apaga hasta pagar Pro | Sin leer | — | 6 |
| Archivos: fotos del menú y facturas de gastos | 1 GB, promedio del ciclo | 34,5 MB de fotos; facturas sin leer | Las facturas se suben sin reducir | 7 |
| Registros («Logs Ingest») | 1 GB. Se cuenta ya; se cobra desde inicios de 2027 | 1,9–3,6 GB | 1,5–3,6 GB con el ajuste «café quieto» apagado, 1,1–2,6 GB encendido (estimación, D-078: la versión 5 no baja el número de consultas con el café abierto); la versión 5 sola probablemente no baja de 1 GB: decide la medición de 14 días (`docs/VOLVER-AL-PLAN-GRATUITO.md`) | 3 |

Nada de «tras los cambios» está medido. La base supone 150 ventas diarias.

**El plan gratuito tiene fecha.** Los registros del negocio no se borran: la base llegaría a 500 MB en unos 4 a 6 años. Antes pesa el respaldo. La copia nocturna de la base viaja completa y crece con cada venta: con un año de historia serían unos 2,5 GB al mes. Sola llenaría el segundo cupo en unos dos años. Sumada al resto del tráfico de hoy, podría llenarlo en cerca de un año **[deducido de una medición local del 29–30 nov, que se perdió]**. Si el renglón 4b falla, hace falta un respaldo nuevo: copia completa una vez por semana y, cada noche, solo lo nuevo (sin diseñar). Llegado un límite, se decide entre pagar y mudar la base.

**Trampas**

- No hay plazo de gracia: el próximo exceso corta de inmediato, en todos los proyectos de la organización.
- En el plan gratuito, un corte dura hasta el ciclo siguiente, salvo que se vuelva a Pro, que lo quita enseguida.
- Supabase también puede pasar la base a solo lectura o pausar el proyecto, no solo responder 402.
- El plan gratuito no trae respaldos de Supabase: solo queda el suyo.
- Guarda los registros un solo día: si algo pasa, mírelos ese mismo día.
- Pausa el proyecto tras una semana sin uso, y Supabase no dice qué cuenta como uso. Si el café cierra más de una semana, revise que siga activo.
- No traslade el proyecto a otra organización. No se deshace. El crédito se queda en la organización vieja. Y una organización gratuita no tiene historial de cobros: soporte quizá no pueda devolverle el acceso.
- Lo no usado de Pro vuelve como crédito, no a la tarjeta.

**Costos posibles, y cómo dejarlos en cero**

- **Pro:** US$25 por renovación mientras dure, más impuesto si Supabase lo cobra (la factura del 29 de noviembre lo muestra). Si el banco agrega IVA a servicios digitales del exterior, lo dice su contador (A-21). En cero: bajar cuando la hoja pase.
- **Otro proyecto en una organización Pro:** unos US$10 al mes cada uno. En cero: un solo proyecto en la organización del café.
- **Más que lo incluido en Pro:** una base más grande que la «Micro» que trae Pro, y los agregados («add-ons»: dirección IPv4 propia, recuperación a un momento exacto, dominio propio), se cobran aparte **aunque el tope de gasto esté encendido**: el tope no los cubre **[documentado por Supabase]**. Y si el tope de gasto está apagado, lo que pase de los cupos de Pro también se cobra. Nadie ha leído hoy esos ajustes (E-10, E-52). En cero: tope encendido, base «Micro», ningún agregado, un solo proyecto.
- **GitHub, el repositorio principal:** debe seguir **público**. Así sus pruebas completas («Tests») no cuestan: cada corrida dura unos 80 minutos (78 medidos el jueves 10 de diciembre). Si fuera privado, unas 25 corridas gastarían los 2 000 minutos gratis del mes.
- **GitHub, el repositorio aparte de la versión 7** (`canopy-publico`): debe seguir **público**. Privado, GitHub Pages pide un plan de pago, y sus unas 4 464 corridas al mes (cada una cuenta al menos un minuto) pasarían de los 2 000 minutos gratis (`docs/ACTIVACION-SITIO-PUBLICO.md`, paso 2).
- **GitHub, los minutos del repositorio privado de respaldos:** unos 270 a 300 al mes, más las corridas a mano, de 2 000 gratis. La suma está en `docs/RESPALDOS.md`, «Costos».
- **GitHub:** da 500 MB gratis para los archivos de las corridas; lo que pase se cobra a US$0,25 por GB al mes si hay una tarjeta registrada. En cero: el respaldo en dos partes. Lea Settings → Billing (E-48).
- **Cloudflare R2,** si lo elige para la copia fuera de GitHub: gratis hasta 10 GB, pero pide una tarjeta. En cero: quedarse bajo 10 GB, o guardar la copia en su computadora.
- **El servidor ajeno** que guarda diez fotos del menú, el logo y el video (E-57): su plan no se conoce. En cero: la versión 3 copia esas fotos al sitio. Aun así, cada publicación del sitio baja de ahí 14 archivos; si uno falla, no se publica nada (E-57).
- **Cloudflare Pages,** si se elige para la versión 7: 500 publicaciones al mes gratis. En cero: publicar solo cuando algo cambia.
- **Google, para el vigía:** gratis dentro de sus límites diarios. En cero: un correo por caída, las caídas cortas con tope y 20 destinatarios guardados para un 402 (`ops/vigia/INSTALAR.md`).

Ningún servicio del plan está en un periodo de prueba que venza.

## 6. Riesgos del plan y lo que no está verificado

**Riesgos**

- El puente se alarga si la hoja de mediciones no pasa. Cada renglón que falla nombra la versión que lo corrige; después se miden otros 14 días.
- En Pro, con el tope de gasto encendido, Supabase también corta si se pasa un cupo. Esos cupos son 50 veces más grandes. Con el tope encendido, el disco tampoco crece más allá de 8 GB.
- Si la tarjeta falla al renovar, Supabase pausa el proyecto y baja la organización al plan gratuito.
- Cada página carga la biblioteca de Supabase desde jsDelivr, otro servicio de afuera. La versión 1 (construida, D-076) la trae dentro del propio sitio desde que se publique.
- La versión 1 protege una caja solo después de cargar una vez la versión nueva.
- Sin segunda persona, una alerta puede quedar sin leer.

**Sin verificar**

- Qué agotó el cupo.
- Ningún aparato del café: iPad, iPhone, TV, impresora.
- Si Supabase cuenta los encabezados; el volumen de consultas registradas; el tamaño de la base.
- Si la base se puede copiar durante un corte: la prueba del respaldo simula el rechazo solo en las fotos; la parte de la base nunca se ha probado contra una restricción real (`docs/RESPALDOS.md`). El tope del depósito en producción; el último cambio de base aplicado.
- Cajas y cocina (versión 5): construidas y probadas en copias locales. Lectura mínima de las TV y sitio público aparte (versión 7): construidos y probados en copias locales, con un doble del lugar publicado; los límites gratuitos de GitHub Pages y Cloudflare Pages, y los unos 13 MB de fotos de las primeras corridas, son estimaciones sin medir.
- Versiones 0 a 7, respaldo en dos partes, guardia del chat, vigía y alertas: probados solo en copias locales y con dobles de Google. Nada corrió en GitHub, salvo las pruebas completas «Tests», en verde el jueves 10 de diciembre (6c02d43, corrida #265); nada en el Supabase real, en una cuenta de Google ni en sus aparatos. Los cambios de D-083 (del jueves 10 de diciembre) todavía no corrieron en GitHub.
- Validez laboral de marcas sin PIN; impuesto sobre Pro; si los contadores se reinician al cambiar de plan.

## 7. Decisiones del dueño

1. **Ventas en papel con su fecha real** (con el contador, antes de la declaración de IVA de noviembre: A-20). La versión 0 está construida (D-072). Sí: se aplica la 0041, se publica y se registran las notas; noviembre sigue abierto hasta que el contador asiente esos días. No: digitarlas en Caja (cuentan el día en que se digitan, sin vuelta atrás), o un asiento manual por día (solo libros).
2. **Versión 1.** Autorizada para construir el 8 de diciembre y construida (D-076); publicarla es otro permiso, suyo (paso 2 del orden, sección 4). Mientras no esté, Pro sigue como única protección.
3. **Puente Pro** (cada renovación). Hasta que la hoja de mediciones pase: US$25 por renovación, más impuesto si lo hay; luego US$0 (`docs/VOLVER-AL-PLAN-GRATUITO.md`). Bajar ya: repetiría el corte. Pro permanente: US$300 al año, más impuesto si lo hay.
4. **Dónde ensayar** (antes de aplicar). Proyecto de pruebas temporal en una organización gratuita aparte, nunca en la del café: ensayos reales, otra cuenta que cuidar. Ese proyecto usa uno de los dos proyectos gratuitos activos que cada dueño puede tener, sumando todas sus organizaciones; al volver al plan gratuito, el café usa el otro. Solo local: más riesgo el primer día.
5. **Registro del chat** (antes del primer cambio de base). La guardia (0043) está construida. Va en la primera tanda, salvo que la versión 0 no pueda esperar (entonces, en la segunda) o que pida otro número para ella (E-64). Si no lee el registro, también se puede dejar de grabar.
6. **Fotos** (antes de la versión 2). Aceptar que no se guarde el original de las nuevas y permitir el botón. Si no, siguen pesando 34 MB.
7. **Publicación automática de datos y fotos** (se decide con la versión 3; se construye en la 7). Repositorio aparte en GitHub: sin cuenta nueva ni secreto, pero en la misma cuenta. Cloudflare Pages: pedidos ilimitados y 500 publicaciones al mes; pide cuenta, llave y un registro en el dominio. Ninguna: desde la versión 3 las fotos públicas salen del sitio en cada publicación manual; una foto nueva sale de Supabase hasta la siguiente publicación, y los datos públicos se siguen leyendo de Supabase. La hoja de mediciones dice si eso alcanza.
8. **Segunda persona y respaldo** (hoy). Quién recibe alertas; copia fuera de GitHub.
9. **Ritmo de consultas** (tras leer «Logs Ingest»). Conservar 4–5 s: quizá no quepa en el cupo anunciado. Reducir cuatro veces: cocina cada 15 s con el café quieto.
10. **Reloj, con el contador** (antes de la versión 6). Apagado (papel), solo nota, u horas que cuentan solo tras aprobarlas un encargado (lo construido; una marca que cuente de inmediato no está construida). La regla para volver al plan gratuito no exige las marcas guardadas; si elige papel, acéptelo por escrito.
11. **Precios de las TV** (antes de la versión 7). Mantener la regla con la lectura mínima (recomendado) o relajarla por escrito.
12. **Caja sin ingreso** (tras observar la versión 1). «Empezar sin el sistema» y ventas por archivo abren puertas que hoy no existen; el segundo, con el contador.
