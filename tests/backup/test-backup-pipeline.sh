#!/usr/bin/env bash
# Canopy OS · end-to-end test of the backup system on local test databases:
#   build a "production" copy → nightly backup (dump, restore test, age encryption, upload) → restore into an
#   empty database with the OFFLINE recovery key → compare every table → owner-computer sync and verification.
#   Since D-074 the backup runs in two independent parts: the database (BACKUP_PART=base) and the photos
#   (BACKUP_PART=fotos, incremental), section 5 below.
# CANOPY_BACKUP_TEST_SUFFIX (optional) is added to every database this test makes, and CANOPY_BACKUP_TEST_PORT (default
# 18431; it uses that port and the next) to the local stand-ins for Storage, so two copies of the test can share a server
# (the role canopy_backup is the server's own: two copies must still not run at the very same time)
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; ROOT="$(cd "$HERE/../.." && pwd)"
# shellcheck source=/dev/null
source "$ROOT/tests/pg.sh"
SFX="${CANOPY_BACKUP_TEST_SUFFIX:-}"
[[ "$SFX" =~ ^[a-z0-9_]*$ ]] || { echo "  FAIL  CANOPY_BACKUP_TEST_SUFFIX may hold only a-z, 0-9 and _"; exit 1; }
WWW_PORT="${CANOPY_BACKUP_TEST_PORT:-18431}"
command -v age >/dev/null || { echo "  skip  backup pipeline (age not installed)"; exit 0; }
T="$(mktemp -d)"
# check 6i's cases below store key-like settings on canopy_legacysim; 6i reads every database's settings, so a run that
# stops early must not leave them behind (every later paste on this server would stop on them)
reset_6i() { psql -X -q -d postgres -c "alter database canopy_legacysim${SFX} reset app.settings.jwt_secret" \
               -c "alter database canopy_legacysim${SFX} reset pgtle.enable_password_check" >/dev/null 2>&1 || true; }
trap 'reset_6i; rm -rf "$T"' EXIT
URL_BASE="postgresql://postgres@${PGHOST}:${PGPORT}"
[ -n "${PGPASSWORD:-}" ] && URL_BASE="postgresql://postgres:${PGPASSWORD}@${PGHOST}:${PGPORT}"

age-keygen -o "$T/owner.key" 2>/dev/null; age-keygen -o "$T/recovery.key" 2>/dev/null
RECIPIENTS="$(age-keygen -y "$T/owner.key") $(age-keygen -y "$T/recovery.key")"

# 0) production as it is today, before migration 0000: the account from supabase/tools/backup-account.sql,
#    menu photos served the way Supabase's public Storage serves them; every table and every file is checked
CANOPY_LEGACY_ONLY=1 "$ROOT/tests/build-db.sh" canopy_legacysim${SFX} > "$T/build-legacy.log" 2>&1 \
  || { cat "$T/build-legacy.log"; echo "  FAIL  building the copy of production before 0000"; exit 1; }
# the paste checks itself before it keeps anything: an owner-rights function any login may run (a way around every
# rule with a faked app login) stops it, and it creates and changes nothing (D-033)
ACL_SQL="select count(*) from pg_shdepend where refclassid = 'pg_authid'::regclass and refobjid = coalesce(to_regrole('canopy_backup')::oid, 0)
           and dbid in (0, (select oid from pg_database where datname = current_database()))"
# who may run each function of public (the paste takes PUBLIC's right to run the café's owner-rights trigger functions)
FN_SQL="select md5(string_agg(p.oid::regprocedure::text || ' ' || coalesce(p.proacl::text, '-'), ',' order by p.oid)) from pg_proc p
          where p.pronamespace = 'public'::regnamespace"
psql -X -q -d canopy_legacysim${SFX} -v ON_ERROR_STOP=1 -c "create function public.canopy_test_evil() returns void language sql security definer as 'select 1'"
# an owner-rights trigger function given to the account by name: it could attach it to a temporary table of its own,
# and EXECUTE is not checked again when the trigger fires
psql -X -q -d canopy_legacysim${SFX} -v ON_ERROR_STOP=1 \
  -c "create function public.canopy_test_evil_trg() returns trigger language plpgsql security definer as 'begin return new; end'" \
  -c "grant execute on function public.canopy_test_evil_trg() to canopy_backup"
acl_before="$(psql -X -At -d canopy_legacysim${SFX} -c "$ACL_SQL")"; fn_before="$(psql -X -At -d canopy_legacysim${SFX} -c "$FN_SQL")"
if psql -X -q -d canopy_legacysim${SFX} -v ON_ERROR_STOP=1 -f "$ROOT/supabase/tools/backup-account.sql" > "$T/account-refused.log" 2>&1; then
  cat "$T/account-refused.log"; echo "  FAIL  the backup account paste accepted an owner-rights function any login can run"; exit 1; fi
grep -q 'NO SE CREÓ NI SE CAMBIÓ NADA' "$T/account-refused.log" && grep -qF 'canopy_test_evil()' "$T/account-refused.log" \
  && grep -qF 'canopy_test_evil_trg()' "$T/account-refused.log" \
  || { cat "$T/account-refused.log"; echo "  FAIL  the refused paste does not say why (owner-rights function, or trigger function given by name)"; exit 1; }
[ "$(psql -X -At -d canopy_legacysim${SFX} -c "$FN_SQL")" = "$fn_before" ] \
  || { echo "  FAIL  the refused paste changed who may run a function"; exit 1; }
# run statement by statement (no stop on error), its result row must not say "lista" either
psql -X -q -At -d canopy_legacysim${SFX} -f "$ROOT/supabase/tools/backup-account.sql" > "$T/account-refused2.log" 2>&1 || true
grep -q '^REVISAR: la revisión de arriba no terminó bien' "$T/account-refused2.log" && ! grep -q '^lista' "$T/account-refused2.log" \
  || { cat "$T/account-refused2.log"; echo "  FAIL  a refused paste still reported the account ready"; exit 1; }
[ "$(psql -X -At -d canopy_legacysim${SFX} -c "$ACL_SQL")" = "$acl_before" ] \
  || { echo "  FAIL  the refused paste left permissions for the backup account"; exit 1; }
psql -X -q -d canopy_legacysim${SFX} -v ON_ERROR_STOP=1 -c "drop function public.canopy_test_evil(), public.canopy_test_evil_trg()"
# check 6i: a key kept in a setting every login can read stops the paste and is named, never shown; a setting the server
# does not know is text, so it is always judged; an empty one holds nothing
acl_before="$(psql -X -At -d canopy_legacysim${SFX} -c "$ACL_SQL")"; fn_before="$(psql -X -At -d canopy_legacysim${SFX} -c "$FN_SQL")"
psql -X -q -d postgres -v ON_ERROR_STOP=1 -c "alter database canopy_legacysim${SFX} set app.settings.jwt_secret = 'test-only-not-a-key'"
if psql -X -q -d canopy_legacysim${SFX} -v ON_ERROR_STOP=1 -f "$ROOT/supabase/tools/backup-account.sql" > "$T/account-key.log" 2>&1; then
  cat "$T/account-key.log"; echo "  FAIL  the backup account paste accepted a key-like setting every login can read"; exit 1; fi
grep -q 'NO SE CREÓ NI SE CAMBIÓ NADA' "$T/account-key.log" && grep -qF 'parece una clave: app.settings.jwt_secret' "$T/account-key.log" \
  && ! grep -qF 'test-only-not-a-key' "$T/account-key.log" \
  || { cat "$T/account-key.log"; echo "  FAIL  the refused paste does not name the key-like setting, or shows its value"; exit 1; }
[ "$(psql -X -At -d canopy_legacysim${SFX} -c "$ACL_SQL")" = "$acl_before" ] && [ "$(psql -X -At -d canopy_legacysim${SFX} -c "$FN_SQL")" = "$fn_before" ] \
  || { echo "  FAIL  the paste refused for a key-like setting changed permissions"; exit 1; }
psql -X -q -d postgres -v ON_ERROR_STOP=1 -c "alter database canopy_legacysim${SFX} set app.settings.jwt_secret = ''"
psql -X -q -d canopy_legacysim${SFX} -v ON_ERROR_STOP=1 -f "$ROOT/supabase/tools/backup-account.sql" > "$T/account-key-empty.log" 2>&1 \
  && grep -q '^ *lista: la cuenta canopy_backup' "$T/account-key-empty.log" \
  || { cat "$T/account-key-empty.log"; echo "  FAIL  an empty key-like setting stopped the paste"; exit 1; }
psql -X -q -d postgres -v ON_ERROR_STOP=1 -c "alter database canopy_legacysim${SFX} reset app.settings.jwt_secret"
# ...but a switch, a number or a choice from a list cannot hold a key, whatever its name. On Supabase pg_tle defines
# pgtle.enable_password_check (on/off/require): the owner's first paste stopped on it (2026-10-13). pg_tle is not
# installed here, so a copy of the paste reads a stand-in for pg_catalog.pg_settings with that setting as pg_tle defines
# it; only check 6i's two "pg_catalog.pg_settings ps" are swapped, and a text setting with a value still stops the copy
[ "$(grep -c 'pg_catalog\.pg_settings ps' "$ROOT/supabase/tools/backup-account.sql")" = "2" ] \
  || { echo "  FAIL  check 6i no longer reads pg_catalog.pg_settings in exactly two places (update this test)"; exit 1; }
sed 's/pg_catalog\.pg_settings ps/canopy_test_guc.pg_settings ps/g' "$ROOT/supabase/tools/backup-account.sql" > "$T/account-guc.sql"
psql -X -q -d canopy_legacysim${SFX} -v ON_ERROR_STOP=1 -c "create schema canopy_test_guc" -c "create view canopy_test_guc.pg_settings as
  select name, vartype, setting, enumvals from pg_catalog.pg_settings where name <> 'pgtle.enable_password_check'
  union all select 'pgtle.enable_password_check', 'enum', 'on', '{on,off,require}'::text[]"
psql -X -q -d postgres -v ON_ERROR_STOP=1 -c "alter database canopy_legacysim${SFX} set pgtle.enable_password_check = 'on'"
psql -X -q -d canopy_legacysim${SFX} -v ON_ERROR_STOP=1 -f "$T/account-guc.sql" > "$T/account-guc.log" 2>&1 \
  && grep -q '^ *lista: la cuenta canopy_backup' "$T/account-guc.log" \
  || { cat "$T/account-guc.log"; echo "  FAIL  pg_tle's on/off setting pgtle.enable_password_check stopped the paste"; exit 1; }
# a database-level value under that name that is not one of its choices could only be text a superuser stored while
# pg_tle was not loaded: it is judged, named, and its value never shown
psql -X -q -d postgres -v ON_ERROR_STOP=1 -c "alter database canopy_legacysim${SFX} set pgtle.enable_password_check = 'test-only-not-a-choice'"
if psql -X -q -d canopy_legacysim${SFX} -v ON_ERROR_STOP=1 -f "$T/account-guc.sql" > "$T/account-guc1.log" 2>&1 \
   || ! grep -qF 'parece una clave: pgtle.enable_password_check' "$T/account-guc1.log" || grep -qF 'test-only-not-a-choice' "$T/account-guc1.log"; then
  cat "$T/account-guc1.log"; echo "  FAIL  a stored value that is not one of the setting's choices did not stop the paste, or was shown"; exit 1; fi
psql -X -q -d postgres -v ON_ERROR_STOP=1 -c "alter database canopy_legacysim${SFX} set pgtle.enable_password_check = 'on'"
# without pg_tle the same name is text the server does not know: the shipped paste judges it and stops
if psql -X -q -d canopy_legacysim${SFX} -v ON_ERROR_STOP=1 -f "$ROOT/supabase/tools/backup-account.sql" > "$T/account-guc2.log" 2>&1 \
   || ! grep -qF 'parece una clave: pgtle.enable_password_check' "$T/account-guc2.log"; then
  cat "$T/account-guc2.log"; echo "  FAIL  a setting nothing defines (text) named like a key did not stop the paste"; exit 1; fi
psql -X -q -d postgres -v ON_ERROR_STOP=1 -c "alter database canopy_legacysim${SFX} reset pgtle.enable_password_check"
psql -X -q -d canopy_legacysim${SFX} -v ON_ERROR_STOP=1 -c "create or replace view canopy_test_guc.pg_settings as
  select name, vartype, setting, enumvals from pg_catalog.pg_settings
  union all select 'pgtle.enable_password_check', 'enum', 'on', '{on,off,require}'::text[]
  union all select 'pgtle.example_token', 'string', 'not-empty', null"
if psql -X -q -d canopy_legacysim${SFX} -v ON_ERROR_STOP=1 -f "$T/account-guc.sql" > "$T/account-guc3.log" 2>&1 \
   || ! grep -qF 'el servidor tiene, a la vista de toda cuenta, un ajuste que parece una clave: pgtle.example_token' "$T/account-guc3.log" \
   || grep -qF 'pgtle.enable_password_check' "$T/account-guc3.log"; then
  cat "$T/account-guc3.log"; echo "  FAIL  check 6i: a key-like text setting with a value must stop the paste, the on/off one must not"; exit 1; fi
psql -X -q -d canopy_legacysim${SFX} -v ON_ERROR_STOP=1 -c "drop schema canopy_test_guc cascade"
psql -X -q -d canopy_legacysim${SFX} -v ON_ERROR_STOP=1 -f "$ROOT/supabase/tools/backup-account.sql" > "$T/account.log"
grep -q 'lista: la cuenta canopy_backup' "$T/account.log" || { cat "$T/account.log"; echo "  FAIL  backup account (before 0000)"; exit 1; }
# it reads the café's tables and the photo list, never the logins
[ "$(psql -X -At -d canopy_legacysim${SFX} -c "select has_table_privilege('canopy_backup', 'public.orders', 'select') and has_table_privilege('canopy_backup', 'storage.objects', 'select')
       and not has_table_privilege('canopy_backup', 'auth.users', 'select') and not pg_has_role('canopy_backup', 'pg_read_all_data', 'member')")" = "t" ] \
  || { echo "  FAIL  the backup account does not read exactly the café's tables and the photo list"; exit 1; }
# ...and can no longer attach the café's owner-rights trigger functions (today 3 run by every login) to a table of its own
[ "$(psql -X -At -d canopy_legacysim${SFX} -c "select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prosecdef
       and p.prorettype = 'trigger'::regtype and has_function_privilege('canopy_backup', p.oid, 'execute')")" = "0" ] \
  && [ "$(psql -X -At -d canopy_legacysim${SFX} -c "select has_function_privilege('authenticated', 'public._order_tab_voided()', 'execute')")" = "t" ] \
  || { echo "  FAIL  the paste left the café's trigger functions to every login, or took a right from another account"; exit 1; }
# the password tool (supabase/tools/backup-password.sql, RESPALDOS 3.4), sent as ONE query string the way Supabase's
# SQL Editor sends a paste (psql -c: one implicit transaction, the result is the last statement's row). It may change
# only LOGIN and the password of canopy_backup, and the password may reach nothing but the result row
PW_SQL="$(cat "$ROOT/supabase/tools/backup-password.sql")"
HEX64='^[0-9a-f]{64}$'
AUTHID_SQL="select rolcanlogin || ' ' || md5(coalesce(rolpassword, '')) from pg_authid where rolname = 'canopy_backup'"
ATTRS_SQL="select rolsuper, rolinherit, rolcreaterole, rolcreatedb, rolreplication, rolbypassrls, rolconnlimit, rolvaliduntil,
             (select count(*) from pg_auth_members where member = a.oid) from pg_authid a where rolname = 'canopy_backup'"
# the placeholder setting of case (a) and the scratch editor of case (d) must not outlive a run that stops early
reset_pw() { psql -X -q -d postgres -c "alter database canopy_legacysim${SFX} reset pgaudit.log" -c "alter database canopy_legacysim${SFX} reset log_lock_waits" \
               -c "alter database canopy_legacysim${SFX} reset deadlock_timeout" -c "drop role if exists canopy_test_editor" \
               -c "drop role if exists canopy_test_ident" >/dev/null 2>&1 || true
             # case (a2)'s stand-in for pg_tle, dropped only when it is the test's own (its comment says so)
             psql -X -q -d canopy_legacysim${SFX} -c "do \$\$ begin if obj_description(to_regnamespace('pgtle'), 'pg_namespace') = 'canopy test stand-in'
               then drop schema pgtle cascade; end if; end \$\$" >/dev/null 2>&1 || true; }
trap 'reset_6i; reset_pw; rm -rf "$T"' EXIT
login_as_backup() { PGPASSWORD="$1" psql -X -At -h "$PGHOST" -p "$PGPORT" -U canopy_backup -d canopy_legacysim${SFX} -c 'select 1' 2>/dev/null; }
scram_ok() {  # verifier password -> true when the stored SCRAM-SHA-256 verifier is this password's (RFC 7677)
  python3 -I - "$1" "$2" <<'PY'
import base64, hashlib, hmac, sys
v, pw = sys.argv[1], sys.argv[2]
sys.exit(1) if not v.startswith('SCRAM-SHA-256$') else None
params, keys = v[len('SCRAM-SHA-256$'):].split('$')
iters, salt = params.split(':'); stored, server = keys.split(':')
salted = hashlib.pbkdf2_hmac('sha256', pw.encode(), base64.b64decode(salt), int(iters))
ok = hashlib.sha256(hmac.new(salted, b'Client Key', hashlib.sha256).digest()).digest() == base64.b64decode(stored) \
     and hmac.new(salted, b'Server Key', hashlib.sha256).digest() == base64.b64decode(server)
sys.exit(0 if ok else 1)
PY
}
verifier() { psql -X -At -d canopy_legacysim${SFX} -c "select rolpassword from pg_authid where rolname = 'canopy_backup'"; }
# a local test server's log is readable: no run below may write a 64-hex string into it (CI's server has none)
SERVER_LOG="${CANOPY_PG_DIR:-/tmp/canopy-test-pg}/server.log"
[ -r "$SERVER_LOG" ] && log_mark="$(wc -l < "$SERVER_LOG")" || log_mark=""
# a) a setting that would record the nested statement (pgaudit.log = role; pgaudit is not loaded here, so a
#    database-level placeholder stands in for it) stops the tool, and the account's login and password stay as they are
psql -X -q -d postgres -v ON_ERROR_STOP=1 -c "alter database canopy_legacysim${SFX} set pgaudit.log = 'role'"
authid_before="$(psql -X -At -d canopy_legacysim${SFX} -c "$AUTHID_SQL")"
if psql -X -q -At -d canopy_legacysim${SFX} -c "$PW_SQL" > "$T/password-refused.log" 2>&1; then
  cat "$T/password-refused.log"; echo "  FAIL  the password tool ran while the database would record the password (pgaudit.log = role)"; exit 1; fi
grep -q 'NO SE CAMBIÓ NADA' "$T/password-refused.log" && grep -q 'pgaudit.log = role' "$T/password-refused.log" && ! grep -qE '[0-9a-f]{64}' "$T/password-refused.log" \
  || { cat "$T/password-refused.log"; echo "  FAIL  the refused password tool does not say why (or shows a value)"; exit 1; }
[ "$(psql -X -At -d canopy_legacysim${SFX} -c "$AUTHID_SQL")" = "$authid_before" ] \
  || { echo "  FAIL  the refused password tool changed the account's login or password"; exit 1; }
psql -X -q -d postgres -v ON_ERROR_STOP=1 -c "alter database canopy_legacysim${SFX} reset pgaudit.log"
# a2) a password checker (pg_tle "passcheck") would receive the new password. pg_tle is not installed here: a
#     database-level placeholder stands in for its switch and a table for its list of registered functions. The tool
#     refuses and says why, the account's login and password stay as they are, and the check tool predicts the refusal
[ "$(psql -X -At -d canopy_legacysim${SFX} -c "select to_regnamespace('pgtle') is null")" = "t" ] \
  || { echo "  FAIL  the test database has a pgtle schema (pg_tle installed?): update case (a2)"; exit 1; }
psql -X -q -d postgres -v ON_ERROR_STOP=1 -c "alter database canopy_legacysim${SFX} set pgtle.enable_password_check = 'on'"
psql -X -q -d canopy_legacysim${SFX} -v ON_ERROR_STOP=1 -c "create schema pgtle" -c "comment on schema pgtle is 'canopy test stand-in'" \
  -c "create table pgtle.feature_info (feature text, proname text)" -c "insert into pgtle.feature_info values ('passcheck', 'test_only_checker')"
if psql -X -q -At -d canopy_legacysim${SFX} -c "$PW_SQL" > "$T/password-passcheck.log" 2>&1; then
  sed -E 's/[0-9a-f]{64}/<64-hex>/g' "$T/password-passcheck.log"; echo "  FAIL  the password tool ran while a pg_tle passcheck function would receive the password"; exit 1; fi
grep -q 'NO SE CAMBIÓ NADA' "$T/password-passcheck.log" && grep -q 'pg_tle passcheck' "$T/password-passcheck.log" && ! grep -qE '[0-9a-f]{64}' "$T/password-passcheck.log" \
  || { cat "$T/password-passcheck.log"; echo "  FAIL  the password tool's pg_tle refusal does not say why (or shows a value)"; exit 1; }
[ "$(psql -X -At -d canopy_legacysim${SFX} -c "$AUTHID_SQL")" = "$authid_before" ] \
  || { echo "  FAIL  the password tool's pg_tle refusal changed the account's login or password"; exit 1; }
[ "$(psql -X -q -At -d canopy_legacysim${SFX} -c "$(cat "$ROOT/supabase/tools/backup-account-check.sql")" \
     | python3 -I -c 'import json, sys; d = json.load(sys.stdin)["logging"]; print(d["pgtle_passcheck_functions"], d["backup_password_would_refuse"])')" = "1 True" ] \
  || { echo "  FAIL  backup-account-check.sql does not count the pg_tle checker or does not predict the refusal"; exit 1; }
psql -X -q -d canopy_legacysim${SFX} -v ON_ERROR_STOP=1 -c "drop schema pgtle cascade"
psql -X -q -d postgres -v ON_ERROR_STOP=1 -c "alter database canopy_legacysim${SFX} reset pgtle.enable_password_check"
# a3) the account does not exist (step 2 not done): the tool refuses, names step 2 and creates nothing. canopy_backup
#     exists by now, so a copy of the tool names an account that does not
ABSENT=canopy_backup_absent_test
[ "$(psql -X -At -d postgres -c "select count(*) from pg_roles where rolname = '$ABSENT'")" = "0" ] \
  || { echo "  FAIL  the test server has a role $ABSENT: case (a3) needs an account that does not exist"; exit 1; }
if psql -X -q -At -d canopy_legacysim${SFX} -c "${PW_SQL//canopy_backup/$ABSENT}" > "$T/password-absent.log" 2>&1; then
  sed -E 's/[0-9a-f]{64}/<64-hex>/g' "$T/password-absent.log"; echo "  FAIL  the password tool ran without the account"; exit 1; fi
grep -q "NO SE CAMBIÓ NADA: la cuenta $ABSENT no existe; primero el paso 2" "$T/password-absent.log" && ! grep -qE '[0-9a-f]{64}' "$T/password-absent.log" \
  || { cat "$T/password-absent.log"; echo "  FAIL  without the account the password tool does not say so (or shows a value)"; exit 1; }
[ "$(psql -X -At -d postgres -c "select count(*) from pg_roles where rolname = '$ABSENT'")" = "0" ] \
  && [ "$(psql -X -At -d canopy_legacysim${SFX} -c "$AUTHID_SQL")" = "$authid_before" ] \
  || { echo "  FAIL  without the account the password tool created one, or changed canopy_backup"; exit 1; }
# b) the normal run: one row of 64 hexadecimal characters, stored as the SCRAM verifier of exactly that value, and the
#    account logs in with it; a second run replaces it (the first no longer matches, and no longer logs in where the
#    server checks passwords: a local test server trusts local connections, CI's checks them)
attrs_before="$(psql -X -At -d canopy_legacysim${SFX} -c "$ATTRS_SQL")"
pw1="$(psql -X -q -At -v ON_ERROR_STOP=1 -d canopy_legacysim${SFX} -c "$PW_SQL" 2> "$T/password1.err")" \
  || { cat "$T/password1.err"; echo "  FAIL  the password tool failed"; exit 1; }
[[ "$pw1" =~ $HEX64 ]] || { echo "$pw1" | sed -E 's/[0-9a-f]{64}/<64-hex>/g' | head -3; echo "  FAIL  the password tool did not answer one row of 64 hexadecimal characters"; exit 1; }
[ "$(psql -X -At -d canopy_legacysim${SFX} -c "select rolcanlogin from pg_roles where rolname = 'canopy_backup'")" = "t" ] \
  || { echo "  FAIL  the password tool did not let the account log in"; exit 1; }
scram_ok "$(verifier)" "$pw1" || { echo "  FAIL  the stored SCRAM verifier is not the shown password's"; exit 1; }
[ "$(login_as_backup "$pw1")" = "1" ] || { echo "  FAIL  the backup account cannot log in with the generated password"; exit 1; }
[ "$(psql -X -At -d canopy_legacysim${SFX} -c "$ATTRS_SQL")" = "$attrs_before" ] \
  || { echo "  FAIL  the password tool changed something other than LOGIN and the password"; exit 1; }
pw2="$(psql -X -q -At -v ON_ERROR_STOP=1 -d canopy_legacysim${SFX} -c "$PW_SQL" 2> "$T/password2.err")" \
  || { cat "$T/password2.err"; echo "  FAIL  the password tool failed on a second run"; exit 1; }
[[ "$pw2" =~ $HEX64 ]] && [ "$pw2" != "$pw1" ] || { echo "  FAIL  a second run did not give a different 64-hex password"; exit 1; }
scram_ok "$(verifier)" "$pw2" && ! scram_ok "$(verifier)" "$pw1" || { echo "  FAIL  a second run did not replace the password"; exit 1; }
[ "$(login_as_backup "$pw2")" = "1" ] || { echo "  FAIL  the backup account cannot log in with the second password"; exit 1; }
if [ "$(login_as_backup 'test-only-wrong')" != "1" ]; then   # the server checks passwords
  [ "$(login_as_backup "$pw1")" != "1" ] || { echo "  FAIL  the first password still logs in after a second run"; exit 1; }
fi
# c) statement by statement (psql -f, not one transaction): the password is set but never shown; the row says REVISAR
psql -X -q -At -d canopy_legacysim${SFX} -f "$ROOT/supabase/tools/backup-password.sql" > "$T/password-f.log" 2>&1 || true
grep -q '^REVISAR: la contraseña no llegó a esta fila' "$T/password-f.log" && ! grep -qE '[0-9a-f]{64}' "$T/password-f.log" \
  || { cat "$T/password-f.log"; echo "  FAIL  run statement by statement, the password tool did not say REVISAR (or showed a value)"; exit 1; }
# d) when the inner ALTER ROLE fails (here: an editor with CREATEROLE but no ADMIN on the account; PostgreSQL 16+
#    refuses that), the error names the cause and carries no password: PostgreSQL would otherwise put the nested
#    statement, password included, in the error's CONTEXT line (shown by the SQL Editor and written to the server log)
psql -X -q -d postgres -v ON_ERROR_STOP=1 -c "drop role if exists canopy_test_editor" \
  -c "create role canopy_test_editor login password 'test-only-editor' nosuperuser createrole nobypassrls"
as_editor() { PGPASSWORD=test-only-editor psql -X -q -At -h "$PGHOST" -p "$PGPORT" -U canopy_test_editor -d canopy_legacysim${SFX} "$@"; }
if [ "$(psql -X -At -c "select current_setting('server_version_num')::int >= 160000")" = "t" ]; then
  authid_before="$(psql -X -At -d canopy_legacysim${SFX} -c "$AUTHID_SQL")"
  if as_editor -c "$PW_SQL" > "$T/password-noadmin.log" 2>&1; then
    cat "$T/password-noadmin.log"; echo "  FAIL  an editor without ADMIN on the account set its password"; exit 1; fi
  grep -q 'NO SE CAMBIÓ NADA: no se pudo poner la contraseña a canopy_backup' "$T/password-noadmin.log" && ! grep -qE '[0-9a-f]{64}' "$T/password-noadmin.log" \
    || { sed -E 's/[0-9a-f]{64}/<64-hex>/g' "$T/password-noadmin.log"; echo "  FAIL  the failed password tool does not name the cause, or its error carries the password"; exit 1; }
  [ "$(psql -X -At -d canopy_legacysim${SFX} -c "$AUTHID_SQL")" = "$authid_before" ] || { echo "  FAIL  the failed password tool changed the account"; exit 1; }
else
  echo "  skip  password tool failure path (PostgreSQL 16+ only)"
fi
# d2) another session holds the account's catalog row while log_lock_waits is on and deadlock_timeout is below the 900 ms
#     the tool used to wait: with those settings the server logs a wait that reaches deadlock_timeout, and that LOG line
#     carries the nested statement, password included. The tool must give up first (lock_timeout under deadlock_timeout),
#     name the lock timeout without the password and change nothing. Both are superuser settings (Supabase: off and 1 s)
psql -X -q -d postgres -v ON_ERROR_STOP=1 -c "alter database canopy_legacysim${SFX} set log_lock_waits = on" -c "alter database canopy_legacysim${SFX} set deadlock_timeout = '200ms'"
authid_before="$(psql -X -At -d canopy_legacysim${SFX} -c "$AUTHID_SQL")"
PGAPPNAME=canopy_test_lock psql -X -q -d canopy_legacysim${SFX} -c "begin; alter role canopy_backup connection limit -1; select pg_sleep(20); rollback" >/dev/null 2>&1 & LOCK_PID=$!
for _ in $(seq 1 100); do   # until that session holds its lock on pg_authid
  [ "$(psql -X -At -d canopy_legacysim${SFX} -c "select count(*) from pg_locks l join pg_stat_activity a on a.pid = l.pid where a.application_name = 'canopy_test_lock'
         and l.locktype = 'relation' and l.relation = 'pg_catalog.pg_authid'::regclass and l.mode = 'RowExclusiveLock' and l.granted")" = "1" ] && break; sleep 0.1; done
if psql -X -q -At -d canopy_legacysim${SFX} -c "$PW_SQL" > "$T/password-locked.log" 2>&1; then
  sed -E 's/[0-9a-f]{64}/<64-hex>/g' "$T/password-locked.log"; echo "  FAIL  the password tool set the password through a lock another session held"; exit 1; fi
psql -X -q -d canopy_legacysim${SFX} -c "select pg_cancel_backend(pid) from pg_stat_activity where application_name = 'canopy_test_lock'" >/dev/null; wait "$LOCK_PID" 2>/dev/null || true
psql -X -q -d postgres -v ON_ERROR_STOP=1 -c "alter database canopy_legacysim${SFX} reset log_lock_waits" -c "alter database canopy_legacysim${SFX} reset deadlock_timeout"
grep -q 'NO SE CAMBIÓ NADA: no se pudo poner la contraseña a canopy_backup (55P03' "$T/password-locked.log" && ! grep -qE '[0-9a-f]{64}' "$T/password-locked.log" \
  || { sed -E 's/[0-9a-f]{64}/<64-hex>/g' "$T/password-locked.log"; echo "  FAIL  behind a lock, the password tool did not give up with the lock timeout, or its error carries the password"; exit 1; }
[ "$(psql -X -At -d canopy_legacysim${SFX} -c "$AUTHID_SQL")" = "$authid_before" ] || { echo "  FAIL  the password tool changed the account while giving up on a lock"; exit 1; }
if [ -n "$log_mark" ] && tail -n +"$((log_mark + 1))" "$SERVER_LOG" | grep -qE '[0-9a-f]{64}'; then
  echo "  FAIL  a run of the password tool wrote a 64-hex string into the server log"; exit 1; fi
# e) the read-only check (supabase/tools/backup-account-check.sql) as the superuser and as a non-superuser editor:
#    the same answer, with what the owner must see after the paste and the password
CHECK_SQL="$(cat "$ROOT/supabase/tools/backup-account-check.sql")"
psql -X -q -At -v ON_ERROR_STOP=1 -d canopy_legacysim${SFX} -c "$CHECK_SQL" > "$T/check.json" || { cat "$T/check.json"; echo "  FAIL  backup-account-check.sql"; exit 1; }
as_editor -v ON_ERROR_STOP=1 -c "$CHECK_SQL" > "$T/check-editor.json" || { cat "$T/check-editor.json"; echo "  FAIL  backup-account-check.sql as a non-superuser editor"; exit 1; }
python3 -I - "$T/check.json" "$T/check-editor.json" <<'PY' || { cat "$T/check.json"; echo "  FAIL  backup-account-check.sql does not show the account as it must be"; exit 1; }
import json, sys
j, e = (json.load(open(f)) for f in sys.argv[1:3])
want = {'account': {'exists': True, 'can_login': True, 'bypassrls': True, 'superuser': False, 'memberships': 0, 'pg_read_all_data_member': False, 'owns_objects': 0},
        'reads': {'app_tables_readable': 26, 'app_tables_total': 26, 'app_tables_not_readable': [], 'storage_objects_readable': True},
        'must_not': {'writable_relations': 0, 'writable_names': [], 'auth_schema_usage': False, 'auth_relations_readable': 0,
                     'can_read_pg_authid_rolpassword': False, 'owner_rights_functions_executable': [], 'set_role_targets': []},
        'logging': {'backup_password_would_refuse': False}}
bad = {(s, k): j[s][k] for s in want for k in want[s] if j[s][k] != want[s][k]}
assert not bad, bad
for s in ('account', 'reads', 'must_not', 'logging'):
    assert j[s] == e[s], (s, j[s], e[s])
assert '@' not in json.dumps(j), 'an email in the check'
PY
grep -qE '[0-9a-f]{64}' "$T/check.json" "$T/check-editor.json" && { echo "  FAIL  the check shows a password"; exit 1; }
psql -X -q -d postgres -c "drop role canopy_test_editor" >/dev/null
# the test's own password for the steps below
psql -X -q -d canopy_legacysim${SFX} -v ON_ERROR_STOP=1 <<'SQL'
alter role canopy_backup login password 'test-only-backup';
insert into public.orders (id, total_crc, payment_method, paid, status)
  select gen_random_uuid(), 500 * g, 'card', true, 'done' from generate_series(1, 25) g;
insert into public.order_items (order_id, item_name, price_crc, qty) select id, 'Café', total_crc, 1 from public.orders;
insert into storage.objects (bucket_id, name, metadata) values
  ('menu-photos', 'desayunos/gallo-pinto.jpg', '{"size": 11}'), ('menu-photos', 'latte.png', '{"size": 5}');
SQL
# like Supabase's supabase_admin: default rights in public held by a role that the server restored into does not
# have (it is dropped below, before the restore): only postgres's own default rights may be restored
psql -X -q -d postgres -c "drop role if exists canopy_test_dacl" -c "create role canopy_test_dacl nologin" >/dev/null
psql -X -q -d canopy_legacysim${SFX} -v ON_ERROR_STOP=1 -c "alter default privileges for role canopy_test_dacl in schema public grant select on tables to anon" >/dev/null
# Storage's public addresses, served by a stand-in (tests/backup/storage-stub.py: ETag headers, a log of every request)
PHOTOS="$T/www/menu-photos"; mkdir -p "$PHOTOS/desayunos" "$T/ctl"
printf 'gallo pinto' > "$PHOTOS/desayunos/gallo-pinto.jpg"; printf 'latte' > "$PHOTOS/latte.png"
python3 -I "$HERE/storage-stub.py" "$T/www" "$WWW_PORT" "$T/ctl" "$T/requests0.log" >/dev/null 2>&1 & WWW_PID=$!
trap 'kill "$WWW_PID" 2>/dev/null || true; reset_6i; reset_pw; rm -rf "$T"' EXIT
for _ in $(seq 1 50); do curl -fsS -o /dev/null "http://127.0.0.1:$WWW_PORT/storage/v1/object/public/menu-photos/latte.png" 2>/dev/null && break; sleep 0.1; done
LEGACY_URL="postgresql://canopy_backup:test-only-backup@${PGHOST}:${PGPORT}/canopy_legacysim${SFX}"
mkdir -p "$T/work0"
CANOPY_DB_URL="$LEGACY_URL" AGE_RECIPIENTS="$RECIPIENTS" RESTORE_TEST_URL="$URL_BASE/postgres" UPLOAD_DIR="$T/offsite0" WORK_DIR="$T/work0" \
  SUPABASE_URL="http://127.0.0.1:$WWW_PORT" BACKUP_SOURCE=manual bash "$ROOT/ops/backup/backup.sh" > "$T/backup0.log" 2>&1 \
  || { cat "$T/backup0.log"; echo "  FAIL  backup before migration 0000"; exit 1; }
# the nightly restore test restored postgres's own default rights and none of the other role's
grep -q ' DEFAULT ACL public DEFAULT PRIVILEGES FOR TABLES postgres$' "$T/work0/toc.list" && ! grep -q ' DEFAULT ACL .* canopy_test_dacl$' "$T/work0/toc.list" \
  || { grep 'DEFAULT ACL' "$T/work0/toc.list"; echo "  FAIL  the nightly restore test keeps default rights of other roles or drops postgres's own"; exit 1; }
grep -q 'restauración: passed' "$T/backup0.log" && grep -q 'contenido idéntico en' "$T/backup0.log" \
  && grep -q 'sin la migración 0002 el resultado no se anota en la base' "$T/backup0.log" && ! grep -q 'ERROR' "$T/backup0.log" \
  || { cat "$T/backup0.log"; echo "  FAIL  backup before 0000: restore or content not verified (or a record was tried before 0002)"; exit 1; }
F0="$(find "$T/offsite0" -name '*.tar.age' | head -1)"
# the photos, the second part: every listed file downloaded and checked, in a file of their own
CANOPY_DB_URL="$LEGACY_URL" AGE_RECIPIENTS="$RECIPIENTS" UPLOAD_DIR="$T/offsite0f" SUPABASE_URL="http://127.0.0.1:$WWW_PORT" \
  BACKUP_PART=fotos FOTOS_ESTADO_NUEVO="$T/state0" BACKUP_SOURCE=manual bash "$ROOT/ops/backup/backup.sh" > "$T/fotos0.log" 2>&1 \
  && grep -q 'fotos: completas (2 de 2; 2 nuevas, 0 ya copiadas) · ' "$T/fotos0.log" && grep -q '^fotos: completas (2 de 2' "$T/state0/estado.txt" \
  || { cat "$T/fotos0.log"; echo "  FAIL  the photo part before 0000"; exit 1; }
psql -X -q -d canopy_legacysim${SFX} -c "alter default privileges for role canopy_test_dacl in schema public revoke select on tables from anon" >/dev/null
psql -X -q -d postgres -c "drop role canopy_test_dacl" >/dev/null
[ "$(psql -X -At -d postgres -c "select count(*) from pg_roles where rolname = 'canopy_test_dacl'")" = "0" ] || { echo "  FAIL  test setup: the default-rights role is still there"; exit 1; }
psql -X -q -d postgres -c "drop database if exists canopy_restored${SFX}0 with (force)" -c "create database canopy_restored${SFX}0"
psql -X -q -d canopy_restored${SFX}0 -f "$ROOT/ops/backup/restore-stub.sql" >/dev/null
KEEP_STORAGE_TO="$T/photos0" bash "$ROOT/ops/backup/restore.sh" "$F0" "$T/recovery.key" "$URL_BASE/canopy_restored${SFX}0" --yes > "$T/restore0.log" 2>&1 \
  || { cat "$T/restore0.log"; echo "  FAIL  restore of the backup taken before 0000"; exit 1; }
grep -q 'contenido idéntico en' "$T/restore0.log" && grep -q 'Este respaldo no trae fotos del menú' "$T/restore0.log" \
  || { cat "$T/restore0.log"; echo "  FAIL  restored content not compared, or the database file carries photos"; exit 1; }
bash "$ROOT/ops/backup/restore-fotos.sh" "$T/offsite0f" "$T/recovery.key" "$T/photos0" > "$T/restore-fotos0.log" 2>&1 \
  && grep -q '^OK: 2 de 2 fotos restauradas y comprobadas' "$T/restore-fotos0.log" \
  || { cat "$T/restore-fotos0.log"; echo "  FAIL  the photos could not be restored with the recovery key"; exit 1; }
cmp -s "$T/photos0/menu-photos/desayunos/gallo-pinto.jpg" "$PHOTOS/desayunos/gallo-pinto.jpg" || { echo "  FAIL  photo missing from the backup"; exit 1; }
! grep -q 'forma de Supabase' "$T/restore0.log" || { cat "$T/restore0.log"; echo "  FAIL  a target that already has the Supabase shape was given the stub again"; exit 1; }
# the owner's drill on a clean PostgreSQL (Docker, D-046): no stub step by hand; restore.sh gives the target the
# Supabase shape itself, with the other key, and still compares rows, content, rights and photos. The API roles are
# cluster-wide and already exist here (tests/db/00_supabase_stub.sql), so this case is "roles present, none of the
# Supabase schemas"; the owner's drill on a truly bare server is recorded in D-046
psql -X -q -d postgres -c "drop database if exists canopy_restored${SFX}0b with (force)" -c "create database canopy_restored${SFX}0b"
[ "$(psql -X -At -d canopy_restored${SFX}0b -c "select count(*) from pg_namespace where nspname in ('auth','storage','extensions')")" = "0" ] \
  && [ "$(psql -X -At -d postgres -c "select count(*) from pg_roles where rolname = 'supabase_admin'")" = "0" ] || { echo "  FAIL  test setup: the clean database is not clean"; exit 1; }
KEEP_STORAGE_TO="$T/photos0b" bash "$ROOT/ops/backup/restore.sh" "$F0" "$T/owner.key" "$URL_BASE/canopy_restored${SFX}0b" --yes > "$T/restore0b.log" 2>&1 \
  || { cat "$T/restore0b.log"; echo "  FAIL  restore into a clean PostgreSQL without a stub step"; exit 1; }
grep -q 'forma de Supabase' "$T/restore0b.log" && grep -q 'contenido idéntico en' "$T/restore0b.log" \
  || { cat "$T/restore0b.log"; echo "  FAIL  the clean target was not given the Supabase shape, or its content was not compared"; exit 1; }
bash "$ROOT/ops/backup/restore-fotos.sh" "$T/offsite0f" "$T/owner.key" "$T/photos0b" > "$T/restore-fotos0b.log" 2>&1 \
  || { cat "$T/restore-fotos0b.log"; echo "  FAIL  the photos could not be restored with the owner's key"; exit 1; }
cmp -s "$T/photos0b/menu-photos/latte.png" "$PHOTOS/latte.png" || { echo "  FAIL  photo missing from the restore into the clean target"; exit 1; }
# a target with only part of the shape (an interrupted preparation) is refused before anything is loaded
psql -X -q -d postgres -c "drop database if exists canopy_restored${SFX}0c with (force)" -c "create database canopy_restored${SFX}0c"
psql -X -q -d canopy_restored${SFX}0c -c "create schema auth" >/dev/null
if bash "$ROOT/ops/backup/restore.sh" "$F0" "$T/owner.key" "$URL_BASE/canopy_restored${SFX}0c" --yes > "$T/restore0c.log" 2>&1; then
  cat "$T/restore0c.log"; echo "  FAIL  a half-prepared target (auth schema, nothing else) was restored into"; exit 1; fi
grep -q 'solo parte de la forma de Supabase' "$T/restore0c.log" \
  && [ "$(psql -X -At -d canopy_restored${SFX}0c -c "select count(*) from information_schema.tables where table_schema in ('public','canopy','acct')")" = "0" ] \
  || { cat "$T/restore0c.log"; echo "  FAIL  the half-prepared target was not refused with the reason, or something was loaded"; exit 1; }
# the restored copy keeps production's rules: anonymous visitors are refused, logins read (the same check the owner runs)
[ "$(psql -X -At -d canopy_restored${SFX}0b -c "set role anon; select count(*) from public.orders" 2>&1 | grep -c 'permission denied')" = "1" ] \
  || { echo "  FAIL  the restored copy lets anonymous visitors read the orders"; exit 1; }
# a login sees in the copy exactly what it sees in the source under the same rules (the policies may depend on the session)
[ "$(psql -X -At -d canopy_restored${SFX}0b -c "set role authenticated; select count(*) from public.orders")" = "$(psql -X -At -d canopy_legacysim${SFX} -c "set role authenticated; select count(*) from public.orders")" ] \
  || { echo "  FAIL  a login does not read the same orders in the restored copy as in the source"; exit 1; }
# the logins are not in the backup (the account cannot read them): no auth file in the archive
age -d -i "$T/owner.key" "$F0" | tar -tf - > "$T/archive0.txt"
grep -q '/app.dump$' "$T/archive0.txt" && ! grep -qi 'auth' "$T/archive0.txt" && ! grep -q '/storage/' "$T/archive0.txt" \
  || { cat "$T/archive0.txt"; echo "  FAIL  the archive holds a copy of the logins (auth), the photos, or no database dump"; exit 1; }
# a photo that cannot be copied: the photo part is never reported complete (and says which), the database part does
# not even ask Storage. These photos have no ETag in Storage (as before 0000 here), so none is ever skipped
sleep 1   # a photo file is named to the second
rm "$PHOTOS/latte.png"
n0="$(wc -l < "$T/requests0.log")"
CANOPY_DB_URL="$LEGACY_URL" AGE_RECIPIENTS="$RECIPIENTS" UPLOAD_DIR="$T/offsite0b" BACKUP_SOURCE=manual bash "$ROOT/ops/backup/backup.sh" > "$T/backup0b.log" 2>&1 \
  && [ "$(wc -l < "$T/requests0.log")" = "$n0" ] || { cat "$T/backup0b.log"; echo "  FAIL  the database part failed, or asked Storage, with a photo missing"; exit 1; }
if CANOPY_DB_URL="$LEGACY_URL" AGE_RECIPIENTS="$RECIPIENTS" UPLOAD_DIR="$T/offsite0b" SUPABASE_URL="http://127.0.0.1:$WWW_PORT" \
     BACKUP_PART=fotos FOTOS_ESTADO_DIR="$T/state0" FOTOS_ESTADO_NUEVO="$T/state0b" BACKUP_SOURCE=manual bash "$ROOT/ops/backup/backup.sh" > "$T/fotos0b.log" 2>&1; then
  cat "$T/fotos0b.log"; echo "  FAIL  a photo copy with a missing photo was reported complete"; exit 1; fi
grep -q 'fotos: incompletas (1 de 2; faltan 1: HTTP 404) · ' "$T/fotos0b.log" && grep -q 'aviso: falta menu-photos/latte.png (HTTP 404)' "$T/fotos0b.log" \
  && [ "$(wc -l < "$T/requests0.log")" = "$((n0 + 2))" ] || { cat "$T/fotos0b.log"; echo "  FAIL  missing photo not named, or a photo without ETag was skipped"; exit 1; }
kill "$WWW_PID" 2>/dev/null || true

"$ROOT/tests/build-db.sh" canopy_prodsim${SFX} > "$T/build-prodsim.log" 2>&1 \
  || { cat "$T/build-prodsim.log"; echo "  FAIL  building the migrated copy"; exit 1; }
# after every migration the read-only check still reads the account's rights (0002 and 0013 give it the new tables)
psql -X -q -At -v ON_ERROR_STOP=1 -d canopy_prodsim${SFX} -c "$(cat "$ROOT/supabase/tools/backup-account-check.sql")" > "$T/check-migrated.json" \
  || { cat "$T/check-migrated.json"; echo "  FAIL  backup-account-check.sql after the migrations"; exit 1; }
python3 -I - "$T/check-migrated.json" <<'PY' || { cat "$T/check-migrated.json"; echo "  FAIL  after the migrations the check does not show every table of the café readable, or something it must not"; exit 1; }
import json, sys
j = json.load(open(sys.argv[1]))
assert j['reads']['app_tables_readable'] == j['reads']['app_tables_total'] > 26 and j['reads']['app_tables_not_readable'] == [], j['reads']
assert j['must_not']['backup_report_executable'] is True and j['must_not']['owner_rights_functions_executable'] == [], j['must_not']
assert j['must_not']['writable_relations'] == 0 and j['must_not']['auth_relations_readable'] == 0 and j['account']['memberships'] == 0, j['must_not']
PY
psql -X -q -d canopy_prodsim${SFX} -v ON_ERROR_STOP=1 <<'SQL'
alter role canopy_backup login password 'test-only-backup';
insert into public.orders (id, total_crc, payment_method, paid, status)
  select gen_random_uuid(), 1000 * g, 'cash_crc', true, 'done' from generate_series(1, 40) g;
insert into public.order_items (order_id, item_name, price_crc, qty) select id, 'Latte', total_crc, 1 from public.orders;
SQL
DBURL="postgresql://canopy_backup:test-only-backup@${PGHOST}:${PGPORT}/canopy_prodsim${SFX}"

# 0) the secrets are checked before any connection (BACKUP_CHECK_ONLY=url stops right after): the owner's postgres
#    account (the first production run, 2026-10-13: "password authentication failed for user postgres"), brackets, the
#    transaction port, the direct host, a missing project or sslmode, another project, a password that is not the
#    64-hex one, a line break, a parameter after the "?" that could replace the account (libpq lets ?user= win), a
#    private age key. A refused run connects to nothing (not even to record the failure),
#    and no message shows the password or the key
PW64=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
THROWAWAY_KEY="$(age-keygen 2>/dev/null | grep -E '^AGE-SECRET')"   # a private key made for this check only
POOL=aws-0-us-east-2.pooler.supabase.com; TREF=abcdefghijklmnopqrst; GOOD="postgresql://canopy_backup.$TREF:$PW64@$POOL:5432/postgres?sslmode=require"
url_case() {  # what the message must say, the address, [recipients]
  local out
  if out="$(CANOPY_DB_URL="$2" AGE_RECIPIENTS="${3:-$RECIPIENTS}" SUPABASE_URL="https://$TREF.supabase.co" BACKUP_CHECK_ONLY=url \
              bash "$ROOT/ops/backup/backup.sh" 2>&1)"; then
    echo "$out" | sed "s/$PW64/<64-hex>/g"; echo "  FAIL  a wrong secret passed the check (expected: $1)"; exit 1; fi
  echo "$out" | grep -qF "$1" && ! echo "$out" | grep -qE "$PW64|${THROWAWAY_KEY: -20}|psql:|no se pudo anotar" \
    || { echo "$out" | sed "s/$PW64/<64-hex>/g"; echo "  FAIL  a refused secret: wrong message, a connection was tried, or a value was shown (expected: $1)"; exit 1; }
}
url_case 'la cuenta es postgres, la del dueño' "postgresql://postgres.$TREF:$PW64@$POOL:5432/postgres?sslmode=require"
url_case 'la cuenta es postgres, la del dueño' "postgresql://postgres.$TREF:$PW64@$POOL:5432/canopy_backup.?sslmode=require"
url_case 'la cuenta es postgres, la del dueño' "postgresql://postgres:test-only@127.0.0.1:1/canopy_prodsim${SFX}"
url_case 'la cuenta no es canopy_backup (no se muestra' "postgresql://$PW64@$POOL:5432/postgres?sslmode=require"
url_case 'quedó entre corchetes' "postgresql://canopy_backup.$TREF:[YOUR-PASSWORD]@$POOL:5432/postgres?sslmode=require"
url_case 'quedó entre corchetes' "postgresql://canopy_backup.$TREF:[$PW64]@$POOL:5432/postgres?sslmode=require"
url_case 'el puerto es 6543' "postgresql://canopy_backup.$TREF:$PW64@$POOL:6543/postgres?sslmode=require"
url_case 'es la conexión directa' "postgresql://canopy_backup.$TREF:$PW64@db.$TREF.supabase.co:5432/postgres?sslmode=require"
url_case 'le falta el proyecto' "postgresql://canopy_backup:$PW64@$POOL:5432/postgres?sslmode=require"
url_case 'de otro proyecto que el de SUPABASE_URL' "postgresql://canopy_backup.zyxwvutsrqponmlkjihg:$PW64@$POOL:5432/postgres?sslmode=require"
url_case 'no es la de 64 caracteres' "postgresql://canopy_backup.$TREF:${PW64:0:60}@$POOL:5432/postgres?sslmode=require"
url_case 'falta ?sslmode=require' "postgresql://canopy_backup.$TREF:$PW64@$POOL:5432/postgres"
url_case 'solo puede ir sslmode=require' "$GOOD&user=postgres.$TREF"
url_case 'el puerto es 6543' "postgresql://canopy_backup.$TREF:$PW64@${POOL^^}.:6543/postgres?sslmode=require"   # the host in upper case with a trailing dot is still the pooler
url_case 'solo puede ir sslmode=require' "postgresql://canopy_backup.$TREF:$PW64@$POOL:5432/postgres?options=-c%20role%3Dpostgres&sslmode=require"
url_case 'solo puede ir sslmode=require' "postgresql://canopy_backup:test-only-backup@127.0.0.1:1/canopy_prodsim${SFX}?user=postgres"
url_case 'un espacio o un salto de línea' "$GOOD
"
url_case 'trae una llave PRIVADA' "$GOOD" "$RECIPIENTS $THROWAWAY_KEY"
url_case 'no es una pública age1' "$GOOD" "$RECIPIENTS age1short"
CANOPY_DB_URL="$GOOD" AGE_RECIPIENTS="$RECIPIENTS" SUPABASE_URL="https://$TREF.supabase.co" BACKUP_CHECK_ONLY=url \
  bash "$ROOT/ops/backup/backup.sh" > "$T/url-ok.log" 2>&1 && grep -q 'secretos en orden' "$T/url-ok.log" && ! grep -q "$PW64" "$T/url-ok.log" \
  || { sed "s/$PW64/<64-hex>/g" "$T/url-ok.log"; echo "  FAIL  the right secrets did not pass the check"; exit 1; }
# the connection check (BACKUP_CHECK_ONLY=1, the private repository's "Comprobar la conexión"): logs in as
# canopy_backup, reads its rights and stops; nothing copied, uploaded or recorded in canopy.backup_runs
runs_before="$(psql -X -At -d canopy_prodsim${SFX} -c "select count(*) from canopy.backup_runs")"
CANOPY_DB_URL="$DBURL" AGE_RECIPIENTS="$RECIPIENTS" UPLOAD_DIR="$T/offsite-check" BACKUP_SOURCE=cloud BACKUP_CHECK_ONLY=1 \
  bash "$ROOT/ops/backup/backup.sh" > "$T/check-only.log" 2>&1 \
  && grep -q 'conexión verificada: entró canopy_backup' "$T/check-only.log" && grep -qE 'lee ([0-9]+) de \1 tablas del café y no puede cambiar ninguna' "$T/check-only.log" \
  && [ ! -e "$T/offsite-check" ] && [ "$(psql -X -At -d canopy_prodsim${SFX} -c "select count(*) from canopy.backup_runs")" = "$runs_before" ] \
  || { cat "$T/check-only.log"; echo "  FAIL  the connection check did not verify the account, or copied or recorded something"; exit 1; }
# ...a connection check never records anything, not even a failure between the login and its own checks (here: an
# older pg_dump than the server, through a fake pg_dump on PATH)
mkdir -p "$T/oldbin"; printf '#!/bin/sh\necho "pg_dump (PostgreSQL) 9.0"\n' > "$T/oldbin/pg_dump"; chmod +x "$T/oldbin/pg_dump"
if PATH="$T/oldbin:$PATH" CANOPY_DB_URL="$DBURL" AGE_RECIPIENTS="$RECIPIENTS" BACKUP_SOURCE=cloud BACKUP_CHECK_ONLY=1 bash "$ROOT/ops/backup/backup.sh" > "$T/check-oldpg.log" 2>&1 \
   || ! grep -q 'es más viejo que el servidor' "$T/check-oldpg.log" \
   || [ "$(psql -X -At -d canopy_prodsim${SFX} -c "select count(*) from canopy.backup_runs")" != "$runs_before" ]; then
  cat "$T/check-oldpg.log"; echo "  FAIL  the connection check did not stop on an old pg_dump, or recorded that failure"; exit 1; fi
# ...a refused first connection says why in the step line (the summary shows it), without the password, and records
# nothing (a closed port here: the message is libpq's)
if CANOPY_DB_URL="postgresql://canopy_backup:$PW64@127.0.0.1:1/canopy_prodsim${SFX}" AGE_RECIPIENTS="$RECIPIENTS" BACKUP_SOURCE=cloud bash "$ROOT/ops/backup/backup.sh" > "$T/refused.log" 2>&1 \
   || ! grep -qE 'ERROR en el paso: conectar con la base: .*(refused|rechaz).*No se copió nada' "$T/refused.log" \
   || grep -q "$PW64" "$T/refused.log" || grep -q 'no se pudo anotar' "$T/refused.log"; then
  sed "s/$PW64/<64-hex>/g" "$T/refused.log"; echo "  FAIL  a refused first connection: no cause in the step line, the password shown, or a second login tried"; exit 1; fi
# ...and it refuses an account that can change the café's data (and records nothing)
psql -X -q -d canopy_prodsim${SFX} -c "grant insert on public.orders to canopy_backup" >/dev/null
if CANOPY_DB_URL="$DBURL" AGE_RECIPIENTS="$RECIPIENTS" BACKUP_SOURCE=cloud BACKUP_CHECK_ONLY=1 bash "$ROOT/ops/backup/backup.sh" > "$T/check-write.log" 2>&1 \
   || ! grep -q 'canopy_backup puede cambiar 1 tablas' "$T/check-write.log" \
   || [ "$(psql -X -At -d canopy_prodsim${SFX} -c "select count(*) from canopy.backup_runs")" != "$runs_before" ]; then
  psql -X -q -d canopy_prodsim${SFX} -c "revoke insert on public.orders from canopy_backup" >/dev/null
  cat "$T/check-write.log"; echo "  FAIL  the connection check passed an account that can change an order, or recorded the failure"; exit 1; fi
psql -X -q -d canopy_prodsim${SFX} -v ON_ERROR_STOP=1 -c "revoke insert on public.orders from canopy_backup" >/dev/null
# a login that is not canopy_backup is refused after connecting too (here: the right address, but a role switched in
# through the connection options), before anything is read or recorded
psql -X -q -d postgres -c "drop role if exists canopy_test_ident" -c "create role canopy_test_ident nologin" -c "grant canopy_test_ident to canopy_backup" >/dev/null
if PGOPTIONS='-c role=canopy_test_ident' CANOPY_DB_URL="$DBURL" AGE_RECIPIENTS="$RECIPIENTS" BACKUP_SOURCE=cloud bash "$ROOT/ops/backup/backup.sh" > "$T/ident.log" 2>&1 \
   || ! grep -q 'entró la cuenta canopy_test_ident, no canopy_backup' "$T/ident.log" \
   || [ "$(psql -X -At -d canopy_prodsim${SFX} -c "select count(*) from canopy.backup_runs")" != "$runs_before" ]; then
  psql -X -q -d postgres -c "drop role if exists canopy_test_ident" >/dev/null
  cat "$T/ident.log"; echo "  FAIL  a run that logged in as another role was not refused, or recorded something"; exit 1; fi
psql -X -q -d postgres -v ON_ERROR_STOP=1 -c "drop role canopy_test_ident" >/dev/null

# 1) nightly backup
CANOPY_DB_URL="$DBURL" AGE_RECIPIENTS="$RECIPIENTS" RESTORE_TEST_URL="$URL_BASE/postgres" UPLOAD_DIR="$T/offsite" \
  BACKUP_SOURCE=cloud bash "$ROOT/ops/backup/backup.sh" > "$T/backup.log" 2>&1 || { cat "$T/backup.log"; echo "  FAIL  backup run"; exit 1; }
F="$(find "$T/offsite" -name '*.tar.age' | head -1)"
[ -n "$F" ] || { echo "  FAIL  no encrypted backup uploaded"; exit 1; }
grep -q 'restauración: passed' "$T/backup.log" || { cat "$T/backup.log"; echo "  FAIL  restore test did not pass"; exit 1; }
if tar -tf "$F" >/dev/null 2>&1 || grep -qa 'CREATE TABLE\|orders' "$F"; then echo "  FAIL  backup is readable without the key"; exit 1; fi
[ "$(psql -X -At -d canopy_prodsim${SFX} -c "select status || '/' || restore_test from canopy.backup_runs order by id desc limit 1")" = "ok/passed" ] \
  || { echo "  FAIL  backup run not recorded"; exit 1; }
# the row's detail in its documented form (docs/RESPALDOS.md, «Cómo queda anotado»): the database on line 1, the photo
# copy on line 2 (here none was handed to the run)
psql -X -At -d canopy_prodsim${SFX} -c "select detail from canopy.backup_runs order by id desc limit 1" > "$T/detail1.txt"
grep -qE '^base: verificada \([0-9]+ tablas, [0-9]+ filas; contenido idéntico en [0-9]+ tablas\)$' "$T/detail1.txt" \
  && [ "$(sed -n 2p "$T/detail1.txt")" = "fotos: sin dato (esta corrida no recibió el estado de la copia de fotos)" ] && [ "$(wc -l < "$T/detail1.txt")" = 2 ] \
  || { cat "$T/detail1.txt"; echo "  FAIL  the database row's detail is not in its documented form"; exit 1; }

# 2) restore with the recovery key into an empty database that sorts text like most servers (glibc en_US, the
#    postgres image's default): the row and rights fingerprints must not depend on the server's language
psql -X -q -d postgres -c "drop database if exists canopy_restored${SFX} with (force)" \
  -c "create database canopy_restored${SFX} template template0 locale_provider icu icu_locale 'en-US-u-ka-shifted' locale 'C.UTF-8'"
psql -X -q -d canopy_restored${SFX} -f "$ROOT/ops/backup/restore-stub.sql" >/dev/null
bash "$ROOT/ops/backup/restore.sh" "$F" "$T/recovery.key" "$URL_BASE/canopy_restored${SFX}" --yes > "$T/restore.log" 2>&1 \
  || { cat "$T/restore.log"; echo "  FAIL  restore"; exit 1; }
grep -q 'OK: ' "$T/restore.log" || { cat "$T/restore.log"; echo "  FAIL  restored rows differ"; exit 1; }
[ "$(psql -X -At -d canopy_restored${SFX} -c 'select count(*) from public.orders')" = "40" ] || { echo "  FAIL  orders missing after restore"; exit 1; }
# the restored copy still enforces its security rules
psql -X -At -d canopy_restored${SFX} -c "select relrowsecurity from pg_class where oid = 'public.orders'::regclass" | grep -q t \
  || { echo "  FAIL  row level security lost in restore"; exit 1; }
# ...and keeps who may run what: Supabase's default grants must not open the owner's functions to visitors
[ "$(psql -X -At -d canopy_restored${SFX} -c "select has_function_privilege('anon', 'public.make_owner(text)', 'execute') or has_function_privilege('anon', 'public.manager_save_staff(uuid, text, uuid, text, text, boolean, text)', 'execute')")" = "f" ] \
  || { echo "  FAIL  the restore opened owner functions to anonymous visitors"; exit 1; }
# refuses to restore over a database that has data
if bash "$ROOT/ops/backup/restore.sh" "$F" "$T/owner.key" "$URL_BASE/canopy_restored${SFX}" --yes > /dev/null 2>&1; then
  echo "  FAIL  restore overwrote a non-empty database"; exit 1; fi

# 2b) a busy backup: a sale is saved while the copy is made (right after pg_dump, before the rows are counted again).
#     The copy holds the rows of its own moment; restore.sh must compare with what the copy holds, not with the
#     count taken after it
mkdir -p "$T/busybin"
cat > "$T/busybin/pg_dump" <<SH
#!/usr/bin/env bash
"$(command -v pg_dump)" "\$@" || exit \$?
case " \$* " in *" --format=custom "*)
  psql -X -q -d canopy_prodsim${SFX} -v ON_ERROR_STOP=1 -c "insert into public.orders (id, total_crc, payment_method, paid, status) values (gen_random_uuid(), 777, 'card', true, 'done')" >/dev/null;;
esac
SH
chmod +x "$T/busybin/pg_dump"
PATH="$T/busybin:$PATH" CANOPY_DB_URL="$DBURL" AGE_RECIPIENTS="$RECIPIENTS" RESTORE_TEST_URL="$URL_BASE/postgres" UPLOAD_DIR="$T/offsite-busy" \
  BACKUP_SOURCE=manual bash "$ROOT/ops/backup/backup.sh" > "$T/backup-busy.log" 2>&1 || { cat "$T/backup-busy.log"; echo "  FAIL  busy backup run"; exit 1; }
grep -q 'restauración: passed' "$T/backup-busy.log" && grep -q 'con movimiento durante la copia' "$T/backup-busy.log" \
  || { cat "$T/backup-busy.log"; echo "  FAIL  busy backup: no sale saved during the copy, or the restore test failed"; exit 1; }
[ "$(psql -X -At -d canopy_prodsim${SFX} -c 'select count(*) from public.orders')" = "41" ] || { echo "  FAIL  busy backup: the sale during the copy is missing"; exit 1; }
FB="$(find "$T/offsite-busy" -name '*.tar.age' | head -1)"
psql -X -q -d postgres -c "drop database if exists canopy_restored${SFX}_busy with (force)" -c "create database canopy_restored${SFX}_busy"
psql -X -q -d canopy_restored${SFX}_busy -f "$ROOT/ops/backup/restore-stub.sql" >/dev/null
bash "$ROOT/ops/backup/restore.sh" "$FB" "$T/recovery.key" "$URL_BASE/canopy_restored${SFX}_busy" --yes > "$T/restore-busy.log" 2>&1 \
  || { cat "$T/restore-busy.log"; echo "  FAIL  restore of a backup taken while a sale was saved"; exit 1; }
grep -q 'OK: ' "$T/restore-busy.log" || { cat "$T/restore-busy.log"; echo "  FAIL  busy backup: restored rows differ"; exit 1; }
[ "$(psql -X -At -d canopy_restored${SFX}_busy -c 'select count(*) from public.orders')" = "40" ] || { echo "  FAIL  busy backup: the copy is not the dump's moment"; exit 1; }

# 2c) a copy taken with version 7's contract applied (supabase/contrato/0048_sitio_contrato.sql): the restore keeps the
#     tables of public unreadable without a session, the new ones too (Supabase's default grants, given back after the
#     load, would reopen those: review 2026-12-09). The contract is reverted afterwards, for the steps below
psql -X -q -v ON_ERROR_STOP=1 --single-transaction -d canopy_prodsim${SFX} -f "$ROOT/supabase/contrato/0048_sitio_contrato.sql" > "$T/contrato.log" 2>&1 \
  || { cat "$T/contrato.log"; echo "  FAIL  the contract on the migrated copy"; exit 1; }
CANOPY_DB_URL="$DBURL" AGE_RECIPIENTS="$RECIPIENTS" RESTORE_TEST_URL="$URL_BASE/postgres" UPLOAD_DIR="$T/offsite-contrato" \
  BACKUP_SOURCE=manual bash "$ROOT/ops/backup/backup.sh" > "$T/backup-contrato.log" 2>&1 && grep -q 'restauración: passed' "$T/backup-contrato.log" \
  || { cat "$T/backup-contrato.log"; echo "  FAIL  the backup of a database with the contract, or its restore test"; exit 1; }
FC="$(find "$T/offsite-contrato" -name '*.tar.age' | head -1)"
psql -X -q -d postgres -c "drop database if exists canopy_restored${SFX}_contrato with (force)" -c "create database canopy_restored${SFX}_contrato"
psql -X -q -d canopy_restored${SFX}_contrato -f "$ROOT/ops/backup/restore-stub.sql" >/dev/null
bash "$ROOT/ops/backup/restore.sh" "$FC" "$T/recovery.key" "$URL_BASE/canopy_restored${SFX}_contrato" --yes > "$T/restore-contrato.log" 2>&1 \
  && grep -q 'OK: ' "$T/restore-contrato.log" || { cat "$T/restore-contrato.log"; echo "  FAIL  restore of a copy with the contract"; exit 1; }
got="$(psql -X -q -At -d canopy_restored${SFX}_contrato -v ON_ERROR_STOP=1 -c "create table public.t_contrato (x int)" \
  -c "select has_table_privilege('anon', 'public.menu_items', 'select')::text || ' ' || has_table_privilege('anon', 'public.t_contrato', 'select')::text
             || ' ' || has_table_privilege('authenticated', 'public.t_contrato', 'select')::text")"
[ "$got" = "false false true" ] || { echo "  FAIL  the restore reopened what the contract closed (menu read, new table read, staff read: $got; want false false true)"; exit 1; }
psql -X -q -d postgres -c "drop database canopy_restored${SFX}_contrato with (force)"
psql -X -q -v ON_ERROR_STOP=1 --single-transaction -d canopy_prodsim${SFX} -f "$ROOT/supabase/tools/reversion-0048.sql" > "$T/reversion-0048.log" 2>&1 \
  || { cat "$T/reversion-0048.log"; echo "  FAIL  reverting the contract on the migrated copy"; exit 1; }

# 5) the backup in two independent parts (D-074, after the outage of November 2026): the database on its own, the photos
#    apart and incremental. Storage is the stand-in again, with photos that carry a size and an ETag (the md5 of a single
#    upload) the way Supabase records them. The photo part writes nothing in the database: its state rides in the next
#    database row. The account reads the photo list as in production (supabase/tools/backup-account.sql)
psql -X -q -d canopy_prodsim${SFX} -v ON_ERROR_STOP=1 -f "$ROOT/supabase/tools/backup-account.sql" > "$T/account5.log" 2>&1 \
  || { cat "$T/account5.log"; echo "  FAIL  backup-account.sql on the migrated copy"; exit 1; }
psql -X -q -d canopy_prodsim${SFX} -v ON_ERROR_STOP=1 -c "alter role canopy_backup login password 'test-only-backup'" >/dev/null
P5=$((WWW_PORT + 1)); W5="$T/www5"; C5="$T/ctl5"; L5="$T/requests5.log"; O5="$T/fotos5"
mkdir -p "$W5/menu-photos" "$C5"; : > "$L5"
python3 -I "$HERE/storage-stub.py" "$W5" "$P5" "$C5" "$L5" >/dev/null 2>&1 & WWW5_PID=$!
trap 'kill "$WWW5_PID" 2>/dev/null || true; reset_6i; reset_pw; rm -rf "$T"' EXIT
put_photo() {  # name content → the file Storage serves and its row in storage.objects (size and ETag as Supabase keeps them)
  mkdir -p "$(dirname "$W5/menu-photos/$1")"; printf '%s' "$2" > "$W5/menu-photos/$1"
  psql -X -q -d canopy_prodsim${SFX} -v ON_ERROR_STOP=1 -c "delete from storage.objects where bucket_id = 'menu-photos' and name = '$1'" \
    -c "insert into storage.objects (bucket_id, name, metadata) values ('menu-photos', '$1',
          jsonb_build_object('size', $(printf '%s' "$2" | wc -c), 'eTag', '\"$(printf '%s' "$2" | md5sum | cut -d' ' -f1)\"', 'mimetype', 'image/png'))" >/dev/null
}
put_photo cafe/latte.png 'latte arte'; put_photo desayunos/gallo-pinto.jpg 'gallo pinto con huevo'; put_photo postres/tres-leches.jpg 'tres leches'
for _ in $(seq 1 50); do curl -fsS -o /dev/null "http://127.0.0.1:$P5/storage/v1/object/public/menu-photos/cafe/latte.png" 2>/dev/null && break; sleep 0.1; done
: > "$L5"
fotos() {  # label VAR=value... → the photo part, its log in $T/f-<label>.log, its exit code returned
  local label="$1"; shift
  sleep 1   # a photo file is named to the second: one per second at most
  env CANOPY_DB_URL="$DBURL" AGE_RECIPIENTS="$RECIPIENTS" SUPABASE_URL="http://127.0.0.1:$P5" UPLOAD_DIR="$O5" BACKUP_PART=fotos \
      BACKUP_SOURCE=manual "$@" bash "$ROOT/ops/backup/backup.sh" > "$T/f-$label.log" 2>&1
}
base() {  # label VAR=value... → the database part with its restore test, its log in $T/b-<label>.log
  local label="$1"; shift
  env CANOPY_DB_URL="$DBURL" AGE_RECIPIENTS="$RECIPIENTS" RESTORE_TEST_URL="$URL_BASE/postgres" UPLOAD_DIR="$T/offsite5" \
      BACKUP_SOURCE=cloud "$@" bash "$ROOT/ops/backup/backup.sh" > "$T/b-$label.log" 2>&1
}
asked() { wc -l < "$L5" | tr -d ' '; }
rows() { psql -X -At -d canopy_prodsim${SFX} -c "select count(*) from canopy.backup_runs"; }
last_row() { psql -X -At -d canopy_prodsim${SFX} -c "select status || '/' || restore_test from canopy.backup_runs order by id desc limit 1"; }
last_detail() { psql -X -At -d canopy_prodsim${SFX} -c "select detail from canopy.backup_runs order by id desc limit 1"; }
newest_photo_file() { find "$O5" -name 'canopy-fotos-*.tar.age' | awk -F/ '{ print $NF "\t" $0 }' | LC_ALL=C sort | tail -1 | cut -f2; }   # by name
manifest_of() { age -d -i "$T/owner.key" "$1" | tar -xOf - --wildcards '*/manifest.json'; }
r0="$(rows)"

# 5a) the first photo copy: each listed photo downloaded once and checked; nothing written in the database
fotos a FOTOS_ESTADO_NUEVO="$T/st-a" && grep -q 'fotos: completas (3 de 3; 3 nuevas, 0 ya copiadas) · ' "$T/f-a.log" \
  && [ "$(asked)" = 3 ] && [ "$(rows)" = "$r0" ] && grep -qE '^fotos: completas \(3 de 3; 3 nuevas, 0 ya copiadas\) · [0-9T:-]+Z$' "$T/st-a/estado.txt" \
  || { cat "$T/f-a.log"; echo "  FAIL  5a the first photo copy (3 of 3, three downloads, no database row)"; exit 1; }
FA="$(newest_photo_file)"
if tar -tf "$FA" >/dev/null 2>&1; then echo "  FAIL  5a the photo file is readable without the key"; exit 1; fi
age -d -i "$T/recovery.key" "$FA" | tar -tf - > "$T/fa.txt"
[ "$(grep -c '/storage/menu-photos/.*\.\(png\|jpg\)$' "$T/fa.txt")" = 3 ] && grep -q '/manifest.json$' "$T/fa.txt" \
  || { cat "$T/fa.txt"; echo "  FAIL  5a the photo file does not hold the three photos and the manifest"; exit 1; }
manifest_of "$FA" | python3 -I -c 'import json, sys; m = json.load(sys.stdin); assert len(m["objetos"]) == 3 and not m["faltan"] and {e["comprobada"] for e in m["objetos"]} == {"md5"}, m' \
  || { echo "  FAIL  5a the manifest does not list the three photos checked by their md5"; exit 1; }

# 5b) incremental: the same photos are not downloaded again (same name, size and ETag, copied in the last 7 days)
fotos b FOTOS_ESTADO_DIR="$T/st-a" FOTOS_ESTADO_NUEVO="$T/st-b" && grep -q 'fotos: completas (3 de 3; 0 nuevas, 3 ya copiadas) · ' "$T/f-b.log" \
  && [ "$(asked)" = 3 ] || { cat "$T/f-b.log"; echo "  FAIL  5b the incremental copy downloaded what the copy holds"; exit 1; }
# ...a new photo and two changed ones (another size; the same size with a new ETag) are the only downloads
put_photo cafe/capuchino.png 'capuchino'; put_photo postres/tres-leches.jpg 'tres leches de coco'; put_photo cafe/latte.png 'LATTE ARTE'
fotos c FOTOS_ESTADO_DIR="$T/st-b" FOTOS_ESTADO_NUEVO="$T/st-c" && grep -q 'fotos: completas (4 de 4; 3 nuevas, 1 ya copiadas) · ' "$T/f-c.log" \
  && [ "$(asked)" = 6 ] && [ "$(tail -3 "$L5" | sort | tr '\n' ' ')" = "/storage/v1/object/public/menu-photos/cafe/capuchino.png /storage/v1/object/public/menu-photos/cafe/latte.png /storage/v1/object/public/menu-photos/postres/tres-leches.jpg " ] \
  || { cat "$T/f-c.log" "$L5"; echo "  FAIL  5c only the new and the changed photos are downloaded"; exit 1; }
FC="$(newest_photo_file)"

# 5d) the database part carries the photo part's last state in its row, and never asks Storage itself
base d FOTOS_ESTADO="$T/st-c/estado.txt" && grep -q 'restauración: passed' "$T/b-d.log" && [ "$(asked)" = 6 ] && [ "$(last_row)" = ok/passed ] \
  || { cat "$T/b-d.log"; echo "  FAIL  5d the database part"; exit 1; }
last_detail > "$T/detail-d.txt"
grep -qE '^base: verificada \(' "$T/detail-d.txt" && [ "$(sed -n 2p "$T/detail-d.txt")" = "$(cat "$T/st-c/estado.txt")" ] \
  || { cat "$T/detail-d.txt"; echo "  FAIL  5d the row does not carry «base: verificada» and the photo copy's state"; exit 1; }

# 5e) Supabase refuses every photo with 402 (the November outage): the photo part says «incompletas», stops asking after
#     three refusals and keeps what it had; the database copy is still made, restore-tested, encrypted and recorded
echo 402 > "$C5/todo"
r1="$(rows)"
if fotos e FOTOS_ESTADO_DIR="$T/st-c" FOTOS_ESTADO_NUEVO="$T/st-e" FOTOS_RENOVAR_DIAS=0; then
  cat "$T/f-e.log"; echo "  FAIL  5e a photo copy refused with 402 ended green"; exit 1; fi
grep -q 'fotos: incompletas (0 de 4; faltan 4: HTTP 402) · ' "$T/f-e.log" && grep -qE '^fotos: incompletas \(0 de 4; faltan 4: HTTP 402\) · ' "$T/st-e/estado.txt" \
  && [ "$(asked)" = 9 ] && [ "$(rows)" = "$r1" ] \
  || { cat "$T/f-e.log"; echo "  FAIL  5e the 402 copy: not «incompletas (0 de 4)», more than three requests, or a database row"; exit 1; }
manifest_of "$(newest_photo_file)" | python3 -I -c '
import json, sys
m = json.load(sys.stdin)
assert not m["objetos"] and len(m["faltan"]) == 4, m
assert sum(f["motivo"] == "HTTP 402" for f in m["faltan"]) == 3 and sum(f["motivo"].startswith("no se intentó") for f in m["faltan"]) == 1, m
assert all(f["anterior"] and f["anterior"]["archivo"].startswith("canopy-fotos-") for f in m["faltan"]), m' \
  || { echo "  FAIL  5e the manifest does not name the refusals and the older copy of each photo"; exit 1; }
rm -rf "$T/offsite5"
base e FOTOS_ESTADO="$T/st-e/estado.txt" && grep -q 'restauración: passed' "$T/b-e.log" && [ "$(asked)" = 9 ] && [ "$(last_row)" = ok/passed ] \
  || { cat "$T/b-e.log"; echo "  FAIL  5e under a 402 the database copy was not made, verified and recorded"; exit 1; }
FE="$(find "$T/offsite5" -name 'canopy-respaldo-*.tar.age' | head -1)"
[ -n "$FE" ] && ! tar -tf "$FE" >/dev/null 2>&1 && age -d -i "$T/recovery.key" "$FE" | tar -tf - > "$T/fe.txt" && grep -q '/app.dump$' "$T/fe.txt" \
  || { echo "  FAIL  5e the database copy under a 402 is missing, readable without the key, or holds no dump"; exit 1; }
[ "$(last_detail | sed -n 2p)" = "$(cat "$T/st-e/estado.txt")" ] || { last_detail; echo "  FAIL  5e the row does not say the photos are incomplete"; exit 1; }
# ...with a copy fresher than FOTOS_RENOVAR_DIAS nothing needs downloading: «completas» is true, and nothing is asked
fotos e2 FOTOS_ESTADO_DIR="$T/st-c" FOTOS_ESTADO_NUEVO="$T/st-e2" && grep -q 'fotos: completas (4 de 4; 0 nuevas, 4 ya copiadas) · ' "$T/f-e2.log" \
  && [ "$(asked)" = 9 ] || { cat "$T/f-e2.log"; echo "  FAIL  5e a fresh copy under a 402"; exit 1; }
# ...but a copy older than that is never «completas» while the photos cannot be downloaded again
python3 -I - "$T/st-c/manifest.json" "$T/st-old" <<'PY'
import datetime as dt, json, os, sys
m = json.load(open(sys.argv[1])); old = (dt.datetime.now(dt.timezone.utc) - dt.timedelta(days=8)).strftime('%Y-%m-%dT%H:%M:%SZ')
for e in m['objetos']: e['fecha'] = old
os.makedirs(sys.argv[2]); json.dump(m, open(os.path.join(sys.argv[2], 'manifest.json'), 'w'))
PY
if fotos e3 FOTOS_ESTADO_DIR="$T/st-old" FOTOS_ESTADO_NUEVO="$T/st-e3"; then cat "$T/f-e3.log"; echo "  FAIL  5e an 8-day-old copy under a 402 ended green"; exit 1; fi
grep -q 'fotos: incompletas (0 de 4; ' "$T/f-e3.log" || { cat "$T/f-e3.log"; echo "  FAIL  5e an 8-day-old copy under a 402 was not «incompletas»"; exit 1; }
rm -f "$C5/todo"

# 5f) one photo missing from Storage (404): «incompletas (3 de 4)», the photo named; its older copy stays reachable
rm "$W5/menu-photos/cafe/capuchino.png"
if fotos f FOTOS_ESTADO_DIR="$T/st-c" FOTOS_ESTADO_NUEVO="$T/st-f" FOTOS_RENOVAR_DIAS=0; then cat "$T/f-f.log"; echo "  FAIL  5f a copy with a photo missing ended green"; exit 1; fi
grep -q 'fotos: incompletas (3 de 4; faltan 1: HTTP 404) · ' "$T/f-f.log" && grep -q 'aviso: falta menu-photos/cafe/capuchino.png (HTTP 404)' "$T/f-f.log" \
  || { cat "$T/f-f.log"; echo "  FAIL  5f the missing photo is not named, or the copy is not «incompletas (3 de 4)»"; exit 1; }
# the owner's restore of the photos (ops/backup/restore-fotos.sh): the newest file's manifest, the files it names, each
# photo checked by its sha256; the missing one from the file that held it before
bash "$ROOT/ops/backup/restore-fotos.sh" "$O5" "$T/recovery.key" "$T/photos5" > "$T/restore-fotos5.log" 2>&1 \
  && grep -q '^OK: 4 de 4 fotos restauradas y comprobadas (copia del .*; 1 en su versión anterior)$' "$T/restore-fotos5.log" \
  && cmp -s "$T/photos5/menu-photos/postres/tres-leches.jpg" "$W5/menu-photos/postres/tres-leches.jpg" \
  && [ "$(cat "$T/photos5/menu-photos/cafe/capuchino.png")" = capuchino ] \
  || { cat "$T/restore-fotos5.log"; echo "  FAIL  5f the photos could not be restored from the chain of photo files"; exit 1; }
# ...a file of the chain that is not in the folder is named, and the restore says it is not complete
mkdir -p "$T/aside"; mv "$FC" "$FC.sha256" "$T/aside/"
if bash "$ROOT/ops/backup/restore-fotos.sh" "$O5" "$T/owner.key" "$T/photos5b" > "$T/restore-fotos5b.log" 2>&1; then
  cat "$T/restore-fotos5b.log"; echo "  FAIL  5f a restore without a file of the chain said it was complete"; exit 1; fi
grep -q "FALTA el archivo $(basename "$FC") en la carpeta" "$T/restore-fotos5b.log" && grep -q '^FALTAN 1 de 4 fotos' "$T/restore-fotos5b.log" \
  || { cat "$T/restore-fotos5b.log"; echo "  FAIL  5f the missing file of the chain is not named"; exit 1; }
mv "$T/aside/"* "$(dirname "$FC")/"
# ...a newest file made without the previous state (the cache lost): the photo it missed is found in an older file
if fotos f2 FOTOS_ESTADO_NUEVO="$T/st-f2"; then cat "$T/f-f2.log"; echo "  FAIL  5f a copy with a photo missing ended green"; exit 1; fi
bash "$ROOT/ops/backup/restore-fotos.sh" "$O5" "$T/owner.key" "$T/photos5c" > "$T/restore-fotos5c.log" 2>&1 \
  && grep -q '^OK: 4 de 4 fotos restauradas y comprobadas (copia del .*; 1 de un archivo más viejo)$' "$T/restore-fotos5c.log" \
  || { cat "$T/restore-fotos5c.log"; echo "  FAIL  5f a photo missed by the newest file was not found in an older one"; exit 1; }
put_photo cafe/capuchino.png 'capuchino'

# 5g) never a false «completas»: the same size with other bytes (another ETag), a file longer than Storage says, a row
#     without a size; then the same bytes without an ETag header (the md5 decides)
printf 'gallo pinto con HUEVO' > "$W5/menu-photos/desayunos/gallo-pinto.jpg"
printf 'tres leches de coco y mas' > "$W5/menu-photos/postres/tres-leches.jpg"
psql -X -q -d canopy_prodsim${SFX} -v ON_ERROR_STOP=1 -c "update storage.objects set metadata = metadata - 'size' where name = 'cafe/capuchino.png'"
if fotos g FOTOS_ESTADO_DIR="$T/st-c" FOTOS_ESTADO_NUEVO="$T/st-g" FOTOS_RENOVAR_DIAS=0; then cat "$T/f-g.log"; echo "  FAIL  5g wrong photos ended green"; exit 1; fi
grep -q 'fotos: incompletas (1 de 4; faltan 3: ' "$T/f-g.log" \
  && grep -q 'aviso: falta menu-photos/desayunos/gallo-pinto.jpg (Storage entregó otra versión \[ETag distinto\])' "$T/f-g.log" \
  && grep -q 'aviso: falta menu-photos/postres/tres-leches.jpg (llegó con 25 bytes en vez de 19)' "$T/f-g.log" \
  && grep -q 'aviso: falta menu-photos/cafe/capuchino.png (sin tamaño en Storage)' "$T/f-g.log" \
  || { cat "$T/f-g.log"; echo "  FAIL  5g a photo with other bytes, another size or no size counted as copied"; exit 1; }
touch "$C5/sin-etag"
if fotos g2 FOTOS_ESTADO_DIR="$T/st-c" FOTOS_ESTADO_NUEVO="$T/st-g2" FOTOS_RENOVAR_DIAS=0; then cat "$T/f-g2.log"; echo "  FAIL  5g wrong bytes without an ETag header ended green"; exit 1; fi
grep -q 'aviso: falta menu-photos/desayunos/gallo-pinto.jpg (el contenido no coincide con su ETag)' "$T/f-g2.log" \
  || { cat "$T/f-g2.log"; echo "  FAIL  5g other bytes of the same size without an ETag header counted as copied"; exit 1; }
rm -f "$C5/sin-etag"
# ...and the same other bytes while the answer's ETag header is exactly the one Storage recorded: the md5 still decides
mkdir -p "$C5/etag/menu-photos/desayunos"
printf '%s' 'gallo pinto con huevo' | md5sum | cut -d' ' -f1 > "$C5/etag/menu-photos/desayunos/gallo-pinto.jpg"
if fotos g2b FOTOS_ESTADO_DIR="$T/st-c" FOTOS_ESTADO_NUEVO="$T/st-g2b" FOTOS_RENOVAR_DIAS=0; then cat "$T/f-g2b.log"; echo "  FAIL  5g wrong bytes under the recorded ETag ended green"; exit 1; fi
grep -q 'aviso: falta menu-photos/desayunos/gallo-pinto.jpg (el contenido no coincide con su ETag)' "$T/f-g2b.log" \
  || { cat "$T/f-g2b.log"; echo "  FAIL  5g other bytes of the same size under the recorded ETag header counted as copied"; exit 1; }
rm -rf "$C5/etag"
put_photo desayunos/gallo-pinto.jpg 'gallo pinto con huevo'; put_photo postres/tres-leches.jpg 'tres leches de coco'; put_photo cafe/capuchino.png 'capuchino'
# ...the database part passes on only a state line of the documented form: a «completas» with a photo missing, a line
#    without its time, a state that is not there, each becomes «fotos: sin dato»
printf 'fotos: completas (3 de 4) · 2026-12-08T08:00:00Z\n' > "$T/estado-falso.txt"
printf 'fotos: completas (4 de 4; 0 nuevas, 4 ya copiadas)\n' > "$T/estado-sin-hora.txt"
for st in estado-falso estado-sin-hora; do
  base "g3-$st" FOTOS_ESTADO="$T/$st.txt" RESTORE_TEST_URL= \
    && [ "$(last_detail | sed -n 2p)" = "fotos: sin dato (el estado de la copia de fotos no tiene la forma esperada)" ] \
    || { cat "$T/b-g3-$st.log"; last_detail; echo "  FAIL  5g the database row passed on a state line of another form ($st)"; exit 1; }
done
base g4 FOTOS_ESTADO="$T/no-existe.txt" RESTORE_TEST_URL= \
  && [ "$(last_detail | sed -n 2p)" = "fotos: sin dato (todavía no hay una copia de fotos registrada)" ] \
  || { cat "$T/b-g4.log"; last_detail; echo "  FAIL  5g the database row with no photo state"; exit 1; }

# 5h) an empty bucket: «completas (0 de 0)», said as such
fotos h STORAGE_BUCKETS=fotos-vacias FOTOS_ESTADO_NUEVO="$T/st-h" && grep -q 'fotos: completas (0 de 0; depósito vacío) · ' "$T/f-h.log" \
  && grep -q 'aviso: el depósito de fotos no tiene ningún archivo' "$T/f-h.log" \
  || { cat "$T/f-h.log"; echo "  FAIL  5h an empty bucket"; exit 1; }

# 5i) the database refuses the connection: each part fails loudly; the photo part's state says «omitidas» and keeps the
#     previous copy's manifest (the next run is still incremental)
r2="$(rows)"; REFUSED="postgresql://canopy_backup:test-only-backup@127.0.0.1:1/canopy_prodsim${SFX}"
if CANOPY_DB_URL="$REFUSED" AGE_RECIPIENTS="$RECIPIENTS" UPLOAD_DIR="$T/offsite5" BACKUP_SOURCE=cloud bash "$ROOT/ops/backup/backup.sh" > "$T/b-i.log" 2>&1; then
  cat "$T/b-i.log"; echo "  FAIL  5i a refused database ended green"; exit 1; fi
grep -q 'ERROR en el paso: conectar con la base: ' "$T/b-i.log" && [ "$(rows)" = "$r2" ] || { cat "$T/b-i.log"; echo "  FAIL  5i the refused database part is not loud"; exit 1; }
if fotos i CANOPY_DB_URL="$REFUSED" FOTOS_ESTADO_DIR="$T/st-c" FOTOS_ESTADO_NUEVO="$T/st-i"; then cat "$T/f-i.log"; echo "  FAIL  5i a refused database ended green (photos)"; exit 1; fi
grep -q 'ERROR en el paso: conectar con la base: ' "$T/f-i.log" && grep -qE '^fotos: omitidas \(falló en: conectar con la base: [^()]*\) · ' "$T/st-i/estado.txt" \
  && cmp -s "$T/st-c/manifest.json" "$T/st-i/manifest.json" \
  || { cat "$T/f-i.log" "$T/st-i/estado.txt"; echo "  FAIL  5i the refused photo part is not loud or lost the previous manifest"; exit 1; }

# 5j) a query that fails after connecting (it used to stop the run with exit 1 and nothing else): the ERROR line, a failed
#     row, a red run; before the dump, and after it (here the account loses a table between the dump and the second count)
psql -X -q -d canopy_prodsim${SFX} -v ON_ERROR_STOP=1 -c "revoke select on public.order_items from canopy_backup"
r3="$(rows)"
if base j FOTOS_ESTADO="$T/st-c/estado.txt"; then cat "$T/b-j.log"; echo "  FAIL  5j a failing query ended green"; exit 1; fi
psql -X -q -d canopy_prodsim${SFX} -v ON_ERROR_STOP=1 -c "grant select on public.order_items to canopy_backup"
grep -q 'ERROR en el paso: contar filas (antes)' "$T/b-j.log" && [ "$(rows)" = "$((r3 + 1))" ] && [ "$(last_row)" = failed/skipped ] \
  && [ "$(last_detail | head -1)" = "base: falló en: contar filas (antes)" ] && [ "$(last_detail | sed -n 2p)" = "$(cat "$T/st-c/estado.txt")" ] \
  || { cat "$T/b-j.log"; last_detail; echo "  FAIL  5j a query failing after connecting is not loud (ERROR line, failed row with the photo state)"; exit 1; }
mkdir -p "$T/revokebin"
cat > "$T/revokebin/pg_dump" <<SH
#!/usr/bin/env bash
"$(command -v pg_dump)" "\$@" || exit \$?
case " \$* " in *" --schema-only "*)
  psql -X -q -d canopy_prodsim${SFX} -v ON_ERROR_STOP=1 -c "revoke select on public.order_items from canopy_backup" >/dev/null;;
esac
SH
chmod +x "$T/revokebin/pg_dump"
if base j2 PATH="$T/revokebin:$PATH"; then cat "$T/b-j2.log"; echo "  FAIL  5j a query failing after the dump ended green"; exit 1; fi
psql -X -q -d canopy_prodsim${SFX} -v ON_ERROR_STOP=1 -c "grant select on public.order_items to canopy_backup"
grep -q 'ERROR en el paso: contar filas (después)' "$T/b-j2.log" && [ "$(last_row)" = failed/skipped ] \
  && [ "$(last_detail | head -1)" = "base: falló en: contar filas (después)" ] \
  || { cat "$T/b-j2.log"; echo "  FAIL  5j a query failing after the dump is not loud"; exit 1; }
# ...and the photo part when the list of photos cannot be read
psql -X -q -d canopy_prodsim${SFX} -v ON_ERROR_STOP=1 -c "revoke select on storage.objects from canopy_backup"
if fotos j3 FOTOS_ESTADO_DIR="$T/st-c" FOTOS_ESTADO_NUEVO="$T/st-j3"; then cat "$T/f-j3.log"; echo "  FAIL  5j an unreadable photo list ended green"; exit 1; fi
psql -X -q -d canopy_prodsim${SFX} -v ON_ERROR_STOP=1 -c "grant select on storage.objects to canopy_backup"
grep -q 'ERROR en el paso: leer la lista de fotos (storage.objects)' "$T/f-j3.log" && grep -q '^fotos: omitidas (falló en: leer la lista de fotos \[storage.objects\]) · ' "$T/st-j3/estado.txt" \
  || { cat "$T/f-j3.log"; echo "  FAIL  5j an unreadable photo list is not loud, or not «omitidas»"; exit 1; }

# 5k) the row is written once the encrypted file is stored (BACKUP_ANOTAR_DESPUES, then BACKUP_PART=anotar with the
#     workflow's step outcome): nothing before; «ok» when stored; «falló» with a red run when GitHub did not keep it
r4="$(rows)"
base k FOTOS_ESTADO="$T/st-c/estado.txt" BACKUP_ANOTAR_DESPUES="$T/anotar-k.json" && [ "$(rows)" = "$r4" ] \
  && grep -q 'se anota en la base cuando el archivo quede guardado' "$T/b-k.log" || { cat "$T/b-k.log"; echo "  FAIL  5k the deferred run recorded at once"; exit 1; }
CANOPY_DB_URL="$DBURL" BACKUP_PART=anotar BACKUP_ANOTAR_DESPUES="$T/anotar-k.json" COPIA_GUARDADA=success BACKUP_SOURCE=cloud \
  bash "$ROOT/ops/backup/backup.sh" > "$T/a-k.log" 2>&1 && [ "$(rows)" = "$((r4 + 1))" ] && [ "$(last_row)" = ok/passed ] \
  && [ "$(last_detail | sed -n 2p)" = "$(cat "$T/st-c/estado.txt")" ] \
  && [ "$(psql -X -At -d canopy_prodsim${SFX} -c "select started_at < finished_at and size_bytes > 0 and file_name like 'canopy-respaldo-%.tar.age' from canopy.backup_runs order by id desc limit 1")" = t ] \
  || { cat "$T/a-k.log"; echo "  FAIL  5k the stored copy was not recorded as the run's own"; exit 1; }
base k2 BACKUP_ANOTAR_DESPUES="$T/anotar-k2.json" || { cat "$T/b-k2.log"; echo "  FAIL  5k second deferred run"; exit 1; }
if CANOPY_DB_URL="$DBURL" BACKUP_PART=anotar BACKUP_ANOTAR_DESPUES="$T/anotar-k2.json" COPIA_GUARDADA=failure BACKUP_SOURCE=cloud \
     bash "$ROOT/ops/backup/backup.sh" > "$T/a-k2.log" 2>&1; then cat "$T/a-k2.log"; echo "  FAIL  5k a copy GitHub did not keep was recorded green"; exit 1; fi
grep -q 'ERROR en el paso: guardar la copia cifrada: GitHub no guardó el archivo de esta corrida (failure)' "$T/a-k2.log" && [ "$(last_row)" = failed/passed ] \
  || { cat "$T/a-k2.log"; echo "  FAIL  5k a copy GitHub did not keep is not a failed row"; exit 1; }
if CANOPY_DB_URL="$DBURL" BACKUP_PART=anotar BACKUP_ANOTAR_DESPUES="$T/no-existe.json" COPIA_GUARDADA=success BACKUP_SOURCE=cloud \
     FOTOS_ESTADO="$T/st-c/estado.txt" bash "$ROOT/ops/backup/backup.sh" > "$T/a-k3.log" 2>&1; then cat "$T/a-k3.log"; echo "  FAIL  5k recording without a result ended green"; exit 1; fi
# (its failed row carries the photo line like every row, and names no file: the database copy's is unknown)
grep -q 'ERROR en el paso: anotar el resultado: no llegó el resultado de la copia de la base' "$T/a-k3.log" && [ "$(last_row)" = failed/skipped ] \
  && [ "$(last_detail | sed -n 2p)" = "$(cat "$T/st-c/estado.txt")" ] \
  && [ "$(psql -X -At -d canopy_prodsim${SFX} -c "select coalesce(file_name, '') from canopy.backup_runs order by id desc limit 1")" = "" ] \
  || { cat "$T/a-k3.log"; last_detail; echo "  FAIL  5k recording without a result is not loud, or its row lacks the photo line"; exit 1; }
# 5l) the final record refused (EXECUTE on canopy.backup_report taken from the account): a copy that cannot be recorded is
#     a red run with the ERROR line, never a green run without a row; immediate, and deferred through BACKUP_PART=anotar
REPORT_FN="canopy.backup_report(text, text, timestamptz, bigint, text, text, jsonb, text)"
psql -X -q -d canopy_prodsim${SFX} -v ON_ERROR_STOP=1 -c "revoke execute on function $REPORT_FN from canopy_backup"
regrant() { psql -X -q -d canopy_prodsim${SFX} -v ON_ERROR_STOP=1 -c "grant execute on function $REPORT_FN to canopy_backup"; }
r5="$(rows)"
if base l RESTORE_TEST_URL= FOTOS_ESTADO="$T/st-c/estado.txt"; then regrant; cat "$T/b-l.log"; echo "  FAIL  5l a copy whose record was refused ended green"; exit 1; fi
grep -q 'ERROR en el paso: anotar el resultado$' "$T/b-l.log" && grep -q 'no se pudo anotar el resultado en la base' "$T/b-l.log" && [ "$(rows)" = "$r5" ] \
  || { regrant; cat "$T/b-l.log"; echo "  FAIL  5l a refused record is not loud"; exit 1; }
base l2 RESTORE_TEST_URL= BACKUP_ANOTAR_DESPUES="$T/anotar-l2.json" || { regrant; cat "$T/b-l2.log"; echo "  FAIL  5l deferred run"; exit 1; }
if CANOPY_DB_URL="$DBURL" BACKUP_PART=anotar BACKUP_ANOTAR_DESPUES="$T/anotar-l2.json" COPIA_GUARDADA=success BACKUP_SOURCE=cloud \
     bash "$ROOT/ops/backup/backup.sh" > "$T/a-l2.log" 2>&1; then regrant; cat "$T/a-l2.log"; echo "  FAIL  5l a deferred record that was refused ended green"; exit 1; fi
regrant
grep -q 'ERROR en el paso: anotar el resultado en la base$' "$T/a-l2.log" && [ "$(rows)" = "$r5" ] \
  || { cat "$T/a-l2.log"; echo "  FAIL  5l a refused deferred record is not loud"; exit 1; }

# 5m) a photo state older than 36 hours (the photo job stopped, or stopped before writing it) or dated after the run is
#     never passed on as current: the row says «sin dato» with what the old state said
OLD_TS="$(date -u -d '-3 days' +%Y-%m-%dT%H:%M:%SZ)"
printf 'fotos: completas (4 de 4; 0 nuevas, 4 ya copiadas) · %s\nfacturas: copiadas (2) · %s\n' "$OLD_TS" "$OLD_TS" > "$T/estado-viejo.txt"
base m FOTOS_ESTADO="$T/estado-viejo.txt" RESTORE_TEST_URL= \
  && [ "$(last_detail | sed -n 2p)" = "fotos: sin dato (el último estado tiene más de 36 horas: completas, del $OLD_TS)" ] && [ "$(last_detail | wc -l)" = 2 ] \
  && grep -qE 'aviso: el estado de la copia de fotos tiene 7[0-9] horas' "$T/b-m.log" \
  || { cat "$T/b-m.log"; last_detail; echo "  FAIL  5m a three-day-old photo state was passed on as current"; exit 1; }
printf 'fotos: completas (4 de 4; 0 nuevas, 4 ya copiadas) · 2099-01-01T00:00:00Z\n' > "$T/estado-futuro.txt"
base m2 FOTOS_ESTADO="$T/estado-futuro.txt" RESTORE_TEST_URL= \
  && [ "$(last_detail | sed -n 2p)" = "fotos: sin dato (la hora del estado de la copia de fotos es posterior a esta corrida)" ] \
  || { cat "$T/b-m2.log"; last_detail; echo "  FAIL  5m a photo state dated after the run was passed on"; exit 1; }

# 5n) the private files (expense receipts, copied with Storage's S3 keys: rclone here is a stand-in) are listed in the
#     manifest with their sha256 and restored and checked by restore-fotos.sh; a night they are not copied keeps the
#     previous copy's list (they stay restorable), and a failed copy is red
mkdir -p "$T/fakercl"
cat > "$T/fakercl/rclone" <<'SH'
#!/usr/bin/env bash
# test stand-in for «rclone copy supastore:<bucket> <folder>»: two receipts, or a failure when FAKE_RCLONE_FALLA is set
[ "$1" = copy ] || exit 2
[ -z "${FAKE_RCLONE_FALLA:-}" ] || { mkdir -p "$3/2026/12" && printf 'a medias' > "$3/2026/12/f1.pdf"; exit 1; }
mkdir -p "$3/2026/12" && printf 'factura uno' > "$3/2026/12/f1.pdf" && printf 'factura dos' > "$3/2026/12/f2.pdf"
SH
chmod +x "$T/fakercl/rclone"
S3KEYS=(PATH="$T/fakercl:$PATH" STORAGE_S3_KEY_ID=test-only STORAGE_S3_SECRET=test-only STORAGE_S3_ENDPOINT=http://127.0.0.1:1)
fotos n "${S3KEYS[@]}" FOTOS_ESTADO_DIR="$T/st-c" FOTOS_ESTADO_NUEVO="$T/st-n" \
  && grep -qE '^facturas: copiadas \(2\) · ' "$T/st-n/estado.txt" && grep -q '^fotos: completas (4 de 4; ' "$T/st-n/estado.txt" \
  || { cat "$T/f-n.log"; echo "  FAIL  5n the photo copy with two receipts"; exit 1; }
FN="$(newest_photo_file)"
manifest_of "$FN" | python3 -I -c '
import hashlib, json, sys
m = json.load(sys.stdin); p = m["privados"]
assert [(e["bucket"], e["nombre"]) for e in p] == [("expense-receipts", "2026/12/f1.pdf"), ("expense-receipts", "2026/12/f2.pdf")], p
assert p[0]["sha256"] == hashlib.sha256(b"factura uno").hexdigest() and all(e["archivo"] == m["archivo"] for e in p), p' \
  || { echo "  FAIL  5n the receipts are not in the manifest with their sha256"; exit 1; }
restore_n() {  # label → restore-fotos.sh on the photo folder; both receipts must come back, checked
  bash "$ROOT/ops/backup/restore-fotos.sh" "$O5" "$T/recovery.key" "$T/photos5$1" > "$T/restore-fotos5$1.log" 2>&1 \
    && grep -qE '^OK: 4 de 4 fotos restauradas y comprobadas \(copia del .*; además 2 facturas restauradas y comprobadas\)$' "$T/restore-fotos5$1.log" \
    && [ "$(cat "$T/photos5$1/expense-receipts/2026/12/f1.pdf")" = 'factura uno' ] && [ "$(cat "$T/photos5$1/expense-receipts/2026/12/f2.pdf")" = 'factura dos' ] \
    || { cat "$T/restore-fotos5$1.log"; echo "  FAIL  5n the receipts were not restored and checked ($1)"; exit 1; }
}
restore_n n
# ...a night without the keys keeps the previous copy's receipts in the list (in the older file)
fotos n2 FOTOS_ESTADO_DIR="$T/st-n" FOTOS_ESTADO_NUEVO="$T/st-n2" && grep -q 'aviso: 2 facturas de una copia anterior siguen en la lista' "$T/f-n2.log" \
  || { cat "$T/f-n2.log"; echo "  FAIL  5n a night without the keys dropped the receipts from the list"; exit 1; }
restore_n n2
# ...a failed copy of the receipts: red, half a bucket never packed, the previous ones kept
if fotos n3 "${S3KEYS[@]}" FAKE_RCLONE_FALLA=1 FOTOS_ESTADO_DIR="$T/st-n2" FOTOS_ESTADO_NUEVO="$T/st-n3"; then cat "$T/f-n3.log"; echo "  FAIL  5n a failed copy of the receipts ended green"; exit 1; fi
grep -qE '^facturas: no se copiaron \(falló la copia por S3\) · ' "$T/st-n3/estado.txt" \
  && age -d -i "$T/owner.key" "$(newest_photo_file)" | tar -tf - > "$T/fn3.txt" && ! grep -q 'expense-receipts' "$T/fn3.txt" \
  || { cat "$T/f-n3.log"; echo "  FAIL  5n a failed copy of the receipts is not said, or half of it was packed"; exit 1; }
restore_n n3

# 5o) the downloads stop after FOTOS_SEGUNDOS_MAX: the rest are «no se intentó: tiempo agotado», the state is written
#     and the run is red (never a job stopped by GitHub with no state at all)
echo 2 > "$C5/lento"; a0="$(asked)"
if fotos o FOTOS_ESTADO_DIR="$T/st-c" FOTOS_ESTADO_NUEVO="$T/st-o" FOTOS_RENOVAR_DIAS=0 FOTOS_SEGUNDOS_MAX=3 UPLOAD_DIR="$T/fotos5o"; then
  rm -f "$C5/lento"; cat "$T/f-o.log"; echo "  FAIL  5o a copy that ran out of time ended green"; exit 1; fi
rm -f "$C5/lento"
grep -qE '^fotos: incompletas \([12] de 4; faltan [23]: no se intentó: tiempo agotado\) · ' "$T/st-o/estado.txt" \
  && grep -q 'aviso: las descargas se detuvieron a los 3 segundos' "$T/f-o.log" && [ "$(asked)" -le "$((a0 + 2))" ] \
  || { cat "$T/f-o.log" "$T/st-o/estado.txt"; echo "  FAIL  5o the time limit: not «tiempo agotado», or more than two downloads asked"; exit 1; }

# 5p) most of the photos disappear from Storage at once: never «completas» (red); that night's copy keeps each one with its
#     previous copy, so restoring it brings them back; the next night the copy follows Storage. restore-fotos.sh --archivo
#     restores an earlier night; an emptied bucket is red too; a damaged newest file is named and the previous one used
psql -X -q -d canopy_prodsim${SFX} -v ON_ERROR_STOP=1 -c "delete from storage.objects where bucket_id = 'menu-photos' and name <> 'cafe/latte.png'"
a0="$(asked)"
if fotos p FOTOS_ESTADO_DIR="$T/st-n3" FOTOS_ESTADO_NUEVO="$T/st-p"; then cat "$T/f-p.log"; echo "  FAIL  5p three of four photos gone ended green"; exit 1; fi
grep -qE '^fotos: incompletas \(1 de 4; faltan 3: ya no está en Storage\) · ' "$T/st-p/estado.txt" \
  && grep -q 'aviso: desaparecieron de Storage 3 de las 4 fotos de la copia anterior' "$T/f-p.log" && [ "$(asked)" = "$a0" ] \
  || { cat "$T/f-p.log"; echo "  FAIL  5p the photos gone from Storage are not «incompletas», or not said"; exit 1; }
FP="$(newest_photo_file)"
bash "$ROOT/ops/backup/restore-fotos.sh" "$O5" "$T/owner.key" "$T/photos5p" > "$T/restore-fotos5p.log" 2>&1 \
  && grep -qE '^OK: 4 de 4 fotos restauradas y comprobadas \(copia del .*; 3 en su versión anterior; además 2 facturas' "$T/restore-fotos5p.log" \
  && grep -q '3 de esas fotos ya no estaban en Storage esa noche' "$T/restore-fotos5p.log" \
  && [ "$(cat "$T/photos5p/menu-photos/desayunos/gallo-pinto.jpg")" = 'gallo pinto con huevo' ] \
  || { cat "$T/restore-fotos5p.log"; echo "  FAIL  5p the night the photos disappeared does not restore them"; exit 1; }
# ...the next night the copy follows Storage (green), and --archivo brings back the night before
fotos p2 FOTOS_ESTADO_DIR="$T/st-p" FOTOS_ESTADO_NUEVO="$T/st-p2" && grep -qE '^fotos: completas \(1 de 1; 0 nuevas, 1 ya copiadas\) · ' "$T/st-p2/estado.txt" \
  || { cat "$T/f-p2.log"; echo "  FAIL  5p the night after"; exit 1; }
bash "$ROOT/ops/backup/restore-fotos.sh" "$O5" "$T/owner.key" "$T/photos5p2" > "$T/restore-fotos5p2.log" 2>&1 \
  && grep -qE '^OK: 1 de 1 fotos restauradas' "$T/restore-fotos5p2.log" \
  || { cat "$T/restore-fotos5p2.log"; echo "  FAIL  5p the newest copy after the deletion"; exit 1; }
bash "$ROOT/ops/backup/restore-fotos.sh" --archivo "$(basename "$FN")" "$O5" "$T/owner.key" "$T/photos5p3" > "$T/restore-fotos5p3.log" 2>&1 \
  && grep -qE '^OK: 4 de 4 fotos restauradas y comprobadas \(copia del ' "$T/restore-fotos5p3.log" && [ -f "$T/photos5p3/menu-photos/postres/tres-leches.jpg" ] \
  || { cat "$T/restore-fotos5p3.log"; echo "  FAIL  5p --archivo did not restore that night's copy"; exit 1; }
TODAY="$(date -u +%Y-%m-%d)"
bash "$ROOT/ops/backup/restore-fotos.sh" --hasta "$TODAY" "$O5" "$T/owner.key" "$T/photos5p4" > "$T/restore-fotos5p4.log" 2>&1 \
  && grep -qE '^OK: 1 de 1 fotos restauradas' "$T/restore-fotos5p4.log" \
  || { cat "$T/restore-fotos5p4.log"; echo "  FAIL  5p --hasta today is not the newest copy"; exit 1; }
if bash "$ROOT/ops/backup/restore-fotos.sh" --hasta 2026-01-01 "$O5" "$T/owner.key" "$T/photos5p5" > "$T/restore-fotos5p5.log" 2>&1 \
   || ! grep -q 'hecho el 2026-01-01 o antes' "$T/restore-fotos5p5.log"; then
  cat "$T/restore-fotos5p5.log"; echo "  FAIL  5p --hasta a day before every copy restored something"; exit 1; fi
# ...an emptied bucket after a copy with photos: red, never «completas (0 de 0)»
psql -X -q -d canopy_prodsim${SFX} -v ON_ERROR_STOP=1 -c "delete from storage.objects where bucket_id = 'menu-photos'"
if fotos p3 FOTOS_ESTADO_DIR="$T/st-p2" FOTOS_ESTADO_NUEVO="$T/st-p3"; then cat "$T/f-p3.log"; echo "  FAIL  5p an emptied bucket ended green"; exit 1; fi
grep -qE '^fotos: incompletas \(0 de 1; faltan 1: ya no está en Storage\) · ' "$T/st-p3/estado.txt" \
  || { cat "$T/f-p3.log"; echo "  FAIL  5p an emptied bucket is not «incompletas»"; exit 1; }
# ...a damaged newest file (cut short, no .sha256 beside it: a cancelled upload): named as damaged, not as a wrong key,
#    and the previous file's copy restored, said as such; a key that opens none of them is named
cp -r "$O5" "$T/o5-damaged"; NEWEST_D="$(find "$T/o5-damaged" -name 'canopy-fotos-*.tar.age' | awk -F/ '{ print $NF "\t" $0 }' | LC_ALL=C sort | tail -1 | cut -f2)"
head -c 100 "$NEWEST_D" > "$NEWEST_D.cut"; mv "$NEWEST_D.cut" "$NEWEST_D"; rm -f "$NEWEST_D.sha256"
bash "$ROOT/ops/backup/restore-fotos.sh" "$T/o5-damaged" "$T/owner.key" "$T/photos5p6" > "$T/restore-fotos5p6.log" 2>&1 \
  && grep -q "DAÑADO: $(basename "$NEWEST_D") no se pudo descifrar" "$T/restore-fotos5p6.log" && ! grep -q 'Esa llave no abre' "$T/restore-fotos5p6.log" \
  && grep -qE "^OK: 1 de 1 fotos restauradas y comprobadas \(copia del .*ATENCIÓN: no se pudo usar el archivo más nuevo \($(basename "$NEWEST_D")\)" "$T/restore-fotos5p6.log" \
  || { cat "$T/restore-fotos5p6.log"; echo "  FAIL  5p a damaged newest file: not named as damaged, or the previous copy not used"; exit 1; }
age-keygen -o "$T/other.key" 2>/dev/null
if bash "$ROOT/ops/backup/restore-fotos.sh" "$O5" "$T/other.key" "$T/photos5p7" > "$T/restore-fotos5p7.log" 2>&1 \
   || ! grep -q 'La llave no abre los archivos de fotos' "$T/restore-fotos5p7.log"; then
  cat "$T/restore-fotos5p7.log"; echo "  FAIL  5p a key that opens none of the photo files is not named"; exit 1; fi
kill "$WWW5_PID" 2>/dev/null || true

# 3) owner computer: catch up, verify checksums, status
CANOPY_CONF=/dev/null SOURCE_DIR="$T/offsite" DEST="$T/computer" bash "$ROOT/ops/backup/computer/sincronizar-respaldos.sh" > /dev/null \
  || { cat "$T/computer/ESTADO.txt"; echo "  FAIL  computer sync"; exit 1; }
grep -q 'Estado: BIEN' "$T/computer/ESTADO.txt" || { cat "$T/computer/ESTADO.txt"; echo "  FAIL  computer status"; exit 1; }
cmp -s "$F" "$T/computer/archivo/$(basename "$F")" || { echo "  FAIL  computer copy differs"; exit 1; }
# ...the photo files (canopy-fotos-…) never stand for the newest database copy: they are counted on a line of their own
mkdir -p "$T/mixed"; cp "$F" "$F.sha256" "$T/mixed/"; find "$O5" -name 'canopy-fotos-*' -exec cp {} "$T/mixed/" \;
CANOPY_CONF=/dev/null SOURCE_DIR="$T/mixed" DEST="$T/computer2" bash "$ROOT/ops/backup/computer/sincronizar-respaldos.sh" > /dev/null \
  && grep -q 'Estado: BIEN' "$T/computer2/ESTADO.txt" && grep -qx "Más nuevo: $(basename "$F")" "$T/computer2/ESTADO.txt" \
  && grep -qx 'Respaldos de la base guardados en esta computadora: 1' "$T/computer2/ESTADO.txt" \
  && grep -qE '^Archivos de fotos: [1-9][0-9]* \(más nuevo: canopy-fotos-[0-9]{8}-[0-9]{6}Z\.tar\.age\)$' "$T/computer2/ESTADO.txt" \
  || { cat "$T/computer2/ESTADO.txt"; echo "  FAIL  computer status with photo files"; exit 1; }
# ...with photo files only, it says no database copy is there yet (no hours read from a photo file's name)
if CANOPY_CONF=/dev/null SOURCE_DIR="$O5" DEST="$T/computer3" bash "$ROOT/ops/backup/computer/sincronizar-respaldos.sh" > /dev/null 2>&1 \
   || ! grep -q 'todavía no hay ningún respaldo de la base en esta computadora' "$T/computer3/ESTADO.txt" || grep -q 'horas' "$T/computer3/ESTADO.txt"; then
  cat "$T/computer3/ESTADO.txt"; echo "  FAIL  computer status with photo files only"; exit 1; fi

# 4) the private-repository copies of the scripts are identical to the reviewed ones
for f in backup.sh restore-stub.sql; do
  cmp -s "$ROOT/ops/backup/$f" "$ROOT/ops/backup/repositorio-respaldos/$f" || { echo "  FAIL  repositorio-respaldos/$f is out of date"; exit 1; }
done
psql -X -q -d postgres -c "drop database if exists canopy_restored${SFX} with (force)" -c "drop database if exists canopy_prodsim${SFX} with (force)" \
  -c "drop database if exists canopy_restored${SFX}0 with (force)" -c "drop database if exists canopy_restored${SFX}0b with (force)" -c "drop database if exists canopy_restored${SFX}0c with (force)" -c "drop database if exists canopy_legacysim${SFX} with (force)" \
  -c "drop database if exists canopy_restored${SFX}_busy with (force)" -c "drop database if exists canopy_restored${SFX}_contrato with (force)" >/dev/null
echo "  ok    backup pipeline (two independent parts: the database copy made, restore-tested, encrypted and recorded while every photo is refused with 402; photos incremental by name, size and ETag, «incompletas» for a missing, changed, longer or sizeless photo, other bytes under the recorded ETag, many photos gone from Storage at once or an emptied bucket, a download time limit, and never «completas»; «omitidas» with the database refused; every database failure loud, also a query after connecting and after the dump and a refused record; the row written once the file is stored, a stale or future photo state never passed on as current; the photos and the expense receipts restored and checked from their chain of files, an earlier night with --archivo/--hasta, a damaged newest file skipped and named, a wrong key named; the computer's status counts database copies only; before 0000 and after: account self-check (trigger functions too), password tool (refused with nothing changed: a setting that would record it, a pg_tle checker, no account; 64-hex row and login, replaced on a second run, REVISAR statement by statement, a failure carries no password, gives up on a lock before the server would log it) and read-only check, the secrets checked before connecting (the owner's postgres account refused), the connection check, backup, content fingerprints, photos, no logins, encryption, offline-key restore into an en_US-sorting database, a busy backup, a copy with version 7's contract restored still closed, computer sync)"
