#!/usr/bin/env bash
# Canopy OS · the test of tests/rehearsal/live-build-check.sh (which pages the rehearsal runs as the ones in use), on a
# throw-away repository, then on this repository's own tests/rehearsal/LIVE_PAGES. No network. Run by tests/lint.sh (23).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; ROOT="$(cd "$HERE/../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
g() { git -C "$T/repo" -c user.name=test -c user.email=test@example.invalid -c commit.gpgsign=false "$@"; }
fail=0; n=0
expect() {  # want-exit, label, LIVE_PAGES text, [what it must print], [--strict]
  local out rc=0; n=$((n + 1))
  printf '%s\n' "$3" > "$T/LIVE_PAGES"
  out="$(bash "$HERE/live-build-check.sh" ${5:-} "$T/LIVE_PAGES" "$T/repo" 2>/dev/null)" || rc=$?
  if [ "$rc" -ne "$1" ]; then echo "  FAIL  live-build-check: $2: exit $rc, wanted $1 ($out)"; fail=1; return; fi
  if [ -n "${4:-}" ] && [ "$out" != "$4" ]; then echo "  FAIL  live-build-check: $2: printed «$out», wanted «$4»"; fail=1; fi
}
git init -q "$T/repo"; g checkout -q -b main
echo a > "$T/repo/a"; g add -A; g commit -qm "the build from before the rules"; OLD="$(g rev-parse HEAD)"
echo b > "$T/repo/b"; g add -A; g commit -qm "version 1"; V1="$(g rev-parse HEAD)"
echo c > "$T/repo/c"; g add -A; g commit -qm "version 2"; V2="$(g rev-parse HEAD)"
g checkout -q --orphan gh-pages; g rm -rq --cached .; echo built > "$T/repo/index.html"; g add index.html
g commit -qm "Publish website v2026.12.10-1 $V1"; GH1="$(g rev-parse HEAD)"
echo again > "$T/repo/index.html"; g commit -qam "Publish website v2026.12.10-1"; GH1B="$(g rev-parse HEAD)"
echo two > "$T/repo/index.html"; g commit -qam "Publish website v2026.12.11-1 · sitio-2026-12-11 $V2"; GH2="$(g rev-parse HEAD)"
MISSING="$(printf '%040d' 7)"

expect 0 "before any live-release: the build from before the rules" "$OLD" "$OLD"
expect 0 "the live build of the newest live-release" "$(printf '%s\nlive-build %s\nlive-release v2026.12.10-1 %s' "$OLD" "$GH1" "$V1")" "$GH1"
expect 0 "an older publish message without its commit: the tag is enough" "$(printf '%s\nlive-build %s\nlive-release v2026.12.10-1 %s' "$OLD" "$GH1B" "$V1")" "$GH1B"
expect 0 "a message with its recovery copy and commit" \
  "$(printf '%s\nlive-build %s\nlive-release v2026.12.10-1 %s\nlive-release v2026.12.11-1 %s' "$OLD" "$GH2" "$V1" "$V2")" "$GH2"
expect 1 "a live-release without a live-build line (the rehearsal would run the old build: round D-083's review)" \
  "$(printf '%s\nlive-release v2026.12.10-1 %s' "$OLD" "$V1")"
expect 1 "a new live-release added, live-build not moved" \
  "$(printf '%s\nlive-build %s\nlive-release v2026.12.10-1 %s\nlive-release v2026.12.11-1 %s' "$OLD" "$GH1" "$V1" "$V2")"
expect 1 "live-build moved, the live-release line not added" "$(printf '%s\nlive-build %s\nlive-release v2026.12.10-1 %s' "$OLD" "$GH2" "$V1")"
expect 1 "the tag right, the commit another one" "$(printf '%s\nlive-build %s\nlive-release v2026.12.10-1 %s' "$OLD" "$GH1" "$V2")"
expect 1 "a live-build that is not a publish (the build from before the rules)" "$(printf '%s\nlive-build %s\nlive-release v2026.12.10-1 %s' "$OLD" "$OLD" "$V1")"
expect 1 "two live-build lines" "$(printf '%s\nlive-build %s\nlive-build %s\nlive-release v2026.12.10-1 %s' "$OLD" "$GH1" "$GH1B" "$V1")"
expect 0 "a live build not fetched yet: named, checked after the fetch" "$(printf '%s\nlive-build %s\nlive-release v2026.12.10-1 %s' "$OLD" "$MISSING" "$V1")" "$MISSING"
expect 2 "… and after the fetch it must be readable (--strict)" "$(printf '%s\nlive-build %s\nlive-release v2026.12.10-1 %s' "$OLD" "$MISSING" "$V1")" "" --strict
# this repository's own pointers: they agree (checked whole when the gh-pages commit is in this clone; in CI's shallow
# checkout it is fetched and checked by live-pages.sh, in the rehearsal step)
n=$((n + 1))
if ! out="$(bash "$HERE/live-build-check.sh" "$ROOT/tests/rehearsal/LIVE_PAGES" "$ROOT" 2>/dev/null)"; then
  echo "  FAIL  live-build-check: tests/rehearsal/LIVE_PAGES: its live-build and its newest live-release disagree"; fail=1
elif ! grep -qxE "live-build $out" "$ROOT/tests/rehearsal/LIVE_PAGES"; then
  echo "  FAIL  live-build-check: tests/rehearsal/LIVE_PAGES: the rehearsal would run $out, not a live-build line"; fail=1
fi
[ "$fail" -eq 0 ] && echo "  ok    live-build-check ($n cases)"
exit "$fail"
