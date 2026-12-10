#!/usr/bin/env bash
# Canopy OS · two-connection checks of the punches kept on the tablet (migration 0046, version 6). They need committed
# rows and two connections at the same moment, so they run on a database of their own, built fresh (tests/build-db.sh)
# and dropped at the end. tests/run-sql.sh runs this after the SQL files when it is given no pattern.
# Usage: tests/sql/concurrency-marcas.sh [base database name]
#  1) the same kept punch uploaded by two tabs at the same moment: one keeps it, the other answers «ya estaba»; one row.
#     Once as a race (both released together) and once in a fixed order (the second waits for the person's lock, then
#     finds the row the first one committed);
#  2) the same person confirms the same two punches from two tabs at once: one confirms them, the other answers «ya»;
#     one confirmation each;
#  3) two managers approve the same pair at once (Ana with her PIN, the owner with the phone code): one shift, the other
#     answers «revisada»; then an approval and a rejection of the same pair at once, in a fixed order: the approval
#     stands, the rejection answers «revisada». Never two shifts, never two final decisions, no deadlock;
#  4) the migration's own guard (canopy.migration_begin, which requires the 0045), on its own connection: 0046 applied a
#     second time is refused with its message; 0046 on a database whose last migration is the 0044 (the 0045 reverted) is
#     refused with its message and changes nothing; 0046 after the 0045, reverted and applied again, applies.
# Test PINs only (tests/db/90_seed.sql: Ana manager 4826, Luis staff 5284, Marta staff 6173).
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
# shellcheck source=/dev/null
source "$HERE/pg.sh"
BASE="${1:-${CANOPY_TEST_DB:-canopy_test}}"
DB="${BASE}_conc46"
TMP="$(mktemp -d)"
ANA=a1000000-0000-4000-8000-000000000001; LUIS=a1000000-0000-4000-8000-000000000002; MARTA=a1000000-0000-4000-8000-000000000003
pass=0; fail=0
cleanup() {
  psql -X -q -d postgres -c "select pg_terminate_backend(pid) from pg_stat_activity where datname = '$DB' and pid <> pg_backend_pid()" >/dev/null 2>&1 || true
  psql -X -q -d postgres -c "drop database if exists \"$DB\" with (force)" >/dev/null 2>&1 || true
  rm -rf "$TMP"
}
trap cleanup EXIT
"$HERE/build-db.sh" "$DB" >/dev/null
psql -X -q -d "$DB" -v ON_ERROR_STOP=1 -f "$HERE/sql/_helpers.sql" >/dev/null

q() { psql -X -q -At -d "$DB" -v ON_ERROR_STOP=1 "$@"; }
r() { grep '^R:' | sed 's/^R://' || true; }
ok() {  # label, got, want
  if [ "$2" = "$3" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "  FAIL  $1 — got '$2', want '$3'"; fi
}
until_t() { local i; for i in $(seq 1 200); do [ "$(q -c "$1" 2>/dev/null || true)" = "t" ] && return 0; sleep 0.1; done; return 1; }
# is that connection waiting for a lock (an advisory lock by default; a row lock with "row")
waiting() {
  local ev="= 'advisory'"; [ "${2:-}" = row ] && ev="in ('transactionid', 'tuple')"
  echo "select exists (select 1 from pg_stat_activity where datname = '$DB' and application_name = '$1' and wait_event_type = 'Lock' and wait_event $ev)"
}
gate_close() {
  ( PGAPPNAME="gate-$1" psql -X -q -d "$DB" -c "select pg_advisory_lock(hashtextextended('conc46.$1', 0)); select pg_sleep(120);" >/dev/null 2>&1 || true ) &
  until_t "select exists (select 1 from pg_locks l join pg_stat_activity a using (pid) where a.datname = '$DB' and a.application_name = 'gate-$1' and l.locktype = 'advisory' and l.granted)" \
    || { echo "  FAIL  gate $1 could not be closed"; fail=$((fail + 1)); }
}
gate_open() { q -c "select pg_terminate_backend(pid) from pg_stat_activity where datname = '$DB' and application_name = 'gate-$1'" >/dev/null; }
gate_sql() { echo "select pg_advisory_xact_lock_shared(hashtextextended('conc46.$1', 0));"; }
start() { ( PGAPPNAME="$1" psql -X -q -At -d "$DB" -v ON_ERROR_STOP=1 -f "$TMP/$1.sql" > "$TMP/$1.out" 2>&1 || true ) & bg=$!; }
finish() {
  local p i; for p in "$@"; do for i in $(seq 1 300); do kill -0 "$p" 2>/dev/null || break; sleep 0.1; done; done
  for p in "$@"; do if kill -0 "$p" 2>/dev/null; then echo "  FAIL  a connection never finished"; fail=$((fail + 1)); kill "$p" 2>/dev/null || true; fi; done
  wait "$@" 2>/dev/null || true
}
outcome() { if grep -q 'ERROR' "$TMP/$1.out"; then grep -m1 -o 'ERROR:.*' "$TMP/$1.out"; else r < "$TMP/$1.out" | tail -1; fi; }
# a tab of the tablet (the café login, or the owner's with the phone code: "owner"), in one transaction. With a gate:
# waits at it before the call, or after it ("after": the call done, its locks held until the gate opens)
txn() {  # name, sql, [gate], [after], [owner]
  local who="select test.login('cafe');" g1="" g2=""
  [ "${5:-}" = owner ] && who="select test.login('owner', 'aal2');"
  if [ -n "${3:-}" ]; then if [ "${4:-}" = after ]; then g2="$(gate_sql "$3")"; else g1="$(gate_sql "$3")"; fi; fi
  printf "%s\nbegin;\n%s\nset local role authenticated;\n%s\nreset role;\n%s\ncommit;\n" "$who" "$g1" "$2" "$g2" > "$TMP/$1.sql"
}
cafe1() { printf "select test.login('cafe');\nset role authenticated;\n%s\n" "$1" | q | r; }   # one call from the tablet
k() { printf '58600000-0000-4000-8000-%012d' "$1"; }
sube() {  # n, person, kind, at: the page's upload of a kept punch, answering «false» (kept now) or «true …» (it was there)
  echo "select 'R:' || coalesce(r ->> 'error', (r ->> 'ya_estaba') || coalesce(' ' || (r ->> 'igual'), '')) from (select public.reloj_guardada_subir('$(k "$1")', '$2', '$3', '$4', now(), 'Tableta C46', 'sin conexión') r) x;"
}
rev() {  # decision, motivo, manager, pin, ids...: a review, answering «done:what happened to the first one». Approving
          # sends what the manager's list showed of each punch, read when the review is written (before the tabs start)
  local d="$1" m="$2" g="$3" p="$4"; shift 4
  local ids; ids="$(for n in "$@"; do printf "'%s'::uuid," "$(k "$n")"; done)"; ids="array[${ids%,}]"
  local v="null"
  [ "$d" = aprobar ] && v="'$(q -c "select coalesce(jsonb_object_agg(x::text, public._reloj_efecto(x)), '{}') from unnest($ids) x")'::jsonb"
  echo "select 'R:' || (r ->> 'hechas') || ':' || coalesce(r -> 'resultados' -> 0 ->> 'error', r -> 'resultados' -> 0 ->> 'decision', r ->> 'error') from (select public.reloj_guardadas_revisar($ids, '$d', $m, $g, $p, 'Tableta C46', $v) r) x;"
}

# fixture (committed): the accountant's confirmation recorded, the switch on «hours»; two times of the day for Luis and Marta
q >/dev/null <<SQL
insert into public.compliance_confirmations (key, confirmed_by, reference, note) values ('clock_offline_rules', 'Contadora C46', 'correo C46', 'Fecha de la confirmación: 2026-12-01');
insert into public.settings (key, value, updated_by) values ('clock_offline', '"hours"', 'prueba C46');
SQL
IN1="$(q -c "select date_trunc('minute', now() - interval '9 hours')")"; OUT1="$(q -c "select date_trunc('minute', now() - interval '1 hour')")"
IN2="$(q -c "select date_trunc('minute', now() - interval '8 hours')")"; OUT2="$(q -c "select date_trunc('minute', now() - interval '2 hours')")"
ok "0) (the switch is on)" "$(q -c "select public._reloj_modo()")" "hours"

# 1) the same kept punch uploaded by two tabs at the same moment ---------------------------------------------------------------
gate_close g1
txn conc-a "$(sube 1 "$LUIS" in "$IN1")" g1; start conc-a; A=$bg
txn conc-b "$(sube 1 "$LUIS" in "$IN1")" g1; start conc-b; B=$bg
until_t "$(waiting conc-a)" && until_t "$(waiting conc-b)" || { echo "  FAIL  the two uploads never met at the gate"; fail=$((fail + 1)); }
gate_open g1; finish "$A" "$B"
ok "1) the same kept punch from two tabs at once: one keeps it, the other «ya estaba» (the same punch)" \
   "$(printf '%s\n%s\n' "$(outcome conc-a)" "$(outcome conc-b)" | sort | tr '\n' ' ')" "false true true "
ok "1) ... one row" "$(q -c "select count(*) from public.clock_kept_punches where id = '$(k 1)'")" "1"
gate_close g1b
txn conc-a1 "$(sube 2 "$LUIS" out "$OUT1")" g1b after; start conc-a1; A=$bg
until_t "$(waiting conc-a1)" || { echo "  FAIL  the first upload never reached its gate"; fail=$((fail + 1)); }
txn conc-b1 "$(sube 2 "$LUIS" out "$OUT1")"; start conc-b1; B=$bg
until_t "$(waiting conc-b1)" || { echo "  FAIL  the second upload did not wait for the person's lock"; fail=$((fail + 1)); }
gate_open g1b; finish "$A" "$B"
ok "1) a tab holding the person while it keeps the punch, the other tab the same punch: it waits, then «ya estaba»" \
   "$(outcome conc-a1) / $(outcome conc-b1)" "false / true true"
ok "1) ... one row, Luis has his two punches" "$(q -c "select count(*) from public.clock_kept_punches where staff_id = '$LUIS'")" "2"

# 2) one person confirms the same punches from two tabs at once -----------------------------------------------------------------
ok "2) (Marta's two punches kept)" "$(cafe1 "$(sube 3 "$MARTA" in "$IN2")")$(cafe1 "$(sube 4 "$MARTA" out "$OUT2")")" "falsefalse"
CONF="select 'R:' || (r ->> 'hechas') || '+' || (r ->> 'ya') from (select public.reloj_guardada_confirmar('$MARTA', '6173', array['$(k 3)'::uuid, '$(k 4)'::uuid], true) r) x;"
gate_close g2
txn conc-c1 "$CONF" g2; start conc-c1; A=$bg
txn conc-c2 "$CONF" g2; start conc-c2; B=$bg
until_t "$(waiting conc-c1)" && until_t "$(waiting conc-c2)" || { echo "  FAIL  the two confirmations never met at the gate"; fail=$((fail + 1)); }
gate_open g2; finish "$A" "$B"
ok "2) Marta confirms her two punches from two tabs at once: one confirms them, the other «ya»" \
   "$(printf '%s\n%s\n' "$(outcome conc-c1)" "$(outcome conc-c2)" | sort | tr '\n' ' ')" "0+2 2+0 "
ok "2) ... one confirmation each" "$(q -c "select count(*) from public.clock_kept_reviews where punch_id in ('$(k 3)', '$(k 4)') and action = 'confirmada'")" "2"
ok "2) (Luis confirms his two)" \
   "$(cafe1 "select 'R:' || (public.reloj_guardada_confirmar('$LUIS', '5284', array['$(k 1)'::uuid, '$(k 2)'::uuid], true) ->> 'hechas');")" "2"

# 3) two managers review the same pair at once --------------------------------------------------------------------------------
gate_close g3
txn conc-r1 "$(rev aprobar null "'$ANA'" "'4826'" 1 2)" g3; start conc-r1; A=$bg
txn conc-r2 "$(rev aprobar null null null 1 2)" g3 "" owner; start conc-r2; B=$bg
until_t "$(waiting conc-r1)" && until_t "$(waiting conc-r2)" || { echo "  FAIL  the two approvals never met at the gate"; fail=$((fail + 1)); }
gate_open g3; finish "$A" "$B"
ok "3) Ana (PIN) and the owner (phone code) approve Luis's pair at once: one approves both, the other «revisada»" \
   "$(printf '%s\n%s\n' "$(outcome conc-r1)" "$(outcome conc-r2)" | sort | tr '\n' ' ')" "0:revisada 2:aprobada "
ok "3) ... one shift of 8 h, two approvals, one line in the log" \
   "$(q -c "select (select count(*) || ' ' || coalesce(sum(round(extract(epoch from clock_out - clock_in) / 3600, 2)), 0) from public.time_entries where staff_id = '$LUIS') || ' ' || (select count(*) from public.clock_kept_reviews where punch_id in ('$(k 1)', '$(k 2)') and action = 'aprobada') || ' ' || (select count(*) from public.audit_log where action = 'marcas_guardadas_aprobadas')")" "1 8.00 2 1"
gate_close g3b
txn conc-r3 "$(rev aprobar null "'$ANA'" "'4826'" 3 4)" g3b after; start conc-r3; A=$bg
until_t "$(waiting conc-r3)" || { echo "  FAIL  the approval never reached its gate"; fail=$((fail + 1)); }
txn conc-r4 "$(rev rechazar "'no vino'" null null 3 4)" "" "" owner; start conc-r4; B=$bg
until_t "$(waiting conc-r4)" || { echo "  FAIL  the rejection did not wait for the person's lock"; fail=$((fail + 1)); }
gate_open g3b; finish "$A" "$B"
ok "3) Ana approving Marta's pair (holding her), the owner rejecting it at the same moment: the approval stands, the rejection «revisada»" \
   "$(outcome conc-r3) / $(outcome conc-r4)" "2:aprobada / 0:revisada"
ok "3) ... one shift for Marta, one final decision per punch, none of them a rejection" \
   "$(q -c "select (select count(*) from public.time_entries where staff_id = '$MARTA') || ' ' || (select count(*) from public.clock_kept_reviews where punch_id in ('$(k 3)', '$(k 4)') and action in ('aprobada', 'rechazada')) || ' ' || (select count(*) from public.clock_kept_reviews where action = 'rechazada')")" "1 2 0"
ok "3) ... no deadlock anywhere" "$(grep -l 'deadlock' "$TMP"/*.out 2>/dev/null | wc -l | tr -d ' ')" "0"

# 4) the migration's own guard, on a connection of its own (a refused script stops at its first error: nothing changes) ------
M46="$ROOT/supabase/migrations/0046_marcas_guardadas.sql"; R46="$ROOT/supabase/tools/reversion-0046.sql"
R45="$ROOT/supabase/tools/reversion-0045.sql"; R47="$ROOT/supabase/tools/reversion-0047.sql"   # 0047 (version 7) comes after 0046
err() { psql -X -q -At -d "$DB" -v ON_ERROR_STOP=1 -f "$1" 2>&1 | grep -m1 -o 'ERROR:.*' | sed 's/^ERROR: *//' || true; }
printf 'begin;\n\\i %s\ncommit;\n' "$M46" > "$TMP/m-twice.sql"
ok "4) 0046 applied a second time: refused with its message" "$(err "$TMP/m-twice.sql")" "La migración 46 (marcas_guardadas) ya estaba aplicada: no se cambió nada."
printf 'begin;\n\\i %s\n\\i %s\n\\i %s\n\\i %s\ncommit;\n' "$R47" "$R46" "$R45" "$M46" > "$TMP/m-early.sql"
ok "4) 0046 on a database whose last migration is the 0044 (0047 and 0045 reverted): refused with migration_begin's message" "$(err "$TMP/m-early.sql")" \
   "Falta aplicar antes la migración 45. Esta es la 46; la última aplicada es 44. No se cambió nada."
ok "4) ... nothing changed: 45, 46 and 47 are there, the functions too" \
   "$(q -c "select (select string_agg(version::text, ' ' order by version) from canopy.migrations where version >= 43) || ' ' || (select count(*) from pg_proc where proname ~ 'reloj_' and pronamespace = 'public'::regnamespace) || ' ' || (select count(*) from pg_proc where proname ~ '_en_vivo$' and pronamespace = 'public'::regnamespace)")" "43 44 45 46 47 17 2"
printf "begin;\n\\\\i %s\n\\\\i %s\n\\\\i %s\nselect 'R:' || string_agg(version::text, ' ' order by version) from canopy.migrations where version >= 43;\nrollback;\n" "$R47" "$R46" "$M46" > "$TMP/m-again.sql"
ok "4) 0046 after the 0045, reverted (0047 first) and applied again: it applies (rolled back here)" "$(q -f "$TMP/m-again.sql" 2>&1 | r)" "43 44 45 46"

echo "concurrency-marcas: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
