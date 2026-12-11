#!/usr/bin/env bash
# Canopy OS · the test of tests/tools/release-contains-live.sh, on a throw-away repository and its own stand-in for
# GitHub (a local bare repository): nothing leaves this machine. Run by tests/lint.sh (18).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
g() { git -C "$1" -c user.name=test -c user.email=test@example.invalid -c commit.gpgsign=false -c tag.gpgsign=false "${@:2}"; }
fail=0
expect() {  # want-exit, label, commit, [text the output must hold]
  local out rc=0
  out="$(CANOPY_REPO="$T/clone" bash "$HERE/release-contains-live.sh" "$3" 2>&1)" || rc=$?
  if [ "$rc" -ne "$1" ]; then echo "  FAIL  release-contains-live: $2: exit $rc, wanted $1: $out"; fail=1; fi
  if [ -n "${4:-}" ] && [[ "$out" != *"$4"* ]]; then echo "  FAIL  release-contains-live: $2: the output does not say «$4»: $out"; fail=1; fi
  [ -z "${VERBOSE:-}" ] || echo "        $2 → $rc: $out"
}
git init -q --bare "$T/origin.git"; git -C "$T/origin.git" symbolic-ref HEAD refs/heads/main
git init -q "$T/dev"; g "$T/dev" checkout -q -b main
mkdir -p "$T/dev/website"; echo base > "$T/dev/website/index.html"; g "$T/dev" add -A; g "$T/dev" commit -qm "base, the release live today"
A="$(g "$T/dev" rev-parse HEAD)"
g "$T/dev" checkout -q -b v0; echo papel > "$T/dev/website/papel.html"; g "$T/dev" add -A; g "$T/dev" commit -qm "version 0 alone"
V0="$(g "$T/dev" rev-parse HEAD)"
g "$T/dev" checkout -q main; echo sw > "$T/dev/website/sw.js"; g "$T/dev" add -A; g "$T/dev" commit -qm "version 1"
V1="$(g "$T/dev" rev-parse HEAD)"
g "$T/dev" merge -q --no-ff -m "versions 0 and 1" v0; BOTH="$(g "$T/dev" rev-parse HEAD)"
g "$T/dev" tag v2026.12.10-1 "$V1"
g "$T/dev" checkout -q --orphan gh-pages; g "$T/dev" rm -rq --cached .; echo built > "$T/dev/index.html"; g "$T/dev" add index.html
g "$T/dev" commit -qm "Publish website v2026.12.10-1 $V1"
g "$T/dev" push -q "$T/origin.git" main v0 gh-pages v2026.12.10-1 2>/dev/null
git clone -q "$T/origin.git" "$T/clone"; g "$T/clone" fetch -q origin v0:v0
# version 1 is live: version 0 alone would take it away; version 1 itself and the merge of both keep it
expect 1 "version 0 alone after version 1 is live" "$V0"
expect 0 "version 1 itself" "$V1"
expect 0 "a commit that merges version 1" "$BOTH"
expect 1 "the commit before version 1" "$A"
expect 2 "not a commit" "no-such-commit"
# a release message without the commit (the older format): the tag says which commit it was
g "$T/dev" checkout -q gh-pages; echo again > "$T/dev/index.html"; g "$T/dev" commit -qam "Publish website v2026.12.10-1"
g "$T/dev" push -q "$T/origin.git" gh-pages 2>/dev/null
expect 1 "older message: version 0 alone" "$V0"
expect 0 "older message: the merge" "$BOTH"
# something on gh-pages that is not a release: it cannot tell
echo hand > "$T/dev/index.html"; g "$T/dev" commit -qam "edited by hand"; g "$T/dev" push -q "$T/origin.git" gh-pages 2>/dev/null
expect 2 "gh-pages not written by a release" "$BOTH"
# no gh-pages at all (no connection, a fork): it cannot tell
g "$T/dev" push -q "$T/origin.git" --delete gh-pages 2>/dev/null
expect 2 "no live site branch to read" "$BOTH"
# version 1 recorded as live in tests/rehearsal/LIVE_PAGES (D-083): a commit without it is refused with no network at all,
# and also when gh-pages is the build from before the release rules; a commit with it goes on to the gh-pages check
mkdir -p "$T/clone/tests/rehearsal"
printf '# test\nlive-release v2026.12.10-1 %s\n' "$V1" > "$T/clone/tests/rehearsal/LIVE_PAGES"
expect 1 "recorded as live, no live site branch: version 0 alone" "$V0"
expect 1 "recorded as live, no live site branch: the commit before version 1" "$A"
expect 2 "recorded as live, no live site branch: the merge (contains it, nothing newer could be read)" "$BOTH"
g "$T/dev" push -q "$T/origin.git" gh-pages 2>/dev/null
KNOWN="$(g "$T/dev" rev-parse gh-pages)"
printf '# test\n%s\nlive-release v2026.12.10-1 %s\n' "$KNOWN" "$V1" > "$T/clone/tests/rehearsal/LIVE_PAGES"
expect 1 "recorded as live, gh-pages the build from before the rules: version 0 alone" "$V0"
expect 0 "recorded as live, gh-pages the build from before the rules: the merge" "$BOTH"
# a recorded release that is not a commit here: it cannot tell, whatever gh-pages says (here the known build, which alone
# would answer 0: only the missing commit can make this 2)
printf '# test\n%s\nlive-release v2026.12.10-1 %s\n' "$KNOWN" "$(printf '%040d' 7)" > "$T/clone/tests/rehearsal/LIVE_PAGES"
expect 2 "the release recorded as live is not in the repository" "$BOTH" "is not in this repository"
[ "$fail" -eq 0 ] && echo "  ok    release-contains-live (15 cases)"
exit "$fail"
