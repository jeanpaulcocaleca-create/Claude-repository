# Marcas guardadas en la tableta · versión 6 (D-079 y D-080, migración 0046) · sale APAGADA

Para el dueño y el contador. Miércoles 9 de diciembre de 2026.

**Estado: construida y probada en copias locales. Nada aplicado, nada publicado, nada encendido.** Aplicar la migración,
publicar las páginas y encender el interruptor son permisos suyos (docs/PUBLICAR.md, docs/MIGRACIONES.md). Encenderlo
necesita además la respuesta del contador a la pregunta A-17 (sección 3). Los pasos suyos están en E-71. Lo que dice esta guía se comprobó con pruebas
automáticas en un navegador de computadora (Chromium) contra una copia local de la base; **no se probó en el iPad del
reloj, en Safari, con el Supabase real ni durante un corte real**.

## 1. Qué es, en una página

Durante el corte de noviembre el reloj no guardó ninguna marca: el personal anotó sus horas en la hoja de papel. La
versión 1 dejó eso claro en la pantalla («Anote en la hoja de papel»). La versión 6 agrega una posibilidad, **apagada**:
que la tableta guarde la marca y la envíe cuando el sistema vuelva.

| | Apagado (como sale) | Encendido |
|---|---|---|
| El sistema no responde y alguien toca su nombre | «Anote su hora en la hoja de papel» (versión 1, idéntica) | La tableta pregunta «Entrada» o «Salida» y **guarda la marca** («Entrada guardada a las 07:02 · pendiente») |
| Qué guarda la tableta | Nada. Ni la marca, ni el interruptor, ni una copia | La persona, entrada o salida, la hora de la tableta y un número propio de la marca. **Nunca un PIN** |
| Dónde la guarda | — | Dos copias en el navegador de la tableta (como las ventas de la Caja). Si una se pierde, la otra la devuelve |
| Cuando el sistema vuelve | Nada que enviar | La tableta envía sola sus marcas, de la más vieja a la más nueva. El sistema anota la hora de la tableta, la hora en que llegó y la diferencia entre los dos relojes |
| ¿Cuenta en las horas? | — | **No.** Una marca guardada no está en las horas, ni en la aprobación del período, ni en la planilla, hasta que (1) la persona la confirma con su PIN y (2) un encargado la aprueba con el modo «horas». Con el modo «nota», aprobada queda como nota y no suma (sección 3) |
| Si llega dos veces | — | Es una sola: la segunda vez el sistema contesta «ya estaba» |
| Aprobar el período | Igual que hoy | Igual que hoy: las marcas pendientes se **listan** en Contabilidad › Planilla y nunca se cuentan. Una marca pendiente no bloquea la aprobación por sí sola; **un turno abierto sí, como siempre**: si la salida de ese turno es una marca guardada que espera, Planilla lo nombra («turnos abiertos cuya salida es una marca guardada») y el encargado la revisa (con «horas», aprobarla cierra el turno) o cierra el turno a mano en «Horas» |

### El camino de una marca guardada (encendido)

1. **En la tableta, sin sistema.** La persona toca su nombre y elige «Entrada» o «Salida». No escribe PIN: sin el
   sistema un PIN no se puede comprobar. Su tarjeta dice «Entrada guardada a las 07:02 · pendiente».
2. **El sistema vuelve.** La tableta envía la marca sola. Queda en una lista aparte, con sus marcas de alerta si las
   tiene (sección 2).
3. **La persona confirma, con el sistema.** Debajo de los nombres aparece «Marcas guardadas por confirmar». Cada persona
   toca «Confirmar con mi PIN», **marca una por una** las suyas (ninguna viene marcada) y escribe **su propio PIN**:
   «OK» = son mías; «No es mía» = no lo son.
   **Al marcar con PIN** el reloj hace lo de siempre (abre o cierra el turno), salvo en tres casos, según la última marca
   guardada de la persona después de su último turno del sistema:
   - es una **marca de la tableta de menos de 16 horas que la persona no ha confirmado** (entrada o salida): el reloj
     **pregunta primero** («Esta tableta guardó una entrada a su nombre a las 07:02. ¿Es suya? Escriba su PIN otra
     vez.») y no registra nada hasta la respuesta. «OK» = es mía (y sigue como los casos siguientes); «No es mía» = no lo
     es, y la marca es la de siempre (después de una entrada falsa, una entrada normal); «Cancelar» = no se registra
     nada («Marta: no se registró nada. Marque otra vez cuando quiera.»);
   - es una **entrada de menos de 16 horas, suya**: la marca con PIN es **su salida** y queda guardada con ella (con la
     hora del sistema y ya confirmada), para que se revisen juntas: «Marta: salida guardada · pendiente de revisión».
     Solo una marca con PIN queda guardada así; la siguiente vuelve a ser normal;
   - su **turno del sistema sigue abierto, pero después tiene una salida guardada**: la marca con PIN es **su entrada,
     guardada** (con la hora del sistema y ya confirmada): «Marta: entrada guardada · pendiente de revisión · el turno
     anterior espera la revisión de su salida guardada». No cierra el turno viejo con horas equivocadas ni abre un
     segundo turno: la persona sigue con **un solo** turno abierto. Su marca con PIN siguiente es la salida de esa
     entrada, guardada con ella; la pareja se aprueba después de cerrar el turno viejo (revisión de la integración del
     9 de diciembre: antes abría un turno nuevo y el viejo quedaba abierto, y caminos de siempre, como «Terminar mi turno»
     en la Caja, lo podían cerrar con horas que se cruzaban).
   Una entrada guardada de hace más de 16 horas ya no hace que la marca con PIN sea su salida (otro día), y el reloj ya
   no pregunta por ella. Las marcas con PIN nunca tienen tope.
4. **Un encargado revisa.** En «Horas y equipo» › «Bitácora de aprobaciones» › «Marcas guardadas en la tableta»: cada
   marca con lo que dijo la persona, sus alertas y lo que haría aprobarla («Al aprobarla se agrega el turno 07:02 →
   15:01 · 7.98 h»). Aprueba o rechaza de a una o varias a la vez («Seleccionar todas»); rechazar pide un motivo. Al
   aprobar varias, solo van las que la lista muestra como aprobables (de las demás dice cuántas quedaron fuera). La
   página manda lo que la lista mostraba de cada una (el turno, sus horas, las marcas que empareja) y el sistema la
   aprueba solo si sigue siendo eso: si algo cambió entre tanto (otro aparato rechazó una marca de la pareja, u otra
   marca de la misma aprobación la cambió), no la aprueba y dice «cambió desde que se mostró la lista (otro aparato, u
   otra marca de esta aprobación): revísela de nuevo». Nunca aprueba lo que la lista no mostraba. Rechazar la salida
   guardada de un turno que sigue abierto lo dice: «turnos que siguen abiertos: 1 (ponga su salida a mano en Horas)». Firma con su PIN en
   el recuadro de siempre; el dueño puede hacerlo con el código del teléfono. **Nadie revisa sus propias marcas.**
5. **Qué hace aprobar.** Solo se aprueba una marca confirmada por la persona, sin alertas, en pareja entrada–salida (o
   la salida que le falta a un turno abierto), de 16 horas o menos, que no se cruza con otro turno y sin un turno
   anterior de la persona todavía abierto (primero se aprueba su salida guardada o se cierra a mano): **nunca las mismas
   horas dos veces**. Cada marca se empareja solo con la marca guardada **inmediatamente** anterior o siguiente de la
   persona: una marca con alerta en medio corta la pareja, nunca se salta. Aprobar una entrada aprueba también su
   salida. Un turno de más de 12 horas se puede aprobar, con el aviso «más de 12 horas: verifíquelo con la persona». Con
   el modo «horas», aprobar crea un turno nuevo (o pone la salida que faltaba), igual que una marca normal; ninguna hora
   ya registrada cambia. Con el modo «nota», queda solo la decisión, sin horas, salvo lo que se marcó con PIN en el
   reloj (cuenta como cualquier marca con PIN). **Con el interruptor apagado no se aprueba nada** (sección 6). En
   «Horas» el turno muestra «de marcas guardadas»; las que esperan se ven aparte, bajo la persona («Marcas guardadas
   por revisar (no cuentan)»), y no suman.

## 2. Qué prueba una marca guardada y qué no prueba

**Lo importante:** al guardar la marca **nadie escribe un PIN**. Mientras el sistema no responde, **cualquiera que esté
frente a la tableta puede marcar por otra persona**, y para que el sistema «no responda» basta con apagar el wifi de la
tableta, cualquier día. **El control es la revisión:** la confirmación de la persona con su PIN y la aprobación de un
encargado que conoce el turno.

| Prueba | No prueba |
|---|---|
| Que en esa tableta (su nombre de estación y su ingreso) alguien tocó ese nombre | Que fue esa persona quien lo tocó |
| La hora del reloj de la tableta al tocar, la hora en que llegó al sistema y la diferencia entre los dos relojes | Que la hora de la tableta era la verdadera: si alguien atrasa el reloj de la tableta, marca y lo vuelve a poner en hora antes de que la marca suba, la diferencia sale en cero |
| Que después la persona dijo «es mía» con su propio PIN (o «no es mía») | Que la persona estaba trabajando a esa hora (solo dice que está de acuerdo) |
| Quién la aprobó o la rechazó, cuándo, con qué motivo, y qué turno creó | — |

Las alertas que el sistema pone solo (una marca con alerta **no se puede aprobar**, tampoco su pareja; se rechaza o el
encargado pasa el turno a mano en «Horas», como hoy):

| Alerta | Cuándo |
|---|---|
| «sobre el tope del día» | Más de 4 marcas guardadas **por la tableta sin PIN** de una persona en un día. Desde la 13.ª el sistema no guarda nada más de la tableta para esa persona ese día (papel). Las marcas con PIN no cuentan para el tope |
| «el reloj de la tableta no estaba en hora» | La tableta y el sistema difieren en más de 5 minutos al subir |
| «hora en el futuro» / «de hace más de 14 días» | Una hora imposible |
| «copia de una marca que ya está en el sistema» | Una marca de la tableta a menos de 10 minutos de la misma marca ya registrada en las horas con PIN |
| «persona no activa» | La persona no estaba activa en el equipo cuando llegó la marca (aunque después la reactiven) |
| «se cruza con un turno del sistema» | Las horas se cruzan con un turno ya registrado: no se aprueba, para no contarlas dos veces |
| «no tiene entrada o salida con que emparejarla» | Su vecina inmediata no es la marca contraria (por ejemplo, dos entradas seguidas, o una marca con alerta en medio) |
| «más de 16 horas» | La pareja dura más de 16 horas. De 12 a 16 horas se puede aprobar, con el aviso «más de 12 horas» |
| «un turno anterior de esta persona sigue abierto: apruebe primero su salida guardada, o ciérrelo a mano en Horas» | La persona tiene un turno del sistema abierto que empezó antes: la marca espera a que ese turno se cierre, para que nunca haya dos turnos abiertos ni las mismas horas dos veces |

## 3. La decisión del contador (A-17)

El interruptor tiene tres posiciones. **El contador elige; el dueño la registra y la pone.**

| Posición | Qué significa | Para quién |
|---|---|---|
| **Apagado: la hoja de papel (como antes)** | La tableta no guarda nada; todo corte va a la hoja de papel (versión 1) | Si el contador no acepta marcas sin PIN como prueba de la jornada |
| **Encendido: una marca aprobada es una nota (sin horas)** | Las marcas se guardan, se confirman y se revisan, pero **aprobar no suma horas**: queda como nota para la planilla; las horas las pasa un encargado a mano en «Horas», como con la hoja de papel | Si el contador quiere el registro como respaldo, pero que las horas sigan entrando a mano |
| **Encendido: una marca aprobada suma sus horas** | Aprobar una pareja confirmada crea el turno | Si el contador acepta que una marca confirmada por la persona y aprobada por un encargado cuenta |

Las preguntas para el contador (A-17), con lo que hace hoy esta versión:

1. **¿Una marca guardada cuenta una vez aprobada («horas»), o solo como nota («nota»), o ninguna («apagado»)?**
2. ¿Debe cada persona confirmar sus marcas con su PIN? *Hoy: sí, sin confirmación no se puede aprobar.*
3. ¿Quién revisa las marcas de un encargado? *Hoy: otro encargado con su PIN, o el dueño con el código; nunca él mismo.*
4. ¿Está bien el tope de 4 marcas guardadas por persona y día?
5. ¿Hay que avisar al personal por escrito que, durante un corte, la tableta guarda la marca sin PIN y que la revisión es
   el control?
6. Con «nota», ¿aprobar una salida guardada debe cerrar el turno abierto de la persona? *Hoy: no; un encargado lo cierra
   a mano en «Horas». Las marcas hechas con PIN en el reloj cuentan también con «nota».*

La validez laboral de estas marcas **no está establecida**: no se encontró una regla sobre el formato del registro y el
Código de Trabajo pone en el patrono la prueba de la jornada. Por eso sale apagado.

## 4. Cómo encenderlo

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

Esta guía es el paso 8: la 0046 después de la 0045, la publicación, y encenderlo solo con la respuesta del
contador (A-17).

Antes, una sola vez:

1. La migración `0046_marcas_guardadas.sql` aplicada (después de la 0045; docs/MIGRACIONES.md) y las páginas de la
   versión 6 publicadas. Con las páginas nuevas y el interruptor apagado no cambia nada para el personal. Aplicar la
   0046 deja el interruptor **apagado**, también si estaba puesto de antes (por ejemplo, después de una vuelta atrás);
   queda la línea «clock_offline: … → off (al aplicar la 0046)» en la bitácora.
2. La respuesta del contador por escrito: quién, la fecha y dónde está (un correo, un acta).

Encender (solo el dueño, con el código del teléfono):

1. **Inicio › Ajustes del sistema**, recuadro «Registrar la confirmación»: elegir `clock_offline_rules`, escribir quién
   lo confirmó, el documento o la referencia y **la fecha** (el recuadro de la fecha aparece solo para esta regla; sin
   fecha no se registra). Tocar «Registrar la confirmación» y aceptar. Dice «Confirmación registrada.» y el candado de «Marcas guardadas en la tableta» desaparece.
   Sin esta confirmación el sistema no deja encenderlo («Con candado: primero registre la confirmación de esta regla.»).
   El sistema exige también la fecha: una confirmación registrada sin ella (por ejemplo, desde el SQL Editor) deja el
   interruptor funcionando como **apagado**, aunque diga otra cosa.
2. En «Marcas guardadas en la tableta (necesita la decisión del contador, A-17)», elegir la posición que decidió el
   contador. Dice «Guardado.» y queda en la bitácora.
3. **En la tableta del reloj: recargar la página.** Apagada, la tableta pregunta por el interruptor a lo sumo una vez
   cada 15 minutos (al marcar alguien o al recargar); encendida, en cada lectura del reloj.
4. Explicar al personal la sección 5.

## 5. Qué ve el personal (encendido)

| Dónde | Mensaje | Qué hacer |
|---|---|---|
| Reloj, sin sistema | «Toque su nombre: esta tableta guarda su marca y la envía cuando el sistema responda. No suma horas hasta que usted la confirme con su PIN y un encargado la revise. Sin esta tableta, la hoja de papel.» | Tocar su propio nombre, elegir Entrada o Salida. Nunca por otra persona |
| Reloj, tarjeta de la persona | «Entrada guardada a las 07:02 · pendiente» | Nada: sube sola |
| Reloj, al marcar con PIN y sin respuesta | «El sistema no responde. Esta tableta guarda su marca…» con «Entrada», «Salida» y «Cancelar: la hoja de papel» | Elegir; o cancelar y anotar en la hoja |
| Reloj, la respuesta se perdió | «El sistema no contestó: no se sabe si su marca se guardó. Esta tableta puede guardarla también; si llegan las dos, el encargado aprueba solo una.» | Guardarla. La copia lleva el número de la marca con PIN: si el sistema la había guardado como marca guardada, la copia es la misma («ya estaba») y no aparece dos veces. Si el sistema la había registrado como marca normal, el encargado ve la copia como «copia de una marca que ya está en el sistema» (o «no tiene entrada o salida con que emparejarla») y la rechaza. Volver a marcar con PIN en los 2 minutos siguientes es la misma marca («ya estaba») **solo si el sistema la había guardado** como marca guardada; si había sido una marca normal del reloj, volver a marcar es otra marca y abre o cierra el turno: mire la tarjeta antes de marcar otra vez |
| Reloj, con sistema | «Marcas guardadas por confirmar» › «Confirmar con mi PIN» | Cada persona las suyas, con su PIN: marcar cada una (ninguna viene marcada), «OK» o «No es mía» |
| Reloj, al marcar con PIN después de una entrada guardada sin confirmar | «Esta tableta guardó una entrada a su nombre a las 07:02. ¿Es suya? Escriba su PIN otra vez. OK: es mía. «No es mía»: no lo es.» | Escribir el PIN otra vez: «OK» si es suya, «No es mía» si no. «Cancelar»: no se registra nada |
| Reloj, entrada con un turno abierto | «Marta: entrada guardada · pendiente de revisión · el turno anterior espera la revisión de su salida guardada» | Nada: el encargado revisa primero la salida guardada del turno anterior (o cierra ese turno a mano en «Horas») y después la entrada |
| Reloj, tope | «Esta tableta no puede guardar más marcas de esta persona hoy. Anote esta en la hoja de papel.» | La hoja de papel |
| Reloj, tarjeta «Guardadas en esta tableta, no están en el sistema» | Marcas que el sistema no tomó (el interruptor se apagó, o el sistema las rechazó) | Anotarlas en la hoja de papel; un encargado las quita de la tableta |

**La hoja de papel sigue siendo el respaldo**: si la tableta se apaga, se rompe o se borran los datos del navegador, lo
que tenía guardado se pierde.

## 6. Cómo apagarlo

**Inicio › Ajustes del sistema › «Marcas guardadas en la tableta» › «Apagado: la hoja de papel (como antes)».** Solo el
dueño, con el código del teléfono (como todo ajuste de Inicio). Siempre se puede, sin la confirmación del contador. Queda
en la bitácora.

**Antes de apagarlo, resuelva los turnos abiertos cuya salida es una marca guardada** (Contabilidad › Planilla los
nombra): apagado ya no se aprueban, y la siguiente marca con PIN de esa persona es el reloj de siempre, que cierra ese
turno con todas las horas desde su entrada (como hoy cuando se pierde una salida). Lo mismo hace «Terminar mi turno» en la
Caja con la salida, encendido o apagado. La versión 6 nunca vuelve a sumar esas horas (las marcas guardadas de ese rato
ya no tienen pareja); el encargado corrige ese turno a mano en «Horas».

- La tableta lo sabe la próxima vez que el sistema le contesta. Si está sin sistema, sigue con lo último que supo: una
  tableta que estaba encendida sigue guardando marcas hasta que el sistema le conteste. Esas marcas el sistema ya no las
  toma («el interruptor está apagado»): la tableta las muestra en «Guardadas en esta tableta, no están en el sistema»
  para pasarlas a la hoja de papel.
- Las marcas que ya están en el sistema y esperan revisión se quedan en la lista del encargado. Con el interruptor
  apagado **no se pueden aprobar** (el sistema contesta «el interruptor está apagado» y la lista no ofrece «Aprobar»):
  se rechazan con un motivo y las horas se pasan a mano en «Horas», como con la hoja de papel; o se dejan esperando
  hasta que el interruptor se vuelva a encender. Rechazarlas se puede siempre.
- Las personas todavía pueden decir «es mía» o «no es mía» de sus marcas: el sistema lo acepta también apagado (la
  tableta lo ofrece solo encendido). Esa palabra no suma horas por sí sola.
- Al marcar con PIN, apagado es exactamente el reloj de siempre: no pregunta nada ni guarda nada.
- Nada se borra: las marcas y sus revisiones quedan guardadas para siempre (no se pueden cambiar ni borrar).

## 7. Riesgos

1. **Validez laboral no establecida** (A-17). Sale apagado hasta que el contador responda.
2. **Cualquiera marca por otro mientras no hay sistema**, y apagar el wifi basta. El control es la confirmación de la
   persona y la revisión del encargado; una marca que la persona dice «No es mía» no se puede aprobar.
3. **El reloj de la tableta se puede cambiar.** Una diferencia de más de 5 minutos al subir queda marcada; un reloj
   atrasado y vuelto a poner en hora antes de subir, no. El encargado compara con lo que sabe del turno.
4. **Horas que faltan en un período ya aprobado.** Las marcas pendientes por sí solas nunca bloquean la aprobación del
   período (un turno abierto sí, punto 5) y nunca se cuentan solas. Si el período se aprueba con marcas pendientes, ya
   no se pueden aprobar en ese período («su periodo de pago está aprobado»): el dueño revisa la lista de Contabilidad ›
   Planilla **antes** de aprobar, o reabre el período con su motivo, como hoy.
5. **Un turno abierto en el período sigue impidiendo su aprobación** (regla de siempre, no cambia), también cuando su
   salida es una marca guardada que espera revisión: Contabilidad › Planilla lo nombra. Con «horas», aprobar esa salida
   cierra el turno; con «nota» o apagado, el encargado cierra el turno a mano en «Horas» (y la marca queda como nota o se
   rechaza). Una entrada guardada aprobada sin su salida no existe: solo se aprueban parejas o la salida de un turno
   abierto.
6. **Una tableta que no supo del cambio.** Encendido durante un corte, la tableta que no lo leyó sigue mandando a la hoja
   de papel; apagado durante un corte, la tableta sigue guardando hasta que el sistema le contesta (sección 6).
7. **Los datos del navegador.** Borrar los datos del sitio en la tableta borra las dos copias. Las marcas guardadas viven
   solo en esa tableta hasta que suben.
8. **El dueño con el código.** El dueño puede aprobar cualquier marca con el código del teléfono, también las de una
   persona con puesto de dueño; el sistema no distingue si es la suya.
9. **Una entrada en línea durante una cadena.** Si alguien con marcas guardadas pendientes abre un turno por otro
   camino (por ejemplo, al entrar como cajero en la Caja), ese turno puede cruzarse con la marca guardada: queda marcada
   «se cruza con un turno del sistema» y el encargado la resuelve a mano.
10. **Una marca falsa sin confirmar y el PIN.** Una entrada guardada por otra persona hace que el reloj pregunte «¿Es
    suya?» la próxima vez que la persona marca con PIN (dentro de 16 horas). Si la persona contesta «OK» sin leer, su
    marca queda guardada como salida de esa entrada y espera revisión (no cuenta sola); el encargado ve las dos y puede
    rechazarlas. Una marca guardada con alerta también hace que la siguiente marca con PIN quede guardada como su
    salida (a lo sumo una), para que el reloj no registre lo contrario de lo que la persona quiso.
11. **Volver a marcar después de una respuesta perdida.** La tableta reusa el número de la marca con PIN durante 2
    minutos. El sistema contesta «ya estaba» solo si esa marca había quedado guardada (una marca guardada, o su copia
    en la tableta). Si había sido una marca normal del reloj (también cuando la persona canceló la ventana de guardar),
    volver a marcar es otra marca: abre o cierra el turno, como hoy en la versión 1 (mirar la tarjeta antes de marcar
    otra vez). Después de 2 minutos, siempre es otra marca.
12. **Un turno abierto y los caminos de siempre.** «Terminar mi turno» en la Caja (con «Marcar también la salida»), o el reloj con el interruptor apagado,
    cierran el turno abierto de la persona como siempre, con todas las horas desde su entrada. La versión 6 no los
    cambia y nunca suma esas horas otra vez; el encargado corrige ese turno a mano en «Horas». Por eso, encendido, la
    marca con PIN de alguien con un turno abierto que espera su salida guardada queda guardada (nunca un segundo turno),
    y antes de apagar conviene resolver esos turnos (sección 6).
13. **Probado solo en copias locales**, con Chromium. No en el iPad del reloj, en Safari, con el Supabase real ni en un
    corte real.

## 8. Vuelta atrás

**La vuelta atrás normal es apagar el interruptor** (sección 6). No hay que tocar la base.

La 0045 (versión 5) va antes que la 0046: revertir la 0045 exige antes esta reversión, y la versión 6 no puede volver
hasta que la 0045 se aplique otra vez. Para un problema de cajas o cocina, use el apagado de la versión 5 en Inicio
(`docs/ACTIVACION-CONSULTAS.md` §7), que no toca la versión 6.

Si además hay que quitar la versión de la base (solo el dueño, en el SQL Editor, después de un «Respaldo inmediato»):

1. Pegar `supabase/tools/reversion-0046.sql` completo y «Run». Si hay una migración posterior a la 0046 aplicada (la
   0047 de la versión 7: antes la 0047 (`reversion-0047.sql`, con su contrato revertido antes si está aplicado: `docs/ACTIVACION-SITIO-PUBLICO.md`, «Vuelta atrás»)), se
   detiene sin cambiar nada («Hay una migración posterior a la 0046 aplicada (…): revierta esa primero. No se cambió
   nada.»); si la 0046 no está aplicada, también («La migración 0046 no está aplicada: no hay nada que revertir.»).
2. Qué hace: apaga el interruptor (con su línea en la bitácora: «clock_offline: … → off (reversión de la 0046)») y
   quita las 16 funciones de la versión. **Quedan** las dos tablas con todo lo registrado (las marcas y sus revisiones,
   que siguen sin poder cambiarse ni borrarse), el ajuste y la confirmación del contador. Los turnos creados al aprobar
   siguen siendo turnos normales: si alguno estaba mal, se corrige en «Horas» con el PIN de un encargado, como cualquier
   turno.
3. Después, `supabase/tools/release-check.sql` muestra la 46 y la 47 en `migrations_missing` y sus funciones en
   `functions_missing`: es lo esperado.
4. Las páginas de la versión 6 con la base sin la 0046 se comportan como la versión 1 (la hoja de papel): lo comprueban
   las pruebas.
5. La 0046 se puede volver a aplicar después de la reversión; las pruebas lo hacen dos veces y comprueban que queda
   idéntica. Entre la reversión y la nueva aplicación el ajuste todavía se puede cambiar en Inicio, pero no hace nada
   (sin las funciones, las páginas son la versión 1); al volver a aplicar la 0046 el interruptor queda **apagado**.

## 9. Qué se probó

En copias locales de la base, con datos de prueba (nunca producción):

- `tests/sql/600_marcas_guardadas.test.sql` (262 comprobaciones): cada garantía y cada familia de defectos del
  prototipo: aprobada sin revisión; aprobada dos veces; cruce con una marca en línea; apagado no bloquea nada; apagado no
  guarda nada; la misma marca dos veces; el tope; el reloj desfasado; además los permisos, las alertas y la planilla. Y
  las de la revisión: una marca con alerta nunca se salta al emparejar y aprobar en bloque aprueba solo lo que la lista
  mostraba (D9); una marca guardada no desvía las marcas con PIN que no debe (una salida vieja, un turno abierto, una
  marca falsa: se pregunta), y en «nota» las horas con PIN cuentan (D10); el tope nunca con PIN; un turno abierto con
  su salida guardada, encendido y apagado; «persona no activa» bloquea; más de 12 horas avisa; apagado no aprueba; sin
  fecha la confirmación no enciende. Y las de la revisión de la integración (9 de diciembre, sección 25): la marca con
  PIN con un turno abierto que espera su salida guardada queda guardada (un solo turno abierto; «Terminar mi turno» en la
  Caja cierra ese único turno, sin cruces); rechazar esa salida lo dice; apagado, el reloj cierra el único turno; una
  aprobación con una lista que cambió (otro aparato rechazó una marca de la pareja) no aprueba nada («cambió»), y sin lo
  que la lista mostraba tampoco.
- `tests/sql/concurrency-marcas.sh` (18): la misma marca subida por dos pestañas a la vez (una sola); dos
  confirmaciones a la vez; un encargado y el dueño aprobando la misma pareja a la vez (un solo turno, sin bloqueo
  mutuo); la migración aplicada dos veces o fuera de orden se detiene sin cambiar nada.
- `tests/sql/605_reversion_0046.test.sql` (30): la reversión, volver a aplicar y revertir otra vez; el ajuste puesto
  después de la reversión queda apagado al volver a aplicar.
- `tests/e2e/specs/470_marcas_guardadas.spec.js` (12 escenarios en el navegador): el interruptor en Inicio (la fecha
  solo para esta regla); apagado (idéntico a la versión 1, nada guardado en la tableta); encendido con el sistema
  rechazando y volviendo; una subida repetida («ya estaba»); la confirmación con PIN (nada marcado de antemano); una
  marca con PIN cuya respuesta se perdió (la copia y la segunda marca son la misma); el reloj que pregunta «¿Es
  suya?» (cancelar, «No es mía», «OK»); la lista del encargado apagada (solo rechazar) y un turno de más de 12 horas con
  aviso; la revisión del encargado, una selección no aprobable que no se envía y el rechazo en bloque; la base
  revertida; la planilla sin las marcas sin revisar y con el turno abierto nombrado; y (revisión de la integración) la
  marca con PIN con un turno abierto que espera su salida guardada (guardada, un solo turno), una aprobación después de
  un rechazo en otro aparato (nada aprobado, la lista dice lo nuevo) y el rechazo de la salida de un turno abierto.
- El ensayo de migraciones (`tests/rehearsal/`, dentro de `tests/run.sh`), corrido por primera vez con la 0046 en la
  integración: `tests/rehearsal/compare.py` declara `clock_offline` en «off», el valor con que sale, y el ensayo falla
  si una migración lo creara encendido.

No se probó: el iPad del reloj, Safari, el Supabase real, un corte real, ni cómo lo entiende el personal.
