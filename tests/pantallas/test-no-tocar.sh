#!/usr/bin/env bash
# Canopy OS · the test of tests/pantallas/no-tocar.sh, on a throw-away repository (nothing leaves this machine: it has no
# origin, so the guard checks the local tag only). Run by tests/lint.sh (22). It proves the guard's verdicts and that its
# «ok» line says what is true of pages.yml: «idéntico» only when its bytes are BASE's, «cambiado» when it differs (it is
# on the CHANGED list); the line once said «pages.yml idénticos byte a byte» while pages.yml was changed (D-083).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
g() { git -C "$T/repo" -c user.name=test -c user.email=test@example.invalid -c commit.gpgsign=false -c tag.gpgsign=false "$@"; }
fail=0; n=0
expect() {  # want-exit, label, [text the output must hold], [text it must not hold]
  local out rc=0; n=$((n + 1))
  out="$(bash "$T/repo/tests/pantallas/no-tocar.sh" 2>&1)" || rc=$?
  if [ "$rc" -ne "$1" ]; then echo "  FAIL  no-tocar: $2: exit $rc, wanted $1: $out"; fail=1; return; fi
  if [ -n "${3:-}" ] && [[ "$out" != *"$3"* ]]; then echo "  FAIL  no-tocar: $2: the output does not say «$3»: $out"; fail=1; fi
  if [ -n "${4:-}" ] && [[ "$out" == *"$4"* ]]; then echo "  FAIL  no-tocar: $2: the output says «$4»: $out"; fail=1; fi
  [ -z "${VERBOSE:-}" ] || echo "        $2 → $rc: $out"
}
git init -q "$T/repo"; g checkout -q -b main
mkdir -p "$T/repo/tests/pantallas" "$T/repo/website" "$T/repo/supabase/migrations" "$T/repo/.github/workflows"
cp "$HERE/no-tocar.sh" "$T/repo/tests/pantallas/no-tocar.sh"
echo inicio > "$T/repo/website/index.html"; echo otra > "$T/repo/website/otra.html"
echo 'select 1;' > "$T/repo/supabase/migrations/0001_base.sql"; echo 'name: publish' > "$T/repo/.github/workflows/pages.yml"
g add -A; g commit -qm "the published release"; g tag v2026.01.01-1
printf 'tag    v2026.01.01-1\ncommit %s\n' "$(g rev-parse HEAD)" > "$T/repo/tests/pantallas/BASE"
g add -A; g commit -qm "its base"

expect 0 "nothing changed" "(pages.yml idéntico)" "pages.yml cambiado"
expect 0 "nothing changed: the counts" "0 cambiado(s) y 0 nuevo(s)"
echo 'name: publish, with photos' > "$T/repo/.github/workflows/pages.yml"
expect 0 "pages.yml changed in the working tree (it is on CHANGED)" "(pages.yml cambiado, está en la lista)" "pages.yml idéntico"
expect 0 "pages.yml changed: the counts" "1 cambiado(s) y 0 nuevo(s)" "y pages.yml idénticos byte a byte"
g add -A
expect 0 "pages.yml changed in the index too" "(pages.yml cambiado, está en la lista)" "pages.yml idéntico"
git -C "$T/repo" show HEAD:.github/workflows/pages.yml > "$T/repo/.github/workflows/pages.yml"
expect 0 "pages.yml changed in the index only (the working tree back to its bytes)" "(pages.yml cambiado, está en la lista)" "pages.yml idéntico"
g checkout -q HEAD -- .github/workflows/pages.yml
expect 0 "pages.yml back to its bytes" "(pages.yml idéntico)"
echo 'inicio con la tarjeta' > "$T/repo/website/index.html"
expect 0 "a page on CHANGED differs: allowed, pages.yml still the same" "1 cambiado(s) y 0 nuevo(s), todos de las listas de esta versión (pages.yml idéntico)"
echo 'otra, cambiada' > "$T/repo/website/otra.html"
expect 1 "a page off the lists differs: refused" "website/otra.html: cambiado en el árbol de trabajo"
g checkout -q HEAD -- website/otra.html
echo nueva > "$T/repo/website/nueva.html"
expect 1 "a new page off the lists: refused" "website/nueva.html: nuevo y fuera de la lista"
rm -f "$T/repo/website/nueva.html"
g tag -f -a -m moved v2026.01.01-1 HEAD >/dev/null
expect 1 "the tag names another commit: refused" "la etiqueta local v2026.01.01-1 apunta a"
[ "$fail" -eq 0 ] && echo "  ok    no-tocar ($n cases)"
exit "$fail"
