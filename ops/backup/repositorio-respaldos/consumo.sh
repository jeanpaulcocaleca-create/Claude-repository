#!/usr/bin/env bash
# =====================================================================================================
# Canopy OS · Lectura de consumo (va en el repositorio PRIVADO "canopy-respaldos"; la corre consumo.yml cada 6 horas)
# Entra a la base con la cuenta canopy_consumo (secreto CONSUMO_DB_URL), que solo puede ejecutar
# canopy.consumo_tomar() (migración 0044): la base mide, estima contra los cupos del plan gratuito, anota la lectura y
# devuelve el resumen. Este script lo revisa y decide el color de la corrida:
#   * verde: la lectura salió bien y nada llega al 75 % (el 50 % se ve solo en la tarjeta de Inicio); o algo sigue en el
#     75/90 % ya avisado en las últimas 20 horas, o un «posible aviso» de una ventana corta: el título lo dice
#     («Sigue el AVISO», «Posible AVISO») y queda una anotación amarilla en la corrida, pero sin otro correo;
#   * ROJA: la lectura falló (sin extensión, sin permiso, sin ver el texto de las consultas, lectura anterior vieja,
#     respuesta vacía, nula o imposible, sin conexión) o algo llegó al 75 % o al 90 % (dice qué, y cuántos días quedan).
#     GitHub manda un correo por cada corrida roja (docs/ACTIVACION-AVISOS.md, paso 4). Nunca una corrida verde con 0 %
#     en lugar de «no se pudo medir». Una lectura «repetida» (otra corrida en menos de 20 minutos) conserva el color de la
#     lectura que repite.
# Nunca muestra la dirección del secreto ni la contraseña (GitHub solo tapa el secreto ENTERO en sus registros).
# Variables: CONSUMO_DB_URL (secreto, obligatorio), SUPABASE_URL (variable, opcional: revisa que la cuenta sea de ese
# proyecto), GITHUB_STEP_SUMMARY (la pone GitHub). Para las pruebas: CONSUMO_PSQL (el psql a usar).
# =====================================================================================================
set -uo pipefail
PSQL="${CONSUMO_PSQL:-psql}"
SUMMARY="${GITHUB_STEP_SUMMARY:-/dev/null}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
# the one-minute limit is the account's own (consumo-cuenta.sql: alter role ... set statement_timeout): no startup options,
# which the Session pooler may refuse
export PGCONNECT_TIMEOUT=20 PGAPPNAME=canopy-consumo
unset PGOPTIONS

resumen() { printf '%s\n' "$@" >> "$SUMMARY"; }
rojo() {   # the run turns red with one plain line (and, when it can, a failed reading in the database)
  echo "ERROR: $1"
  resumen '### Lectura de consumo: FALLÓ' '' "- $1"
  if [ "${2:-}" = anotar ]; then
    # best effort: the reason goes to the database as a failed reading, so the Home card says it too
    if printf '%s\n' "select (canopy.consumo_tomar(:'motivo') ->> 'estado');" \
         | "$PSQL" "$CONSUMO_DB_URL" -X -q -At -v ON_ERROR_STOP=1 -v motivo="$1" -f - > "$WORK/anotada" 2>/dev/null; then
      echo "anotada en la base como lectura fallida"
      resumen '- anotada en la base como lectura fallida (la tarjeta de Inicio la muestra)'
    else
      resumen '- no se pudo anotar en la base: la tarjeta de Inicio la verá «vieja» a las 14 horas'
    fi
  fi
  exit 1
}
sin_secretos() {  # an error message without the password (by value and any 64-hex run) and without the address
  local t="$1" pw=""
  [[ "${CONSUMO_DB_URL:-}" =~ ^postgres(ql)?://[^:@/?#]*:([^@/?#]*)@ ]] && pw="${BASH_REMATCH[2]}"
  [ -n "$pw" ] && t="${t//"$pw"/‹contraseña›}"
  printf '%s' "$t" | sed -E 's/[0-9a-f]{64}/‹contraseña›/g; s#postgres(ql)?://[^ ]*#‹dirección›#g' | tr '\n' ' ' | cut -c1-300
}

# 1) the secret, before connecting: the reading account's, never the owner's postgres or another login
url_problem() {
  local u="$1" re user pass host port db query kv
  case "$u" in *[[:space:]]*) echo "tiene un espacio o un salto de línea: péguela otra vez, en una sola línea"; return 0 ;; esac
  re='^postgres(ql)?://([^:@/?#]*)(:([^@/?#]*))?@([^:/?#]+)(:([0-9]+))?/([^?#]*)(\?([^#]*))?$'
  if ! [[ "$u" =~ $re ]]; then
    echo "no tiene la forma postgresql://canopy_consumo.‹proyecto›:‹contraseña›@‹servidor›:5432/postgres?sslmode=require"; return 0
  fi
  user="${BASH_REMATCH[2]}"; pass="${BASH_REMATCH[4]}"; host="${BASH_REMATCH[5],,}"; host="${host%.}"; port="${BASH_REMATCH[7]:-5432}"
  db="${BASH_REMATCH[8]}"; query="${BASH_REMATCH[10]}"
  if ! [[ "$user" =~ ^canopy_consumo(\.[a-z0-9]+)?$ ]]; then
    if [[ "$user" =~ ^postgres(\.[a-z0-9]+)?$ ]]; then
      echo "la cuenta es postgres, la del dueño: esa llave no debe guardarse aquí; cámbiela por la de canopy_consumo (docs/ACTIVACION-AVISOS.md, paso 3) y borre este secreto"
    elif [[ "$user" =~ ^canopy_backup(\.[a-z0-9]+)?$ ]]; then
      echo "la cuenta es canopy_backup, la del respaldo (lee todo el negocio): use la de canopy_consumo"
    else
      echo "la cuenta no es canopy_consumo (no se muestra: podría traer parte de la contraseña): debe empezar con postgresql://canopy_consumo.‹proyecto›:"
    fi
    return 0
  fi
  for kv in ${query//&/ }; do
    case "${kv%%=*}" in sslmode) ;; *) echo "después del «?» solo puede ir sslmode=require"; return 0 ;; esac
  done
  [ -n "$pass" ] || { echo "no trae la contraseña (va entre «canopy_consumo.‹proyecto›:» y «@»)"; return 0; }
  case "$pass" in *'['*|*']'*) echo "la contraseña quedó entre corchetes: reemplace [YOUR-PASSWORD] completo"; return 0 ;; esac
  case "$host" in *.supabase.co|*.supabase.com) ;; *) return 0 ;; esac   # a local or test server: only the account is checked
  if [[ "$host" =~ ^db\..*\.supabase\.co$ ]]; then
    echo "es la conexión directa (solo IPv6, los servidores de GitHub no llegan): use la del Session pooler"; return 0
  fi
  [[ "$host" =~ ^aws-[0-9]+-[a-z0-9-]+\.pooler\.supabase\.com$ ]] || { echo "el servidor no es el del Session pooler (aws-…pooler.supabase.com)"; return 0; }
  [ "$port" = 5432 ] || { echo "el puerto es $port: el del Session pooler es 5432"; return 0; }
  [[ "$user" =~ ^canopy_consumo\.([a-z0-9]{20})$ ]] || { echo "a la cuenta le falta el proyecto: debe ser canopy_consumo.‹proyecto›, con el punto"; return 0; }
  local uref="${BASH_REMATCH[1]}"
  if [[ "${SUPABASE_URL:-}" =~ ^https://([a-z0-9]{20})\.supabase\.co/?$ ]] && [ "$uref" != "${BASH_REMATCH[1]}" ]; then
    echo "la cuenta es de otro proyecto que el de SUPABASE_URL (${BASH_REMATCH[1]})"; return 0
  fi
  [ "$db" = postgres ] || { echo "al final, antes del «?», debe decir /postgres"; return 0; }
  [[ "$pass" =~ ^[0-9a-f]{64}$ ]] || { echo "la contraseña no es la de 64 caracteres que muestra supabase/tools/consumo-cuenta.sql"; return 0; }
  [[ "&$query&" =~ \&sslmode=(require|verify-ca|verify-full)\& ]] || { echo "falta ?sslmode=require al final"; return 0; }
  return 0
}
[ -n "${CONSUMO_DB_URL:-}" ] || rojo "falta el secreto CONSUMO_DB_URL (Settings → Secrets and variables → Actions; docs/ACTIVACION-AVISOS.md, paso 3)"
P="$(url_problem "$CONSUMO_DB_URL")"
[ -z "$P" ] || rojo "el secreto CONSUMO_DB_URL $P"
command -v python3 >/dev/null || rojo "falta python3 en el servidor de GitHub"

# 2) the reading: one query, and only as canopy_consumo (another account takes no reading)
SQL="select case when current_user = 'canopy_consumo' then canopy.consumo_tomar()::text else 'CUENTA ' || current_user end"
if ! "$PSQL" "$CONSUMO_DB_URL" -X -q -At -v ON_ERROR_STOP=1 -c "$SQL" > "$WORK/respuesta" 2> "$WORK/error"; then
  CAUSA="$(sin_secretos "$(grep -E 'FATAL|ERROR|error' "$WORK/error" | tail -1 | sed -E 's/^psql: error: //')")"
  case "$CAUSA" in
    *'function canopy.consumo_tomar'*'does not exist'*|*'schema "canopy" does not exist'*)
      rojo "falta la migración 0044 en la base (canopy.consumo_tomar no existe): ${CAUSA}" ;;
    *'permission denied for function'*|*'permission denied for schema'*)
      rojo "la cuenta canopy_consumo no tiene permiso para tomar la lectura: ejecute otra vez supabase/tools/consumo-cuenta.sql (${CAUSA})" ;;
    *'password authentication failed'*)
      rojo "la contraseña del secreto no es la de canopy_consumo (o el pooler aún tiene la anterior: hasta un día): ${CAUSA}" ;;
    *'too many connections for role'*)
      rojo "la cuenta canopy_consumo ya tiene sus 2 conexiones abiertas (¿otra corrida, o la llave en otro lado?): ${CAUSA}" ;;
    *'statement timeout'*|*'canceling statement'*)
      rojo "la lectura tardó más de un minuto: ${CAUSA}" anotar ;;
    *) rojo "no se pudo tomar la lectura: ${CAUSA:-sin detalle}" ;;
  esac
fi
if grep -q '^CUENTA ' "$WORK/respuesta"; then
  rojo "el secreto entra con la cuenta $(sed -E 's/^CUENTA //' "$WORK/respuesta" | tr -cd 'a-z0-9_.' | cut -c1-40), no con canopy_consumo: no se tomó la lectura; corrija CONSUMO_DB_URL"
fi

# 3) check the answer: never a silent green on an empty, null or impossible one
python3 -I - "$WORK/respuesta" "$WORK" <<'PY'
import json, sys, datetime, os
src, work = sys.argv[1], sys.argv[2]
def out(name, text):
    with open(os.path.join(work, name), 'w', encoding='utf-8') as f:
        f.write(text)
raw = open(src, encoding='utf-8', errors='replace').read().strip()
def bad(why):
    out('mala', why)
    sys.exit(0)
if not raw:
    bad('respuesta vacía de la base')
try:
    r = json.loads(raw)
except Exception:
    bad('respuesta que no es JSON (%d caracteres)' % len(raw))
if r is None:
    bad('respuesta nula de la base')
if not isinstance(r, dict) or r.get('v') != 1:
    bad('respuesta de otra forma (no es la versión 1 de consumo_tomar)')
estado = r.get('estado')
if estado not in ('ok', 'fallida'):
    bad('estado imposible: %r' % (estado,))
items = r.get('items')
motivos = r.get('motivos')
avisar = r.get('avisar')
alerta = r.get('alerta', [])
notas = r.get('notas', [])
if not isinstance(motivos, list) or not isinstance(avisar, list) or not isinstance(items, list) or not isinstance(alerta, list) or not isinstance(notas, list):
    bad('faltan partes de la respuesta (motivos, avisar, alerta, notas o items)')
if estado == 'fallida' and not motivos:
    bad('una lectura fallida sin motivo')
if estado == 'ok' and motivos:
    bad('una lectura «ok» con motivos de falla')
try:
    t = datetime.datetime.fromisoformat(str(r.get('medido_en')).replace('Z', '+00:00'))
except Exception:
    bad('sin la hora de la lectura')
edad = (datetime.datetime.now(datetime.timezone.utc) - t).total_seconds()
# a «repetida» answers the reading of less than 20 minutes ago: it is checked too, with that margin
if abs(edad) > (1500 if r.get('repetida') else 900):
    bad('la hora de la lectura no es la de ahora (%d minutos de diferencia)' % (edad // 60))
claves = {'egreso_cache', 'egreso', 'registros', 'base', 'archivos', 'disco'}
if items or estado == 'ok':
    if {i.get('clave') for i in items if isinstance(i, dict)} != claves:
        bad('la lista de cupos no es la esperada')
    for i in items:
        p, n, disp = i.get('porcentaje'), i.get('nivel'), i.get('disponible')
        if disp is True and i.get('tipo') == 'tamano' and p is None:
            bad('%s: medido sin porcentaje' % i.get('clave'))
        if disp is not True and (p is not None or n is not None):
            bad('%s: «no disponible» con un porcentaje' % i.get('clave'))
        if disp is not True and not i.get('motivo'):
            bad('%s: «no disponible» sin decir por qué' % i.get('clave'))
        if p is not None:
            if not isinstance(p, (int, float)) or p < 0 or p > 100000:
                bad('%s: porcentaje imposible (%r)' % (i.get('clave'), p))
            nv = 90 if p >= 90 else 75 if p >= 75 else 50 if p >= 50 else 0
            if n != nv:
                bad('%s: el nivel (%r) no corresponde al porcentaje (%r)' % (i.get('clave'), n, p))
        if i.get('tipo') == 'tamano' and disp is True and (not isinstance(i.get('bytes'), (int, float)) or i['bytes'] < 0):
            bad('%s: tamaño imposible' % i.get('clave'))
        if i.get('clave') == 'base' and disp is True and i.get('bytes', 0) <= 0:
            bad('la base midió 0 bytes')
    for k in avisar + alerta:
        it = next((i for i in items if i.get('clave') == k), None)
        if not it or (it.get('nivel') or 0) < 75:
            bad('un aviso de %s sin un nivel de 75 %% o más' % k)
    if 'alerta' in r and not set(avisar) <= set(alerta):
        bad('un aviso que no está en la lista de alertas')
    for i in items:
        if i.get('disponible') is True and i.get('cuenta', True) and (i.get('nivel') or 0) >= 75 and 'alerta' in r and i.get('clave') not in alerta:
            bad('%s: %r %% sin alerta' % (i.get('clave'), i.get('porcentaje')))

def num(x, d=1):
    return ('%.*f' % (d, x)).replace('.', ',')
def gb(b):
    if b is None:
        return '?'
    return num(b / 1e9, 2) + ' GB' if b >= 1e9 else num(b / 1e6, 1) + ' MB' if b >= 1e6 else num(b / 1e3, 0) + ' KB'
lines = []
sin_correo = {i.get('sin_correo') for i in items if isinstance(i, dict) and i.get('clave') in alerta}
if estado == 'fallida':
    titulo = 'FALLÓ'
elif avisar:
    titulo = 'AVISO'
elif alerta and 'ya_avisado' in sin_correo:
    titulo = 'Sigue el AVISO (ya avisado en las últimas 20 horas: esta corrida no repite el correo)'
elif alerta:
    titulo = 'Posible AVISO (ventana corta: se confirma con un día de lecturas)'
else:
    titulo = 'bien'
if r.get('repetida'):
    titulo += ' · repetida (la lectura de hace menos de 20 minutos, con su color)'
lines.append('### Lectura de consumo: ' + titulo)
lines.append('')
for l in str(r.get('mensaje') or '').split('\n'):
    if l.strip():
        lines.append('- ' + l.strip())
lines.append('')
lines.append('| Cupo (plan gratuito) | Estimado | Nivel | Días | Para volver al gratuito | Nota |')
lines.append('|---|---|---|---|---|---|')
for i in items:
    if i.get('disponible'):
        est = (num(i['porcentaje']) + ' %') if i.get('porcentaje') is not None else '?'
        if i.get('tipo') == 'ritmo':
            est += ' (' + gb(i.get('ritmo_dia')) + ' por día)'
        else:
            est += ' (' + gb(i.get('bytes')) + ')'
        nota = '' if i.get('calibrada', True) else 'sin calibrar: compárela con Supabase → Usage'
        if i.get('base_ritmo') == 'peor':
            nota = (nota + '; ' if nota else '') + 'al ritmo del peor día de los últimos 14 (' + gb(i.get('peor_dia')) + ' por día)'
        if i.get('nota'):
            nota = (nota + '; ' if nota else '') + i['nota']
    else:
        est, nota = 'no disponible', i.get('motivo') or ''
    dias = num(i['dias'], 0) if i.get('dias') is not None else ''
    # the two figures the return to the free plan is decided on (docs/ACTIVACION-AVISOS.md, paso 6): 45+ days at the
    # worst day, 80 % or less in 12 months
    volver = ''
    if i.get('disponible') and i.get('tipo') == 'ritmo' and i.get('dias_cupo') is not None:
        volver = '%s días de cupo al %s (45 o más)' % (num(i['dias_cupo'], 0), 'peor día' if i.get('dias_cupo_base') == 'peor' else 'ritmo de hoy')
    elif i.get('disponible') and i.get('porcentaje_12_meses') is not None:
        volver = '%s %% en 12 meses (80 %% o menos)' % num(i['porcentaje_12_meses'])
    lines.append('| %s | %s | %s | %s | %s | %s |' % (i.get('nombre', i.get('clave')), est,
                 (str(i['nivel']) + ' %') if i.get('nivel') is not None else '', dias, volver, nota.replace('|', '/')))
rutas = r.get('rutas') or []
if rutas:
    lines.append('')
    lines.append('Lo que más consulta (por día): ' + ', '.join('%s %s' % (x.get('ruta'), x.get('por_dia')) for x in rutas[:6]))
out('resumen.md', '\n'.join(lines) + '\n')
out('mensaje', str(r.get('mensaje') or ''))
out('color', 'rojo' if (estado == 'fallida' or avisar) else 'verde')
# a level of 75/90 % without an e-mail this time (already warned, or a short window): a yellow note on the run
# (GitHub's workflow command: % and line breaks escaped)
anot = '' if (estado == 'fallida' or avisar or not alerta) else \
    (' / '.join(l.strip() for l in str(r.get('mensaje') or '').split('\n') if 'AVISO' in l)[:900] or ('alerta en ' + ', '.join(alerta)))
out('anotacion', anot.replace('%', '%25').replace('\r', '%0D').replace('\n', '%0A'))
PY
[ $? -eq 0 ] || rojo "no se pudo revisar la respuesta (python3 falló)"
if [ -s "$WORK/mala" ]; then
  rojo "la respuesta de la lectura no sirve: $(cat "$WORK/mala")" anotar
fi
cat "$WORK/resumen.md" >> "$SUMMARY"
cat "$WORK/mensaje"; echo
if [ -s "$WORK/anotacion" ]; then
  echo "::warning title=Consumo alto sin correo esta vez::$(cat "$WORK/anotacion")"
fi
if [ "$(cat "$WORK/color")" = rojo ]; then
  echo "Corrida en ROJO: vea el resumen (docs/ACTIVACION-AVISOS.md, «Qué hacer con un aviso»)."
  exit 1
fi
exit 0
