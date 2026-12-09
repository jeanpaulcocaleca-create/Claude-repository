# Vigía de caída: instalación, simulacro y qué hacer si se detiene

Versión 4 del plan del corte de noviembre (docs/INCIDENTE-2026-11-29-PLAN.md). Guía general de la versión 4:
docs/ACTIVACION-AVISOS.md.

## Qué es

Un programa corto (`ops/vigia/vigia.gs`) que corre **en su cuenta de Google**, gratis, fuera de Supabase y fuera de
GitHub. Cada 5 minutos pregunta al sistema del café **una sola cosa pequeña** (qué versión tiene la base de datos), con
la **llave pública** (la misma que cualquier visitante del menú ya usa). Si dos veces seguidas no recibe respuesta buena
(10 minutos), **escribe a dos correos**: el suyo y el de una segunda persona.

- **Un correo por caída**, no uno cada 5 minutos. Otro cuando el sistema **vuelve** (dos respuestas buenas seguidas).
- Distingue: **402 = Supabase cortó por cuota** (el corte del 24 al 29 de noviembre; el asunto dice **URGENTE**), otro
  error HTTP (llave rechazada, proyecto pausado, error del servidor), **no contestó a tiempo** y **sin respuesta**.
- **Cada 7 días** manda «el vigía sigue vigilando», con el resumen de la semana. **Si un correo semanal no llega, el
  vigía está detenido**: vea «Si el vigía se detiene».
- Como mucho **8 correos al día** (16 destinatarios de los 100 que Google regala por día a una cuenta personal). Un
  aviso de caída que no cupo ese día sale apenas se pueda (el día siguiente) si la caída sigue; un aviso de vuelta que no
  cupo, también, salvo que para entonces se haya caído otra vez.

Qué **no** hace: no entra a la base, no ve ventas ni datos, no usa contraseñas ni llaves secretas, no arregla nada.
Solo avisa. Tampoco reemplaza a la tarjeta de Inicio ni a los correos de GitHub de los respaldos.

## Lo que necesita (15 minutos)

1. Una **cuenta de Google** suya (un Gmail personal sirve). Mejor la del dueño que la del café: si el café pierde
   acceso a su correo, el vigía sigue.
2. Dos correos: el suyo y el de **una segunda persona de confianza** (por ejemplo, quien abre el café). Tienen que ser
   distintos.
3. La **dirección** y la **llave pública** del sistema del café. Están en el repositorio público, en
   `website/config.js`, en la línea `production:` → `url: '…'` y `key: '…'` (la llave larga que empieza con `eyJ`).
   **Nunca** use la llave `service_role` ni una que empiece con `sb_secret_`: el vigía las rechaza. Si en Supabase
   cambian las llaves a `sb_publishable_…`, use esa.

## Instalación (una vez)

1. Entre a <https://script.google.com> con su cuenta de Google → **Nuevo proyecto**. Póngale de nombre
   **Vigía Canopy**.
2. Borre lo que trae el archivo `Código.gs` y pegue **todo** el contenido de `ops/vigia/vigia.gs` (del repositorio
   público, rama de la versión publicada). Guarde (el disquete o Ctrl+S).
3. A la izquierda, el engranaje **Configuración del proyecto** → abajo, **Propiedades de la secuencia de comandos** →
   **Agregar propiedad de secuencia de comandos**, cuatro veces:

   | Propiedad           | Valor                                                    |
   |---------------------|----------------------------------------------------------|
   | `SUPABASE_URL`      | la dirección de `website/config.js` (`https://….supabase.co`) |
   | `SUPABASE_ANON_KEY` | la llave pública de `website/config.js` (empieza con `eyJ`) |
   | `CORREO_1`          | su correo                                                |
   | `CORREO_2`          | el correo de la segunda persona                          |

   En la misma página, **Zona horaria**: `(GMT-06:00) Costa Rica` (solo para que el registro muestre la hora de aquí;
   los correos ya usan la hora de Costa Rica). Guarde.
4. Vuelva al editor (`< >` a la izquierda). Arriba, en la lista de funciones, elija **instalar** → **Ejecutar**.
   Google pide permiso la primera vez: **Revisar permisos** → su cuenta → «Google no verificó esta app» →
   **Configuración avanzada** → **Ir a Vigía Canopy (no seguro)** → **Permitir**. (Es su propio programa; los permisos
   son: conectarse a un servicio externo, enviar correo como usted, y correr solo cada 5 minutos.)
   - Si dice «Corrija las propiedades del script: …», lea qué falta, corríjalo en el paso 3 y vuelva a ejecutar.
   - Si todo está bien, en el registro de abajo dice «Instalado. Primera revisión: ok · versión de la base 44» (o el
     número que corresponda) y **las dos personas reciben** «Canopy: vigía de caída instalado». Si una no lo recibe,
     que busque en spam y lo marque «No es spam»: si no, los avisos también irán a spam.
5. **Simulacro** (obligatorio la primera vez; luego, una vez al año). En la lista de funciones elija
   **simulacroCompleto** → **Ejecutar**. Durante 16 minutos el vigía pregunta a una dirección que nunca contesta (no
   toca nada del café; el vigía real sigue):
   - a los **10 minutos más o menos**, las dos personas reciben **«Canopy: el sistema del café NO responde
     (SIMULACRO)»**;
   - unos **15 minutos después**, **«Canopy: el sistema del café VOLVIÓ a responder (SIMULACRO)»**.

   Si los dos correos llegaron a las dos personas, el vigía funciona. Si no llegó nada en 30 minutos: menú
   **Activadores** (el reloj a la izquierda) → debe haber **uno** con la función `vigilar`, «Basado en tiempo», «Cada 5
   minutos». Si no está, ejecute `instalar` otra vez. Si está, mire **Ejecuciones** (a la izquierda): cada fila es una
   revisión; abra una en rojo y lea el error.
6. Anote en docs/ACTIVACION-AVISOS.md («Registro») la fecha del simulacro y quién recibió los dos correos.

## Qué hacer con un aviso

Está en docs/ACTIVACION-AVISOS.md, «Qué hacer con un aviso». En corto:

- **URGENTE … CUOTA (402)**: es el corte de noviembre. Con la versión 1 publicada, las cajas siguen vendiendo con lo
  guardado; sin ella, notas en papel (`docs/RECUPERACION-CORTE-2026-11.md`). El **Reloj no guarda marcas**: use la hoja
  de papel. Para quitarlo ya: Supabase → Billing → Upgrade a Pro (si está en el plan
  gratuito) o revise el tope de gasto si ya está en Pro.
- **NO responde** (otro motivo): mire <https://status.supabase.com> y abra la Caja en un aparato. Si la llave fue
  rechazada (401), alguien cambió las llaves en Supabase: hay que publicar el sitio con la nueva y cambiar
  `SUPABASE_ANON_KEY` aquí.
- **VOLVIÓ**: abra la Caja en cada aparato y revise que suba sus ventas pendientes.

## Si el vigía se detiene

Señales: no llegó el correo semanal, o Google le escribió «Summary of failures for Google Apps Script: Vigía Canopy».

1. script.google.com → **Vigía Canopy** → **Ejecuciones**. Si las últimas están en rojo, abra una:
   - «Vigía sin configurar: …»: falta o cambió una propiedad (paso 3).
   - «Exception: Service invoked too many times» o «… quota …»: Google limitó la cuenta ese día; se arregla solo al
     día siguiente. Si se repite, use otra cuenta de Google para el vigía.
   - «Authorization is required»: ejecute **instalar** otra vez y dé los permisos.
2. Si no hay ejecuciones recientes: **Activadores** → si no hay ninguno de `vigilar`, ejecute **instalar**.
3. Si alguien quita el permiso de «Vigía Canopy» en la cuenta de Google (Cuenta → Seguridad → conexiones con apps de
   terceros) o la cuenta se desactiva, el vigía deja de correr **sin avisar**. Por eso el correo semanal.

## Cuotas de Google (gratis)

Cada revisión es una petición pequeña (unos cientos de bytes): 288 al día, muy por debajo de las 20 000 diarias de una
cuenta personal. Cada correo cuenta dos destinatarios; el vigía manda como mucho 8 al día (16 de 100). Los activadores
pueden correr unos minutos antes o después: es normal.

Lo que el vigía cuesta al **cupo de Supabase**: 288 consultas pequeñas al día (unos 0,3 MB de salida al día,
unos 9 MB al mes, menos del 0,2 % del cupo gratuito de 5 GB). Cuenta como cualquier visitante del menú.

## Volver atrás

- **Pausar**: función **desinstalar** → Ejecutar. El vigía deja de revisar; las propiedades y el estado quedan. Para
  volver: **instalar**.
- **Quitar del todo**: desinstalar y luego, en script.google.com, los tres puntos del proyecto → **Mover a la
  papelera**. Nada del café cambia: el vigía nunca escribió en el sistema.
- **Cambiar un correo**: cambie `CORREO_1` o `CORREO_2` en las propiedades; vale desde la próxima revisión.
- **Actualizar el programa** (si el repositorio trae una versión nueva de `vigia.gs`): pegue el contenido nuevo
  encima, guarde y ejecute **instalar** (deja un solo activador y manda el correo de instalado).
