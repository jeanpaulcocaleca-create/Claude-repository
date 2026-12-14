# Plan consolidado tras el corte del 29 de noviembre de 2026

Para el dueño del café y su contador.

**Estado: propuesta**, actualizada el lunes 30 de noviembre con la versión 0 (ventas en papel con su fecha real). Nada está construido, publicado ni aplicado; solo se autorizó diagnosticar. Base de cada dato: **[medido]** en producción, solo lectura; **[reproducido]** en copia local (×2: repetido por un segundo revisor); **[documentado]** por el proveedor; **[deducido]** sin comprobar. El detalle y las fuentes están en la entrada D-071 del registro de decisiones.

## 1. Para decidir

**Qué pasó.** Entre el martes 24 de noviembre (14:41) y el domingo 29 (11:41), Supabase empezó a rechazar todas las solicitudes del café (código 402, «cuota excedida»). Las cajas perdieron su ingreso, el Reloj no guardó marcas y el respaldo nocturno no podía completarse. Usted contrató Pro como emergencia y a las 15:26 del 29 todo respondía. Las ventas ya cobradas quedan guardadas en cada caja **[reproducido; ningún aparato del café se ha revisado]**.

**La causa.** El detonante está medido: 13 fotos PNG de 2,0 a 2,7 MB, subidas por el Gestor del menú, son 29,9 de los 34,2 MB de fotos. Con ese peso, unas 146 descargas completas agotan los 5 GB mensuales de fotos del plan gratuito. Que bastara el tráfico normal es probable, no está demostrado: nadie ha leído aún la página «Usage» de Supabase.

**Por qué el diseño lo permitió.** Desde la primera versión el sitio público y las cajas usan un solo proyecto de Supabase. Supabase cuenta el consumo por organización y, al pasarse un cupo, rechaza todo. Este asistente nunca escribió ese riesgo. Además cometió tres errores. Estimó el consumo sin contar las fotos y sin saber qué plan tenía el café. Vio que el Gestor subía fotos sin reducir y lo trató solo como lentitud. Probó el caso «sin internet», nunca el rechazo del servicio entero. Ese rechazo es peor: borra el ingreso de cada aparato, y la Caja no vende sin ingreso.

**Qué se propone.** Primero, una versión 0 urgente y de un solo uso: registrar las ventas anotadas en papel con su fecha real. Después, siete versiones, en este orden: caja que sigue vendiendo; fotos livianas; fotos públicas fuera de la cuota de las cajas; avisos y respaldo; menos consultas; marcas sin conexión, apagadas hasta el visto bueno del contador; sitio público separado. Después, volver al plan gratuito por criterios escritos, no por fecha.

**Cuánto cuesta.** Meta: US$0 al mes. Todo lo propuesto usa servicios gratuitos; sus límites se nombran en cada versión. Único gasto: Pro como puente, US$25 por ciclo. Se estiman 3 o 4 ciclos: US$75 a 100 contando el mes ya pagado, más impuesto si Supabase lo cobra. El plan gratuito tampoco es eterno: la sección 5 dice cuándo dejaría de alcanzar.

**Qué tendría que autorizar primero.**

1. Registrar el incidente y este plan en el repositorio (solo documentos).
2. Construir y probar la versión 0, con el visto bueno de su contador. Publicarla es otro permiso, suyo.
3. Construir y probar la versión 1. Publicarla es otro permiso, suyo.
4. Escribir, sin publicar nada, el vigía de caída, el respaldo en dos partes y la guardia del chat. Usted los instalaría o aplicaría.

Los pasos de hoy (sección 4) son suyos y no cambian programas.

## 2. El incidente

**Línea de tiempo (hora de Costa Rica)**

- **29 oct a 5 nov:** se suben las 13 fotos PNG **[medido]**.
- **24 nov, 14:41:** última foto que producción aceptó **[medido]**.
- **Entre esa hora y el 29 nov, 11:41:** empieza el rechazo. Se midió 1 h 50 min; pudo durar hasta 5 días.
- **29 nov, 15:26:** con Pro contratado (entre 13:31 y 15:26), todo responde.

**Cadena de causas**

**Detonante:** 13 fotos sin reducir, 87 % del peso.

**Amplificadores:** cada página descarga el original entero. Al abrir, la portada pide 35 de las 37 fotos, el menú QR 20 y la TV de promociones 28 a 30 MB **[reproducido, en Chromium]**. El respaldo baja todas las fotos cada noche: hasta un 15 % del cupo.

**Acoplamiento:** un cupo para toda la organización y, al excederlo, rechazo de todo **[documentado]**.

**Salvaguardas que faltaban:** tope de peso al subir; alguien vigilando el consumo; un ingreso que sobreviva al rechazo (el programa de Supabase lo borra al renovarlo **[reproducido ×2]**); venta sin ingreso; marcas guardadas en la tableta; respaldo de la base que no dependa de las fotos; mensajes veraces.

**Decisiones y supuestos que contribuyeron**

**Un solo proyecto** desde el 31 de agosto, sin registro escrito. Ningún documento nombró el riesgo de cuotas.

**Estimación equivocada** (31 de octubre, con las pantallas). El asistente escribió «unos 150 MB al mes, dentro del plan». Dejó fuera las fotos y no conocía el plan. Anotó «vigilar el uso» sin responsable ni fecha.

**Fotos sin reducir** (2 de noviembre). El asistente vio que el Gestor sube sin reducir, lo evaluó solo como lentitud y dejó una regla manual. Nueve de las 13 fotos llegaron después. Esa misma versión puso la TV de promociones a usar las fotos del menú. La reducción automática existía solo para Pantallas.

**Plan sin confirmar.** El 12 de octubre el asistente anotó que faltaba saber el plan de Supabase. Aun así preparó el lanzamiento y cada versión sin ese dato. Sus documentos nombraban la pausa por inactividad como único riesgo del plan gratuito.

**Pruebas.** El asistente probó rechazos sueltos y «sin internet», nunca el rechazo del servicio entero. Sus pruebas cuentan fotos pedidas, no su peso.

**Lo que funcionó según el diseño [reproducido ×2].** Las ventas quedan en cada caja y suben una sola vez. Las pantallas nuevas ocultan precios sin confirmar. Los datos privados siguieron cerrados **[medido]**.

**Lo que no se sabe hasta que usted lea «Usage».** Quién gastó el cupo y cuándo (no se descartan otro proyecto ni descargas de terceros); el inicio exacto del corte; el plan anterior (gratuito es deducción); el día de facturación; el uso del segundo cupo (estimado 1,2 a 4,5 de 5 GB); si Supabase avisó y a qué correo. Tampoco cuántas noches falló el respaldo (0 a 5) ni cuántas marcas se perdieron.

## 3. Lo investigado

**1. Consumo real.** Todo es estimación: no hay dato por proyecto ni de visitas. Por módulo, al mes, sin contar encabezados: dos cajas 0,50 GB, cocina 0,21, TV de promociones 0,31, TV de menú 0,12, Reloj 0,02. Son 37 500 consultas automáticas al día y 1,16 GB al mes **[reproducido ×2]**; como tope, 2,80 si Supabase cuenta los encabezados. El respaldo baja 1,04 GB al mes en fotos y 0,3 a 0,6 GB de la base, que crece con cada venta. En fotos, abrir el menú QR pide 18,5 MB y visitar la portada, 19 a 29. *Recomendación:* leer «Usage» antes de construir.

**2. Compresión de fotos.** En el navegador de prueba, la más pesada baja de 2,73 a 0,31 MB **[reproducido ×2]**; su aparato parece producir archivos 1,6 veces más pesados **[deducido]**. Con miniaturas, el menú QR completo pasaría de 29,4 MB a 1 o 2. Reducir solo las 13 cuadruplica el margen, no quita el límite. *Recomendación:* reducir al subir, botón para las guardadas, tope en el depósito. El prototipo no se firma: «Deshacer» repuso una foto vieja sobre una nueva y una foto conservó su ubicación GPS. *Sin verificar:* iPhone, tabletas y TV.

**3. Imágenes públicas sin costo.** Copiar las fotos al propio sitio (GitHub Pages) dio cero pedidos de fotos a Supabase en el menú QR **[reproducido ×2]**. Pero si una copia falla, el prototipo vuelve en silencio a Supabase. GitHub Pages no cobra. Su límite es blando, 100 GB al mes; el video de la portada lo alcanzaría hacia 6 300 visitas de computadora **[deducido; visitas sin medir]**. *Recomendación:* copias en el sitio primero, copia automática después. Descartados: Cloudflare R2 (cobra pasado el límite), jsDelivr (prohíbe imágenes), las funciones de fotos de Supabase (solo en Pro). *Sin verificar:* cinco de seis páginas.

**4. Separar el sitio público.** Con la llave pública alguien de afuera puede agotar la organización sin tocar las fotos: con lecturas del menú mucho más pesadas que las normales o llenando el registro de preguntas del chat, lo que puede detener la base hasta pagar **[reproducido en copias locales; nunca en producción]**. Las cifras se le entregan aparte, no en el repositorio público. *Recomendación:* reforzar el chat ya; páginas públicas que lean archivos; luego quitar las lecturas sin sesión. Los pedidos diminutos en masa no se pueden impedir: las cajas deben sobrevivir un rechazo.

**5. Consultas y caché.** Preguntar «¿cambió algo?» antes de bajar la lista ahorra 90 % en cajas y cocina y 97 a 99 % en TV **[reproducido ×2]**. Baja el peso, no el número de consultas. Supabase anunció además un cupo por consulta registrada, con plazo hasta inicios de 2027: 1 GB, contra 1,9 a 3,6 estimados hoy **[deducido]**. El prototipo de cajas y cocina no se firma: una cuenta nueva tardó 7,8 s (hoy 2,5) y una comanda anulada quedó 63 s en cocina. *Recomendación:* primero las TV; cajas y cocina rehechas, aparte.

**6. Cajas sin Supabase.** Prototipo sin cambio de base: la caja conservó el ingreso ante cinco tipos de corte, reiniciada abrió la venta en menos de 1 s y luego subió cada venta una vez **[reproducido ×2]**. *Recomendación:* versión 1, sin «Empezar sin el sistema» (en modo avión se vendió sin contraseña) ni ventas por archivo (uno escrito a mano entró como venta). *Sin verificar:* iPad, Safari, impresora, Supabase real.

**7. Marcas sin conexión.** Un PIN no se puede comprobar sin servidor: la marca guardada va sin PIN, y con el wifi apagado cualquiera marca por otro. Se reprodujeron seis defectos que tocan planilla. *Recomendación:* primero nombres, mensaje y hoja de papel; después las marcas guardadas, apagadas. *Sin verificar:* validez laboral (el patrono debe probar la jornada).

**8. Respaldo independiente.** Hoy una foto rechazada anula todo el respaldo **[reproducido]**. En dos trabajos, la base se copió, se restauró de prueba y se guardó aun con las fotos rechazadas; bajar solo fotos nuevas gasta 23 MB al mes, no 1,04 GB. Además, el respaldo de hoy ocupa unos 520 MB en GitHub, que da 500 gratis **[deducido]**; en dos partes ocuparía 110 a 230. Faltan seis cambios: el prototipo dijo «fotos completas» sin serlo. *Sin verificar:* nada corrió en GitHub; si la base se puede copiar durante un corte.

**9. Alertas.** Supabase no avisa por porcentaje: escribe al correo de facturación con el cupo ya pasado. Ese plazo de gracia ya se gastó: el próximo exceso corta sin plazo **[documentado]**. *Recomendación:* vigía de caída cada 5 minutos y lectura estimada cada 6 horas con niveles 50, 75 y 90 %. No se firma que esa lectura «habría avisado días antes»: puede fallar en silencio; la protección real es sacar las fotos. *Sin verificar:* ninguno se ha ejecutado.

**10. Volver al plan gratuito.** Viable por criterios, no por fecha (sección 5); bajar ya repetiría el corte.

## 4. Plan consolidado

Cada versión: pruebas completas en verde, copia de recuperación del sitio y publicación suya. Una semana después usted relee «Usage» y se compara con lo previsto. Cada cambio de base de datos es un archivo numerado, con reversión y ensayo; lo aplica usted tras un respaldo. Todos agregan. Solo dos restringen, y llegan con sus páginas ya publicadas: el tope del depósito (versión 2) y el cierre de lecturas (versión 7). Vuelta atrás, salvo otra indicación: publicar de nuevo la copia de recuperación.

Varios ensayos piden un proyecto de pruebas de Supabase, que hoy no existe: es la decisión 4.

**Hoy, sin tocar programas (usted)**

1. Guarde el último respaldo bueno (24 de noviembre o anterior) y pruebe su llave: GitHub lo borraría hacia el 8 de diciembre **[deducido]**. Lea el paso en rojo de las corridas del 25 al 29.
2. Lea «Usage» y «Billing» de Supabase: tráfico por día y proyecto, consultas, «Logs Ingest», tamaños, fechas del ciclo, y si aparece «Your grace period is over». Urge: Pro guarda solo 7 días de registros.
3. Dirija el correo de facturación de Supabase a un buzón que le suene en el teléfono. Busque el aviso que Supabase debió enviar en noviembre («grace period») **[deducido]**. Active los avisos de GitHub.
4. En Supabase: tope de gasto («Spend Cap») encendido; apague Realtime (ninguna página lo usa). No active límites de sesión ni cambie la contraseña del café con ventas pendientes.
5. Nombre a una segunda persona que reciba alertas y pueda reactivar Pro.

No hace falta volver a subir fotos a mano: en Pro no urge y una regla manual ya falló.

**En paralelo, sin publicar el sitio**

**Vigía de caída:** un programa corto en su cuenta de Google revisa cada 5 minutos y escribe a dos personas; cada semana avisa que sigue vigilando. Antes: corregir el borrador; simulacro.

**Respaldo en dos partes**, con los seis cambios pendientes. Usted sube cuatro archivos a su repositorio privado. Debe estar antes del botón de la versión 2.

**Guardia del chat:** un cambio de base que limita el registro de preguntas. La otra opción, dejar de grabarlo, saldría con la siguiente publicación.

**Versión 0 · Ventas en papel con su fecha real (urgente, un solo uso)**

*Contiene:* una página aparte, «Ventas en papel», que abre un encargado con su PIN y que solo acepta los días del corte. Se registra una nota a la vez, con su número, día y hora, quién cobró, forma de pago y los precios de la nota. El identificador de cada venta sale del día y del número de nota: la misma nota nunca entra dos veces. No pasa por cocina. En Contabilidad, un control «Asentar desde … hasta …» para usted con su código o el contador. Sin cambio de base. Detalle: `docs/VENTAS-PAPEL-FECHA-REAL.md`. Atiende: las ventas del corte quedan en su día, en Ventas, inventario y libros.

*Antes:* visto bueno del contador; hoja de cada día aprobada; notas cotejadas contra lo que subieron las cajas; comprobar que «Anular» funciona en un día sin caja.

*De usted:* autorizar; publicar; nombrar al encargado que registra. Del contador: aprobar las hojas y asentar los días del corte; decidir el costo de ventas (a mano, o un cambio de base pequeño que usted aplicaría).

*Riesgos:* una nota con día equivocado sería otra venta (el número lleva el día y la página lo exige); una nota que repite una venta ya subida por una caja solo la evita el cotejo. Meta: registrar antes del lunes 7 de diciembre. Vuelta atrás: la página se retira; lo registrado se corrige como cualquier venta.

**Versión 1 · La caja sigue vendiendo**

*Contiene:* el aparato conserva su ingreso aunque Supabase rechace o calle; la Caja abre la venta con lo guardado, también tras reiniciar, y sube sola después; segunda copia de las ventas pendientes; comanda de papel; mensajes veraces en Caja, Cocina y Reloj; el Reloj muestra los nombres y remite a la hoja de papel. Sin cambio de base. Atiende: el ingreso borrado y la venta que no abre sin él.

*¿Habría bastado en este corte?* Para vender, sí en las pruebas: tres días simulados con reinicio cada noche, y cada venta subió una vez **[reproducido; el segundo revisor repitió los reinicios, no los tres días]**. No está probado en sus aparatos ni con Supabase real. No habría salvado las marcas (papel), los descuentos, las anulaciones ni el cierre de caja.

*Antes:* imprimir la comanda cuando falla su envío; aviso en Cocina (decía «Nada que preparar»); que una contraseña escrita no quede retenida y la caja siempre pueda volver a ingresar; pruebas al día, una por tipo de corte. Ensayo en sus cajas e impresora (un 402 real no se puede ensayar: se desconecta el internet).

*De usted:* aprobar los textos; publicar; abrir la Caja una vez en cada aparato con el sistema sano.

*Riesgos:* Safari borra lo guardado tras 7 días sin uso; cada caja queda protegida solo después de esa primera apertura.

**Versión 2 · Fotos livianas**

*Contiene:* el Gestor reduce cada foto al subirla y guarda una miniatura para QR, portada y habitaciones; botón suyo «Reducir las fotos guardadas» (nada se borra); tope de peso en el depósito (cambio de base); límite de peso por página en las pruebas. Atiende: el detonante.

*Antes:* los diez cambios que pidió la revisión. Los principales: «Deshacer» seguro; borrar datos de cámara y ubicación; peso máximo por foto, no calidad fija; no aplanar fotos con transparencia; textos en español; ensayo desde su aparato.

*De usted:* publicar; presionar el botón (cambia 37 direcciones en producción); aplicar el tope; aceptar que de las fotos nuevas no se guarda el original.

*Riesgos:* las fotos siguen en la cuota de las cajas. Vuelta atrás: «Deshacer»; lo reducido sobrevive.

**Versión 3 · Fotos públicas fuera de la cuota de las cajas**

*Contiene:* al publicar, cada foto se copia al propio sitio y las páginas públicas y de TV usan la copia; también el logo y las diez fotos alojadas en un servidor ajeno. El Gestor dice cuántas fotos esperan copia. Atiende el acoplamiento: un pico de visitas sería «faltan fotos», no «café cerrado».

*Antes:* si una copia falla, no se muestra foto; no vaciar las copias tras una lectura fallida; que la guía nombre la etiqueta exacta por publicar (hay una sin aprobar); ensayo en las seis páginas, un iPhone y ambas TV.

*De usted:* publicar, y volver a publicar tras subir fotos.

*Riesgos:* una foto nueva sale de Supabase hasta la siguiente publicación (13 en 19 días); volver a una versión anterior devuelve todas las fotos a Supabase; GitHub Pages sostiene también las páginas de las cajas y sus condiciones no contemplan operar un negocio (riesgo ya existente). No es la solución definitiva.

**Versión 4 · Avisos y respaldo a la vista**

*Contiene:* lectura estimada del consumo cada 6 horas (fotos, consultas y registros) con niveles 50, 75 y 90 % y tarjeta en Inicio; tarjeta de respaldo con base y fotos por separado; las TV preguntan «¿cambió algo?». Tres cambios de base. Atiende: «nadie vigilaba».

*Antes:* que falle ante respuestas vacías; calibrar una semana contra «Usage»; simulacro; corregir la tarjeta (un respaldo de fotos incompleto ocultó 60 horas sin copia de la base).

*De usted:* crear una llave de solo lectura, guardada solo en su repositorio privado; aplicar; publicar; anotar los horarios de las TV.

*Riesgos:* exactitud desconocida; toda alerta termina en un correo.

**Versión 5 · Menos consultas en cajas y cocina**

*Contiene:* una sola consulta por pantalla que responde «igual» o la lista; ritmo lento con la pestaña oculta, fuera de horario y, si «Logs Ingest» lo exige, con el café quieto. Un cambio de base. Atiende: el segundo cupo y el de consultas registradas.

*Antes:* no publicar el prototipo; rehacerlo y probar sus dos fallas con demora de red.

*De usted:* decidir la demora aceptable; aplicar; publicar.

*Riesgos:* toca las páginas de venta; tras un rato quieto, la primera orden tarda hasta 10 s.

**Versión 6 · Marcas guardadas en la tableta (sale apagada)**

*Contiene:* la marca que no llega queda en la tableta y sube después, marcada para revisión; cada persona la confirma luego con su PIN; tope diario por persona. Un cambio de base. Se enciende solo con el visto bueno del contador. Atiende: las marcas perdidas.

*Antes:* corregir los seis defectos, cada uno con su prueba (tres dejaron aprobar horas dobles o sin revisar; «apagada» no era cierto).

*De usted y del contador:* decidir si la marca cuenta de inmediato o solo tras aprobarla; aplicar; publicar; activar.

*Riesgos:* validez laboral no establecida; apagar el wifi basta, cualquier día, para marcar por otro. Vuelta atrás: apagar el interruptor.

**Versión 7 · Sitio público separado**

*Contiene, en tres pasos:* un publicador automático solo de datos y fotos, cada 5 a 10 minutos, hacia un lugar aparte; páginas públicas y TV que leen esos archivos más una lectura mínima en vivo; dos semanas después, quitar las lecturas sin sesión. Tres cambios de base. Atiende: el acoplamiento completo.

*Antes:* nunca publicar una lectura vacía; respetar su regla de precios de las TV (2 y 10 minutos); que Habitaciones lea su menú con el código de habitación; aviso si el publicador se detiene (GitHub apaga los trabajos programados tras 60 días sin actividad); ensayo con teléfonos y ambas TV.

*De usted:* permitir esa publicación automática (excepción a «solo publica el dueño»); elegir el lugar; aplicar; publicar; recargar las TV.

*Riesgos:* sus cambios de menú tardarían 10 a 30 minutos en verse, o más; sin la lectura mínima, también un «agotado». El cierre rompe páginas viejas abiertas. Cerrar además el depósito de fotos exige que el publicador entre con una cuenta: un secreto que solo usted guardaría.

**Para después:** abrir la Caja sin internet; cierre de caja tardío (contador); comprobantes reducidos; llave pública nueva antes de 2027.

| Versión | Costo al mes / único | Esfuerzo | Riesgo principal | Necesita de usted |
|---|---|---|---|---|
| 0 Ventas en papel | US$0 / 0 | Pequeño a medio | Nota con día equivocado | Contador; publicar |
| 1 Caja | US$0 / 0 | Medio | iPad y Safari sin probar | Publicar |
| 2 Fotos livianas | US$0 / 0 | Pequeño a medio | Aparatos reales sin probar | Publicar; botón; cambio de base |
| 3 Fotos fuera | US$0 / 0 | Medio | Fotos nuevas siguen en Supabase | Publicar |
| 4 Avisos | US$0 / 0 | Medio | Estimación sin calibrar | Llave; tres cambios de base; publicar |
| 5 Consultas | US$0 / 0 | Medio | Toca las páginas de venta | Cambio de base; publicar |
| 6 Reloj | US$0 / 0 | Medio a grande | Planilla | Contador; cambio de base; publicar |
| 7 Separación | US$0 / 0 | Medio | Demora en precios | Repositorio o cuenta; tres cambios; publicar |

## 5. Volver al plan gratuito

**Respuesta corta:** sí se puede, de forma sostenible por varios años, pero no ahora. Hace falta que se cumplan los seis criterios de abajo durante un ciclo completo en Pro. Bajar antes repetiría el corte, ahora sin plazo de gracia.

| Lo que Supabase mide | Cupo al mes | Hoy (estimado) | Tras los cambios (estimado) | Margen |
|---|---|---|---|---|
| Fotos desde su copia rápida | 5 GB | Agotado | Cerca de 0 | Más de 10 veces |
| Resto del tráfico | 5 GB | 1,2–4,5 GB | 0,3–1,8 GB | 3 a 16 veces |
| Base de datos | 500 MB | Sin leer | Crece 77–115 MB al año | 3,8–5,7 años |
| Archivos | 1 GB | 34,5 MB visibles | Poco más | Más de 20 veces |
| Consultas registradas (anunciado) | 1 GB | 1,9–3,6 GB | Bajo 0,5 GB con cuatro veces menos consultas | 2 veces, si se logra |

Nada de «tras los cambios» está medido. La base supone 150 ventas diarias.

**El plan gratuito tiene fecha.** Los registros del negocio no se borran: la base llegaría a 500 MB en unos 4 a 6 años. Antes pesa el respaldo: la copia nocturna de la base crece con cada venta y sola llenaría el segundo cupo en unos dos años **[deducido de una medición local ×2]**. Habrá que pasarla a copia completa semanal y cambios diarios (sin diseñar). Llegado un límite, se decide entre pagar y mudar la base.

**Criterios de salida (todos)**

1. Ninguna foto pública sale de Supabase.
2. Lecturas sin sesión quitadas y chat reforzado.
3. Un ciclo completo en Pro con cada medida bajo el 50 % del cupo gratuito, ajustado al mes más fuerte. Incluye las consultas: unas 270 000 al mes, contra 1,05 millones hoy **[deducido]**.
4. Cajas probadas sin Supabase; para el Reloj, marcas guardadas o la hoja de papel aceptada por escrito.
5. Respaldo propio verde 14 noches, con restauración probada.
6. Vigía y alertas probados; segunda persona capaz de reactivar Pro.

**Calendario, por criterios.** Ciclo ya pagado (termina hacia el 29 de diciembre **[deducido]**): lecturas, trabajos en paralelo, versiones 1 y 2. Ciclos siguientes: versiones 3 a 5 y 7. Luego, un ciclo de prueba completo. Si falla, el plan gratuito no alcanza: se decide entre US$25 al mes y otro proveedor.

**Cómo bajar.** Dos noches antes de la renovación, tras cerrar y con respaldo manual. Si ya no aparece «Your grace period is over», se baja en el mismo lugar. Si aparece, se traslada el proyecto a una organización gratuita nueva y esa noche se baja la vieja, que si no sigue cobrando. Después: «Usage» los días 1, 3, 7 y 14; ante cualquier 402, reactivar Pro (otros US$25).

**Trampas.** El traslado no se deshace y reinicia el ingreso. Una organización nueva no tiene plazo garantizado para el cupo de consultas. El plan gratuito no trae respaldos y pausa el proyecto tras una semana sin actividad. En él un corte dura hasta el ciclo siguiente, salvo que se pague. Lo no usado de Pro vuelve como crédito, no a la tarjeta.

| Ciclos en Pro | Total, con el mes pagado | Nota |
|---|---|---|
| 2 | US$50 | No firmado: exige todo publicado antes del 28 dic |
| 3 | US$75 | Estimación baja |
| 4 | US$100 | Estimación alta; cada ciclo más, US$25 |

Más impuesto si aplica, y unos US$10 al mes por cada otro proyecto activo.

## 6. Riesgos del plan y lo que no está verificado

**Riesgos**

- El puente se alarga: siete versiones con publicación manual, en temporada alta. Los 3 a 4 ciclos no se contrastaron con ese ritmo.
- Pro con tope de gasto también corta al pasar sus cupos, 50 veces mayores. Si la tarjeta falla al renovar, Supabase pausa el proyecto.
- La versión 1 protege una caja solo después de cargar una vez la versión nueva.
- Sin segunda persona, una alerta puede quedar sin leer.

**Sin verificar**

- Qué agotó el cupo.
- Ningún aparato del café: iPad, iPhone, TV, impresora.
- Si Supabase cuenta los encabezados; el volumen de consultas registradas; el tamaño de la base.
- Si la base se puede copiar durante un corte; el tope del depósito en producción; el último cambio de base aplicado.
- Rediseño de cajas y cocina, lectura mínima de las TV, vigía y alertas: diseñados, no ejecutados.
- Validez laboral de marcas sin PIN; impuesto sobre Pro; si los contadores se reinician al cambiar de plan.

## 7. Decisiones del dueño

1. **Ventas en papel con su fecha real** (hoy, con el contador). Sí: no se digitan en Caja; se construye la versión 0; noviembre sigue abierto hasta que el contador asiente esos días. No: digitarlas en Caja hoy, lunes 30 (cuentan el día en que se digitan, sin vuelta atrás), o un asiento manual por día (solo libros).
2. **Registro y versión 1** (esta semana). Sí: se construye desde lo publicado hoy. No: Pro sigue como única protección.
3. **Puente Pro** (antes de la primera renovación). Por criterios: US$75–100 estimados, luego US$0. Bajar ya: repetiría el corte. Pro permanente: US$300 al año.
4. **Dónde ensayar** (antes de construir). Proyecto de pruebas temporal en una organización gratuita aparte, nunca en la del café: ensayos reales, otra cuenta que cuidar. Solo local: más riesgo el primer día.
5. **Registro del chat** (antes del primer cambio de base). Si no lo lee, se deja de grabar.
6. **Fotos** (antes de la versión 2). Aceptar que no se guarde el original de las nuevas y permitir el botón. Si no, siguen pesando 34 MB.
7. **Publicación automática de datos y fotos** (se decide con la versión 3; se construye en la 7). Repositorio aparte en GitHub: sin cuenta nueva ni secreto, pero en la misma cuenta. Cloudflare Pages: pedidos ilimitados y 500 publicaciones al mes; pide cuenta, llave y un registro en el dominio. Ninguna: no se cumple el criterio 1.
8. **Segunda persona y respaldo** (hoy). Quién recibe alertas; copia fuera de GitHub.
9. **Ritmo de consultas** (tras leer «Logs Ingest»). Conservar 4–5 s: quizá no quepa en el cupo anunciado. Reducir cuatro veces: cocina cada 15 s con el café quieto.
10. **Reloj, con el contador** (antes de la versión 6). Marca que cuenta de inmediato, solo tras aprobarla, o papel. Dos revisiones pedían las marcas guardadas antes de volver al plan gratuito: si elige papel, acéptelo por escrito (criterio 4).
11. **Precios de las TV** (antes de la versión 7). Mantener la regla con la lectura mínima (recomendado) o relajarla por escrito.
12. **Caja sin ingreso** (tras observar la versión 1). «Empezar sin el sistema» y ventas por archivo abren puertas que hoy no existen; el segundo, con el contador.
