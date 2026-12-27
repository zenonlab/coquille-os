#!/bin/sh
# A STATE shown in Settings is READ BY NAME (14/12/2026, doc coquille-composants.md): a bare `Text { text: root.X }` is
# no AT-SPI element, so an agent or a route never reads it (route 83: the USB modem's « connected » line invisible to
# `coquille ordi liste`). A live string shown that way needs InfoText, or a `Target { name: root.X; genre: 3; }`
# beside it. CLIQUET (tests/statique/156-etat-lu-par-le-nom.cliquet): the count of such texts only goes DOWN.
# couvre: coquille/src/settings *.slint tests/statique/156-etat-lu-par-le-nom.cliquet
# sabotage: the ethernet line's Target removed
. "$(dirname "$0")/commun.sh"
cliquet=$racine/tests/statique/156-etat-lu-par-le-nom.cliquet
fichiers=$(find "$racine/coquille/src/settings" -name '*.slint' | sort)
# shellcheck disable=SC2086
km=$(memo_cle $fichiers "$cliquet")
if memo_lire etat-lu-par-le-nom "$km" > /dev/null; then ok "Settings states read by name (kept verdict)"; exit 0; fi
muets() {   # muets <file>...: « file: property » for each root string shown by a bare Text with no Target of that name
  awk '
    FNR == 1 { for (p in vu) if (!(p in nomme)) print fichier ": " p; delete vu; delete nomme; fichier = FILENAME }
    /^[[:space:]]*\/\// { next }
    # A shown text is a `Label` (guard 174, 18/12: every text of a piece) or a bare `Text`; `InfoText` is exposed.
    match($0, /(^|[^A-Za-z])(Text|Label) *\{[^}]*text: *root\.[a-z0-9-]+ *;/) { s = substr($0, RSTART, RLENGTH); sub(/.*text: *root\./, "", s); sub(/ *;.*$/, "", s); vu[s] = 1 }
    # Named alone or inside a sentence (`@tr("Layout: {}", root.x)`): every root string the name says is read.
    match($0, /Target *\{ *name: *[^;]*;/) { s = substr($0, RSTART, RLENGTH); while (match(s, /root\.[a-z0-9-]+/)) { nomme[substr(s, RSTART + 5, RLENGTH - 5)] = 1; s = substr(s, RSTART + RLENGTH) } }
    END { for (p in vu) if (!(p in nomme)) print fichier ": " p }
  ' "$@"
}
# shellcheck disable=SC2086
n=$(muets $fichiers | wc -l); c=$(cat "$cliquet")
if [ "$n" -gt "$c" ]; then ko "Settings: $n states shown as a bare Text (ratchet $c), an agent cannot read them: $(muets $fichiers | tr '\n' ';' | cut -c1-300)"
elif [ "$n" -lt "$c" ]; then ko "Settings: $n states unread by name, the ratchet says $c: write $n in $cliquet"
else ok "Settings: $n states still shown as a bare Text, never more (ratchet)"; fi
d=$(mktemp -d)
sed '/Target { name: root.ethernet; genre: 3; }/d' "$racine/coquille/src/settings/wifi/ui.slint" > "$d/ui.slint"
muets "$d/ui.slint" | grep -q ': ethernet$' && ok "seen red: the ethernet line's Target removed" || ko "guard BLIND: the ethernet line's Target removed"
printf 'Label { text: root.a; }\nLabel { text: root.b; }\nTarget { name: @tr("Layout: {}", root.a); genre: 3; }\n' > "$d/ui.slint"
[ "$(muets "$d/ui.slint")" = "$d/ui.slint: b" ] && ok "a state named inside a sentence is read, its neighbour is not" || ko "guard: a sentence names the wrong states ($(muets "$d/ui.slint" | tr '\n' ' '))"
rm -rf "$d"
[ "$rouge" = 0 ] && memo_garder etat-lu-par-le-nom "$km" vert
exit $rouge
