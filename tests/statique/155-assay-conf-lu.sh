#!/bin/sh
# assay.conf READ WHOLE by assay itself at commit time (14/12/2026): a step written with a missing or malformed key
# (`select command` without `all-word`) was refused only when the bench started (« REFUSED: step profil: `all-word`
# takes one word », FIN 2), after the commit. `assay check` is assay's own reader (never a second parser here).
# couvre: assay.conf
# sabotage: select command without all-word
. "$(dirname "$0")/commun.sh"
command -v assay >/dev/null || { ko "assay not on the PATH (doc assay.md: install /usr/local/bin/assay)"; exit $rouge; }
km=$(memo_cle "$racine/assay.conf" "$0")-$(sha256sum "$(command -v assay)" | cut -c1-16)
if memo_lire assay-conf-lu "$km" > /dev/null; then ok "assay.conf read whole by assay (kept verdict)"; exit 0; fi
lu() { (cd "$1" && assay check >/dev/null 2>&1); }   # lu <folder holding an assay.conf>
d=$(mktemp -d)
git init -q "$d" && cp "$racine/assay.conf" "$d/"   # assay check asks git for the top level: a bare folder is refused for THAT, not for the file
lu "$d" && ok "assay.conf read whole by assay check" || ko "assay.conf refused: $({ cd "$d" && assay check; } 2>&1 | tr '\n' ' ')"
awk '/^select command/ { s = 1 } s && /^all-word/ { s = 0; next } { print }' "$racine/assay.conf" > "$d/assay.conf"
{ cd "$d" && assay check; } 2>&1 | grep -q all-word && ok "seen red, for all-word: select command without all-word" || ko "guard BLIND: select command without all-word not refused for all-word"
rm -rf "$d"
[ "$rouge" = 0 ] && memo_garder assay-conf-lu "$km" vert
exit $rouge
