# Publicador del sitio público (versión 7 «Sitio público separado»)

Guía completa, con los pasos en orden, las comprobaciones y la vuelta atrás: `docs/ACTIVACION-SITIO-PUBLICO.md`.
Este archivo explica qué hay en esta carpeta y por qué se recomienda un lugar y no el otro.

## Qué hace

Cada 10 minutos lee de la base, **con la llave pública** (la misma de `website/config.js`, pública por diseño), el menú,
el tablero viejo, los datos de cada TV y sus fotos, en **una sola lectura** (`rpc/sitio_publicacion`, migración 0047).
Revisa esa lectura antes de escribir nada y, si algo cambió, deja en un **lugar aparte** (no en el repositorio del café):

| Archivo | Qué es |
|---|---|
| `manifiesto.json` | Qué está publicado, el sello de cada parte, cuándo se leyó la base, los conteos. Se escribe **al final**. |
| `datos/menu-….json`, `datos/tablero-….json`, `datos/pantalla-<tv>-….json` | Las partes. El nombre cambia cuando cambia el contenido. |
| `datos/fotos-….json` y `fotos/….jpg` | La lista de fotos copiadas y las fotos (mismas reglas que la versión 3, `copiar-fotos.py`). |

Las páginas públicas comparan el sello de cada parte con el de la base **en cada lectura** (`rpc/sitio_vivo`, unos
cientos de bytes). Si coinciden, usan la copia. Si no (el publicador todavía no pasó, o se detuvo), leen la base con las
funciones de forma fija, **nunca** una copia vieja como si fuera la de ahora.

**Falla cerrado.** No publica nada (y la corrida queda en rojo) si la lectura:

- viene vacía o con una forma rara;
- trae conteos que no cuadran;
- es más vieja que lo ya publicado;
- trae una baja brusca frente a la copia anterior: más del 30 % de productos o categorías menos, más de la mitad de las
  fotos menos, o todo agotado a la vez.

La última copia buena queda como estaba. Una baja real y querida se acepta **una vez**, a mano: «Run workflow» con la
casilla *aceptar_baja*.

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

- **0**: publicó, o no había nada nuevo.
- **3**: rechazó la lectura. No se escribió nada y queda la última copia.
- **2**: mal configurado.

## Ningún secreto

El publicador solo acepta la llave **pública**: una `anon` (JWT con `role: anon`) o una `sb_publishable_…`.
Rechaza por nombre una `service_role` o una `sb_secret_…`, y nunca imprime la llave. Para publicar en GitHub Pages usa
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

## Cuando el publicador se detiene

Las páginas siguen mostrando lo correcto: leen la base, como antes de esta versión. Pero cada visita vuelve a gastar la
cuota de la base, y las fotos nuevas salen de Supabase. Hay tres avisos:

1. **La corrida en rojo.** GitHub manda un correo a quien configuró el horario cuando una corrida falla.
2. **El vigía de caída** (`ops/vigia`, opcional). Con la propiedad `PUBLICADO_URL`, lee el manifiesto una vez por hora.
   Avisa una vez si la copia lleva más de 8 horas sin moverse (`PUBLICADO_HORAS`; con Cloudflare y `--latido 12`, ponga
   14), y otra vez cuando vuelve.
3. **El diagnóstico de cada TV** (Pantallas → diagnóstico): la línea «Copia publicada» dice si está en uso, atrasada o
   en pausa, y de cuándo es.

GitHub apaga un horario tras 60 días sin actividad en el repositorio. Por eso el flujo hace un commit de `latido.txt`
cada semana.
