#!/usr/bin/env bash
# Canopy OS · two-connection checks of the paper notes (migration 0041, version 0). They need committed rows and two
# connections at the same moment, so they run on a database of their own, built fresh (tests/build-db.sh) and dropped at
# the end. tests/run-sql.sh runs this after the SQL files when it is given no pattern.
# Usage: tests/sql/concurrency-papel.sh [base database name]
#  1) the same note number registered from two devices at the same moment (papel_registrar, the page's call), approved by
#     two managers (Ana with her PIN on one, the owner's staff PIN on the other: one manager on both would wait for her own
#     PIN check first): one row and one sale; the other device answers «ya estaba» (error «already», the same note) and
#     that refusal is in the log. Once as a race (both released together) and once in a fixed order (the second waits for
#     the number's lock, then finds the note the first one committed);
#  2) two different numbers of the same day at the same moment: both go in, two rows, no deadlock anywhere.
# Test PINs only (tests/db/90_seed.sql: Ana manager 4826, Dueño owner 7391).
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=/dev/null
source "$HERE/pg.sh"
BASE="${1:-${CANOPY_TEST_DB:-canopy_test}}"
DB="${BASE}_conc41"
TMP="$(mktemp -d)"
ANA=(a1000000-0000-4000-8000-000000000001 4826); DUENO=(a1000000-0000-4000-8000-000000000004 7391)   # staff id and PIN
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
# is that connection waiting for an advisory lock (a gate, or the number's own lock)
waiting() {
  echo "select exists (select 1 from pg_stat_activity where datname = '$DB' and application_name = '$1' and wait_event_type = 'Lock' and wait_event = 'advisory')"
}
gate_close() {
  ( PGAPPNAME="gate-$1" psql -X -q -d "$DB" -c "select pg_advisory_lock(hashtextextended('conc41.$1', 0)); select pg_sleep(120);" >/dev/null 2>&1 || true ) &
  until_t "select exists (select 1 from pg_locks l join pg_stat_activity a using (pid) where a.datname = '$DB' and a.application_name = 'gate-$1' and l.locktype = 'advisory' and l.granted)" \
    || { echo "  FAIL  gate $1 could not be closed"; fail=$((fail + 1)); }
}
gate_open() { q -c "select pg_terminate_backend(pid) from pg_stat_activity where datname = '$DB' and application_name = 'gate-$1'" >/dev/null; }
gate_sql() { echo "select pg_advisory_xact_lock_shared(hashtextextended('conc41.$1', 0));"; }
start() { ( PGAPPNAME="$1" psql -X -q -At -d "$DB" -v ON_ERROR_STOP=1 -f "$TMP/$1.sql" > "$TMP/$1.out" 2>&1 || true ) & bg=$!; }
finish() {
  local p i; for p in "$@"; do for i in $(seq 1 300); do kill -0 "$p" 2>/dev/null || break; sleep 0.1; done; done
  for p in "$@"; do if kill -0 "$p" 2>/dev/null; then echo "  FAIL  a connection never finished"; fail=$((fail + 1)); kill "$p" 2>/dev/null || true; fi; done
  wait "$@" 2>/dev/null || true
}
outcome() { if grep -q 'ERROR' "$TMP/$1.out"; then grep -m1 -o 'ERROR:.*' "$TMP/$1.out"; else r < "$TMP/$1.out" | tail -1; fi; }
# a device of the café (papel.html), in one transaction. With a gate: waits at it before the call, or after it ("after":
# the call done, its locks held until the gate opens)
txn() {  # name, sql, [gate], [after]
  local g1="" g2=""
  if [ -n "${3:-}" ]; then if [ "${4:-}" = after ]; then g2="$(gate_sql "$3")"; else g1="$(gate_sql "$3")"; fi; fi
  printf "select test.login('cafe');\nbegin;\n%s\nset local role authenticated;\n%s\nreset role;\n%s\ncommit;\n" "$g1" "$2" "$g2" > "$TMP/$1.sql"
}
D="$(q -c "select public.cr_today() - 3")"; DD="$(q -c "select to_char(public.cr_today() - 3, 'DD')")"
# the page's call for one note of that day (1× Americano at the note's price), answering «true» (in) or «already true» (it
# was there, the same note) or the refusal
nota() {  # manager's staff id, manager's PIN, number, time, method, price
  echo "select 'R:' || coalesce((r ->> 'error') || ' ' || (r ->> 'same'), r ->> 'error', r ->> 'ok') from (select public.papel_registrar('$1', '$2', jsonb_build_object('number', '$3', 'day', '$D', 'time', '$4', 'payment_method', '$5', 'station', 'Tableta C41', 'lines', jsonb_build_array(jsonb_build_object('menu_item_id', (select id from public.menu_items where name = 'Americano'), 'price_crc', $6, 'qty', 1)))) r) x;"
}

# fixture (committed): the accountant switches the paper notes on for the three days before yesterday (no register those days)
ok "0) (the switch is on)" "$(printf "select test.login('accountant', 'aal2');\nset role authenticated;\nselect 'R:' || (public.papel_interruptor(true, public.cr_today() - 3, public.cr_today() - 1, 'Contadora C41', public.cr_today() - 1, 'correo C41') ->> 'on');\n" | q | r)" "true"

# 1) the same note from two devices at the same moment ------------------------------------------------------------------------
N1="P$DD-001"
gate_close g1
txn conc-a "$(nota "${ANA[@]}" "$N1" 09:10 cash_crc 1500)" g1; start conc-a; A=$bg
txn conc-b "$(nota "${DUENO[@]}" "$N1" 09:10 cash_crc 1500)" g1; start conc-b; B=$bg
until_t "$(waiting conc-a)" && until_t "$(waiting conc-b)" || { echo "  FAIL  the two devices never met at the gate"; fail=$((fail + 1)); }
gate_open g1; finish "$A" "$B"
ok "1) the same note number from two devices at once: one registers it, the other «ya estaba» (the same note)" \
   "$(printf '%s\n%s\n' "$(outcome conc-a)" "$(outcome conc-b)" | sort | tr '\n' ' ')" "already true true "
ok "1) ... one note, one sale, one refusal in the log" \
   "$(q -c "select (select count(*) from public.paper_notes where number = '$N1') || ' ' || (select count(*) from public.orders o join public.paper_notes pn on pn.order_id = o.id where pn.number = '$N1') || ' ' || (select count(*) from public.audit_log where action = 'papel_rechazada' and target_id = '$N1' and details ->> 'error' = 'already')")" "1 1 1"
N2="P$DD-002"
gate_close g1b
txn conc-a1 "$(nota "${ANA[@]}" "$N2" 10:30 card 2000)" g1b after; start conc-a1; A=$bg
until_t "$(waiting conc-a1)" || { echo "  FAIL  the first device never reached its gate"; fail=$((fail + 1)); }
txn conc-b1 "$(nota "${DUENO[@]}" "$N2" 10:30 card 2000)"; start conc-b1; B=$bg
until_t "$(waiting conc-b1)" || { echo "  FAIL  the second device did not wait for the number's lock"; fail=$((fail + 1)); }
gate_open g1b; finish "$A" "$B"
ok "1) a device holding the number while it registers the note, another device the same note: it waits, then «ya estaba»" \
   "$(outcome conc-a1) / $(outcome conc-b1)" "true / already true"
ok "1) ... one note, one sale" \
   "$(q -c "select (select count(*) from public.paper_notes where number = '$N2') || ' ' || (select count(*) from public.orders o join public.paper_notes pn on pn.order_id = o.id where pn.number = '$N2')")" "1 1"

# 2) two different notes of the same day at the same moment --------------------------------------------------------------------
gate_close g2
txn conc-c1 "$(nota "${ANA[@]}" "P$DD-003" 12:00 sinpe 1700)" g2; start conc-c1; A=$bg
txn conc-c2 "$(nota "${DUENO[@]}" "P$DD-004" 15:40 cash_crc 2600)" g2; start conc-c2; B=$bg
until_t "$(waiting conc-c1)" && until_t "$(waiting conc-c2)" || { echo "  FAIL  the two devices never met at the gate"; fail=$((fail + 1)); }
gate_open g2; finish "$A" "$B"
ok "2) two different notes of the same day from two devices at once: both go in" "$(outcome conc-c1) / $(outcome conc-c2)" "true / true"
ok "2) ... four notes that day, four sales, each note its own sale" \
   "$(q -c "select count(*) || ' ' || count(distinct o.id) || ' ' || count(*) filter (where o.id = pn.order_id) from public.paper_notes pn join public.orders o on o.id = pn.order_id where pn.business_date = '$D'")" "4 4 4"
ok "2) ... no deadlock anywhere" "$(grep -l 'deadlock' "$TMP"/*.out 2>/dev/null | wc -l | tr -d ' ')" "0"

echo "concurrency-papel: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
