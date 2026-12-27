#!/bin/sh
# IS THIS KEY IMAGE OUT OF DATE? Prints the files changed since it was made that an installation has to prove; nothing = the
# image still stands. The answer is assay's (rules tests/banc/assay/regles-cle.txt), never a list written here.
# Usage: sh outils/cle-usb/a-reinstaller.sh <commit of the image> [<tree, default HEAD>]
# 🛑 Whatever cannot be read (unknown commit, assay silent) prints a line: in doubt the image is made again. Guard 202.
set -u
depot=$(cd "$(dirname "$0")/../.." && pwd); c=${1:-}; t=${2:-HEAD}
g() { git -c safe.directory='*' -c core.quotePath=false -C "$depot" "$@"; }
[ -n "$c" ] && g cat-file -e "$c^{commit}" 2>/dev/null || { echo "no key of a known commit"; exit 0; }
d=$(mktemp -d); trap 'rm -rf "$d"' EXIT
g diff --name-only --no-renames "$c" "$t" > "$d/chemins" || { echo "the changes since $c cannot be read"; exit 0; }
[ -s "$d/chemins" ] || exit 0
(cd "$depot" && assay select cle --tree "$t" --each) < "$d/chemins" > "$d/avis" 2> "$d/dit" \
  && [ "$(grep -c '' "$d/avis")" = "$(grep -c '' "$d/chemins")" ] || { echo "assay does not answer: $(tail -n 1 "$d/dit")"; exit 0; }
# « tout » (the step's all-word) = the image itself; a trial's own name (tests/cle/<name>.pc changed) = that trial alone.
awk 'NR == FNR { avis[NR] = $0; next } avis[FNR] == "tout"' "$d/avis" "$d/chemins"
