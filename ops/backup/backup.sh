#!/usr/bin/env bash
# =====================================================================================================
# Canopy OS · nightly backup, in two independent parts (D-071: on the nights of the November outage one refused photo
# stopped the whole run, so no database copy was kept)
#
#   BACKUP_PART=base (the default) · the DATABASE, on its own, whatever happens to the photos:
#     1. counts rows + fingerprints (before)   4. restores the dump into a throw-away database and checks every
#     2. dumps the database                       table: same rows AND same content (md5 fingerprint) and rights
#     3. counts rows + fingerprints (after)    5. packs + ENCRYPTS with age (public keys only) + checksums
#     6. uploads the encrypted file            7. records the result in canopy.backup_runs (owner's Home tile)
#     Every failure is loud: the line «ERROR en el paso: …», a failed row whenever the database answers, exit 1.
#   BACKUP_PART=fotos · the menu PHOTOS (and the private files), a second, separate, best-effort part:
#     lists Storage's files through the database (no download for that), downloads only what the previous copy does
#     not hold (same name, size and ETag, copied less than FOTOS_RENOVAR_DIAS days ago), checks each one (HTTP 200,
#     size, ETag and md5), packs the new files with a manifest of the whole copy (the private files too, each with its
#     sha256), encrypts, uploads, and writes its state: «fotos: completas (M de M)», «fotos: incompletas (N de M)» or
#     «fotos: omitidas (motivo)»; never «completas» while one file is missing, nor on the night many of the previous
#     copy's photos disappear from Storage (the count drops by 3 or more and by a fifth or more, or to none). It writes
#     nothing in the database: the next database row carries it.
#   BACKUP_PART=anotar · records a database copy that BACKUP_ANOTAR_DESPUES kept aside, once the workflow has stored
#     the encrypted file (GitHub keeps a run's file only after this script ends): a copy nobody stored is «falló».
# The detail text of each row (base on line 1, the last photo copy on line 2) has a fixed, documented form that the
# Home card can read: docs/RESPALDOS.md, «Cómo queda anotado».
# Works before migration 0000 too (account from supabase/tools/backup-account.sql). Until migration 0002 exists
# nothing is recorded in the database: the GitHub run is the record.
# The logins (auth: emails, password hashes, sessions) are NOT copied: the backup account cannot read them, so a
# stolen backup password or file can never sign anyone in. After a disaster they are created again by hand
# (docs/RESPALDOS.md → Cuentas de acceso).
# Nothing unencrypted is ever uploaded or kept. The script can encrypt but can never decrypt a backup.
#
# Settings (environment variables; in GitHub they come from the PRIVATE backup repository's secrets):
#   CANOPY_DB_URL      postgresql://canopy_backup.<ref>:<password>@<session-pooler-host>:5432/postgres?sslmode=require
#   AGE_RECIPIENTS     the owner's age PUBLIC keys (age1...), separated by spaces or new lines (2 recommended)
#   BACKUP_PART        base (default) | fotos | anotar
#   BACKUP_SOURCE      cloud | computer | manual (default cloud)
#   RCLONE_REMOTE      optional: rclone destination, e.g. offsite:canopy-respaldos   (or)
#   UPLOAD_DIR         optional: copy the encrypted file to this folder instead
#   WORK_DIR           scratch folder (default: a new temp folder, deleted at the end)
#   BACKUP_CHECK_ONLY  1: check the secrets, log in as canopy_backup and check its rights, then stop (no copy, no
#                      upload, nothing recorded); url: check the secrets only, without connecting
#  base:
#   RESTORE_TEST_URL   optional: a THROW-AWAY Postgres server (never Supabase) for the nightly restore test
#   FOTOS_ESTADO       optional: the photo part's last state (its estado.txt); without it, or with a state more than 36 hours
#                      older than this run, the row says «fotos: sin dato (…)»
#   BACKUP_ANOTAR_DESPUES  optional: a file; the good result is written there and recorded later by BACKUP_PART=anotar
#                      (failures are always recorded at once)
#  anotar:
#   BACKUP_ANOTAR_DESPUES  the file the base part wrote
#   COPIA_GUARDADA     success when the workflow stored the run's encrypted file (a step's outcome)
#   FOTOS_ESTADO       as in base: the photo line of a failed row when the base part's result cannot be read
#  fotos:
#   SUPABASE_URL       https://<ref>.supabase.co (public; the photos are downloaded from its public Storage addresses)
#   STORAGE_BUCKETS    public buckets to copy (default: menu-photos)
#   PRIVATE_BUCKETS    private buckets to copy with Storage's S3 access (default: expense-receipts)
#   STORAGE_S3_ENDPOINT, STORAGE_S3_REGION, STORAGE_S3_KEY_ID, STORAGE_S3_SECRET
#                      Supabase → Storage → S3 access keys (they open every bucket, read and write: keep them only
#                      in the private repository); without them private buckets are skipped
#   FOTOS_ESTADO_DIR   the previous copy's state (manifest.json, estado.txt); missing or empty = copy every file
#   FOTOS_ESTADO_NUEVO the folder for this copy's state (default: inside WORK_DIR)
#   FOTOS_RENOVAR_DIAS a file copied this many days ago or more is downloaded again (default 7; 0 = every file, every
#                      time). Keeps every file of the copy in a file of the last few days (GitHub keeps them 14)
#   FOTOS_SEGUNDOS_MAX the downloads stop after this many seconds (default 1200, 1 to 1500); the rest are «no se
#                      intentó: tiempo agotado» and the state is written as usual, well before the job's 30 minutes
# =====================================================================================================
set -Eeuo pipefail   # -E: the ERR trap also fires inside functions and $( ): a query that fails is never silent
umask 077
export PGTZ=UTC   # fingerprints compare text: the same time zone everywhere
exec 3>&1         # the step and summary lines always reach the log, also from inside a call whose output is redirected
MAINPID="$BASHPID"

PART="${BACKUP_PART:-base}"
case "$PART" in base|fotos|anotar) ;; *) echo "BACKUP_PART debe ser base, fotos o anotar (llegó: ${PART:0:20})"; exit 1 ;; esac
: "${CANOPY_DB_URL:?Falta CANOPY_DB_URL}"
[ "$PART" = anotar ] || : "${AGE_RECIPIENTS:?Falta AGE_RECIPIENTS (llaves públicas age1...)}"
SOURCE="${BACKUP_SOURCE:-cloud}"
BUCKETS="${STORAGE_BUCKETS:-menu-photos}"
HERE="$(cd "$(dirname "$0")" && pwd)"
STARTED="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
STAMP="${STARTED:0:4}${STARTED:5:2}${STARTED:8:2}-${STARTED:11:2}${STARTED:14:2}Z"   # the same moment as STARTED
# a photo file is named to the second: the copy is a chain of files, and two of them must never share a name
if [ "$PART" = fotos ]; then NAME="canopy-fotos-${STAMP%Z}${STARTED:17:2}Z"; else NAME="canopy-respaldo-$STAMP"; fi
WORK="${WORK_DIR:-$(mktemp -d)}"
PACK="$WORK/$NAME"
mkdir -p "$PACK"
STEP="inicio"
RESTORE_RESULT="skipped"
COUNTS_JSON='{}'
REPORT_OK=0   # report() writes to the database only once this run has logged in as canopy_backup
FOTOS_LINES=""   # base/anotar: the last photo copy's state, the row's lines after the first
ROW_FILE="$NAME"   # the file a failed row names (anotar: none until the base part's result is read)
RESTORE_LINE=""
TS_RE='[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z'

log() { echo "[$(date -u +%H:%M:%S)] $*" >&3; }
sql() { psql -X -q -At -v ON_ERROR_STOP=1 "$CANOPY_DB_URL" "$@"; }
cleanup() { if [ -z "${WORK_DIR:-}" ]; then rm -rf "$WORK"; fi; }
plain() {   # one line, no parentheses, at most 200 characters (never half of one): a reason inside the «(…)» of a state line
  python3 -I -c 'import re, sys; print(re.sub(r"[()\n\r\t]", lambda m: {"(": "[", ")": "]"}.get(m.group(0), " "), sys.argv[1])[:200], end="")' "$1"
}

# the photo part's last state, as the lines a database row carries: only lines of the documented form are taken
fotos_lines() {
  local f="${FOTOS_ESTADO:-}" line got_f="" got_b="" out="" n m
  local re_f="^fotos: ((completas|incompletas) \(([0-9]+) de ([0-9]+)(; [^()]*)?\)|omitidas \([^()]*\)) · $TS_RE\$"
  local re_b="^facturas: (copiadas \([0-9]+\)|sin copiar \([^()]*\)|no se copiaron \([^()]*\)) · $TS_RE\$"
  if [ -z "$f" ]; then echo "fotos: sin dato (esta corrida no recibió el estado de la copia de fotos)"; return 0; fi
  if [ ! -f "$f" ] || [ ! -s "$f" ]; then echo "fotos: sin dato (todavía no hay una copia de fotos registrada)"; return 0; fi
  while IFS= read -r line || [ -n "$line" ]; do
    [ "${#line}" -le 400 ] || continue
    if [ -z "$got_f" ] && [[ "$line" =~ $re_f ]]; then
      n="${BASH_REMATCH[3]}"; m="${BASH_REMATCH[4]}"
      # «completas» only with nothing missing, «incompletas» only with something missing
      case "${BASH_REMATCH[2]}" in
        completas) [ "$n" = "$m" ] || continue ;;
        incompletas) [ "$n" -lt "$m" ] 2>/dev/null || continue ;;
      esac
      got_f="$line"
    elif [ -z "$got_b" ] && [[ "$line" =~ $re_b ]]; then got_b="$line"; fi
  done < "$f"
  if [ -z "$got_f" ]; then echo "fotos: sin dato (el estado de la copia de fotos no tiene la forma esperada)"; return 0; fi
  # a state is the photo copy of the night before: one older than 36 hours (the photo job stopped running, or stopped
  # before writing it) is not passed on as current, nor one dated after this run
  local ts="${got_f##* · }" word secs
  word="${got_f#fotos: }"; word="${word%% *}"
  secs="$(python3 -I -c 'import datetime as d, sys; f = lambda s: d.datetime.strptime(s, "%Y-%m-%dT%H:%M:%SZ"); print(int((f(sys.argv[2]) - f(sys.argv[1])).total_seconds()))' "$ts" "$STARTED")"
  if [ "$secs" -gt $((36 * 3600)) ]; then
    log "aviso: el estado de la copia de fotos tiene $((secs / 3600)) horas ($ts): la fila dice «sin dato»"
    echo "fotos: sin dato (el último estado tiene más de 36 horas: $word, del $ts)"; return 0
  fi
  if [ "$secs" -lt -600 ]; then echo "fotos: sin dato (la hora del estado de la copia de fotos es posterior a esta corrida)"; return 0; fi
  out="$got_f"; [ -z "$got_b" ] || out="$out"$'\n'"$got_b"
  printf '%s\n' "$out"
}
detail_base() {   # the database's line, then the photo copy's
  printf 'base: %s\n%s' "$(printf '%s' "$1" | tr '\n\r' '  ')" "$FOTOS_LINES"
}

report() {  # status detail size file → 0 when recorded (or nothing to record yet), 1 when the database refused it
  [ "$REPORT_OK" = 1 ] || return 0   # a refused or failed login is never tried a second time just to report it
  local esc_detail has=""
  # before migration 0002 there is no record to write: the GitHub run is the record
  has="$(sql -c "select to_regprocedure('canopy.backup_report(text, text, timestamp with time zone, bigint, text, text, jsonb, text)') is not null" 2>/dev/null)" || has=""
  if [ "$has" = f ]; then log "sin la migración 0002 el resultado no se anota en la base: la corrida de GitHub es el registro"; return 0; fi
  esc_detail="$(printf '%s' "$2" | sed "s/'/''/g")"
  if sql -c "select canopy.backup_report('$SOURCE', '$1', '$STARTED', ${3:-null}, '${4:-}', '$RESTORE_RESULT',
          '$(printf '%s' "$COUNTS_JSON" | sed "s/'/''/g")'::jsonb, '$esc_detail')" >/dev/null 2>&1; then return 0; fi
  log "no se pudo anotar el resultado en la base"
  return 1
}
# the photo part's state when it stops before the end: the previous copy is unchanged, this run copied nothing
fotos_stopped() {
  local new="${FOTOS_ESTADO_NUEVO:-$WORK/estado-fotos}" line
  line="fotos: omitidas ($(plain "$1")) · $STARTED"
  mkdir -p "$new" 2>/dev/null || return 0
  if [ -n "${FOTOS_ESTADO_DIR:-}" ] && [ -s "$FOTOS_ESTADO_DIR/manifest.json" ]; then
    cp "$FOTOS_ESTADO_DIR/manifest.json" "$new/manifest.json" 2>/dev/null || true
  fi
  printf '%s\n' "$line" > "$new/estado.txt" 2>/dev/null || true
  log "$line"
}
fail() {
  local rc=$?
  [ "$BASHPID" = "$MAINPID" ] || exit "$rc"   # inside $( … ) or ( … ): the main shell reports it, once
  trap - ERR
  STEP="$(printf '%s' "$STEP" | tr '\n\r' '  ')"
  log "ERROR en el paso: $STEP"
  case "$PART" in
    base|anotar) report failed "$(detail_base "falló en: $STEP")" null "$ROW_FILE" || true ;;
    fotos) fotos_stopped "falló en: $STEP" ;;
  esac
  cleanup
  exit 1
}
trap fail ERR

# Before any connection: CANOPY_DB_URL must be the backup account's (canopy_backup), never the owner's postgres or
# another login, and AGE_RECIPIENTS only public keys. A wrong secret stops the run here, before it connects, with a
# message that names the wrong part. No message shows anything taken from a secret: GitHub hides only a WHOLE
# secret in its logs, never a piece of one.
url_problem() {   # what is wrong with the connection address (nothing when it is right)
  local u="$1" re user pass host port db query
  case "$u" in *[[:space:]]*) echo "tiene un espacio o un salto de línea: péguela otra vez, en una sola línea"; return 0 ;; esac
  re='^postgres(ql)?://([^:@/?#]*)(:([^@/?#]*))?@([^:/?#]+)(:([0-9]+))?/([^?#]*)(\?([^#]*))?$'
  if ! [[ "$u" =~ $re ]]; then
    echo "no tiene la forma postgresql://canopy_backup.‹proyecto›:‹contraseña›@‹servidor›:5432/postgres?sslmode=require"; return 0
  fi
  user="${BASH_REMATCH[2]}"; pass="${BASH_REMATCH[4]}"; host="${BASH_REMATCH[5],,}"; host="${host%.}"; port="${BASH_REMATCH[7]:-5432}"
  db="${BASH_REMATCH[8]}"; query="${BASH_REMATCH[10]}"
  if ! [[ "$user" =~ ^canopy_backup(\.[a-z0-9]+)?$ ]]; then
    if [[ "$user" =~ ^postgres(\.[a-z0-9]+)?$ ]]; then
      echo "la cuenta es postgres, la del dueño, no la de respaldo: cambie «postgres.» (justo después de «postgresql://») por «canopy_backup.»"
    elif [ -z "$user" ]; then
      echo "no trae la cuenta: debe empezar con postgresql://canopy_backup.‹proyecto›:"
    else
      echo "la cuenta no es canopy_backup (no se muestra: podría traer parte de la contraseña): debe empezar con postgresql://canopy_backup.‹proyecto›:"
    fi
    return 0
  fi
  # libpq lets a parameter after the "?" replace the account, password, server, base or role written before it
  local kv
  for kv in ${query//&/ }; do
    case "${kv%%=*}" in
      sslmode) ;;
      *) echo "después del «?» solo puede ir sslmode=require (otro ajuste podría cambiar la cuenta o el servidor)"; return 0 ;;
    esac
  done
  [ -n "$pass" ] || { echo "no trae la contraseña (va entre «canopy_backup.‹proyecto›:» y «@»)"; return 0; }
  case "$pass" in *'['*|*']'*) echo "la contraseña quedó entre corchetes: reemplace [YOUR-PASSWORD] completo, sin dejar ningún corchete"; return 0 ;; esac
  case "$host" in
    *.supabase.co|*.supabase.com) ;;
    *) return 0 ;;   # a local or test server: only the account is checked
  esac
  if [[ "$host" =~ ^db\..*\.supabase\.co$ ]]; then
    echo "es la conexión directa (db.‹proyecto›.supabase.co: solo IPv6, los servidores de GitHub no llegan): use la del Session pooler"; return 0
  fi
  [[ "$host" =~ ^aws-[0-9]+-[a-z0-9-]+\.pooler\.supabase\.com$ ]] \
    || { echo "el servidor no es el del Session pooler (aws-…pooler.supabase.com): cópiela otra vez de Connect, Method: Session pooler"; return 0; }
  [ "$port" = 5432 ] || { echo "el puerto es $port: el del Session pooler es 5432 (6543 es el modo Transaction, que no sirve para respaldos)"; return 0; }
  [[ "$user" =~ ^canopy_backup\.([a-z0-9]{20})$ ]] \
    || { echo "a la cuenta le falta el proyecto: debe ser canopy_backup.‹proyecto›, con el punto"; return 0; }
  local uref="${BASH_REMATCH[1]}"
  if [[ "${SUPABASE_URL:-}" =~ ^https://([a-z0-9]{20})\.supabase\.co/?$ ]] && [ "$uref" != "${BASH_REMATCH[1]}" ]; then
    echo "la cuenta es de otro proyecto que el de SUPABASE_URL (${BASH_REMATCH[1]}): copie la dirección de ese proyecto"; return 0
  fi
  [ "$db" = postgres ] || { echo "al final, antes del «?», debe decir /postgres"; return 0; }
  [[ "$pass" =~ ^[0-9a-f]{64}$ ]] \
    || { echo "la contraseña no es la de 64 caracteres (cifras 0-9 y letras a-f) que muestra supabase/tools/backup-password.sql: cópiela completa otra vez"; return 0; }
  [[ "&$query&" =~ \&sslmode=(require|verify-ca|verify-full)\& ]] || { echo "falta ?sslmode=require al final"; return 0; }
  return 0
}
keys_problem() {   # what is wrong with AGE_RECIPIENTS (nothing when it is right)
  local k n=0
  case "$AGE_RECIPIENTS" in *AGE-SECRET-KEY*) echo "trae una llave PRIVADA (AGE-SECRET-KEY-…): bórrela de este secreto ya; solo van las públicas age1…"; return 0 ;; esac
  for k in $AGE_RECIPIENTS; do
    [[ "$k" =~ ^age1[0-9a-z]{58}$ ]] || { echo "una de las llaves no es una pública age1… de 62 caracteres (no se muestra)"; return 0; }
    n=$((n + 1))
  done
  [ "$n" -ge 1 ] || echo "no trae ninguna llave pública age1…"
  return 0
}
STEP="revisar CANOPY_DB_URL"
PROBLEM="$(url_problem "$CANOPY_DB_URL")"
if [ -n "$PROBLEM" ]; then STEP="revisar el secreto CANOPY_DB_URL: $PROBLEM. No se conectó"; false; fi
KEYS=0
if [ "$PART" != anotar ]; then   # recording a result needs no key
  STEP="revisar AGE_RECIPIENTS"
  PROBLEM="$(keys_problem)"
  if [ -n "$PROBLEM" ]; then STEP="revisar el secreto AGE_RECIPIENTS: $PROBLEM. No se conectó"; false; fi
  for k in $AGE_RECIPIENTS; do KEYS=$((KEYS + 1)); done
  [ "$KEYS" -ge 2 ] || log "aviso: AGE_RECIPIENTS trae una sola llave pública; se recomiendan dos (la del dueño y la de recuperación)"
fi
if [ "${BACKUP_CHECK_ONLY:-}" = url ]; then
  log "secretos en orden: CANOPY_DB_URL con la cuenta canopy_backup, AGE_RECIPIENTS con $KEYS llave(s) pública(s) (sin conectar)"
  cleanup
  exit 0
fi
# the photo part downloads from Supabase's public Storage addresses: without SUPABASE_URL it has nothing to compare
if [ "$PART" = fotos ] && [ -z "${SUPABASE_URL:-}" ]; then
  STEP="copiar fotos: falta la variable SUPABASE_URL (Settings → Secrets and variables → Actions → pestaña Variables)"; false
fi
# the database part's row carries the photo part's last state (read before anything can fail; anotar reads it too, for a
# failed row written before the base part's result is read). Never a reason to stop: an unreadable state is «sin dato»
case "$PART" in
  base|anotar) FOTOS_LINES="$(fotos_lines 2>/dev/null)" || FOTOS_LINES="fotos: sin dato (no se pudo leer el estado de la copia de fotos)" ;;
esac
[ "$PART" != anotar ] || ROW_FILE=

APP_SCHEMAS_SQL="select string_agg(quote_literal(nspname), ',') from pg_namespace where nspname in ('public','canopy','acct')"
COUNT_SQL="select coalesce(jsonb_object_agg(t, n), '{}'::jsonb) from (
  select format('%s.%s', schemaname, relname) as t,
         (xpath('/row/c/text()', query_to_xml(format('select count(*) as c from %I.%I', schemaname, relname), false, true, '')))[1]::text::bigint as n
    from pg_stat_user_tables where schemaname in ('public','canopy','acct')) s"

# per table: "rows:md5 of every row" (the content itself never leaves the database in this check)
FP_SQL="select coalesce(jsonb_object_agg(t, f), '{}'::jsonb) from (
  select format('%s.%s', schemaname, relname) as t,
         (xpath('/row/f/text()', query_to_xml(format('select count(*)::text || '':'' || coalesce(md5(string_agg(x::text, E''\\n'' order by x::text collate \"C\")), ''-'') as f from %I.%I x', schemaname, relname), false, true, '')))[1]::text as f
    from pg_stat_user_tables where schemaname in ('public','canopy','acct')) s"

# Supabase gives anonymous visitors and logins every new table and function in "public" (default privileges). A dump
# only records how each object differs from PostgreSQL's own default, so restoring it with those defaults on would
# open every function (make_owner included) to anonymous visitors. They are switched off while restoring, back on after.
DEFAULTS_OFF="alter default privileges in schema public revoke all on tables from anon, authenticated, service_role;
alter default privileges in schema public revoke all on functions from anon, authenticated, service_role;
alter default privileges in schema public revoke all on sequences from anon, authenticated, service_role;"
DEFAULTS_ON="alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public grant all on functions to anon, authenticated, service_role;
alter default privileges in schema public grant all on sequences to anon, authenticated, service_role;"
# what visitors, logins, the service and the backup account may run, read or write; row security; rules (md5)
PRIV_SQL="select md5(coalesce(string_agg(x, E'\n' order by x collate \"C\"), '')) from (
  select 'f|' || n.nspname || '.' || p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')|' || coalesce(g.rolname, 'PUBLIC') || '|' || a.privilege_type || '|' || p.prosecdef as x
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    cross join lateral aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a left join pg_roles g on g.oid = a.grantee
   where n.nspname in ('public', 'canopy', 'acct') and coalesce(g.rolname, 'PUBLIC') in ('PUBLIC', 'anon', 'authenticated', 'service_role', 'canopy_backup')
     and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
  union all
  select 't|' || n.nspname || '.' || c.relname || '|' || coalesce(g.rolname, 'PUBLIC') || '|' || a.privilege_type
    from pg_class c join pg_namespace n on n.oid = c.relnamespace
    cross join lateral aclexplode(coalesce(c.relacl, acldefault('r', c.relowner))) a left join pg_roles g on g.oid = a.grantee
   where n.nspname in ('public', 'canopy', 'acct') and c.relkind in ('r', 'p', 'v', 'm') and coalesce(g.rolname, 'PUBLIC') in ('PUBLIC', 'anon', 'authenticated', 'service_role', 'canopy_backup')
  union all
  select 's|' || n.nspname || '.' || c.relname || '|' || coalesce(g.rolname, 'PUBLIC') || '|' || a.privilege_type
    from pg_class c join pg_namespace n on n.oid = c.relnamespace
    cross join lateral aclexplode(coalesce(c.relacl, acldefault('s', c.relowner))) a left join pg_roles g on g.oid = a.grantee
   where n.nspname in ('public', 'canopy', 'acct') and c.relkind = 'S' and coalesce(g.rolname, 'PUBLIC') in ('PUBLIC', 'anon', 'authenticated', 'service_role', 'canopy_backup')
  union all
  select 'rls|' || n.nspname || '.' || c.relname || '|' || c.relrowsecurity from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where n.nspname in ('public', 'canopy', 'acct') and c.relkind in ('r', 'p')
  union all
  select 'pol|' || schemaname || '.' || tablename || '|' || policyname || '|' || cmd || '|' || array_to_string(roles, ',') || '|' || permissive
    from pg_policies where schemaname in ('public', 'canopy', 'acct')) q"

STEP="conectar con la base"
log "conectando ($SOURCE)…"
# the first connection: its error (the server's or libpq's own) goes into the step line the summary shows, without the
# password (removed by value, and any 64-hex run with it) and with the usual pooler answers explained
if ! SERVER_VERSION="$(sql -c 'show server_version' 2> "$WORK/conectar.err")"; then
  PW_IN_URL=""; [[ "$CANOPY_DB_URL" =~ ^postgres(ql)?://[^:@/?#]*:([^@/?#]*)@ ]] && PW_IN_URL="${BASH_REMATCH[2]}"
  CAUSE="$( { grep -E 'FATAL|error|ERROR' "$WORK/conectar.err" || true; } | tail -1 | sed -E 's/^psql: error: //; s/^connection to server at //')"
  [ -n "$PW_IN_URL" ] && CAUSE="${CAUSE//"$PW_IN_URL"/‹contraseña›}"
  CAUSE="$(printf '%s' "$CAUSE" | sed -E 's/[0-9a-f]{64}/‹contraseña›/g' | cut -c1-300)"
  case "$CAUSE" in
    *'password authentication failed for user "canopy_backup"'*)
      HINT="la contraseña del secreto no es la de canopy_backup (o el pooler aún tiene la anterior: hasta un día): docs/RESPALDOS.md, paso 3.4, punto 3, y arme el secreto otra vez" ;;
    *'password authentication failed for user'*)
      HINT="el secreto entra con otra cuenta: debe empezar con postgresql://canopy_backup." ;;
    *'user not found in the database'*|*'rolcanlogin'*)
      HINT="la cuenta canopy_backup no existe o aún no puede entrar: paso 2 (backup-account.sql) y paso 3.4 (backup-password.sql)" ;;
    *'Tenant or user not found'*|*'ENOTFOUND'*|*'ENOIDENTIFIER'*)
      HINT="el proyecto de la cuenta (lo que sigue a canopy_backup.) no es el de este servidor: copie la dirección de Connect otra vez" ;;
    *'too many authentication failures'*|*'ECIRCUITBREAKER'*)
      HINT="el pooler bloqueó este servidor de GitHub unos minutos por intentos fallidos: corrija el secreto y espere 5 minutos" ;;
    *) HINT="" ;;
  esac
  STEP="conectar con la base: ${CAUSE:-sin detalle}${HINT:+. $HINT}. No se copió nada"; rm -f "$WORK/conectar.err"; false
fi
rm -f "$WORK/conectar.err"
WHO="$(sql -c 'select current_user')"
if [ "$WHO" != canopy_backup ]; then STEP="conectar con la base: entró la cuenta $WHO, no canopy_backup. No se copió nada"; false; fi
# the connection check records nothing, not even a failure; the photo part writes nothing in the database
if [ "${BACKUP_CHECK_ONLY:-}" != 1 ] && [ "$PART" != fotos ]; then REPORT_OK=1; fi
if [ "$PART" = base ]; then   # (the connection check runs as base)
CLIENT_MAJOR="$(pg_dump --version | grep -Eo '[0-9]+' | head -1)"
SERVER_MAJOR="${SERVER_VERSION%%.*}"
if [ "$CLIENT_MAJOR" -lt "$SERVER_MAJOR" ]; then
  STEP="pg_dump $CLIENT_MAJOR es más viejo que el servidor $SERVER_MAJOR: actualice postgresql-client"; false
fi
STEP="leer los esquemas"
SCHEMAS="$(sql -c "select string_agg(nspname, ' ') from pg_namespace where nspname in ('public','canopy','acct')")"
# the old account (supabase/tools/backup-account.sql version 1) could read the logins too: say so, keep going (the
# query itself failing stops the run like any other)
STEP="revisar la cuenta canopy_backup"
READS_LOGINS="$(sql -c "select pg_has_role('pg_read_all_data', 'member')
                     or coalesce((select has_schema_privilege(n.oid, 'usage') and has_table_privilege(c.oid, 'select')
                                    from pg_class c join pg_namespace n on n.oid = c.relnamespace
                                   where n.nspname = 'auth' and c.relname = 'users'), false)")"
[ "$READS_LOGINS" = "f" ] \
  || log "aviso: la cuenta de respaldo todavía puede leer las cuentas de acceso: ejecute otra vez supabase/tools/backup-account.sql"
fi

if [ "${BACKUP_CHECK_ONLY:-}" = 1 ]; then   # the connection check: the account's rights, then stop (nothing copied or recorded)
  STEP="revisar los permisos de canopy_backup"
  RIGHTS="$(sql -c "select (select rolsuper from pg_roles where rolname = current_user)
      || '|' || count(*) filter (where has_table_privilege(c.oid, 'select'))
      || '|' || count(*)
      || '|' || count(*) filter (where has_table_privilege(c.oid, 'insert, update, delete, truncate'))
      || '|' || coalesce((select has_table_privilege(x.oid, 'select') from pg_class x join pg_namespace y on y.oid = x.relnamespace
                           where y.nspname = 'storage' and x.relname = 'objects'), false)
    from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where n.nspname in ('public', 'canopy', 'acct') and c.relkind in ('r', 'p')")"
  IFS='|' read -r R_SUPER R_READ R_TOTAL R_WRITE R_PHOTOS <<< "$RIGHTS"
  if [ "$R_SUPER" != false ] || [ "$R_WRITE" != 0 ]; then
    STEP="revisar los permisos: canopy_backup puede cambiar $R_WRITE tablas del café (o es superusuario); ejecute otra vez supabase/tools/backup-account.sql"; false
  fi
  if [ "$R_READ" != "$R_TOTAL" ]; then
    STEP="revisar los permisos: canopy_backup lee $R_READ de $R_TOTAL tablas del café; ejecute otra vez supabase/tools/backup-account.sql"; false
  fi
  [ "$R_PHOTOS" = true ] || log "aviso: canopy_backup no puede leer la lista de fotos (storage.objects): ejecute otra vez supabase/tools/backup-account.sql"
  log "conexión verificada: entró canopy_backup (PostgreSQL $SERVER_VERSION); lee $R_READ de $R_TOTAL tablas del café y no puede cambiar ninguna. No se copió nada"
  cleanup
  exit 0
fi

# ---- BACKUP_PART=anotar: record the database copy the base part kept aside, now that the workflow stored its file ----
if [ "$PART" = anotar ]; then
  STEP="anotar el resultado: falta BACKUP_ANOTAR_DESPUES"
  [ -n "${BACKUP_ANOTAR_DESPUES:-}" ] || false
  STEP="anotar el resultado: no llegó el resultado de la copia de la base"
  [ -s "$BACKUP_ANOTAR_DESPUES" ] || false
  STEP="anotar el resultado: el resultado de la copia de la base no se pudo leer"
  # what the base part wrote: one value per line, the detail and the counts as JSON strings
  KEPT="$(python3 -I - "$BACKUP_ANOTAR_DESPUES" <<'PY'
import json, sys
d = json.load(open(sys.argv[1], encoding='utf-8'))
for k in ('started', 'name', 'size', 'restore', 'offsite'):
    v = str(d[k]); assert '\n' not in v
    print(v)
print(json.dumps(d['counts']))
print(json.dumps(d['detail']))
print(json.dumps(d['fotos']))
PY
)"
  { IFS= read -r STARTED; IFS= read -r NAME; IFS= read -r SIZE; IFS= read -r RESTORE_RESULT; IFS= read -r OFFSITE
    IFS= read -r COUNTS_JSON; IFS= read -r DETAIL_JSON; IFS= read -r FOTOS_JSON; } <<< "$KEPT"
  DETAIL="$(python3 -I -c 'import json, sys; print(json.loads(sys.argv[1]), end="")' "$DETAIL_JSON")"
  FOTOS_LINES="$(python3 -I -c 'import json, sys; print(json.loads(sys.argv[1]), end="")' "$FOTOS_JSON")"
  [[ "$SIZE" =~ ^[0-9]+$ ]] && [[ "$STARTED" =~ ^$TS_RE$ ]] && [[ "$NAME" =~ ^canopy-respaldo-[0-9]{8}-[0-9]{4}Z$ ]] \
    && [[ "$RESTORE_RESULT" =~ ^(passed|skipped)$ ]] || { STEP="anotar el resultado: el resultado guardado no tiene la forma esperada"; false; }
  ROW_FILE="$NAME"
  if [ "${COPIA_GUARDADA:-}" = success ] || [ "$OFFSITE" = 1 ]; then
    STEP="anotar el resultado en la base"
    report ok "$DETAIL" "$SIZE" "$NAME.tar.age" || false
    trap - ERR
    log "anotado: ${DETAIL%%$'\n'*}"
    cleanup
    exit 0
  fi
  STEP="guardar la copia cifrada: GitHub no guardó el archivo de esta corrida (${COPIA_GUARDADA:-sin dato}) y no hay almacenamiento externo: no queda ninguna copia de esta noche"
  false
fi

# ---- BACKUP_PART=fotos: the photos, apart from the database ------------------------------------------------------------
if [ "$PART" = fotos ]; then
  STATE_OLD="${FOTOS_ESTADO_DIR:-}"
  STATE_NEW="${FOTOS_ESTADO_NUEVO:-$WORK/estado-fotos}"
  RENOVAR="${FOTOS_RENOVAR_DIAS:-7}"
  STEP="copiar fotos: FOTOS_RENOVAR_DIAS debe ser un número de días (0 a 13)"
  [[ "$RENOVAR" =~ ^[0-9]{1,2}$ ]] && [ "$RENOVAR" -le 13 ] || false
  MAXS="${FOTOS_SEGUNDOS_MAX:-1200}"
  STEP="copiar fotos: FOTOS_SEGUNDOS_MAX debe ser un número de segundos (1 a 1500)"
  [[ "$MAXS" =~ ^[0-9]{1,4}$ ]] && [ "$MAXS" -ge 1 ] && [ "$MAXS" -le 1500 ] || false
  # 1) what Storage holds, read through the database: names, sizes and ETags (nothing is downloaded for this)
  STEP="leer la lista de fotos (storage.objects)"
  : > "$WORK/fotos-lista.jsonl"
  for b in $BUCKETS; do
    [[ "$b" =~ ^[a-z0-9][a-z0-9._-]{0,62}$ ]] || { STEP="leer la lista de fotos: el nombre de depósito «$(plain "$b")» no es válido"; false; }
    sql -c "select coalesce(jsonb_agg(jsonb_build_object('b', bucket_id, 'n', name, 's', metadata ->> 'size', 'e', metadata ->> 'eTag')
                                      order by name collate \"C\"), '[]'::jsonb)
              from storage.objects where bucket_id = '$b' and name not like '%/.emptyFolderPlaceholder'" >> "$WORK/fotos-lista.jsonl"
  done
  # 2) download what the previous copy does not hold, check every file, write the manifest of the whole copy
  STEP="copiar fotos (Storage)"
  mkdir -p "$PACK/storage"
  python3 -I - "$WORK/fotos-lista.jsonl" "${STATE_OLD:+$STATE_OLD/manifest.json}" "$PACK" "${SUPABASE_URL%/}" "$STARTED" "$RENOVAR" \
               "$NAME.tar.age" "$WORK/fotos-linea.txt" "$MAXS" <<'PY'
import collections, datetime as dt, hashlib, http.client, json, os, re, sys, time, urllib.error, urllib.parse, urllib.request
listing, prev_path, pack, base, started, renovar, archive, line_out, max_secs = sys.argv[1:10]
renovar, max_secs, t0 = int(renovar), int(max_secs), time.monotonic()
GONE = 'ya no está en Storage'
now = dt.datetime.strptime(started, '%Y-%m-%dT%H:%M:%SZ').replace(tzinfo=dt.timezone.utc)
HEX32 = re.compile(r'^[0-9a-f]{32}$')

def say(msg): print(msg, flush=True)
def plain(s): return re.sub(r'[()\n\r\t]', ' ', str(s))[:120]
def norm_etag(e):
    if not isinstance(e, str): return ''
    e = e.strip()
    if e.startswith('W/'): e = e[2:]
    return e.strip('"').lower()
def age_days(stamp):
    try: return (now - dt.datetime.strptime(stamp, '%Y-%m-%dT%H:%M:%SZ').replace(tzinfo=dt.timezone.utc)).total_seconds() / 86400
    except (TypeError, ValueError): return None

listed = []
for line in open(listing, encoding='utf-8'):
    if line.strip():
        listed.extend(json.loads(line))
# the previous copy: only entries of the expected shape; anything unreadable means «copy everything again»
prev, older, prev_names = {}, {}, set()
if prev_path and os.path.isfile(prev_path):
    try:
        pm = json.load(open(prev_path, encoding='utf-8'))
        def ok_entry(e):
            return (isinstance(e, dict) and all(isinstance(e.get(k), str) and e.get(k) for k in ('bucket', 'nombre', 'etag', 'sha256', 'archivo', 'fecha'))
                    and isinstance(e.get('tamano'), int) and re.fullmatch(r'canopy-fotos-\d{8}-\d{4}(\d\d)?Z\.tar\.age', e['archivo']) is not None)
        for e in pm.get('objetos', []):
            if ok_entry(e): prev[(e['bucket'], e['nombre'])] = e
        prev_names = set(prev)
        for f in pm.get('faltan', []):
            a = f.get('anterior') if isinstance(f, dict) else None
            if ok_entry(a): older[(a['bucket'], a['nombre'])] = a
            # what Storage listed that night (a photo already reported gone is not counted again)
            if isinstance(f, dict) and isinstance(f.get('bucket'), str) and isinstance(f.get('nombre'), str) and f.get('motivo') != GONE:
                prev_names.add((f['bucket'], f['nombre']))
    except (ValueError, AttributeError, TypeError) as ex:
        say(f'aviso: el estado de la copia anterior de fotos no se pudo leer ({type(ex).__name__}): se copian todas')
        prev, older, prev_names = {}, {}, set()
    if archive in {e['archivo'] for e in list(prev.values()) + list(older.values())}:
        say('aviso: la copia anterior tiene el mismo nombre de archivo que esta: se copian todas')   # never a broken chain
        prev, older, prev_names = {}, {}, set()

STOP_CODES = {401, 402, 403, 429}
objetos, faltan = [], []
new = carried = 0
in_a_row, stopped = 0, None
for o in listed:
    b, n = o.get('b'), o.get('n')
    size = int(o['s']) if isinstance(o.get('s'), str) and o['s'].isdigit() else None
    etag = norm_etag(o.get('e'))
    p = prev.get((b, n))
    # 2a) already in the copy: same name, same size, same ETag, in a file of the last FOTOS_RENOVAR_DIAS days
    if p and size is not None and etag and p['tamano'] == size and p['etag'] == etag:
        a = age_days(p['fecha'])
        if a is not None and 0 <= a < renovar:
            objetos.append(p); carried += 1; continue
    anterior = p or older.get((b, n))
    def missing(reason):
        faltan.append({'bucket': b, 'nombre': n, 'tamano': size, 'etag': etag or None, 'motivo': reason, 'anterior': anterior})
    if not isinstance(n, str) or not n or n.startswith('/') or '\\' in n or '\x00' in n or any(s in ('', '.', '..') for s in n.split('/')):
        missing('nombre no válido'); continue
    if size is None:
        missing('sin tamaño en Storage'); continue
    if stopped:
        missing(f'no se intentó: el servicio respondió {stopped}'); continue
    if time.monotonic() - t0 > max_secs:   # the job must still write its state and end before GitHub stops it
        missing('no se intentó: tiempo agotado'); continue
    # 2b) download (a refusal of the service is not retried; a dropped connection or a 5xx is, twice)
    url = f"{base}/storage/v1/object/public/{urllib.parse.quote(b, safe='')}/{urllib.parse.quote(n)}"
    body, code, hdr = None, None, ''
    for attempt in range(3):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers={'User-Agent': 'canopy-respaldo'}), timeout=60) as r:
                code, hdr, body = r.status, r.headers.get('ETag') or '', r.read()
            break
        except urllib.error.HTTPError as ex:
            code = ex.code
            if code < 500: break
            ex.close()
        except (urllib.error.URLError, OSError, http.client.HTTPException):   # also a body cut off half way
            code, body = 'sin respuesta', None
        if attempt < 2: time.sleep(2 * (attempt + 1))
    refused = code in STOP_CODES or code == 'sin respuesta' or (isinstance(code, int) and code >= 500)
    in_a_row = in_a_row + 1 if refused else 0
    if in_a_row >= 3:
        stopped = f'HTTP {code}' if isinstance(code, int) else code   # the service refuses: stop asking
    # 2c) the check: answer 200, Storage's size, the same object (ETag), and the content's md5 whenever the ETag is one
    if code != 200 or body is None:
        missing(f'HTTP {code}' if isinstance(code, int) else str(code)); continue
    if len(body) != size:
        missing(f'llegó con {len(body)} bytes en vez de {size}'); continue
    md5 = hashlib.md5(body).hexdigest()
    got = norm_etag(hdr)
    if etag and got and got != etag:
        missing('Storage entregó otra versión [ETag distinto]'); continue
    if HEX32.match(etag or '') and md5 != etag:   # also when the answer's ETag header agrees: the bytes decide
        missing('el contenido no coincide con su ETag'); continue
    how = 'md5' if md5 == etag else ('etag' if etag and got else 'tamaño')
    dest = os.path.join(pack, 'storage', b, *n.split('/'))
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    with open(dest, 'wb') as fh: fh.write(body)
    objetos.append({'bucket': b, 'nombre': n, 'tamano': size, 'etag': etag or None, 'sha256': hashlib.sha256(body).hexdigest(),
                    'archivo': archive, 'fecha': started, 'comprobada': how})
    new += 1   # (an entry without an ETag is never skipped: it is downloaded again on the next run)

# 2d) photos of the previous copy that Storage no longer lists: a few are dropped from the copy (they stay in the older
#     photo files); many at once (the count drops by 3 or more and by a fifth or more) or all is never «completas»: that
#     night they count as missing, each with its previous copy, so restoring that night's copy brings them back (and the
#     night after, the copy follows Storage)
listed_names = {(o.get('b'), o.get('n')) for o in listed}
gone = sorted(prev_names - listed_names, key=lambda k: (str(k[0]), str(k[1])))
drop = len(prev_names) - len(listed)
alarm = bool(prev_names) and (not listed or (drop >= 3 and drop * 5 >= len(prev_names)))
if alarm:
    for b, n in gone:
        a = prev.get((b, n)) or older.get((b, n))
        if a:
            faltan.append({'bucket': b, 'nombre': n, 'tamano': a['tamano'], 'etag': a['etag'], 'motivo': GONE, 'anterior': a})
    say(f'aviso: desaparecieron de Storage {len(gone)} de las {len(prev_names)} fotos de la copia anterior: si no fue a propósito, '
        'restáurelas con restore-fotos.sh [docs/RESPALDOS.md, Fotos de otra fecha]')
elif gone:
    say(f'aviso: {len(gone)} fotos ya no están en Storage desde la copia anterior (siguen en los archivos de fotos anteriores)')
n_gone = sum(1 for f in faltan if f['motivo'] == GONE)
total, have = len(listed) + n_gone, len(objetos)
assert have + len(faltan) == total
json.dump({'version': 1, 'archivo': archive, 'creado': started, 'renovar_dias': renovar,
           'objetos': sorted(objetos, key=lambda e: (e['bucket'], e['nombre'])),
           'faltan': sorted(faltan, key=lambda e: (str(e['bucket']), str(e['nombre'])))},
          open(os.path.join(pack, 'manifest.json'), 'w', encoding='utf-8'), indent=1, ensure_ascii=False)
for f in faltan[:10]:
    say(f"aviso: falta {f['bucket']}/{f['nombre']} ({plain(f['motivo'])})")
if len(faltan) > 10: say(f'aviso: y {len(faltan) - 10} más')
if any(f['motivo'] == 'no se intentó: tiempo agotado' for f in faltan):
    say(f'aviso: las descargas se detuvieron a los {max_secs} segundos [FOTOS_SEGUNDOS_MAX]: las que faltan se piden la próxima noche')
weak = sum(1 for e in objetos if e.get('comprobada') == 'tamaño' and e.get('archivo') == archive)
if weak: say(f'aviso: {weak} fotos se comprobaron solo por su tamaño (Storage no dio su ETag)')
if not faltan:
    extra = f'{new} nuevas, {carried} ya copiadas' if total else 'depósito vacío'
    line = f'fotos: completas ({have} de {total}; {extra}) · {started}'
    if total == 0: say('aviso: el depósito de fotos no tiene ningún archivo')
else:
    top = GONE if n_gone else collections.Counter(plain(f['motivo']) for f in faltan).most_common(1)[0][0]
    line = f'fotos: incompletas ({have} de {total}; faltan {len(faltan)}: {top}) · {started}'
open(line_out, 'w', encoding='utf-8').write(line + '\n')
PY
  FOTOS_LINE="$(cat "$WORK/fotos-linea.txt")"
  # 3) the private files (expense receipts), with Storage's S3 keys only; never the reason this part says «completas».
  #    Each one goes into the manifest with its sha256 (restore-fotos.sh brings them back and checks them); a bucket not
  #    copied tonight keeps the previous copy's entries, which name the older photo file that holds them
  STEP="copiar facturas (Storage privado)"
  PRIVATE="${PRIVATE_BUCKETS:-expense-receipts}"
  FACT_LINE=""; FACT_FAILED=0; COPIED=""; CARRIED=""
  if [ -n "${STORAGE_S3_KEY_ID:-}" ] && [ -n "${STORAGE_S3_SECRET:-}" ] && [ -n "${STORAGE_S3_ENDPOINT:-}" ]; then
    export RCLONE_CONFIG_SUPASTORE_TYPE=s3 RCLONE_CONFIG_SUPASTORE_PROVIDER=Other
    export RCLONE_CONFIG_SUPASTORE_ENDPOINT="$STORAGE_S3_ENDPOINT" RCLONE_CONFIG_SUPASTORE_REGION="${STORAGE_S3_REGION:-us-east-1}"
    export RCLONE_CONFIG_SUPASTORE_ACCESS_KEY_ID="$STORAGE_S3_KEY_ID" RCLONE_CONFIG_SUPASTORE_SECRET_ACCESS_KEY="$STORAGE_S3_SECRET"
    export RCLONE_CONFIG_SUPASTORE_FORCE_PATH_STYLE=true
    nf=0
    for b in $PRIVATE; do
      [[ "$b" =~ ^[a-z0-9][a-z0-9._-]{0,62}$ ]] || { STEP="copiar facturas: el nombre de depósito «$(plain "$b")» no es válido"; false; }
      mkdir -p "$PACK/storage/$b"
      if rclone copy "supastore:$b" "$PACK/storage/$b" --quiet; then
        nf=$((nf + $(find "$PACK/storage/$b" -type f | wc -l))); COPIED="$COPIED $b"
      else
        FACT_FAILED=1; CARRIED="$CARRIED $b"; rm -rf "${PACK:?}/storage/$b"   # half a bucket is never packed
        log "aviso: no se pudieron copiar los archivos de $b (rclone)"
      fi
    done
    if [ "$FACT_FAILED" = 1 ]; then FACT_LINE="facturas: no se copiaron (falló la copia por S3) · $STARTED"
    else FACT_LINE="facturas: copiadas ($nf) · $STARTED"; fi
  else
    nf=0
    for b in $PRIVATE; do
      [[ "$b" =~ ^[a-z0-9][a-z0-9._-]{0,62}$ ]] || continue
      c="$(sql -c "select count(*) from storage.objects where bucket_id = '$b'")"
      nf=$((nf + c)); CARRIED="$CARRIED $b"
    done
    if [ "$nf" != 0 ]; then
      log "aviso: $nf archivos de $PRIVATE NO se copiaron (faltan las llaves S3 de Storage, docs/RESPALDOS.md)"
      FACT_LINE="facturas: sin copiar ($nf; faltan las llaves S3) · $STARTED"
    fi
  fi
  STEP="anotar las facturas en la lista de la copia"
  python3 -I - "$PACK" "${STATE_OLD:+$STATE_OLD/manifest.json}" "$NAME.tar.age" "$STARTED" "$COPIED" "$CARRIED" <<'PY'
import hashlib, json, os, re, sys
pack, prev_path, archive, started, copied, carried = sys.argv[1:7]
copied, carried = copied.split(), carried.split()
mpath = os.path.join(pack, 'manifest.json')
m = json.load(open(mpath, encoding='utf-8'))
priv = []
for b in copied:
    root = os.path.join(pack, 'storage', b)
    for d, _, names in os.walk(root):
        for n in names:
            body = open(os.path.join(d, n), 'rb').read()
            priv.append({'bucket': b, 'nombre': os.path.relpath(os.path.join(d, n), root).replace(os.sep, '/'), 'tamano': len(body),
                         'sha256': hashlib.sha256(body).hexdigest(), 'archivo': archive, 'fecha': started})
kept = 0
if carried and prev_path and os.path.isfile(prev_path):
    try:
        old = json.load(open(prev_path, encoding='utf-8')).get('privados', [])
    except (ValueError, AttributeError):
        old = []
    for e in old if isinstance(old, list) else []:
        if (isinstance(e, dict) and e.get('bucket') in carried and isinstance(e.get('tamano'), int)
                and all(isinstance(e.get(k), str) and e.get(k) for k in ('nombre', 'sha256', 'archivo', 'fecha'))
                and re.fullmatch(r'canopy-fotos-\d{8}-\d{4}(\d\d)?Z\.tar\.age', e['archivo']) and e['archivo'] != archive):
            priv.append(e); kept += 1
m['privados'] = sorted(priv, key=lambda e: (e['bucket'], e['nombre']))
json.dump(m, open(mpath, 'w', encoding='utf-8'), indent=1, ensure_ascii=False)
if kept:
    print(f'aviso: {kept} facturas de una copia anterior siguen en la lista (esta noche no se copiaron)', flush=True)
PY
  # 4) pack and encrypt the new files with the manifest of the whole copy, then upload
  STEP="empaquetar y cifrar las fotos"
  RECIPS=(); for k in $AGE_RECIPIENTS; do RECIPS+=(-r "$k"); done
  tar -C "$WORK" -cf - "$NAME" | age "${RECIPS[@]}" -o "$WORK/$NAME.tar.age"
  cp "$PACK/manifest.json" "$WORK/manifest.json"
  rm -rf "$PACK"
  ( cd "$WORK" && sha256sum "$NAME.tar.age" > "$NAME.tar.age.sha256" )
  SIZE="$(stat -c %s "$WORK/$NAME.tar.age" 2>/dev/null || stat -f %z "$WORK/$NAME.tar.age")"
  STEP="subir la copia cifrada de las fotos"
  YEAR="${STAMP:0:4}"; MONTH="${STAMP:4:2}"
  if [ -n "${RCLONE_REMOTE:-}" ]; then
    rclone copyto "$WORK/$NAME.tar.age" "$RCLONE_REMOTE/$YEAR/$MONTH/$NAME.tar.age"
    rclone copyto "$WORK/$NAME.tar.age.sha256" "$RCLONE_REMOTE/$YEAR/$MONTH/$NAME.tar.age.sha256"
  fi
  if [ -n "${UPLOAD_DIR:-}" ]; then
    mkdir -p "$UPLOAD_DIR/$YEAR/$MONTH"
    cp "$WORK/$NAME.tar.age" "$WORK/$NAME.tar.age.sha256" "$UPLOAD_DIR/$YEAR/$MONTH/"
  fi
  if [ -z "${RCLONE_REMOTE:-}" ] && [ -z "${UPLOAD_DIR:-}" ]; then
    log "sin destino (RCLONE_REMOTE/UPLOAD_DIR): la copia queda en $WORK"
  fi
  # 5) the state the next photo copy starts from, and the line the next database row carries
  STEP="guardar el estado de la copia de fotos"
  mkdir -p "$STATE_NEW"
  cp "$WORK/manifest.json" "$STATE_NEW/manifest.json"
  { printf '%s\n' "$FOTOS_LINE"; [ -z "$FACT_LINE" ] || printf '%s\n' "$FACT_LINE"; } > "$STATE_NEW/estado.txt"
  trap - ERR
  log "$FOTOS_LINE"
  [ -z "$FACT_LINE" ] || log "$FACT_LINE"
  log "listo: $NAME.tar.age ($SIZE bytes)"
  cleanup
  case "$FOTOS_LINE" in "fotos: completas "*) [ "$FACT_FAILED" = 0 ] && exit 0 ;; esac
  exit 1
fi

# ---- BACKUP_PART=base: the database, on its own -------------------------------------------------------------------
STEP="contar filas (antes)"
sql -c "$COUNT_SQL" > "$PACK/counts-before.json"
sql -c "$FP_SQL" > "$PACK/fingerprints-before.json"

STEP="volcar la base (pg_dump)"
log "volcando esquemas: $SCHEMAS"
SCHEMA_ARGS=(); for s in $SCHEMAS; do SCHEMA_ARGS+=(--schema="$s"); done
pg_dump "$CANOPY_DB_URL" --format=custom --no-owner --compress=6 "${SCHEMA_ARGS[@]}" --file="$PACK/app.dump"
pg_dump "$CANOPY_DB_URL" --schema-only --no-owner "${SCHEMA_ARGS[@]}" --file="$PACK/schema.sql"

STEP="contar filas (después)"
sql -c "$COUNT_SQL" > "$PACK/counts-after.json"
sql -c "$FP_SQL" > "$PACK/fingerprints-after.json"
sql -c "$PRIV_SQL" > "$PACK/privileges.md5"
COUNTS_JSON="$(cat "$PACK/counts-after.json")"

if [ -n "${RESTORE_TEST_URL:-}" ]; then
  STEP="prueba de restauración"
  log "probando la restauración en una base desechable…"
  TESTDB="canopy_restore_test_$$"
  psql -X -q "$RESTORE_TEST_URL" -c "drop database if exists $TESTDB" -c "create database $TESTDB" >/dev/null
  TURL="$(python3 - "$RESTORE_TEST_URL" "$TESTDB" <<'PY'
import sys, urllib.parse as u
p = u.urlsplit(sys.argv[1]); print(u.urlunsplit(p._replace(path='/' + sys.argv[2])))
PY
)"
  psql -X -q -v ON_ERROR_STOP=1 "$TURL" -f "$HERE/restore-stub.sql" >/dev/null
  # Supabase keeps default rights for its own admin role in public (ALTER DEFAULT PRIVILEGES FOR ROLE
  # supabase_admin): that role is not on a throw-away server and postgres may not act for it on Supabase, so only
  # postgres's own default rights are restored
  pg_restore -l "$PACK/app.dump" | grep -v -E 'SCHEMA - public |COMMENT - SCHEMA public ' | awk '!(/ DEFAULT ACL / && $NF != "postgres")' > "$WORK/toc.list"
  psql -X -q -v ON_ERROR_STOP=1 "$TURL" -c "$DEFAULTS_OFF" >/dev/null
  pg_restore --no-owner --exit-on-error -L "$WORK/toc.list" -d "$TURL" "$PACK/app.dump"
  psql -X -q -v ON_ERROR_STOP=1 "$TURL" -c "$DEFAULTS_ON" >/dev/null
  psql -X -q -At "$TURL" -c "$COUNT_SQL" > "$PACK/counts-restored.json"
  if [ "$(psql -X -q -At "$TURL" -c "$PRIV_SQL")" != "$(cat "$PACK/privileges.md5")" ]; then
    psql -X -q "$RESTORE_TEST_URL" -c "drop database if exists $TESTDB" >/dev/null || true
    STEP="prueba de restauración: los permisos restaurados no son los de la base"; false
  fi
  psql -X -q -At "$TURL" -c "$FP_SQL" > "$PACK/fingerprints-restored.json"
  if python3 - "$PACK/counts-before.json" "$PACK/counts-after.json" "$PACK/counts-restored.json" \
               "$PACK/fingerprints-before.json" "$PACK/fingerprints-after.json" "$PACK/fingerprints-restored.json" <<'PY' > "$WORK/restauracion.txt"
import json, sys
b, a, r, fb, fa, fr = (json.load(open(f)) for f in sys.argv[1:7])
bad = [t for t in a if not (min(b.get(t, 0), a[t]) <= r.get(t, -1) <= max(b.get(t, 0), a[t]))]
missing = [t for t in a if t not in r]
# a table nobody wrote to during the copy must come back with exactly the same content
quiet = [t for t in fa if fb.get(t) == fa[t]]
changed = [t for t in quiet if fr.get(t) != fa[t]]
busy = sorted(set(fa) - set(quiet))
if bad or missing or changed:
    print('tablas que no coinciden:', ', '.join(sorted(set(bad + missing + changed))[:20])); sys.exit(1)
print(f'restauración verificada: {len(r)} tablas, {sum(r.values())} filas; contenido idéntico en {len(quiet)} tablas'
      + (f'; {len(busy)} con movimiento durante la copia (filas dentro del rango): {", ".join(busy[:10])}' if busy else ''))
PY
  then RESTORE_RESULT="passed"; else RESTORE_RESULT="failed"; fi
  RESTORE_LINE="$(cat "$WORK/restauracion.txt")"
  [ -z "$RESTORE_LINE" ] || log "$RESTORE_LINE"
  psql -X -q "$RESTORE_TEST_URL" -c "drop database if exists $TESTDB" >/dev/null || true
  if [ "$RESTORE_RESULT" = "failed" ]; then STEP="prueba de restauración: las filas no coinciden"; false; fi
fi

STEP="empaquetar y cifrar"
python3 - "$PACK" "$STARTED" "$SERVER_VERSION" "$(pg_dump --version)" "$RESTORE_RESULT" "$SOURCE" <<'PY'
import hashlib, json, os, sys
pack, started, server, client, restore, source = sys.argv[1:7]
files = {}
for root, _, names in os.walk(pack):
    for n in names:
        p = os.path.join(root, n); rel = os.path.relpath(p, pack)
        files[rel] = hashlib.sha256(open(p, 'rb').read()).hexdigest()
load = lambda n: json.load(open(os.path.join(pack, n)))
if restore == 'passed':
    # what the dump holds, measured on its restored copy: every table's rows and content, also a table that was
    # written to during the copy (its count after the copy is not the dump's)
    counts, fps = load('counts-restored.json'), load('fingerprints-restored.json')
else:
    # no restore test: the rows after the copy, and the content of the tables nobody wrote to during it
    fb, fa = load('fingerprints-before.json'), load('fingerprints-after.json')
    counts, fps = load('counts-after.json'), {t: f for t, f in fa.items() if fb.get(t) == f}
json.dump({'started_at': started, 'server_version': server, 'pg_dump': client, 'restore_test': restore,
           'source': source, 'row_counts': counts,
           'fingerprints': fps,
           'privileges_md5': open(os.path.join(pack, 'privileges.md5')).read().strip(),
           'files': files}, open(os.path.join(pack, 'manifest.json'), 'w'), indent=1)
PY
RECIPS=(); for k in $AGE_RECIPIENTS; do RECIPS+=(-r "$k"); done
tar -C "$WORK" -cf - "$NAME" | age "${RECIPS[@]}" -o "$WORK/$NAME.tar.age"
rm -rf "$PACK"
( cd "$WORK" && sha256sum "$NAME.tar.age" > "$NAME.tar.age.sha256" )
SIZE="$(stat -c %s "$WORK/$NAME.tar.age" 2>/dev/null || stat -f %z "$WORK/$NAME.tar.age")"

STEP="subir la copia cifrada"
YEAR="${STAMP:0:4}"; MONTH="${STAMP:4:2}"
OFFSITE=0
if [ -n "${RCLONE_REMOTE:-}" ]; then
  rclone copyto "$WORK/$NAME.tar.age" "$RCLONE_REMOTE/$YEAR/$MONTH/$NAME.tar.age"
  rclone copyto "$WORK/$NAME.tar.age.sha256" "$RCLONE_REMOTE/$YEAR/$MONTH/$NAME.tar.age.sha256"
  OFFSITE=1
fi
if [ -n "${UPLOAD_DIR:-}" ]; then   # also (or only) a folder: e.g. the GitHub run keeps it as a downloadable file
  mkdir -p "$UPLOAD_DIR/$YEAR/$MONTH"
  cp "$WORK/$NAME.tar.age" "$WORK/$NAME.tar.age.sha256" "$UPLOAD_DIR/$YEAR/$MONTH/"
fi
if [ -z "${RCLONE_REMOTE:-}" ] && [ -z "${UPLOAD_DIR:-}" ]; then
  log "sin destino (RCLONE_REMOTE/UPLOAD_DIR): la copia queda en $WORK"
fi

STEP="anotar el resultado"
if [ "$RESTORE_RESULT" = passed ]; then BASE_LINE="verificada ($(plain "${RESTORE_LINE#restauración verificada: }"))"
else BASE_LINE="copiada sin prueba de restauración"; fi
DETAIL="$(detail_base "$BASE_LINE")"
log "base: $BASE_LINE"
while IFS= read -r l; do [ -z "$l" ] || log "la fila lleva también: $l"; done <<< "$FOTOS_LINES"
if [ -n "${BACKUP_ANOTAR_DESPUES:-}" ]; then
  # recorded by BACKUP_PART=anotar once the workflow has stored the file (a failure above was recorded already)
  python3 -I - "$BACKUP_ANOTAR_DESPUES" "$STARTED" "$NAME" "$SIZE" "$RESTORE_RESULT" "$OFFSITE" "$COUNTS_JSON" "$DETAIL" "$FOTOS_LINES" <<'PY'
import json, sys
f, started, name, size, restore, offsite, counts, detail, fotos = sys.argv[1:10]
json.dump({'started': started, 'name': name, 'size': int(size), 'restore': restore, 'offsite': int(offsite),
           'counts': json.loads(counts), 'detail': detail, 'fotos': fotos}, open(f, 'w', encoding='utf-8'), ensure_ascii=False)
PY
  trap - ERR
  log "listo: $NAME.tar.age ($SIZE bytes, restauración: $RESTORE_RESULT); se anota en la base cuando el archivo quede guardado"
else
  report ok "$DETAIL" "$SIZE" "$NAME.tar.age" || false
  trap - ERR
  log "listo: $NAME.tar.age ($SIZE bytes, restauración: $RESTORE_RESULT)"
fi
cleanup
exit 0
