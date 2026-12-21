#!/bin/sh
# STALE INPUTS of the bench (assay.conf `stale-check`, contract C28 of assay): one line per tool older than its
# sources, NOTHING when everything is fresh. `frais.sh reparer` (`stale-repair`) rebuilds and installs what is stale.
# Paid on 10/12/2026: assay's state names changed, the Linux binary the bench runs stayed the old one until it was
# rebuilt BY HAND, from memory. Now the bench asks before every run.
#   assay: fingerprint of its sources = the CONTENT of `crates` + Cargo.lock as on disk (tracked and new files), read
#   in the assay repository next to this one. 🛑 Never HEAD's tree + the uncommitted diff: a COMMIT alone moved it
#   (15/12, pass 1797371346: same code, assay rebuilt, 37 static checks replayed, statique over budget). Guard 140; the fingerprint the installed binary was built from is written beside
#   it ($ASSAY_EMPREINTE) by `reparer` only. A binary installed by hand has none: stale once, rebuilt once.
#   Sources absent (another machine): not judged, said on stderr, never « fresh » on stdout by guess.
# Guard: tests/statique/140-constats.sh.
set -u
# 🛑 assay is found by `depot_voisin` (lieux.sh), beside the REAL repository: the single launch plays a FROZEN copy in
#    /dev/shm (19/12/2026: `../assay` beside the copy was /dev/shm/assay, the build output, « not judged », a stale
#    assay without `--again` ran the whole launch: 2 lines UNKNOWN). Guard 140.
src=${ASSAY_SRC:-}
[ -n "$src" ] || { . "$(dirname "$0")/../../../coquille/outils/lieux.sh"; src=$(depot_voisin "$(cd "$(dirname "$0")/../../.." && pwd)" assay); }
bin="${ASSAY_BIN:-/usr/local/bin/assay}"
ASSAY_EMPREINTE="$bin.empreinte"
empreinte() {   # the git read checked on its own: a pipe would hide its failure behind sha256sum's success
  _l=$(git -C "$src" ls-files -co --exclude-standard -- crates Cargo.lock) || return 1
  (cd "$src" && printf '%s\n' "$_l" | while IFS= read -r f; do if [ -f "$f" ]; then sha256sum "$f"; fi; done) | sha256sum | cut -d' ' -f1
}
git -C "$src" rev-parse --git-dir >/dev/null 2>&1 || { echo "stale-check: no assay sources next to the repository ($src): assay freshness not judged" >&2; exit 0; }
e=$(empreinte) || { echo "stale-check: assay sources unreadable ($src)" >&2; exit 1; }
[ "${1:-}" = empreinte ] && { echo "$e"; exit 0; }
if [ "${1:-}" = reparer ]; then
  # Memory door included (forge); release build into /dev/shm/assay (forge-linux.conf of assay), then installed.
  (cd "$src" && forge --conf forge-linux.conf build --release -q) || { echo "ROUGE  stale-repair: assay did not build"; exit 1; }
  install -m 755 /dev/shm/assay/release/assay "$bin" && echo "$e" > "$ASSAY_EMPREINTE" || { echo "ROUGE  stale-repair: assay not installed in $bin"; exit 1; }
  echo "assay rebuilt and installed (sources $e)"
  exit 0
fi
[ "$(cat "$ASSAY_EMPREINTE" 2>/dev/null)" = "$e" ] || echo "assay: $bin was not built from the current sources of $src (rebuild: sh tests/banc/assay/frais.sh reparer)"
exit 0
