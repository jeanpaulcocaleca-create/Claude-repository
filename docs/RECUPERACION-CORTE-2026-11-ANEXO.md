# Anexo de la guía de recuperación: detalles que se quitaron por espacio

No hace falta para seguir la guía (`docs/RECUPERACION-CORTE-2026-11.md`). Son datos de los mismos ensayos que la revisión sacó para dejarla en menos de 3 200 palabras. El estado de cada uno va entre paréntesis: visto en pantalla, deducido, leído en el código o según documentación.

## Cajas

- Si la tableta todavía muestra «La sesión terminó porque no se pudo renovar. Vuelva a ingresar. (error · 402)», se ingresa ahí mismo, sin salir de la página (visto).
- El aviso «N sin guardar todavía» puede salir un instante en inglés (visto). Ingresar en una caja con el correo del dueño también sube sus ventas (visto).
- Los saltos en los números de recibo no son ventas perdidas: cada reenvío gasta un número (visto).
- Un encargado sin permiso de ventas no puede listar días anteriores: «Este encargado no puede ver las ventas de días anteriores. Escriba el número de recibo para encontrar una venta, o pida a un encargado con permiso de ventas.» (visto). En esa ventana la lista puede seguir mostrando las filas de hoy bajo una fecha vieja: guíese por el número de recibo (visto).
- Si una tableta muestra «¿Pagado dos veces?», su cobro no quedó registrado en ningún lado: fotografíe el aviso y avise al dueño (visto en el primer ensayo; poco probable en este corte).
- Si la noche del día del corte se contó la gaveta: ese conteo menos el efectivo en papel de ese día debe dar lo que el sistema espera (ensayado).
- Tras cerrar la caja vieja se ve «Caja cerrada» y enseguida «La caja no se ha abierto hoy.» (visto). Los días entre el corte y hoy no se pueden abrir (visto).
- Al cancelar una cuenta: «¿Cancelar este pedido? No se pagó, así que no se cobra nada.», sin PIN, y «Pedido cancelado» (visto). Al cobrarla: «Cuenta pagada · ₡… · (forma de pago) · (mesa)» (visto).
- La salida de dinero se ensayó con «Sale: depósito en el banco» (visto). Registrada hoy por un depósito de días atrás, queda con fecha de hoy (deducido).
- Con el asiento automático apagado, nada se asienta hasta «Asentar» (visto). En producción está **encendido**, según lo leído el 26 de octubre (D-058/D-059): allí cada cierre de caja asienta su día en ese momento (guía, «El asiento automático está encendido»; *nota del jueves 10 de diciembre*).
- La cuenta de la diferencia de caja es la 6211, Faltantes y sobrantes de caja; el fondo y la diferencia de tarjeta no se asientan (visto en los libros de la base de prueba).

## Reloj de marcas

- En una tarjeta vieja, la cifra de horas «hoy» cuenta solo desde medianoche (visto).
- Las casillas de fecha son las de la tableta; en el ensayo mostraban mes/día/año y AM/PM. Un día o un AM/PM equivocado se acepta sin aviso (visto).
- La ventana de «+ Agregar turno» trae hoy, o el lunes de la semana en pantalla, de 08:00 a 16:00. Una entrada futura se guarda y no aparece en la lista (visto).
- A los 15 minutos la página se recarga sola y se pierde el turno a medio escribir (visto).
- Cinco PIN incorrectos bloquean 10 minutos el PIN y la marca de esa persona. El desbloqueo dice «¿Bloqueado tras 5 PIN incorrectos? Quitar el bloqueo del PIN (con el PIN de otro encargado)» (visto).
- «Bitácora de aprobaciones» dice quién y por qué, no las horas, y solo las líneas más recientes (visto; el límite de 40, leído en el código).
- Si el café usa periodos de pago: solo el dueño aprueba, con su propio ingreso y desde el día siguiente al fin del periodo. La columna «Para revisar» de «Horas del periodo» marca «sin salida», «de más de 12 h», «que se cruzan» y «cambiados a mano» (visto). Con el periodo aprobado, todo cambio responde «Ese periodo de pago está aprobado: sus horas ya no pueden cambiar. Pida al dueño que lo reabra.» hasta que el dueño toque «Reabrir» (visto).
- Desde el lunes 7 de diciembre todavía se puede agregar un turno de esos días, a ciegas y con riesgo de duplicar; ya no se puede ver ni corregir (visto).
- Proveedores, si se usa: quien tenga un turno abierto desde el día del corte no puede recibir; el aviso le pide avisar a un encargado (visto).
- En Caja, si «¿Quién cobra?» exige turno, quien no lo tiene debe tocar «Marcar entrada y empezar»; con un turno viejo abierto, «Terminar mi turno» no lo cierra (visto).

## Ventas en papel

- Quien digita debería tener su entrada marcada: si no, cada nota queda con una marca interna, sin efecto en el dinero (visto).
- En «Nombre o mesa (opcional)» va el número de la nota; en «¿Qué número de mesa?», «Sin número» (visto). Ese nombre se ve en Caja, no en Ventas.
- El asiento manual del contador (Contabilidad › «Contabilidad» › Diario › «Nuevo asiento») acepta cualquier fecha de un mes abierto, también futura (visto).
- Ventas › «Este mes» debe leerse a más tardar el 30: el 1 de diciembre ya muestra diciembre (deducido).
- Comprobación del contador sin el informe nuevo: en el informe de IVA del período, el IVA de las ventas debe igualar el IVA por pagar asentado (pantalla no abierta en los ensayos).
- El costo de una venta que subió tarde lleva la fecha del día en que llegó (visto).
- Un modo de ventas en papel con fecha real no existe ni está autorizado. Estimación sin comprobar: 2 a 3 días de trabajo más la publicación del dueño; aun así no serviría para el día del corte si esa caja ya está cerrada (visto en el ensayo de ese modo). *Al 9 de diciembre: ya existe. La versión 0 (migración 0041, D-072) se construyó y probó en copia local; falta aplicarla y publicarla (`docs/ACTIVACION-VENTAS-PAPEL.md`). Acepta notas de un día cuya caja ya está cerrada; niega un día con la caja abierta.*

## Respaldo (sin segunda revisión)

- En verde, «Respaldo: lo que se verificó» dice «restauración verificada: N tablas, N filas; contenido idéntico en N tablas», «N archivos verificados» y «listo: canopy-respaldo-….tar.age (…, restauración: passed)». «1 con movimiento durante la copia» es normal (ensayo local).
- Un verde prueba que la base se copió y que la copia se restauró idéntica en una base de prueba. No prueba que la llave del dueño lo abre ni que todas las ventas llegaron. No cubre las cuentas de acceso ni los ajustes de Supabase, las 10 fotos del menú alojadas fuera de Supabase, los comprobantes de gastos, ni una copia fuera de GitHub.
- En la primera corrida roja, «ERROR en el paso: conectar con la base: … No se copió nada» dice que la base rechazó la conexión; «restauración verificada: …» seguido de «ERROR en el paso: verificar los archivos de menu-photos», que la base se leyó, fallaron las fotos y no quedó archivo (ensayo local).
- La tarjeta «Respaldos al día» de Inicio sigue verde 26 horas tras un respaldo: debe decir pocas horas (visto con el código de la página publicada).
- Supabase, según su documentación (https://supabase.com/docs/guides/platform/backups): las copias diarias del plan Pro, 7 días, solo sirven para restaurar, no se descargan y no incluyen las fotos. La recuperación a un punto en el tiempo es un complemento pagado aparte; no hace falta activarla. No cambie los secretos de canopy-respaldos.
- Cada respaldo descarga todas las fotos, unos 33 MB: en el plan gratuito eso cuenta en la cuota mensual (deducido). *Al 9 de diciembre: el respaldo en dos partes (D-074, construido, sin instalar) copia la base aparte y baja solo las fotos nuevas o cambiadas (E-55).*
- production-snapshot.sql y release-check.sql, de supabase/tools, también solo leen; sus celdas no traen montos, nombres ni PIN.

## Informe recuperacion-interrupcion.sql

- Confirme que «ultimo_cambio_aceptado» cae el día en que empezó el problema. Si no, el corte se fija a mano en las dos líneas ▶ (las dos, en hora de Costa Rica).
- Junta las cajas por nombre: dos cajas con el mismo nombre salen juntas.
- En «falta», un número positivo es un débito y uno negativo un crédito (para el contador).
- Lee toda la historia: con 30 000 pedidos tardó menos de medio segundo en el ensayo.
- Miraba 14 días hacia atrás: desde el 9 de diciembre sus partes por día ya no mostraban el 24 de noviembre (`a_corte` sí encontraba el corte). El informe del repositorio mira ahora 45 días, sin cambiar nada: ve el 24 de noviembre hasta el viernes 8 de enero de 2027 (guía, 6.2).

## Otros módulos

- Inventario: pantalla no abierta en los ensayos.
- Pantallas y menú QR: a las 15:33, medidos desde fuera y sin ingresar, cargaban sin errores.
