#!/usr/bin/env bash
# Canopy OS · the usage reading job (ops/backup/repositorio-respaldos/consumo.sh, run every 6 hours by consumo.yml in the
# owner's private repository). Two parts:
#   A) with a stand-in for psql (no database): each answer the job can get — empty, null, not JSON, impossible, a reset,
#      the extension missing, permission denied, the wrong account, no connection, each level (50, 75, 90 %) — and the
#      secret's checks. The run must be red (exit 1) on every failure and at 75/90 %, green at 50 % and below; never green
#      on an answer it cannot trust; the password never printed.
#   B) the real thing on a local test database: the account from supabase/tools/consumo-cuenta.sql, the job, the reading
#      recorded; the account removed at the end (supabase/tools/consumo-cuenta-quitar.sql).
# CANOPY_OPS_TEST_SUFFIX (optional) is added to the database it builds.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; ROOT="$(cd "$HERE/../.." && pwd)"
JOB="$ROOT/ops/backup/repositorio-respaldos/consumo.sh"
SFX="${CANOPY_OPS_TEST_SUFFIX:-}"
[[ "$SFX" =~ ^[a-z0-9_]*$ ]] || { echo "  FAIL  CANOPY_OPS_TEST_SUFFIX may hold only a-z, 0-9 and _"; exit 1; }
T="$(mktemp -d)"
pass=0; fail=0
ok()   { pass=$((pass + 1)); }
bad()  { fail=$((fail + 1)); echo "  FAIL  $*"; }
check() { if eval "$2"; then ok; else bad "$1"; [ -n "${3:-}" ] && sed 's/^/        /' "$3" | head -20; fi; }

# --- A) stand-ins --------------------------------------------------------------------------------------------------------
PW="$(printf 'a%.0s' {1..32})$(printf 'b%.0s' {1..32})"   # 64 hex characters, like the real one
REF=abcdefghijklmnopqrst
GOOD_URL="postgresql://canopy_consumo.$REF:$PW@aws-0-us-east-1.pooler.supabase.com:5432/postgres?sslmode=require"
cat > "$T/psql" <<'EOF'
#!/usr/bin/env bash
# a stand-in for psql: answers what the test put in $FAKE/respuesta (exit $FAKE/codigo, stderr $FAKE/error); a call
# with -f - is the job recording a failed reading: what it sends is kept in $FAKE/anotada
for a in "$@"; do
  if [ "$a" = "-f" ]; then
    { cat; printf '%s\n' "$@"; } > "$FAKE/anotada"; echo fallida; exit 0
  fi
done
printf '%s\n' "$@" > "$FAKE/llamada"
[ -f "$FAKE/error" ] && cat "$FAKE/error" >&2
[ -f "$FAKE/respuesta" ] && cat "$FAKE/respuesta"
exit "$(cat "$FAKE/codigo" 2>/dev/null || echo 0)"
EOF
chmod +x "$T/psql"
# an answer of consumo_tomar: python builds it from a few words
respuesta() {   # estado nivel-de-registros avisar(coma) [extra json]
  python3 -I - "$@" <<'PY'
import json, sys, datetime
estado, niv, avisar = sys.argv[1], sys.argv[2], [a for a in sys.argv[3].split(',') if a]
extra = json.loads(sys.argv[4]) if len(sys.argv) > 4 else {}
now = datetime.datetime.now(datetime.timezone.utc).isoformat()
def it(k, tipo, pct, disp=True, motivo=None, **kw):
    n = None if pct is None else (90 if pct >= 90 else 75 if pct >= 75 else 50 if pct >= 50 else 0)
    d = {'clave': k, 'nombre': k, 'tipo': tipo, 'disponible': disp, 'motivo': motivo, 'porcentaje': pct, 'nivel': n,
         'dias': 40.0 if pct else None, 'cuenta': True, 'calibrada': True, 'ritmo_dia': 1000000, 'bytes': 100000000 if tipo == 'tamano' else None}
    d.update(kw); return d
pct = {'0': 12.4, '50': 50.8, '75': 75.6, '90': 90.5}.get(niv)
items = [it('egreso_cache', 'ritmo', 0.0), it('egreso', 'ritmo', 2.5), it('registros', 'ritmo', pct),
         it('base', 'tamano', 20.0), it('archivos', 'tamano', 3.4), it('disco', 'tamano', 10.0)]
r = {'v': 1, 'id': 7, 'medido_en': now, 'estado': estado, 'nivel': int(niv) if niv.isdigit() else 0, 'calibrada': True,
     'avisar': avisar, 'motivos': [] if estado == 'ok' else ['un motivo'], 'items': items, 'rutas': [{'ruta': 'menu_categories', 'por_dia': 4000}],
     'notas': [], 'mensaje': 'Bien: todo lo medido está por debajo del 50 % del plan gratuito.'}
for k, v in extra.items():
    if k == 'items_patch':
        for p in v:
            for i in r['items']:
                if i['clave'] == p['clave']: i.update(p)
    elif k == 'hace_min':   # medido_en this many minutes ago
        r['medido_en'] = (datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(minutes=v)).isoformat()
    else:
        r[k] = v
# «alerta»: every item at 75 % or more (the server's list), unless the case sets its own
if 'alerta' not in extra:
    r['alerta'] = [i['clave'] for i in r['items'] if i.get('disponible') and i.get('cuenta', True) and (i.get('nivel') or 0) >= 75]
print(json.dumps(r, ensure_ascii=False))
PY
}
caso() {   # name, expected exit, text that must be in the output, [url]
  local name="$1" want="$2" text="$3" url="${4-$GOOD_URL}"
  : > "$T/summary"
  FAKE="$T/fake" CONSUMO_PSQL="$T/psql" CONSUMO_DB_URL="$url" SUPABASE_URL="https://$REF.supabase.co" GITHUB_STEP_SUMMARY="$T/summary" \
    bash "$JOB" > "$T/out" 2>&1
  local got=$?
  check "$name: exit $got, want $want" "[ $got -eq $want ]" "$T/out"
  check "$name: the output says «$text»" "grep -qF -- \"\$text\" '$T/out'" "$T/out"
  check "$name: the summary is written" "[ -s '$T/summary' ]"
  check "$name: no password in the output or the summary" "! grep -qF '$PW' '$T/out' '$T/summary'"
}
nuevo() { rm -rf "$T/fake"; mkdir -p "$T/fake"; }

# 1) the answers
nuevo; respuesta ok 0 '' > "$T/fake/respuesta"
caso 'ok under 50 %' 0 'Bien: todo lo medido'
check 'ok: the table of quotas in the summary' "grep -qF '| registros | 12,4 % (1,0 MB por día) | 0 % | 40 |' '$T/summary'" "$T/summary"
check 'ok: nothing recorded as failed' "[ ! -f '$T/fake/anotada' ]"
check 'ok: the reading runs only as canopy_consumo' "grep -qF \"when current_user = 'canopy_consumo' then canopy.consumo_tomar()\" '$T/fake/llamada'"
# no startup options (the Session pooler may refuse them): the one-minute limit is the account's own setting
nuevo; respuesta ok 0 '' > "$T/fake/respuesta"
printf '%s\n' '#!/usr/bin/env bash' 'printf "%s" "${PGOPTIONS-unset}" > "$FAKE/pgoptions"' 'exec "$(dirname "$0")/psql" "$@"' > "$T/psql-env"
chmod +x "$T/psql-env"
FAKE="$T/fake" CONSUMO_PSQL="$T/psql-env" CONSUMO_DB_URL="$GOOD_URL" PGOPTIONS='-c search_path=x' GITHUB_STEP_SUMMARY=/dev/null bash "$JOB" > /dev/null 2>&1
check 'no PGOPTIONS reach the connection (not even one set outside)' "[ \"\$(cat '$T/fake/pgoptions')\" = unset ]"
nuevo; respuesta ok 50 '' '{"mensaje": "En la tarjeta de Inicio: 50 %: Consultas registradas llegaría al 50,8 %."}' > "$T/fake/respuesta"
caso '50 %: card only, green' 0 'En la tarjeta de Inicio: 50 %'
nuevo; respuesta ok 75 registros '{"mensaje": "AVISO 75 %: Consultas registradas (Logs Ingest) llegaría al 75,6 % del cupo gratuito (1,00 GB); a este ritmo, el cupo entero dura unos 41 días."}' > "$T/fake/respuesta"
caso '75 %: red, the item and the days' 1 'AVISO 75 %: Consultas registradas (Logs Ingest) llegaría al 75,6 %'
check '75 %: the days left' "grep -qF 'dura unos 41 días' '$T/out'"
check '75 %: the summary says AVISO' "grep -qF '### Lectura de consumo: AVISO' '$T/summary'"
nuevo; respuesta ok 90 registros '{"mensaje": "AVISO 90 %: Consultas registradas (Logs Ingest) llegaría al 90,5 %."}' > "$T/fake/respuesta"
caso '90 %: red' 1 'AVISO 90 %'
# still at 75 % but already warned in the last 20 hours: green (no second e-mail), but the heading and a yellow annotation
# say so (review 2026-12-09: never «bien» at 75/90 %)
nuevo; respuesta ok 75 '' '{"mensaje": "Sigue el AVISO 75 % (ya se avisó en las últimas 20 horas: el correo no se repite hasta entonces): Consultas registradas llegaría al 75,6 %.", "items_patch": [{"clave": "registros", "sin_correo": "ya_avisado"}]}' > "$T/fake/respuesta"
caso '75 % already warned: green, no second e-mail' 0 'Sigue el AVISO 75 %'
check '75 % already warned: the heading says so, never «bien»' "grep -qF '### Lectura de consumo: Sigue el AVISO (ya avisado' '$T/summary' && ! grep -qF 'Lectura de consumo: bien' '$T/summary'" "$T/summary"
check '75 % already warned: a yellow annotation on the run' "grep -qF '::warning title=Consumo alto sin correo esta vez::Sigue el AVISO 75 %25 (ya' '$T/out'" "$T/out"
nuevo; respuesta ok 90 '' '{"mensaje": "Posible AVISO 90 % (ventana corta de 3 h: se confirma con un día de lecturas): Consultas registradas.", "items_patch": [{"clave": "registros", "sin_correo": "ventana_corta"}]}' > "$T/fake/respuesta"
caso 'a short window at 90 %: green, «Posible AVISO»' 0 'Posible AVISO 90 %'
check 'short window: the heading and the annotation' "grep -qF '### Lectura de consumo: Posible AVISO (ventana corta' '$T/summary' && grep -qF '::warning title=' '$T/out'" "$T/out"
nuevo; respuesta ok 75 '' '{"alerta": []}' > "$T/fake/respuesta"
caso 'an item at 75 % missing from «alerta»: red' 1 'registros: 75.6 % sin alerta'
nuevo; respuesta ok 0 '' > "$T/fake/respuesta"
caso 'under 50 %: green' 0 'Bien'
check 'under 50 %: no annotation' "! grep -qF '::warning' '$T/out'" "$T/out"
# the boundary: the level follows the percentage as shown (74,96 is shown 75,0 % and is a 75)
nuevo; respuesta ok 0 registros '{"items_patch": [{"clave": "registros", "porcentaje": 75.0, "nivel": 75}], "mensaje": "AVISO 75 %: Consultas registradas llegaría al 75,0 %."}' > "$T/fake/respuesta"
caso 'exactly 75,0 %: red' 1 'AVISO 75 %'
nuevo; respuesta ok 0 '' '{"items_patch": [{"clave": "registros", "porcentaje": 75.0, "nivel": 50}]}' > "$T/fake/respuesta"
caso '75,0 % with a level of 50 (the old rounding): red' 1 'registros: el nivel (50) no corresponde al porcentaje (75.0)'
nuevo; respuesta ok 0 '' '{"items_patch": [{"clave": "registros", "porcentaje": 74.9, "nivel": 50}], "mensaje": "En la tarjeta de Inicio: 50 %: Consultas registradas."}' > "$T/fake/respuesta"
caso '74,9 %: green' 0 'En la tarjeta de Inicio'
# the two figures the return to the free plan is decided on, and the worst day
nuevo; respuesta ok 75 registros '{"items_patch": [{"clave": "registros", "base_ritmo": "peor", "peor_dia": 40000000, "dias_cupo": 25.0, "dias_cupo_base": "peor"}, {"clave": "base", "porcentaje_12_meses": 85.3}], "mensaje": "AVISO 75 %: Consultas registradas llegaría al 75,6 % al ritmo del peor día de los últimos 14 (40,0 MB por día; hoy 1,0 MB)."}' > "$T/fake/respuesta"
caso 'the worst day: red, said in the message' 1 'al ritmo del peor día de los últimos 14'
check 'worst day: days of quota at the worst day in the summary' "grep -qF '| 25 días de cupo al peor día (45 o más) |' '$T/summary'" "$T/summary"
check 'worst day: the note names the worst day' "grep -qF 'al ritmo del peor día de los últimos 14 (40,0 MB por día)' '$T/summary'" "$T/summary"
check 'a size in 12 months in the summary' "grep -qF '| 85,3 % en 12 meses (80 % o menos) |' '$T/summary'" "$T/summary"
nuevo; respuesta fallida 0 '' '{"motivos": ["los contadores de consultas se reiniciaron o se recortaron (reinicio de pg_stat_statements): el ritmo vuelve a medirse desde esta lectura"], "mensaje": "FALLÓ la lectura de consumo: los contadores de consultas se reiniciaron.", "items_patch": [{"clave": "registros", "disponible": false, "porcentaje": null, "nivel": null, "motivo": "los contadores se reiniciaron"}]}' > "$T/fake/respuesta"
caso 'counters reset: red' 1 'FALLÓ la lectura de consumo: los contadores de consultas se reiniciaron'
check 'reset: «no disponible» in the table, never 0 %' "grep -qF '| registros | no disponible |' '$T/summary'" "$T/summary"
nuevo; respuesta fallida 0 '' '{"motivos": ["falta la extensión pg_stat_statements"], "mensaje": "FALLÓ la lectura de consumo: falta la extensión pg_stat_statements.", "items_patch": [{"clave": "egreso", "disponible": false, "porcentaje": null, "nivel": null, "motivo": "falta la extensión pg_stat_statements"}, {"clave": "registros", "disponible": false, "porcentaje": null, "nivel": null, "motivo": "falta la extensión pg_stat_statements"}, {"clave": "egreso_cache", "disponible": false, "porcentaje": null, "nivel": null, "motivo": "falta la extensión pg_stat_statements"}]}' > "$T/fake/respuesta"
caso 'extension missing: red' 1 'falta la extensión pg_stat_statements'
nuevo; respuesta fallida 0 '' '{"motivos": ["sin permiso para leer pg_stat_statements"], "mensaje": "FALLÓ la lectura de consumo: sin permiso para leer pg_stat_statements.", "items_patch": [{"clave": "egreso", "disponible": false, "porcentaje": null, "nivel": null, "motivo": "sin permiso para leer pg_stat_statements"}]}' > "$T/fake/respuesta"
caso 'permission denied on the counters: red' 1 'sin permiso para leer pg_stat_statements'
nuevo; respuesta fallida 0 '' '{"motivos": ["la lectura anterior tiene 20 horas"], "mensaje": "FALLÓ la lectura de consumo: la lectura anterior tiene 20 horas (debería tener unas 6)."}' > "$T/fake/respuesta"
caso 'stale previous reading: red' 1 'la lectura anterior tiene 20 horas'

# 2) answers it cannot trust: red, and recorded in the database as a failed reading
nuevo; : > "$T/fake/respuesta"
caso 'empty answer: red' 1 'la respuesta de la lectura no sirve: respuesta vacía de la base'
check 'empty answer: recorded as a failed reading' "grep -qF 'respuesta vacía de la base' '$T/fake/anotada' && grep -qF \"canopy.consumo_tomar(:'motivo')\" '$T/fake/anotada'" "$T/fake/anotada"
check 'empty answer: the summary says it was recorded' "grep -qF 'anotada en la base como lectura fallida' '$T/summary'"
nuevo; echo null > "$T/fake/respuesta"
caso 'null answer: red' 1 'respuesta nula de la base'
nuevo; echo 'hola' > "$T/fake/respuesta"
caso 'not JSON: red' 1 'respuesta que no es JSON'
nuevo; echo '{"v": 2}' > "$T/fake/respuesta"
caso 'another shape: red' 1 'respuesta de otra forma'
nuevo; respuesta ok 0 '' '{"items_patch": [{"clave": "egreso", "porcentaje": -5.0, "nivel": 0}]}' > "$T/fake/respuesta"
caso 'a negative percentage: red' 1 'egreso: porcentaje imposible'
nuevo; respuesta ok 0 '' '{"items_patch": [{"clave": "egreso", "porcentaje": 80.0, "nivel": 0}]}' > "$T/fake/respuesta"
caso 'a level that does not match: red' 1 'egreso: el nivel (0) no corresponde al porcentaje (80.0)'
nuevo; respuesta ok 0 '' '{"items_patch": [{"clave": "base", "bytes": 0}]}' > "$T/fake/respuesta"
caso 'a database of 0 bytes: red' 1 'la base midió 0 bytes'
nuevo; respuesta ok 0 '' '{"items_patch": [{"clave": "disco", "disponible": false, "motivo": null, "porcentaje": null, "nivel": null}]}' > "$T/fake/respuesta"
caso 'not available without a reason: red' 1 'disco: «no disponible» sin decir por qué'
nuevo; respuesta ok 0 '' '{"items_patch": [{"clave": "registros", "disponible": false, "motivo": "x", "porcentaje": 0.0, "nivel": 0}]}' > "$T/fake/respuesta"
caso 'not available with a 0 %: red' 1 'registros: «no disponible» con un porcentaje'
nuevo; respuesta ok 0 '' '{"items": []}' > "$T/fake/respuesta"
caso 'no items: red' 1 'la lista de cupos no es la esperada'
nuevo; respuesta ok 0 '' '{"motivos": ["algo"]}' > "$T/fake/respuesta"
caso 'ok with reasons: red' 1 'una lectura «ok» con motivos de falla'
nuevo; respuesta fallida 0 '' '{"motivos": []}' > "$T/fake/respuesta"
caso 'failed without a reason: red' 1 'una lectura fallida sin motivo'
nuevo; respuesta ok 0 '' '{"medido_en": "2026-01-01T00:00:00+00:00"}' > "$T/fake/respuesta"
caso 'a reading from another time: red' 1 'la hora de la lectura no es la de ahora'
nuevo; respuesta ok 50 egreso > "$T/fake/respuesta"
caso 'a warning for an item under 75 %: red' 1 'un aviso de egreso sin un nivel de 75 % o más'
# «repetida» (another run within 20 minutes): the colour of the reading it repeats, never green on a failed one; its time
# is checked too (review 2026-12-09)
nuevo; respuesta fallida 0 '' '{"repetida": true, "hace_min": 12, "mensaje": "FALLÓ la lectura de consumo: x."}' > "$T/fake/respuesta"
caso 'a failed reading repeated: still red' 1 'FALLÓ la lectura de consumo: x.'
check 'repeated: the summary says so' "grep -qF 'FALLÓ · repetida (la lectura de hace menos de 20 minutos, con su color)' '$T/summary'" "$T/summary"
check 'repeated: not recorded again as failed' "[ ! -f '$T/fake/anotada' ]"
nuevo; respuesta ok 75 registros '{"repetida": true, "hace_min": 22, "mensaje": "AVISO 75 %: Consultas registradas."}' > "$T/fake/respuesta"
caso 'a warning repeated 22 minutes later: still red' 1 'AVISO 75 %'
nuevo; respuesta ok 0 '' '{"repetida": true, "hace_min": 5}' > "$T/fake/respuesta"
caso 'a good reading repeated: green' 0 'Bien'
nuevo; respuesta ok 0 '' '{"repetida": true, "medido_en": "2026-01-01T00:00:00+00:00"}' > "$T/fake/respuesta"
caso 'a «repetida» from another time: red' 1 'la hora de la lectura no es la de ahora'
nuevo; respuesta ok 0 '' '{"repetida": true, "hace_min": 40}' > "$T/fake/respuesta"
caso 'a «repetida» 40 minutes old: red' 1 'la hora de la lectura no es la de ahora (40 minutos'

# 3) the database refuses or cannot be reached: red with the reason, no password
nuevo; echo 3 > "$T/fake/codigo"; echo 'ERROR:  function canopy.consumo_tomar() does not exist' > "$T/fake/error"
caso '0044 not applied: red' 1 'falta la migración 0044'
nuevo; echo 3 > "$T/fake/codigo"; echo 'ERROR:  permission denied for function consumo_tomar' > "$T/fake/error"
caso 'no right to the function: red' 1 'ejecute otra vez supabase/tools/consumo-cuenta.sql'
nuevo; echo 2 > "$T/fake/codigo"
echo "psql: error: connection to server at \"aws-0-us-east-1.pooler.supabase.com\" (1.2.3.4), port 5432 failed: FATAL:  password authentication failed for user \"canopy_consumo\" $PW postgresql://canopy_consumo.$REF:$PW@x" > "$T/fake/error"
caso 'wrong password: red, the password not shown' 1 'la contraseña del secreto no es la de canopy_consumo'
nuevo; echo 'CUENTA postgres' > "$T/fake/respuesta"
caso 'another account behind the secret: red, no reading' 1 'el secreto entra con la cuenta postgres, no con canopy_consumo'

# 4) the secret, before connecting (nothing is called)
nuevo
caso 'no secret: red' 1 'falta el secreto CONSUMO_DB_URL' ''
check 'no secret: psql never called' "[ ! -f '$T/fake/llamada' ]"
caso "the owner's account: red" 1 'la cuenta es postgres, la del dueño' "postgresql://postgres.$REF:$PW@aws-0-us-east-1.pooler.supabase.com:5432/postgres?sslmode=require"
caso "the backup's account: red" 1 'la cuenta es canopy_backup' "postgresql://canopy_backup.$REF:$PW@aws-0-us-east-1.pooler.supabase.com:5432/postgres?sslmode=require"
caso 'the direct connection: red' 1 'es la conexión directa' "postgresql://canopy_consumo.$REF:$PW@db.$REF.supabase.co:5432/postgres?sslmode=require"
caso 'another project: red' 1 'la cuenta es de otro proyecto' "postgresql://canopy_consumo.zyxwvutsrqponmlkjihg:$PW@aws-0-us-east-1.pooler.supabase.com:5432/postgres?sslmode=require"
PH='[YOUR-PASSWORD]'   # Supabase's placeholder, in a variable so the secret scan (tests/lint.sh) does not take it for a password
caso 'the placeholder left in: red' 1 'entre corchetes' "postgresql://canopy_consumo.$REF:$PH@aws-0-us-east-1.pooler.supabase.com:5432/postgres?sslmode=require"
caso 'an option that could change the account: red' 1 'solo puede ir sslmode=require' "postgresql://canopy_consumo.$REF:$PW@aws-0-us-east-1.pooler.supabase.com:5432/postgres?sslmode=require&user=postgres"
check 'secret checks: psql never called' "[ ! -f '$T/fake/llamada' ]"

# --- B) the real thing on a local test database ------------------------------------------------------------------------------
# shellcheck source=/dev/null
source "$ROOT/tests/pg.sh"
set +e   # pg.sh turns on «stop at the first error»: here a red run (exit 1) is an expected answer
DB="canopy_ops${SFX}"
CREADA=""
limpiar() {   # the account is removed only by the run that made it
  [ -n "$CREADA" ] && { psql -X -q -d "$DB" -1 -f "$ROOT/supabase/tools/consumo-cuenta-quitar.sql" >/dev/null 2>&1 || true; }
  psql -X -q -d postgres -c "drop database if exists \"$DB\" with (force)" >/dev/null 2>&1 || true
  rm -rf "$T"
}
trap limpiar EXIT
# the account is cluster-wide: the same lock file as tests/sql/583 (tests/run-sql.sh, «cluster-lock»), so two worktrees
# sharing the test cluster never make or drop it under each other
if command -v flock >/dev/null; then
  exec 9> /tmp/canopy-cluster-canopy_consumo.lock
  flock -w 900 9 || bad "B: another run held the canopy_consumo lock for 15 minutes"
fi
if psql -X -At -d postgres -c "select 1 from pg_roles where rolname = 'canopy_consumo'" | grep -q 1; then
  bad "B: a reading account canopy_consumo already exists on this server (another run?): not touched"
else
  "$ROOT/tests/build-db.sh" "$DB" > "$T/build.log" 2>&1 || { cat "$T/build.log"; bad "B: building $DB"; }
  # the owner's paste, as the SQL Editor runs it (one transaction): one row, «lista», the password
  CREADA=1
  if psql -X -q -At -F '|' -d "$DB" -1 -v ON_ERROR_STOP=1 -f "$ROOT/supabase/tools/consumo-cuenta.sql" > "$T/cuenta" 2> "$T/cuenta.err"; then
    check 'B: the paste says lista' "grep -q '^lista: la cuenta canopy_consumo' '$T/cuenta'" "$T/cuenta"
  else
    bad 'B: the paste failed'; sed 's/^/        /' "$T/cuenta.err"
  fi
  CPW="$(cut -d'|' -f2 "$T/cuenta")"
  check 'B: a 64-character password' "[[ '$CPW' =~ ^[0-9a-f]{64}$ ]]"
  LURL="postgresql://canopy_consumo:$CPW@$PGHOST:$PGPORT/$DB"
  [[ "$PGHOST" == /* ]] && LURL="postgresql://canopy_consumo:$CPW@localhost:$PGPORT/$DB?host=$PGHOST"
  [[ "$PGHOST" == /* ]] && LURL="postgresql://canopy_consumo:$CPW@127.0.0.1:$PGPORT/$DB"
  # 1) no pg_stat_statements in a test database: red, «falta la extensión», the reading recorded as failed
  : > "$T/summary"
  CONSUMO_DB_URL="$LURL" GITHUB_STEP_SUMMARY="$T/summary" bash "$JOB" > "$T/out" 2>&1; got=$?
  check "B1: missing extension: red (exit $got)" "[ $got -eq 1 ]" "$T/out"
  check 'B1: the reason' "grep -qF 'FALLÓ la lectura de consumo: falta la extensión pg_stat_statements' '$T/out'" "$T/out"
  check 'B1: the sizes still measured, in the summary' "grep -qE '^\| Base de datos \(Database Size\) \| [0-9]+,[0-9] % \(' '$T/summary'" "$T/summary"
  check 'B1: the traffic «no disponible», never 0 %' "grep -qF '| Consultas registradas (Logs Ingest) | no disponible |' '$T/summary'" "$T/summary"
  check 'B1: no password in the output' "! grep -qF '$CPW' '$T/out' '$T/summary'"
  check 'B1: recorded as a failed reading' "[ \"\$(psql -X -At -d '$DB' -c \"select string_agg(estado, ' ') from canopy.consumo_lecturas\")\" = fallida ]"
  # 2) again at once after a failed reading (the owner fixed something): measured again, still red; at most 3 readings in
  #    20 minutes, then «repetida» keeps the red (review 2026-12-09: never green after a failure)
  : > "$T/summary"
  CONSUMO_DB_URL="$LURL" GITHUB_STEP_SUMMARY="$T/summary" bash "$JOB" > "$T/out" 2>&1; got=$?
  check "B2: again at once after a failure: measured again, red (exit $got)" "[ $got -eq 1 ] && ! grep -qF 'repetida' '$T/summary' && grep -qF 'falta la extensión' '$T/out'" "$T/out"
  CONSUMO_DB_URL="$LURL" GITHUB_STEP_SUMMARY=/dev/null bash "$JOB" > /dev/null 2>&1
  : > "$T/summary"
  CONSUMO_DB_URL="$LURL" GITHUB_STEP_SUMMARY="$T/summary" bash "$JOB" > "$T/out" 2>&1; got=$?
  check "B2: the fourth run in 20 minutes: repetida, still red (exit $got)" "[ $got -eq 1 ] && grep -qF 'FALLÓ · repetida' '$T/summary'" "$T/out"
  check 'B2: three readings recorded, no more' "[ \"\$(psql -X -At -d '$DB' -c 'select count(*) from canopy.consumo_lecturas')\" = 3 ]"
  # 3) counters stand in for pg_stat_statements (as superuser), six hours later: the job's color follows the reading
  psql -X -q -d "$DB" -v ON_ERROR_STOP=1 > /dev/null <<'SQL'
create extension pg_stat_statements schema extensions;
alter extension pg_stat_statements drop view extensions.pg_stat_statements;
alter extension pg_stat_statements drop view extensions.pg_stat_statements_info;
drop view extensions.pg_stat_statements; drop view extensions.pg_stat_statements_info;
create table extensions.pg_stat_statements (userid oid, dbid oid, query text, calls bigint);
create table extensions.pg_stat_statements_info (dealloc bigint, stats_reset timestamptz);
insert into extensions.pg_stat_statements_info values (0, now() - interval '3 days');
insert into extensions.pg_stat_statements values ('anon'::regrole, (select oid from pg_database where datname = current_database()), 'SELECT "public"."menu_categories" x', 1000);
update canopy.consumo_lecturas set medido_en = medido_en - interval '6 hours';
SQL
  : > "$T/summary"
  CONSUMO_DB_URL="$LURL" GITHUB_STEP_SUMMARY="$T/summary" bash "$JOB" > "$T/out" 2>&1; got=$?
  want="$(psql -X -At -d "$DB" -c "select case when resumen ->> 'estado' = 'fallida' or jsonb_array_length(resumen -> 'avisar') > 0 then 1 else 0 end
                                     from canopy.consumo_lecturas order by medido_en desc limit 1")"
  check "B3: with counters: exit $got follows the reading ($want)" "[ '$got' = '$want' ]" "$T/out"
  check 'B3: the first reading with counters is ok' "[ \"\$(psql -X -At -d '$DB' -c \"select resumen ->> 'estado' from canopy.consumo_lecturas order by medido_en desc limit 1\")\" = ok ]" "$T/out"
  check 'B3: «primera lectura» for the traffic, never 0 %' "grep -qE '^\\| Consultas registradas \\(Logs Ingest\\) \\| no disponible \\| +\\| +\\| +\\| primera lectura: el ritmo se mide desde la próxima \\|' '$T/summary'" "$T/summary"
  # --- C) the owner's calibration (supabase/tools/consumo-calibrar.sql), on readings laid out over a week ----------------------
  # A week of UTC days ending 3 days ago; a reading every 6 hours from an hour before its start to 5 hours after its end:
  # +10 000 API statements, +100 photo reads per reading; 50 MB of data. Usage typed: Egress 1.0 GB, Cached 0.2, Shared
  # Pooler 0.1, Logs 0.5. Expected: 280 000 statements and 2 800 photo reads in the 168 hours (174 covered, scaled), so
  # 2 500 bytes per statement, 1 786 logged, 71 429 per photo read, the backup 0.286 × the data.
  D0="$(date -u -d '9 days ago' +%F)"; D6="$(date -u -d '3 days ago' +%F)"
  psql -X -q -d "$DB" -v ON_ERROR_STOP=1 -c "delete from canopy.consumo_lecturas;
    insert into canopy.consumo_lecturas (medido_en, estado, nivel, datos, resumen)
    select '$D0'::timestamptz - interval '1 hour' + k * interval '6 hours', 'ok', 0,
           jsonb_build_object('epoca', 1, 'datos_bytes', 50000000,
                              'consultas', jsonb_build_object('disponible', true, 'api', 1000000 + k * 10000, 'lecturas_foto', 5000 + k * 100)),
           '{}'::jsonb
      from generate_series(0, 29) k;" > /dev/null || bad 'C: the readings fixture'
  calibrar() {  # name=value ... : the tool with those ▶ values, as the SQL Editor runs it (one transaction); prints its cell
    local f="$T/calibrar.sql" kv k v
    cp "$ROOT/supabase/tools/consumo-calibrar.sql" "$f"
    for kv in "$@"; do k="${kv%%=*}"; v="${kv#*=}"
      grep -qE "^  $k +[a-z]+ +:= " "$f" || { echo "no ▶ line for $k"; return 9; }
      sed -i -E "s/^(  $k +[a-z]+ +:= )[^;]+;/\1$v;/" "$f"
    done
    psql -X -q -At -d "$DB" -1 -v ON_ERROR_STOP=1 -f "$f" 2>&1
  }
  ncal() { psql -X -At -d "$DB" -c "select count(*) from canopy.consumo_calibracion"; }
  SEMANA=("desde=date '$D0'" "hasta=date '$D6'" egress_gb=1.0 cached_gb=0.2 pooler_gb=0.1 logs_gb=0.5)
  n0="$(ncal)"
  out="$(calibrar)"; check 'C: as shipped (no figures): refused, nothing changed' "[[ \"\$out\" == *'NO SE CAMBIÓ NADA: escriba las cifras'* ]] && [ \"\$(ncal)\" = $n0 ]" <(echo "$out")
  out="$(calibrar "${SEMANA[@]}")"
  check 'C: guardar = false: only the calculation' "[[ \"\$out\" == *'solo cálculo'* ]] && [ \"\$(ncal)\" = $n0 ]" <(echo "$out")
  got="$(printf '%s' "$out" | python3 -I -c 'import json,sys; c=json.load(sys.stdin)["calcula"]; print(c["bytes_por_consulta"], c["bytes_registro_por_consulta"], c["bytes_cache_por_lectura_foto"], c["factor_respaldo"])')"
  check "C: the constants from the week ($got)" "[ '$got' = '2500 1786 71429 0.286' ]" <(echo "$out")
  check 'C: the counts scaled to the 168 hours' "[[ \"\$out\" == *'\"consultas\": 280000'* && \"\$out\" == *'\"lecturas_con_fotos\": 2800'* ]]" <(echo "$out")
  out="$(calibrar "${SEMANA[@]}" dia_ciclo=29 guardar=true)"
  check 'C: guardar = true: one calibration more, calibrated, with the cycle day' \
    "[[ \"\$out\" == *'listo: calibración anotada'* ]] && [ \"\$(psql -X -At -d '$DB' -c 'select calibrada::text || chr(32) || bytes_por_consulta || chr(32) || dia_ciclo || chr(32) || (select count(*) from canopy.consumo_calibracion) from canopy.consumo_calibracion order by id desc limit 1')\" = \"true 2500 29 \$(( n0 + 1 ))\" ]" <(echo "$out")
  out="$(calibrar volver_a_la_anterior=true)"
  check 'C: back to the previous one: recorded again as the newest, nothing deleted' \
    "[[ \"\$out\" == *'listo: se volvió a la calibración'* ]] && [ \"\$(psql -X -At -d '$DB' -c 'select calibrada::text || chr(32) || bytes_por_consulta || chr(32) || (select count(*) from canopy.consumo_calibracion) from canopy.consumo_calibracion order by id desc limit 1')\" = \"false 2500 \$(( n0 + 2 ))\" ]" <(echo "$out")
  n1="$(ncal)"
  out="$(calibrar "${SEMANA[@]}" cached_gb=0.95 guardar=true)"
  check 'C: Cached and Shared Pooler more than the total: refused' "[[ \"\$out\" == *'NO SE CAMBIÓ NADA: Cached Egress y Shared Pooler'* ]] && [ \"\$(ncal)\" = $n1 ]" <(echo "$out")
  out="$(calibrar "${SEMANA[@]}" "hasta=date '$(date -u +%F)'" guardar=true)"
  check 'C: a day not finished yet: refused' "[[ \"\$out\" == *'no ha terminado en hora universal'* ]] && [ \"\$(ncal)\" = $n1 ]" <(echo "$out")
  out="$(calibrar "${SEMANA[@]}" "desde=date '$(date -u -d '30 days ago' +%F)'" "hasta=date '$(date -u -d '24 days ago' +%F)'" guardar=true)"
  check 'C: days without readings: refused' "[[ \"\$out\" == *'no hay lecturas buenas cerca'* ]] && [ \"\$(ncal)\" = $n1 ]" <(echo "$out")
  psql -X -q -d "$DB" -c "update canopy.consumo_lecturas set datos = jsonb_set(datos, '{epoca}', '2') where medido_en > '$D0'::timestamptz + interval '3 days'" > /dev/null
  out="$(calibrar "${SEMANA[@]}" guardar=true)"
  check 'C: counters reset in the middle: refused' "[[ \"\$out\" == *'los contadores se reiniciaron'* ]] && [ \"\$(ncal)\" = $n1 ]" <(echo "$out")
  psql -X -q -d "$DB" -c "update canopy.consumo_lecturas set datos = jsonb_set(datos, '{epoca}', '1');
                          delete from canopy.consumo_lecturas where medido_en between '$D0'::timestamptz + interval '6 days' and '$D0'::timestamptz + interval '8 days'" > /dev/null
  out="$(calibrar "${SEMANA[@]}" guardar=true)"
  check 'C: readings that do not reach the end: refused' "[[ \"\$out\" == *'no hay lecturas buenas cerca'* || \"\$out\" == *'hacen falta al menos el 90'* ]] && [ \"\$(ncal)\" = $n1 ]" <(echo "$out")
  out="$(calibrar dia_ciclo=15 guardar=true)"
  check 'C: only the cycle day: recorded, the constants kept' \
    "[[ \"\$out\" == *'listo: día del ciclo anotado'* ]] && [ \"\$(psql -X -At -d '$DB' -c 'select dia_ciclo || chr(32) || bytes_por_consulta from canopy.consumo_calibracion order by id desc limit 1')\" = '15 2500' ]" <(echo "$out")
fi

echo "  ok    consumo job: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
