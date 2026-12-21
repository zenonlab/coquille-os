# Selector « ‹ value › » = component `Choice` of theme/components.slint ONLY (30/11/2026: 7 copies in Réglages, the
# value in cyan on 2 pages and in light text elsewhere, seen on capture). Arrow ‹ (U+F0141) or › (U+F0142) outside
# components.slint = RED. TYPED exception, closed list: `avatar` (greeter: the avatar between the arrows, not a value).
# couvre: coquille/src coquille/theme/components.slint
# sabotage: an arrow ‹ copied into a page of Réglages ; a dead exception
. "$(dirname "$0")/commun.sh"
exceptions="avatar coquille/src/home/ui.slint"
fautes() {   # fautes <racine coquille>
  grep -rln --include=*.slint --include=*.rs 'F014[12]' "$1/src" | sed "s|^$1/|coquille/|" | while read -r f; do
    echo "$exceptions" | awk -v f="$f" '$2 == f { t = 1 } END { exit !t }' || echo "$f"
  done
  echo "$exceptions" | while read -r type f; do
    grep -q 'F014[12]' "$1/${f#coquille/}" 2>/dev/null || echo "dead exception ($type): $f"
  done
}
f=$(fautes "$racine/coquille")
[ -z "$f" ] && ok "selector ‹ ›: one single copy (Choice), typed exception avatar" || ko "selector ‹ › copied: $f"
grep -q '^export component Choice' "$racine/coquille/theme/components.slint" && ok "Choice exported by components.slint" || ko "Choice missing from components.slint"
t=$(mktemp -d); mkdir -p "$t/src/settings" "$t/src/home"
cp "$racine/coquille/src/home/ui.slint" "$t/src/home/"
printf 'ButtonRound { glyphe: "\\u{F0141}"; }\n' > "$t/src/settings/ui.slint"
[ -n "$(fautes "$t")" ] && ok "selector guard seen red on a copied arrow" || ko "selector guard BLIND (copy)"
: > "$t/src/settings/ui.slint"; : > "$t/src/home/ui.slint"
[ -n "$(fautes "$t")" ] && ok "selector guard seen red on a dead exception" || ko "selector guard BLIND (dead exception)"
rm -rf "$t"
exit $rouge
