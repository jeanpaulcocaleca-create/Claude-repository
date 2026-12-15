#!/usr/bin/env bash
# Canopy OS · SQL tests. Builds a fresh test database, then runs every tests/sql/*.test.sql
# (each file in its own transaction, rolled back at the end).
# Usage: tests/run-sql.sh [pattern]     e.g. tests/run-sql.sh ledger
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=/dev/null
source "$HERE/pg.sh"
DB="${CANOPY_TEST_DB:-canopy_test}"
if [ -z "${SKIP_BUILD:-}" ]; then "$HERE/build-db.sh" "$DB" >/dev/null; fi
psql -q -X -d "$DB" -v ON_ERROR_STOP=1 -f "$HERE/sql/_helpers.sql" >/dev/null

pass=0; fail=0; failed=()
# A file that makes a cluster-wide account (roles are not per database) says so in a line «-- cluster-lock: <name>»: it then
# runs holding a lock file of this machine, so two worktrees sharing the test cluster never make the same account at once
# (tests/ops/test-consumo.sh takes the same lock)
con_candado() {  # file, command...
  local name; name="$(grep -m1 -Eo '^-- cluster-lock: [a-z_]+' "$1" | sed 's/^-- cluster-lock: //' || true)"; shift
  if [ -n "$name" ] && command -v flock >/dev/null; then flock -w 900 "/tmp/canopy-cluster-$name.lock" "$@"; else "$@"; fi
}
for t in $(ls "$HERE"/sql/*.test.sql | sort); do
  name="$(basename "$t" .test.sql)"
  if [ -n "${1:-}" ] && [[ "$name" != *"$1"* ]]; then continue; fi
  if out=$(con_candado "$t" psql -X -q -d "$DB" -v ON_ERROR_STOP=1 -c "truncate test.results restart identity" -f "$t" 2>&1); then
    n=$(echo "$out" | grep -Eo '[0-9]+ passed' | tail -1 || true)
    echo "  ok    $name ${n:+($n)}"; pass=$((pass+1))
  else
    echo "  FAIL  $name"; echo "$out" | grep -E 'FAIL|ERROR|failed' | sed 's/^/        /' | head -40
    fail=$((fail+1)); failed+=("$name")
  fi
done
# 0038's two-connection checks (committed rows, several connections at once): on a database of their own, built and
# dropped by the script; after the SQL files when no pattern is given (or when the pattern names them)
c="concurrency-descuentos"
if [ -z "${1:-}" ] || [[ "$c" == *"$1"* ]]; then
  if out=$(bash "$HERE/sql/$c.sh" "$DB" 2>&1); then
    n=$(echo "$out" | grep -Eo '[0-9]+ passed' | tail -1 || true)
    echo "  ok    $c ${n:+($n)}"; pass=$((pass+1))
  else
    echo "  FAIL  $c"; echo "$out" | grep -E 'FAIL|ERROR|failed' | sed 's/^/        /' | head -40
    fail=$((fail+1)); failed+=("$c")
  fi
fi
# 0039/0040's two-connection checks (Proveedores: two deliveries or payments at once, never twice, no deadlock): the same way
c="concurrency-proveedores"
if [ -z "${1:-}" ] || [[ "$c" == *"$1"* ]]; then
  if out=$(bash "$HERE/sql/$c.sh" "$DB" 2>&1); then
    n=$(echo "$out" | grep -Eo '[0-9]+ passed' | tail -1 || true)
    echo "  ok    $c ${n:+($n)}"; pass=$((pass+1))
  else
    echo "  FAIL  $c"; echo "$out" | grep -E 'FAIL|ERROR|failed' | sed 's/^/        /' | head -40
    fail=$((fail+1)); failed+=("$c")
  fi
fi
# 0041's two-connection checks (version 0, sales noted on paper: the same note registered from two devices at once is one
# note, the other device answers «ya estaba»; two different notes at once both go in): the same way
c="concurrency-papel"
if [ -z "${1:-}" ] || [[ "$c" == *"$1"* ]]; then
  if out=$(bash "$HERE/sql/$c.sh" "$DB" 2>&1); then
    n=$(echo "$out" | grep -Eo '[0-9]+ passed' | tail -1 || true)
    echo "  ok    $c ${n:+($n)}"; pass=$((pass+1))
  else
    echo "  FAIL  $c"; echo "$out" | grep -E 'FAIL|ERROR|failed' | sed 's/^/        /' | head -40
    fail=$((fail+1)); failed+=("$c")
  fi
fi
# 0045's two-connection checks (version 5: the stamp of the till's and the kitchen's one-call read changes with every
# commit, also one that commits after a later one or brings an older time): the same way
c="concurrency-consultas"
if [ -z "${1:-}" ] || [[ "$c" == *"$1"* ]]; then
  if out=$(bash "$HERE/sql/$c.sh" "$DB" 2>&1); then
    n=$(echo "$out" | grep -Eo '[0-9]+ passed' | tail -1 || true)
    echo "  ok    $c ${n:+($n)}"; pass=$((pass+1))
  else
    echo "  FAIL  $c"; echo "$out" | grep -E 'FAIL|ERROR|failed' | sed 's/^/        /' | head -40
    fail=$((fail+1)); failed+=("$c")
  fi
fi
# 0046's two-connection checks (version 6, punches kept on the tablet: the same punch uploaded, confirmed or reviewed from two
# tabs at once, never twice; and the migration's own guard on a connection of its own): the same way
c="concurrency-marcas"
if [ -z "${1:-}" ] || [[ "$c" == *"$1"* ]]; then
  if out=$(bash "$HERE/sql/$c.sh" "$DB" 2>&1); then
    n=$(echo "$out" | grep -Eo '[0-9]+ passed' | tail -1 || true)
    echo "  ok    $c ${n:+($n)}"; pass=$((pass+1))
  else
    echo "  FAIL  $c"; echo "$out" | grep -E 'FAIL|ERROR|failed' | sed 's/^/        /' | head -40
    fail=$((fail+1)); failed+=("$c")
  fi
fi
echo "SQL tests: $pass passed, $fail failed${failed:+ (${failed[*]})}"
[ "$fail" -eq 0 ]
