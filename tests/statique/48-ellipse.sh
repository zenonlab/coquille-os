# Interface text: the typographic ellipsis « … », never three dots « ... » (capture of Réglages, 30/11/2026:
# « MP4, WEBM... », « Recherche d'un téléphone... », « feu... » beside « Recherche des scanners… »).
# Read: strings of the .slint and .rs of coquille/src, outside comments and assertions (pacman outputs quoted in tests).
# couvre: coquille/src
# sabotage: an interface string with « ... »
. "$(dirname "$0")/commun.sh"
fautes() {   # fautes <folder>
  grep -rn --include=*.rs --include=*.slint '"[^"]*[^."]\.\.\.[^"]*"' "$1" | grep -v -E '^[^:]+:[0-9]+:[[:space:]]*//|assert' || true
}
f=$(fautes "$racine/coquille/src")
[ -z "$f" ] && ok "interface texts: ellipsis « … » everywhere" || ko "three dots instead of « … »: $(echo "$f" | head -3 | cut -c1-120)"
t=$(mktemp -d); printf 'text: "Recherche en cours...";\n' > "$t/essai.slint"
[ -n "$(fautes "$t")" ] && ok "ellipsis guard seen red on a string with three dots" || ko "ellipsis guard BLIND"
rm -rf "$t"
exit $rouge
