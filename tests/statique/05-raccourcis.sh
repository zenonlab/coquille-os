# Shortcuts: no key bound twice (Super+V was: floating AND clipboard); each hl.bind carries
# « -- aide: » (the produced help is judged by the Rust test `repo_help_complete_and_translated`); Do not disturb =
# ONE toggle, the word of the bus constant (`TOGGLE_DO_NOT_DISTURB`) = the shortcut's.
# couvre: hyprland.lua coquille/src/bus
# sabotage: a copy of hyprland.lua with a duplicate key, a shortcut without help, a different toggle word
. "$(dirname "$0")/commun.sh"
doublons() { grep -oE 'hl\.bind\((mod \.\. )?"[^"]+"' "$1" | grep -v '" + "$' | sort | uniq -d; }
sans_aide() { nb=$(grep -c 'hl\.bind(' "$1"); na=$(grep -c 'hl\.bind(.*-- aide:' "$1"); [ "$nb" = "$na" ] || echo "$na of $nb"; }
mot=$(grep -oE 'TOGGLE_DO_NOT_DISTURB: &str = "[a-z-]+"' "$racine/coquille/src/bus/mod.rs" | grep -oE '"[a-z-]+"' | tr -d '"')
bascule() { [ -n "$mot" ] && grep -q "coquille(\"notifications\", \"$mot\")" "$1"; }
h="$racine/hyprland.lua"
d=$(doublons "$h"); [ -z "$d" ] && ok "shortcuts: no duplicate" || ko "duplicate shortcut: $d"
a=$(sans_aide "$h"); [ -z "$a" ] && ok "shortcuts: $(grep -c 'hl\.bind(' "$h") have their help line" || ko "shortcut without « -- aide: » ($a)"
bascule "$h" && ok "do not disturb: one toggle ($mot)" || ko "do not disturb: hyprland.lua does not send « $mot » (bus/mod.rs)"
t=$(mktemp); { cat "$h"; echo 'hl.bind(mod .. "V", x)'; echo 'hl.bind(mod .. "V", y)'; } | sed "s/coquille(\"notifications\", \"$mot\")/coquille(\"notifications\", \"autre\")/" > "$t"
[ -n "$(doublons "$t")" ] && [ -n "$(sans_aide "$t")" ] && ! bascule "$t" && ok "shortcut guards seen red on three sabotages" || ko "shortcuts guard BLIND"
rm -f "$t"
exit $rouge
