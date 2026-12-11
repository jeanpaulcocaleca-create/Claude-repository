#!/usr/bin/env bash
# Canopy OS · before the assistant names a commit for the owner to tag (read-only): does that commit contain the release
# the café's site serves today? Every publish must carry every version already published (plan §4, D-076/D-077 review
# of 2026-12-09): a commit without the live release's commit takes off what that release put in use. Example: once
# version 1 is published, `wip/v0-ventas-papel` (64b7a52) has no website/sw.js, no website/vendor/ and the old sign-in,
# so publishing it would take the tills' offline start and kept sign-in away.
#   tests/tools/release-contains-live.sh <commit>
# Reads only: first the releases recorded as live in tests/rehearsal/LIVE_PAGES («live-release <tag> <commit>» lines,
# written when the owner publishes one: D-083), with no network, so a commit without them is refused even when GitHub
# cannot be read or gh-pages is the build from before the release rules; then the gh-pages branch's newest commit (its
# message names the release and the commit it was built from) and, when the message has no commit, the release tag.
# CANOPY_REPO: another clone (this script's own test).
# Exit 0: contains it (or nothing was published by a release yet); 1: does not; 2: could not tell.
set -euo pipefail
ROOT="${CANOPY_REPO:-$(cd "$(dirname "$0")/../.." && pwd)}"
[ $# -eq 1 ] || { echo "usage: $0 <commit>"; exit 2; }
CAND="$(git -C "$ROOT" rev-parse --verify -q "$1^{commit}")" || { echo "  FAIL  '$1' is not a commit in this repository"; exit 2; }
# the releases recorded as live: the candidate must contain each one, whatever GitHub answers below
RECORDED=""
if [ -f "$ROOT/tests/rehearsal/LIVE_PAGES" ]; then
  while read -r _ RTAG RSHA; do
    git -C "$ROOT" cat-file -e "$RSHA^{commit}" 2>/dev/null \
      || { echo "  FAIL  the release $RTAG recorded as live (${RSHA:0:7}, tests/rehearsal/LIVE_PAGES) is not in this repository"; exit 2; }
    if ! git -C "$ROOT" merge-base --is-ancestor "$RSHA" "$CAND"; then
      echo "  FAIL  ${CAND:0:7} does NOT contain the release $RTAG (${RSHA:0:7}) recorded as live in tests/rehearsal/LIVE_PAGES:"
      echo "        publishing it would take away what that release put in use. Name a commit that merges ${RSHA:0:7}."
      exit 1
    fi
    RECORDED="$RECORDED $RTAG"
  done < <(grep -E '^live-release v[0-9]{4}\.[0-9]{2}\.[0-9]{2}-[0-9]+ [0-9a-f]{40}$' "$ROOT/tests/rehearsal/LIVE_PAGES" || true)
fi
if ! git -C "$ROOT" fetch -q --depth=1 origin gh-pages 2>/dev/null; then
  echo "  FAIL  cannot read the live site's branch (gh-pages) from origin: ${RECORDED:+it contains the release(s)$RECORDED recorded as live, but }nothing newer checked, do not name a commit yet"; exit 2
fi
LIVE="$(git -C "$ROOT" rev-parse FETCH_HEAD)"
MSG="$(git -C "$ROOT" log -1 --format=%s FETCH_HEAD)"
KNOWN=""
[ -f "$ROOT/tests/rehearsal/LIVE_PAGES" ] && KNOWN="$(grep -E '^[0-9a-f]{40}$' "$ROOT/tests/rehearsal/LIVE_PAGES" || true)"
if [ -n "$KNOWN" ] && [ "$LIVE" = "$KNOWN" ]; then
  echo "  ok    the live site is the build from before the release rules (${LIVE:0:7})${RECORDED:+; it contains the release(s)$RECORDED recorded as live}"; exit 0
fi
# the same message format tests/tools/live-site-check.sh accepts: "Publish website vYYYY.MM.DD-N[ · sitio-…][ <sha>]"
if ! [[ "$MSG" =~ ^Publish\ website\ (v[0-9]{4}\.[0-9]{2}\.[0-9]{2}-[0-9]+)(\ ·\ sitio-[0-9]{4}-[0-9]{2}-[0-9]{2})?(\ ([0-9a-f]{40}))?$ ]]; then
  echo "  FAIL  the live site (gh-pages ${LIVE:0:7}: \"$MSG\") was not published by a release: run tests/tools/live-site-check.sh"; exit 2
fi
TAG="${BASH_REMATCH[1]}"; FROM="${BASH_REMATCH[4]}"
if [ -z "$FROM" ] || ! git -C "$ROOT" cat-file -e "$FROM^{commit}" 2>/dev/null; then
  git -C "$ROOT" fetch -q origin "refs/tags/$TAG:refs/tags/$TAG" 2>/dev/null || true
  T="$(git -C "$ROOT" rev-parse --verify -q "refs/tags/$TAG^{commit}" || true)"
  [ -n "$T" ] || { echo "  FAIL  the live site says release $TAG, but that tag cannot be read here"; exit 2; }
  [ -z "$FROM" ] || [ "$FROM" = "$T" ] || { echo "  FAIL  the live site says $TAG built from ${FROM:0:7}, but the tag is ${T:0:7}"; exit 2; }
  FROM="$T"
fi
if git -C "$ROOT" merge-base --is-ancestor "$FROM" "$CAND"; then
  echo "  ok    ${CAND:0:7} contains the live release $TAG (${FROM:0:7}): publishing it takes nothing away"
else
  echo "  FAIL  ${CAND:0:7} does NOT contain the live release $TAG (${FROM:0:7}): publishing it would take away what that"
  echo "        release put in use. Name a commit that contains it (one that merges ${FROM:0:7})."
  exit 1
fi
