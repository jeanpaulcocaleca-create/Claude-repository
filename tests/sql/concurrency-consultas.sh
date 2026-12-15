#!/usr/bin/env bash
# Canopy OS · two-connection checks of the stamp of migration 0045 (version 5, «menos consultas»; docs/ACTIVACION-CONSULTAS.md).
# A stamp made from the newest time (max of created_at or of an «updated» column) misses a change whose transaction
# commits after a later one, and a sale queued offline that arrives with its own, older time. 0045's stamp is the md5 of
# the list itself, so it cannot. Proved here with committed rows and two writer connections at once, the reader looking
# the way the page does (the café login, a read-only transaction, the stamp of its last answer):
#  1) a transaction that started first (earlier created_at) commits after a later one the till already saw: the next
#     look is a full answer with a new stamp and both orders; the kitchen the same;
#  2) two transactions with the very same created_at (to the microsecond), committed one after the other: each commit
#     changes the stamp;
#  3) a status change by a transaction still open while the till looks: «igual» (nothing committed yet), then after the
#     commit a new stamp;
#  4) a sale queued offline arriving with a time 10 minutes old (earlier than everything on the screen): a new stamp;
#  5) a transaction that rolls back: «igual» before and after (no false change);
#  6) (fix round) every answer's xmax, the position of its read in the database's history: it never goes down from one
#     look to the next, so the till, which drops a list only when its xmax is SMALLER than the one on screen, never drops
#     a list read later; two reads either side of a commit can carry the SAME xmax (case 1: the earlier transaction's
#     commit), so an equal xmax must not be dropped; a commit of a newer transaction (case 4) makes it larger.
#     (integration review 2026-12-09) Each answer also carries nxip, the transactions still in progress at its read: with
#     the same xmax a later read never has more, so the till drops a list whose xmax is smaller, or the same with a
#     greater nxip. Case 1 on a quiet cluster (CI's) has the same xmax either side of the commit and nxip one less after
#     it; on a cluster shared with other work the xmax may grow in between instead: either way the read before the
#     commit is the one the till's rule calls older, and no look is ever called older than the one before it.
# On a database of its own, built fresh (tests/build-db.sh) and dropped at the end; tests/run-sql.sh runs it after the SQL
# files when it is given no pattern (or the pattern names it). Usage: tests/sql/concurrency-consultas.sh [base database name]
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=/dev/null
source "$HERE/pg.sh"
BASE="${1:-${CANOPY_TEST_DB:-canopy_test}}"
DB="${BASE}_conc590"
TMP="$(mktemp -d)"
pass=0; fail=0; n=0
cleanup() {
  exec 7>&- 8>&- 2>/dev/null || true
  psql -X -q -d postgres -c "select pg_terminate_backend(pid) from pg_stat_activity where datname = '$DB' and pid <> pg_backend_pid()" >/dev/null 2>&1 || true
  psql -X -q -d postgres -c "drop database if exists \"$DB\" with (force)" >/dev/null 2>&1 || true
  rm -rf "$TMP"
}
trap cleanup EXIT
"$HERE/build-db.sh" "$DB" >/dev/null
psql -X -q -d "$DB" -v ON_ERROR_STOP=1 -f "$HERE/sql/_helpers.sql" >/dev/null
# (D-082, second review) case 4 inserts a sale 10 minutes old and expects it on today's screens: from 00:00 to 00:11
# Costa Rica (06:00 to 06:11 UTC) it would fall on yesterday, so the script first waits (at most 11 minutes) until 00:11
psql -X -q -d "$DB" -v ON_ERROR_STOP=1 -c "do \$\$ begin perform pg_sleep(greatest(0, extract(epoch from public.cr_today_start() + interval '11 minutes' - clock_timestamp()))); end \$\$;"

q() { psql -X -q -At -d "$DB" -v ON_ERROR_STOP=1 "$@"; }
ok() {  # label, got, want
  if [ "$2" = "$3" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "  FAIL  $1 — got '$2', want '$3'"; fi
}
until_t() { local i; for i in $(seq 1 200); do [ "$(q -c "$1" 2>/dev/null || true)" = "t" ] && return 0; sleep 0.1; done; return 1; }
# two writer connections that stay open (a, b): each reads SQL from a pipe; send waits until the connection ran it
mkfifo "$TMP/a.in" "$TMP/b.in"
( PGAPPNAME=conc590-a psql -X -q -At -d "$DB" -v ON_ERROR_STOP=1 < "$TMP/a.in" > "$TMP/a.out" 2>&1 || true ) &
exec 7>"$TMP/a.in"
( PGAPPNAME=conc590-b psql -X -q -At -d "$DB" -v ON_ERROR_STOP=1 < "$TMP/b.in" > "$TMP/b.out" 2>&1 || true ) &
exec 8>"$TMP/b.in"
send() {  # connection (a|b), SQL
  n=$((n + 1))
  if [ "$1" = a ]; then printf "%s\nselect 'sync-%s.';\n" "$2" "$n" >&7; else printf "%s\nselect 'sync-%s.';\n" "$2" "$n" >&8; fi
  until_t "select exists (select 1 from pg_stat_activity where datname = '$DB' and application_name = 'conc590-$1'
             and query like '%sync-$n.%' and state in ('idle', 'idle in transaction'))" \
    || { echo "  FAIL  connection $1 did not run step $n"; cat "$TMP/$1.out"; fail=$((fail + 1)); }
}
# the page's look: the café login, a read-only transaction (as PostgREST runs a STABLE function), the last stamp.
# prints "igual" or "<stamp> <the test orders on the screen, in its order>"
look() {  # screen (caja|cocina), previous stamp ('' for none)
  local call
  if [ "$1" = caja ]; then call="public.caja_en_vivo(nullif('$2', ''), public.cr_today_start(), public.cr_today_start() - interval '30 days')"
  else call="public.cocina_en_vivo(nullif('$2', ''), public.cr_today_start())"; fi
  local out
  out="$(q <<SQL
select test.login('cafe') \g /dev/null
set role authenticated;
begin read only;
with x as (select $call as a)
select 'R:' || case when a ? 'igual' then 'igual' else (a ->> 'sello') || ' ' || coalesce((
         select string_agg(right(e ->> 'id', 2), ',' order by ord) from jsonb_array_elements(coalesce(a -> 'pedidos', a -> 'comandas')) with ordinality t(e, ord)
          where e ->> 'id' like 'c5900000-%'), '-') end
  from x
union all select 'X:' || (a ->> 'xmax') || ' ' || (a ->> 'nxip') from x;
commit;
SQL
)"
  echo "$out" | grep '^X:' | sed 's/^X://' >> "$TMP/xmax.log"   # every look's xmax, in the order of the looks (6)
  echo "$out" | grep '^R:' | sed 's/^R://'
}
lastx() { tail -1 "$TMP/xmax.log" | cut -d' ' -f1; }
lastn() { tail -1 "$TMP/xmax.log" | cut -d' ' -f2; }
# the till's rule (pos.html liveBefore): the list read at (xmax $1, nxip $2) is older than the one at ($3, $4)
older() { if [ "$1" -lt "$3" ] || { [ "$1" -eq "$3" ] && [ "$2" -gt "$4" ]; }; then echo older; else echo not; fi; }
stamp() { echo "${1%% *}"; }
ids() { echo "${1#* }"; }
ins() {  # id suffix, created_at expression; a kitchen ticket that is also on the till (preparing, paid, today)
  echo "insert into public.orders (id, created_at, total_crc, payment_method, status, paid, source, station, needs_kitchen, pickup_number, accepted_at)
        values ('c5900000-0000-4000-8000-0000000000$1', $2, 2000, 'card', 'preparing', true, 'front', 'Caja', true, ${1#0}, $2);
        insert into public.order_items (order_id, item_name, price_crc, qty, added_at) values ('c5900000-0000-4000-8000-0000000000$1', 'Café $1', 2000, 1, $2);"
}

# 1) the earlier transaction commits after the later one ------------------------------------------------------------------
send a "begin; $(ins 01 'now()')"
sleep 0.05
send b "begin; $(ins 02 'now()') commit;"
C1="$(look caja '')"; X1="$(lastx)"; N1="$(lastn)"; K1="$(look cocina '')"
ok "1) before the earlier one commits, the till shows only the later order" "$(ids "$C1")" "02"
ok "1) and the kitchen" "$(ids "$K1")" "02"
send a "commit;"
ok "1) the earlier order's time is before the later one's (the case a newest-time stamp misses)" \
   "$(q -c "select (select created_at from public.orders where id = 'c5900000-0000-4000-8000-000000000001') < (select created_at from public.orders where id = 'c5900000-0000-4000-8000-000000000002')")" t
C2="$(look caja "$(stamp "$C1")")"; X2="$(lastx)"; N2="$(lastn)"; K2="$(look cocina "$(stamp "$K1")")"
ok "1) after it commits, the till's next look is a full answer with both, in time order" "$(ids "$C2")" "01,02"
ok "1) with a new stamp" "$([ "$(stamp "$C2")" != "$(stamp "$C1")" ] && [ "$C2" != igual ] && echo new)" new
ok "1) the kitchen too" "$(ids "$K2") $([ "$(stamp "$K2")" != "$(stamp "$K1")" ] && echo new)" "01,02 new"
ok "1) and then «igual»" "$(look caja "$(stamp "$C2")") $(look cocina "$(stamp "$K2")")" "igual igual"

# 2) the very same created_at, two transactions -------------------------------------------------------------------------
T="$(q -c "select (now() - interval '1 minute')::text")"
send a "begin; $(ins 03 "'$T'::timestamptz")"
send b "begin; $(ins 04 "'$T'::timestamptz") commit;"
C3="$(look caja "$(stamp "$C2")")"
ok "2) the first of the two committed: a new stamp" "$([ "$C3" != igual ] && [ "$(stamp "$C3")" != "$(stamp "$C2")" ] && echo new) $(ids "$C3")" "new 04,01,02"
send a "commit;"
ok "2) the same time to the microsecond" \
   "$(q -c "select count(distinct created_at) from public.orders where id in ('c5900000-0000-4000-8000-000000000003', 'c5900000-0000-4000-8000-000000000004')")" 1
C4="$(look caja "$(stamp "$C3")")"
ok "2) the second committed: a new stamp again, both on the screen" \
   "$([ "$C4" != igual ] && [ "$(stamp "$C4")" != "$(stamp "$C3")" ] && echo new) $(ids "$C4")" "new 03,04,01,02"

# 3) a status change by a transaction still open ---------------------------------------------------------------------------
K4="$(look cocina '')"
send a "begin; update public.orders set status = 'ready', ready_at = now() where id = 'c5900000-0000-4000-8000-000000000002';"
ok "3) while it is open: «igual» for both" "$(look caja "$(stamp "$C4")") $(look cocina "$(stamp "$K4")")" "igual igual"
send a "commit;"
C5="$(look caja "$(stamp "$C4")")"; K5="$(look cocina "$(stamp "$K4")")"; X5="$(lastx)"
ok "3) after the commit: new stamps for both" \
   "$([ "$C5" != igual ] && [ "$(stamp "$C5")" != "$(stamp "$C4")" ] && echo new) $([ "$K5" != igual ] && [ "$(stamp "$K5")" != "$(stamp "$K4")" ] && echo new)" "new new"

# 4) a sale queued offline arrives with its own, older time ----------------------------------------------------------------
send b "begin; $(ins 05 "now() - interval '10 minutes'") commit;"
C6="$(look caja "$(stamp "$C5")")"; X6="$(lastx)"; K6="$(look cocina "$(stamp "$K5")")"
ok "4) a sale 10 minutes old arriving now: a new stamp, first in the list" \
   "$([ "$C6" != igual ] && [ "$(stamp "$C6")" != "$(stamp "$C5")" ] && echo new) $(ids "$C6")" "new 05,03,04,01,02"
ok "4) the kitchen too" "$([ "$K6" != igual ] && echo new) $(ids "$K6")" "new 05,03,04,01,02"

# 5) a transaction that rolls back: no false change ----------------------------------------------------------------------
send a "begin; $(ins 06 'now()') update public.orders set guest_name = 'nadie' where id = 'c5900000-0000-4000-8000-000000000005';"
ok "5) while it is open: «igual»" "$(look caja "$(stamp "$C6")") $(look cocina "$(stamp "$K6")")" "igual igual"
send a "rollback;"
ok "5) after its rollback: still «igual»" "$(look caja "$(stamp "$C6")") $(look cocina "$(stamp "$K6")")" "igual igual"

# 6) xmax ----------------------------------------------------------------------------------------------------------------
ok "6) every answer carries an xmax and an nxip (whole numbers)" "$(grep -cvE '^[0-9]+ [0-9]+$' "$TMP/xmax.log" || true) $(wc -l < "$TMP/xmax.log" | tr -d ' ')" "0 $(grep -c . "$TMP/xmax.log")"
ok "6) it never goes down from one look to the next (a list read later never has a smaller one)" \
   "$(awk 'NR > 1 && $1 < p { d++ } { p = $1 } END { print d + 0 }' "$TMP/xmax.log")" 0
ok "6) case 1, either side of the earlier transaction's commit: the later list's xmax is not smaller (equal is possible: the page keeps it)" \
   "$([ "$X2" -ge "$X1" ] && echo ok)" ok
ok "6) no look is ever older, by the till's rule (a smaller xmax, or the same with more in progress), than the look before it" \
   "$(awk 'NR > 1 && ($1 < px || ($1 == px && $2 > pn)) { d++ } { px = $1; pn = $2 } END { print d + 0 }' "$TMP/xmax.log")" 0
ok "6) case 1: the till's rule calls the list read before the earlier transaction's commit older than the one read after it" \
   "$(older "$X1" "$N1" "$X2" "$N2")" older
if [ "$X1" -eq "$X2" ]; then
  ok "6) case 1 with the same xmax (a quiet cluster): the read before the commit had more in progress" "$([ "$N1" -gt "$N2" ] && echo more)" more
  echo "  info  6) case 1: the same xmax ($X1) either side of the commit, nxip $N1 then $N2"
else
  echo "  info  6) case 1: xmax $X1 then $X2 (other work on the cluster in between), nxip $N1 then $N2"
fi
ok "6) case 4, after a newer transaction's commit: larger (the till drops a list read before it, if it comes late)" \
   "$([ "$X6" -gt "$X5" ] && echo ok)" ok

exec 7>&- 8>&-
wait 2>/dev/null || true
if grep -q ERROR "$TMP/a.out" "$TMP/b.out"; then echo "  FAIL  a writer connection reported an error:"; cat "$TMP/a.out" "$TMP/b.out"; fail=$((fail + 1)); fi
if [ "$fail" -gt 0 ]; then echo "$fail of $((pass + fail)) checks failed"; exit 1; fi
echo "$pass passed"
