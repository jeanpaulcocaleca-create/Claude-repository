#!/usr/bin/env bash
# Canopy OS rehearsal · which pages the rehearsal runs as «the pages the café uses today», and whether that pointer agrees
# with the release recorded as live (round D-083's review: the rehearsal still ran v2026.11.04-1 after v2026.11.10-1 was
# published). Reads tests/rehearsal/LIVE_PAGES only; no network.
#   tests/rehearsal/live-build-check.sh [LIVE_PAGES] [repository]     (defaults: this repository's)
# Prints the 40-hex commit to run and exits 0 when:
#   * there is a «live-build <gh-pages commit>» line and the newest «live-release <tag> <commit>» line is the release that
#     commit published: its message «Publish website <tag>[ · sitio-…][ <commit>]» names that tag (and that commit, when
#     the message carries one). When the gh-pages commit is not in the repository yet it prints it and exits 0 with a
#     note on stderr (live-pages.sh fetches it, then calls this again with --strict);
#   * there is no live-release line at all (before D-083): the 40-hex line, the build from before the release rules.
# Exit 1: the pointers disagree (a live-release without a live-build line, more than one live-build line, or a live-build
# that published another release: move both together, docs/PUBLICAR.md «Después de publicar»). Exit 2: --strict and the
# gh-pages commit cannot be read.
set -euo pipefail
strict=0; [ "${1:-}" = "--strict" ] && { strict=1; shift; }
HERE="$(cd "$(dirname "$0")" && pwd)"
LP="${1:-$HERE/LIVE_PAGES}"; REPO="${2:-$(cd "$HERE/../.." && pwd)}"
[ -f "$LP" ] || { echo "  FAIL  $LP does not exist" >&2; exit 1; }
builds="$(grep -cE '^live-build [0-9a-f]{40}$' "$LP" || true)"
rel="$(grep -E '^live-release v[0-9]{4}\.[0-9]{2}\.[0-9]{2}-[0-9]+ [0-9a-f]{40}$' "$LP" | tail -1 || true)"
if [ -z "$rel" ]; then
  old="$(grep -E '^[0-9a-f]{40}$' "$LP" | head -1 || true)"
  [ -n "$old" ] || { echo "  FAIL  $LP names no build to run" >&2; exit 1; }
  echo "$old"; exit 0
fi
[ "$builds" -eq 1 ] || { echo "  FAIL  $LP has a live-release line and $builds «live-build» lines (one is needed: the gh-pages commit of that release)" >&2; exit 1; }
SHA="$(sed -n 's/^live-build \([0-9a-f]\{40\}\)$/\1/p' "$LP")"
RTAG="$(echo "$rel" | awk '{print $2}')"; RSHA="$(echo "$rel" | awk '{print $3}')"
if ! git -C "$REPO" cat-file -e "$SHA^{commit}" 2>/dev/null; then
  if [ "$strict" -eq 1 ]; then echo "  FAIL  the live build ${SHA:0:7} cannot be read in $REPO" >&2; exit 2; fi
  echo "  note  the live build ${SHA:0:7} is not in this clone yet: its message is checked once it is fetched (live-pages.sh)" >&2
  echo "$SHA"; exit 0
fi
MSG="$(git -C "$REPO" log -1 --format=%s "$SHA")"
if ! [[ "$MSG" =~ ^Publish\ website\ (v[0-9]{4}\.[0-9]{2}\.[0-9]{2}-[0-9]+)(\ ·\ sitio-[0-9]{4}-[0-9]{2}-[0-9]{2})?(\ ([0-9a-f]{40}))?$ ]] \
   || [ "${BASH_REMATCH[1]}" != "$RTAG" ] || { [ -n "${BASH_REMATCH[4]}" ] && [ "${BASH_REMATCH[4]}" != "$RSHA" ]; }; then
  echo "  FAIL  live-build ${SHA:0:7} («$MSG») is not the build of the newest live-release, $RTAG (${RSHA:0:7}): move both lines" >&2
  echo "        of $LP together when the owner publishes (docs/PUBLICAR.md «Después de publicar»)" >&2
  exit 1
fi
echo "$SHA"
