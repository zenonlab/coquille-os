#!/bin/sh
# LICENCES OF THE LIBRARIES INSIDE THE BINARY (24/12/2026, the day the packages went online): MIT, BSD, Apache and Slint
# all ask that their notice travels with the program built from them. Written by the package's own build, so that every
# way the package travels (repository, installation key, copy) carries it: /usr/share/licenses/coquille/THIRD-PARTY.
# Usage: sh licences-tierces.sh <file to write>     (current folder = the Cargo workspace; no network)
# The list is ASKED to cargo (what the Linux binary links), never written here. The same text is printed once, under the
# names of every library that carries it. A library without a licence file is named with its licence and its address.
# 🛑 A library whose sources are not found = REFUSED: a missing notice must never leave in silence. Guard 218.
set -eu
dst=${1:?"file to write"}
t=$(mktemp -d); trap 's=$?; set +e; rm -rf "$t"; exit $s' EXIT
cargo tree --locked --offline -e normal --target x86_64-unknown-linux-gnu --prefix none --format '{p}|{l}|{r}' > "$t/arbre"
# Our own crates are the lines with a path, `(/…)`; `(proc-macro)` and `(*)` are cargo's marks.
grep '|' "$t/arbre" | grep -v ' (/' | sed -e 's/ (\*)//' -e 's/ (proc-macro)//' | sort -u > "$t/libs"
[ -s "$t/libs" ] || { echo "REFUSED: cargo names no library" >&2; exit 2; }
src=${CARGO_HOME:-${HOME:-$(getent passwd "$(id -u)" | cut -d: -f6)}/.cargo}/registry/src
: > "$t/fichiers"; : > "$t/sans"
while IFS='|' read -r p l r; do
  nom=${p%% *}; v=${p#* v}; d=
  for c in "$src"/*/"$nom-$v"; do [ -d "$c" ] && d=$c; done
  [ -n "$d" ] || { echo "REFUSED: sources of $nom $v not found: its licence cannot be shipped" >&2; exit 2; }
  # Slint is used under its royalty-free licence: its other two texts (GPL, commercial) are not the ones we ship under.
  find "$d" -maxdepth 2 -type f \( -iname 'licen[cs]e*' -o -iname 'copying*' -o -iname 'notice*' -o -iname 'unlicense*' \) \
    ! -iname '*GPL-3.0*' ! -iname '*Slint-Software*' ! -name '*.rs' | sort > "$t/ici"
  if [ -s "$t/ici" ]; then while read -r f; do printf '%s\t%s %s (%s)\n' "$f" "$nom" "$v" "$l"; done < "$t/ici" >> "$t/fichiers"
  else printf '%s %s (%s) %s\n' "$nom" "$v" "$l" "$r" >> "$t/sans"; fi
done < "$t/libs"
cut -f1 "$t/fichiers" | tr '\n' '\0' | xargs -0 -r sha256sum | cut -c1-64 > "$t/sommes"
paste "$t/sommes" "$t/fichiers" | sort > "$t/table"
mkdir -p "$(dirname "$dst")"
{ echo "coquille is built with the libraries below. Each keeps its own licence, reproduced here."
  echo "Slint (https://slint.dev) is used under the Slint Royalty-free Desktop, Mobile, and Web Applications License."
  if [ -s "$t/sans" ]; then echo; echo "Libraries published without a licence file (their declared licence, their address):"; cat "$t/sans"; fi
  cut -f1 "$t/table" | uniq | while read -r s; do
    echo; echo "================================================================================"
    awk -F '\t' -v s="$s" '$1 == s { print $3 }' "$t/table" | uniq
    echo "--------------------------------------------------------------------------------"
    cat "$(awk -F '\t' -v s="$s" '$1 == s { print $2; exit }' "$t/table")"
  done; } > "$dst"
chmod 644 "$dst"
echo "third-party licences: $(wc -l < "$t/libs") libraries, $(cut -f1 "$t/table" | uniq | wc -l) texts"
