# Emojis: one complete list per language (official CLDR names, outils/generer-emojis.py), without skin tone variants:
# English (the fallback of the launcher, sources::emojis_file) and one per catalogue of coquille/translations/.
# couvre: emojis-fr.txt emojis-en.txt outils/generer-emojis.py coquille/translations
# sabotage: a list cut to 100 lines, a list with a skin tone variant, a catalogue without its emoji list
. "$(dirname "$0")/commun.sh"
juge() { [ "$(wc -l < "$1")" -ge 1800 ] && grep -q "  $2" "$1" && ! grep -qP '[\x{1F3FB}-\x{1F3FF}]' "$1"; }
juge "$racine/emojis-fr.txt" 'cœur rouge' && juge "$racine/emojis-en.txt" 'red heart' \
  && ok "emojis: $(wc -l < "$racine/emojis-en.txt") in English and French, without skin tone variant" || ko "emojis: a list incomplete, in the wrong language or with skin tone variants"
t=$(mktemp); head -100 "$racine/emojis-fr.txt" > "$t"; u=$(mktemp); { cat "$racine/emojis-fr.txt"; printf '\360\237\221\215\360\237\217\273  pouce peau claire\n'; } > "$u"
! juge "$t" 'cœur rouge' && ! juge "$u" 'cœur rouge' && ok "emoji guard seen red on two sabotages" || ko "emoji guard BLIND"
rm -f "$t" "$u"
# Every language the shell speaks has its list (the launcher falls back to English otherwise: names in the wrong language).
listes() {   # listes <translations dir> <root>: the catalogues without emojis-<code>.txt
  for po in "$1"/*.po; do c=$(basename "$po" .po); [ -s "$2/emojis-$c.txt" ] || echo "$c"; done
}
m=$(listes "$racine/coquille/translations" "$racine")
[ -z "$m" ] && ok "emojis: one list per shipped language" || ko "emojis: language(s) without emojis-<code>.txt (python outils/generer-emojis.py): $m"
d=$(mktemp -d); : > "$d/xx.po"
[ -n "$(listes "$d" "$racine")" ] && ok "emoji-per-language guard seen red on a catalogue without its list" || ko "emoji-per-language guard BLIND"
rm -rf "$d"
exit $rouge
