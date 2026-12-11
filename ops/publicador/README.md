# Publicador del sitio público (versión 7 «Sitio público separado»)

Guía completa, con los pasos en orden, las comprobaciones y la vuelta atrás: `docs/ACTIVACION-SITIO-PUBLICO.md`.
Este archivo explica qué hay en esta carpeta y por qué se recomienda un lugar y no el otro.

## Qué hace

Cada 10 minutos pregunta a la base, **con la llave pública** (la misma de `website/config.js`, pública por diseño), si
algo cambió desde lo último publicado (`rpc/sitio_vivo` con el sello de esa publicación: unos 60 bytes cuando nada
cambió, y la corrida termina ahí, salvo que toque el latido o una foto pendiente). Si cambió, lee el menú, el tablero viejo, los datos de cada TV y sus fotos, en **una
sola lectura** (`rpc/sitio_publicacion`, migración 0047).
Revisa esa lectura antes de escribir nada y, si algo cambió, deja en un **lugar aparte** (no en el repositorio del café):

| Archivo | Qué es |
|---|---|
| `manifiesto.json` | Qué está publicado, el sello de cada parte, cuándo se leyó la base, los conteos. Se escribe **al final**. |
| `datos/menu-….json`, `datos/tablero-….json`, `datos/pantalla-<tv>-….json` | Las partes: el texto exacto que dio la base y su sello (el SHA-256 de ese texto). El nombre cambia cuando cambia el contenido. |
| `datos/fotos-….json` y `fotos/….jpg` | La lista de fotos copiadas y las fotos (mismas reglas que la versión 3, `copiar-fotos.py`). |

Las páginas públicas comparan el sello de cada parte con el de la base **en cada lectura** y calculan ellas mismas el
SHA-256 del texto que bajaron. La portada, el menú QR y la página de la habitación hacen **una sola pregunta** por
visita, cuando ya bajaron y comprobaron su copia (`rpc/sitio_menu` con el sello de esa copia: si sigue siendo el de la
base, la respuesta es diminuta; si no, o si la copia no llegó a tiempo, es el menú con las columnas que esa página lee
hoy, en JSON compacto: algo menos que su lectura de hoy); las TV preguntan `rpc/sitio_vivo` y, mientras nada cambie,
reciben unos 60 bytes. Si los dos sellos coinciden con el de la base, usan la copia: es exactamente lo que la base tiene, quienquiera
que controle el lugar aparte. Si no (el publicador todavía no pasó, o se detuvo, o el archivo no es lo que dice su
sello, o el lugar no contestó a tiempo), usan lo que trae la base por las funciones de forma fija, **nunca** una copia
vieja como si fuera la de ahora. Las **fotos** no llevan sello: en
ellas se confía en el lugar aparte (una foto no es un precio).

**Fotos: solo las nuevas.** Una foto ya copiada no se vuelve a pedir a Supabase (cada dirección de una foto subida es
para siempre la misma foto). La primera corrida copia todas, unas 40 por corrida y en 2 minutos a lo sumo
(`--fotos-max`, `--fotos-segundos`); las que quedan van en las corridas siguientes. Una que falla queda anotada en la
lista de fotos y no se vuelve a pedir antes de su turno: un día si su contenido no sirve (no es una foto o un formato
que las páginas no pueden asegurar, según su `Content-Type` y, si hace falta, sus primeros 16 bytes; más de 15 MB según
su propio `Content-Length`: se rechaza sin bajarla entera), un 404 u otro 4xx o una redirección a otro servidor; 10
minutos, que se duplican cada vez hasta un día, tras un error de red, un 5xx, 401, 402 (la restricción de noviembre),
403, 408 o 429. Al llegar su turno, una foto rechazada se pide solo «si cambió desde entonces» (`If-Modified-Since`
con la fecha que dio Supabase): sin cambios, Supabase contesta 304 y no manda nada. Una foto ya copiada no se vuelve a
mirar: para cambiarla, súbala otra vez desde el Gestor del menú o Pantallas (una dirección nueva); reemplazarla en el
panel de Supabase con el mismo nombre no llega a la copia. Cuánto se baja la primera vez **no está medido**: unos 13 MB es una estimación de las fotos grandes solamente (37
al tope de 350 KB de la versión 2); las miniaturas y las fotos de las TV se suman. Después, casi siempre 0 (cada
corrida lo dice, también sin cambios: «Fotos pedidas a Supabase en esta vuelta» y «Bytes de fotos bajados de Supabase
en esta vuelta»).

**Falla cerrado.** No publica nada (y la corrida queda en rojo) si la lectura:

- viene vacía, con menos de 3 productos (`--minimo`, también la primera vez) o con una forma rara;
- trae un texto que no da su propio sello, o conteos que no cuadran;
- es más vieja que lo ya publicado;
- trae una baja brusca frente a la copia más grande de los últimos 14 días (aunque llegue de a poco, corrida tras
  corrida): más del 30 % de productos o categorías menos, más de la mitad de las fotos menos, o todo agotado a la vez;
- o si no se pudo leer lo ya publicado (la rama `gh-pages` existe pero no se pudo traer): nunca la trata como una
  primera publicación.

La última copia buena queda como estaba. Una baja real y querida se acepta **una vez**, a mano: «Run workflow» con la
casilla *aceptar_baja* (vacía también el historial de 14 días). Mientras no se acepte, **cada corrida manda un correo
de GitHub**, cada 10 minutos: acéptela pronto, o apague el flujo mientras lo resuelve. El latido semanal corre aunque
la lectura se rechace.

**Supabase no responde** (sin conexión, sin respuesta a tiempo, una respuesta cortada a medias, 402, 408, 429, 502 a
504, los 520 a 530 de Cloudflare, o un error 5xx sin código de PostgREST o con uno de los que dicen que la base no está
disponible: PGRST000 a PGRST003 y los de las clases 08, 53 y 57P0; o con uno de un Supabase sobrecargado: 57014, una
consulta cortada por su tiempo límite, y los de la clase 58, errores del sistema como uno de lectura del disco;
*precisado en la enmienda a D-083 y en su segunda enmienda*). Eso no es una falla del publicador. Si ya hay una copia
publicada, se mantiene. Para no mandar un correo cada 10 minutos (D-083), solo quedan en rojo tres corridas, con un
correo cada una:

- la primera del corte;
- la que corre cuando la copia pasa de 8 horas (la misma regla del vigía; con Cloudflare y `--latido 12`, 14 horas);
- después, una por día.

Las demás quedan en verde. Su resumen dice «**Supabase no responde:** se mantiene la copia publicada de <hora>» y cuándo
toca el próximo aviso. Si Supabase vuelve a fallar menos de un día después del último aviso, no hay correo nuevo hasta
que la copia pase de 8 horas; entonces el resumen no sabe la hora exacta en que empezó y dice «Sin respuesta desde algún
momento después del <hora>, cuando todavía respondía»: la última vez que se sabe que respondió, es decir, cuando volvió
a responder o, si es más tarde, la hora de lectura de la copia publicada. Si vuelve a fallar un día o más después del
último aviso, es un corte nuevo: corrida en rojo y correo, y su inicio es esa corrida («Sin respuesta desde <hora>»). La
memoria del corte (desde cuándo, el último aviso, por qué) queda en `manifiesto.json`, en la clave `corte`. Se escribe
solo en las corridas en rojo, con la misma hora de lectura y los mismos archivos: las páginas y el vigía ven la misma
copia, con su edad real. La primera lectura que funciona cierra el corte, y el resumen dice «Supabase volvió a
responder». Sin ninguna copia publicada todavía, cada corrida queda en rojo.

Las fallas propias del publicador siguen en rojo **en cada corrida**: una lectura rara o falsificada (la lista de
arriba), un 401, 403 o 404, un 5xx con otro código de PostgREST (un error dentro de la función del café, por ejemplo
XX000, P0002 o 54000, o PostgREST mal configurado, PGRST300), una dirección de Supabase que no existe (mal escrita en
`origen.json`), un certificado inválido, una respuesta que no es JSON, un error inesperado o una publicación en
`gh-pages` que falla. Esto se probó con un reloj simulado contra una imitación local de Supabase
(`tests/ops/test-publicador.py`, P24); el flujo real en GitHub no se probó.

## Qué hay aquí

| Archivo | Para qué |
|---|---|
| `publicar.py` | El publicador. Python 3 sin paquetes extra. Usa el código de fotos de `tools/fotos/copiar-fotos.py`. |
| `github/publicar.yml` | El flujo programado. **No está activo aquí**: no está en `.github/workflows/` y se niega a correr donde exista `website/`. |
| `origen.json` | Plantilla vacía: la dirección de Supabase y la llave pública, copiadas de `website/config.js` (producción). |
| `README.md` | Este archivo. |

Las pruebas están en `tests/ops/test-publicador.py`: corren contra un doble de Supabase, sin red ni cuentas.

Para probarlo en la computadora contra la base local de pruebas:

```
python3 ops/publicador/publicar.py --supabase http://127.0.0.1:<puerto> --clave <llave local de config.js> --salida /tmp/publico
```

Códigos de salida:

- **0**: publicó, o no había nada nuevo, o Supabase sigue sin responder y ya se avisó (queda la última copia).
- **4**: Supabase no responde y toca avisar. Solo se escribió la memoria del corte en `manifiesto.json`: el flujo la
  publica y después queda en rojo.
- **3**: rechazó la lectura. No se escribió nada y queda la última copia.
- **2**: mal configurado.

## Ningún secreto

El publicador solo acepta la llave **pública**: una `anon` (JWT con `role: anon`) o una `sb_publishable_…`.
Rechaza por nombre una `service_role` o una `sb_secret_…`, y nunca imprime la llave. Pero lo hace al correr, cuando
`origen.json` ya está en la historia del repositorio público: copie la llave **solo** de `website/config.js`, y si
alguna vez se guardó ahí una secreta, cámbiela en Supabase en seguida (borrar el archivo no la saca de la historia). Para publicar en GitHub Pages usa
el permiso propio de cada corrida (`github.token`), que GitHub crea y borra solo. No hay que crear ni guardar ningún
token.

## Dónde publicar: dos lugares gratuitos

Límites según la documentación publicada de cada uno. **Confírmelos en sus páginas antes de empezar**: cambian, y aquí
no se pudieron volver a consultar el día que se escribió.

| | **GitHub Pages** (recomendado) | **Cloudflare Pages** (alternativa) |
|---|---|---|
| Cuenta nueva | No: la misma cuenta de GitHub del café | Sí: una cuenta de Cloudflare |
| Precio | Gratis para repositorios públicos | Gratis (plan Free) |
| Tamaño | Sitio publicado de hasta 1 GB | Hasta 20 000 archivos, 25 MiB cada uno |
| Tráfico | Límite blando de 100 GB al mes | Sin límite de tráfico para archivos estáticos |
| Publicaciones | Límite blando de 10 por hora (aquí: 6 como máximo, y solo cuando algo cambió) | 500 por mes (aquí: con `--latido 12`, unas 60 de latido más una por cada cambio del menú o de las TV) |
| Minutos de Actions | Gratis para repositorios públicos | No usa Actions para servir (el flujo de GitHub sigue leyendo y escribiendo) |
| Encabezados | Fijos: `Cache-Control: max-age=600` y `Access-Control-Allow-Origin: *`. `_headers` no se usa. | Lee `_headers`: el manifiesto sin caché; datos y fotos inmutables |
| Horario | El de GitHub Actions: puede atrasarse en horas de mucha carga, y se apaga tras 60 días sin actividad | Igual: lo dispara el mismo flujo de GitHub |

**Por qué se recomienda GitHub Pages:**

- No hace falta otra cuenta, ni dar a otra empresa acceso al repositorio.
- Lo que publica es lo que el flujo deja en la rama `gh-pages`, en el mismo lugar.
- Los 10 minutos de `max-age` no importan:
  - las páginas piden `manifiesto.json` con `cache: 'no-store'`;
  - cada parte cambia de nombre cuando cambia su contenido;
  - además, las páginas nunca usan una parte cuyo sello no sea el de la base en ese momento.

**Cuándo pasar a Cloudflare Pages:** si GitHub cambia sus límites, o si el tráfico de fotos se acerca a los 100 GB al
mes. El cambio es pequeño:

1. Conecte el mismo repositorio en Cloudflare: rama de producción `gh-pages`, sin comando de compilación, directorio `/`.
2. En `publicar.yml`, cambie `--latido 6` por `--latido 12`.
3. Ponga la nueva dirección en `website/config.js` («publico») y, si usa el vigía, en `PUBLICADO_URL`.

El publicador ya escribe `_headers` y `.nojekyll`, que sirven en los dos lugares.

**El repositorio aparte (`canopy-publico`) debe seguir público**, con GitHub Pages o con Cloudflare. Privado, GitHub
Pages pide un plan de pago, y sus unas 4 464 corridas al mes (cada una cuenta al menos un minuto) pasarían de los 2 000
minutos gratis de los repositorios privados (`docs/ACTIVACION-SITIO-PUBLICO.md`, paso 2).

## Cuando el publicador se detiene

Las páginas siguen mostrando lo correcto: leen la base, con la misma pregunta de cada visita. Cada visita vuelve a
gastar lo que gasta hoy, o algo menos: la respuesta trae las mismas columnas que la página lee hoy, en JSON compacto
(medido en la base de pruebas, por ejemplo la portada 6 704 bytes frente a 7 215; `docs/ACTIVACION-SITIO-PUBLICO.md`,
«Riesgos»). Las fotos nuevas salen de Supabase. Hay tres avisos:

1. **La corrida en rojo.** GitHub manda un correo a quien configuró el horario cuando una corrida falla. Si la causa
   es que Supabase no responde, solo al empezar, al pasar la copia de 8 horas y una vez por día («Supabase no
   responde», arriba).
2. **El vigía de caída** (`ops/vigia`, opcional). Con la propiedad `PUBLICADO_URL`, lee el manifiesto una vez por hora.
   Avisa una vez si la copia lleva más de 8 horas sin moverse (`PUBLICADO_HORAS`; con Cloudflare y `--latido 12`, ponga
   14), y otra vez cuando vuelve.
3. **El diagnóstico de cada TV** (Pantallas → diagnóstico): la línea «Copia publicada» dice si está en uso, atrasada o
   en pausa, y de cuándo es.

GitHub apaga un horario tras 60 días sin actividad en el repositorio. Por eso el flujo hace un commit de `latido.txt`
cada semana.
