#!/usr/bin/env bash
# Canopy OS rehearsal · the pages live on the café's site today, in a real browser, against the migrated copy
# built by tests/rehearsal/run.sh (database canopy_rehearsal, or REHEARSAL_DB: reset-pages.sh runs this against the
# reset copy). Their production address and public key are swapped for the local test stand-in, so nothing here can
# reach the real Supabase (the browser also blocks *.supabase.co). The stand-in answers on the site port + 1000
# (tests/e2e/gateway.js): E2E_SITE_PORT / E2E_PGRST_PORT / E2E_SUFFIX pick other ports and database names.
# Which build (tests/rehearsal/LIVE_PAGES): by default its «live-build» line, the gh-pages commit of the newest release
# the owner published (checked against that release by live-build-check.sh: the two lines move together);
# LIVE_PAGES_BUILD=antes: its 40-hex line, the build from before the release rules (v2026.11.04-1, by hand: its old
# Orders tab is the one check the live build does not have); LIVE_PAGES_SHA: any other published build.
# Asked for neither, it runs the live-build line and nothing else: it refuses any other commit (review of D-083's fixes:
# a default changed back to the 40-hex line ran the old build while saying «the live build», and lint passed).
#   tests/rehearsal/live-pages.sh --dry-run    prints the commit it would run (one line) and stops: no fetch, no
#                                              database, no browser (tests/rehearsal/test-live-build-check.sh, lint 23)
# LIVE_PAGES_FILE: another LIVE_PAGES file (that test only). reset-pages.sh runs this script: the same choice and guard.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; ROOT="$(cd "$HERE/../.." && pwd)"
dry=0; [ "${1:-}" = "--dry-run" ] && dry=1
LP="${LIVE_PAGES_FILE:-$HERE/LIVE_PAGES}"
case "${LIVE_PAGES_BUILD:-}" in ''|antes) ;; *) echo "  FAIL  LIVE_PAGES_BUILD is «antes» or unset, not «$LIVE_PAGES_BUILD»" >&2; exit 1;; esac
if [ -n "${LIVE_PAGES_SHA:-}" ]; then SHA="$LIVE_PAGES_SHA"; QUE="LIVE_PAGES_SHA"
elif [ "${LIVE_PAGES_BUILD:-}" = "antes" ]; then SHA="$(grep -E '^[0-9a-f]{40}$' "$LP")"; QUE="the build from before the release rules"
else SHA="$(bash "$HERE/live-build-check.sh" "$LP" "$ROOT")"; QUE="the live build"; fi
if [ -z "${LIVE_PAGES_SHA:-}" ] && [ -z "${LIVE_PAGES_BUILD:-}" ] && ! grep -qxF "live-build $SHA" "$LP"; then
  echo "  FAIL  the rehearsal would run «${SHA:0:12}» as the live build, but $LP's «live-build» line names another" >&2
  echo "        commit (or none): the default is that line, the build GitHub Pages serves today" >&2
  exit 1
fi
if [ "$dry" -eq 1 ]; then echo "  · would run the pages of $QUE" >&2; echo "$SHA"; exit 0; fi
git -C "$ROOT" cat-file -e "$SHA^{commit}" 2>/dev/null || git -C "$ROOT" fetch -q --depth=1 origin "$SHA"
[ "$QUE" != "the live build" ] || bash "$HERE/live-build-check.sh" --strict "$LP" "$ROOT" >/dev/null
echo "  · the pages of $QUE: ${SHA:0:7} «$(git -C "$ROOT" log -1 --format=%s "$SHA")»"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/site"; git -C "$ROOT" archive "$SHA" | tar -x -C "$T/site"
PROD_URL="$(node -e "const s=require('fs').readFileSync('$ROOT/website/config.js','utf8');console.log(s.match(/production: \{ url: '([^']+)'/)[1])")"
PROD_KEY="$(node -e "const s=require('fs').readFileSync('$ROOT/website/config.js','utf8');console.log(s.match(/production: \{ url: '[^']+',\s*key: '([^']+)'/)[1])")"
TEST_KEY="$(node -e "const s=require('fs').readFileSync('$ROOT/website/config.js','utf8');console.log(s.match(/local: \{[^}]*key: '([^']+)'/)[1])")"
API_URL="http://127.0.0.1:$(( ${E2E_SITE_PORT:-8090} + 1000 ))"
grep -rl "$PROD_URL" "$T/site" | xargs sed -i "s#$PROD_URL#$API_URL#g; s#$PROD_KEY#$TEST_KEY#g"
if grep -rq "supabase\.co" "$T/site" --include='*.html' --include='*.js'; then echo "  FAIL  a live page still points at Supabase"; exit 1; fi
E2E_TEMPLATE_DB="${REHEARSAL_DB:-canopy_rehearsal}" E2E_SITE_ROOT="$T/site" E2E_SPECS_DIR="$HERE/live-pages" node "$ROOT/tests/e2e/run.js"
