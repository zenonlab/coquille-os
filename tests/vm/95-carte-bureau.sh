# couvre: coquille/src/settings/cards.rs coquille/src/settings/display coquille/src/settings/common.slint coquille/src/bus/gpu.rs coquille/src/bus/hypr.rs coquille/src/settings_hypr.rs coquille/src/piece.rs hyprland.lua
# plafond: 20
# --- Settings > Graphics cards > « Desktop » (08/12/2026, doc coquille-cartes-graphiques.md): the card Hyprland draws on
# (AQ_DRM_DEVICES), KEPT in ~/.config/coquille/hyprland.lua (block `bureau-carte`) and taken at the NEXT session only.
# The choice lists the machine's cards (/sys/class/drm, none hard-coded) after « Automatic », NEVER the processor: a full
# turn of › comes back after exactly cards + 1 clicks. On a card: kept line read back, its PCI address resolves to a
# /dev/dri/cardN exactly as the Lua line does at start, the desktop config reads it without error, « next session » said.
# The session is NEVER signed out here. Delivered state: same choice in the page, kept file as it was.
f="$HOME/.config/coquille/hyprland.lua"; sauve=/tmp/essai-bureau-carte.lua
rm -f "$sauve"; [ -f "$f" ] && cp "$f" "$sauve"
cartes=$(for c in /sys/class/drm/card*; do case ${c##*/} in *-*) continue ;; esac; basename "$(readlink -f "$c/device")"; done | grep -E '^[0-9a-f]{4}:[0-9a-f]{2}:[0-9a-f]{2}\.[0-9a-f]$' | sort -u)
n=$(echo "$cartes" | grep -c .)
[ "$n" -ge 1 ] || ko "desktop card: no PCI card in /sys/class/drm ($({ ls /sys/class/drm | tr '\n' ' '; } 2>&1 | extrait '' 3))"
journal_repere
ouvrir reglages cartes
attendre "$J | grep -q 'desktop graphics card = '" || ko "desktop card: Settings did not read the desktop's card ($(journal_extrait 'card' 1))"
debut=$(sh -c "$J" | grep -o 'desktop graphics card = [^ ,]*' | tail -1 | awk '{print $5}')
i=0; vu=0
while [ $i -le $((n + 1)) ]; do
  cliquer_nom coquille "Carte suivante pour Bureau" || break
  i=$((i + 1))
  attendre "[ \"\$($J | grep -c '(next session)')\" -ge $i ]" || { ko "desktop card: click $i not kept ($(journal_extrait 'card' 1))"; break; }
  v=$(sh -c "$J" | grep -o 'desktop graphics card = [^ ]* (next session)' | tail -1 | awk '{print $5}')
  if [ "$v" != automatic ] && [ $vu = 0 ]; then
    vu=1
    echo "$cartes" | grep -qx "$v" && vert "desktop card: the choice lists the machine's card $v" || ko "desktop card: « $v » is not a card of the machine ($cartes)"
    grep -A1 -x -- "-- coquille:bureau-carte" "$f" | tail -1 | grep -qF "ipairs({ \"$v\"" \
      && vert "desktop card: line kept for the next session" || ko "desktop card: nothing kept ($(extrait_fichier "$f" -A1 -x -- '-- coquille:bureau-carte' 1))"
    grep -lF "PCI_SLOT_NAME=$v" /sys/class/drm/card[0-9]/device/uevent /sys/class/drm/card[0-9][0-9]/device/uevent 2>/dev/null | grep -q . \
      && vert "desktop card: $v resolves to $(grep -lF "PCI_SLOT_NAME=$v" /sys/class/drm/card[0-9]/device/uevent 2>/dev/null | head -1 | cut -d/ -f5) as the Lua line does at start" \
      || ko "desktop card: no /sys/class/drm/cardN/device/uevent names $v (the kept line would set nothing)"
    config_hypr_ok && vert "desktop card: the desktop config reads the kept line without error" \
      || ko "desktop card: desktop config in error ($({ Hyprland --verify-config -c "$HOME/.config/hypr/hyprland.lua" 2>&1 | tail -2 | tr '\n' ' ' | cut -c1-200; } 2>&1 | extrait '' 3))"
    coquille ordi liste coquille 2>/dev/null | grep -qF "Le bureau change de carte à la prochaine session." \
      && vert "desktop card: « next session » said" || ko "desktop card: next session not said ($({ coquille ordi liste coquille 2>&1 | tr -s ' \n' ' ' | cut -c1-200; } 2>&1 | extrait '' 3))"
  fi
  [ "$v" = "$debut" ] && break
done
[ $vu = 1 ] || ko "desktop card: no card offered in $i click(s)"
[ "$v" = "$debut" ] && [ $i -eq $((n + 1)) ] && vert "desktop card: full turn = Automatic + $n card(s), no processor choice" \
  || ko "desktop card: turn of $i click(s) for $n card(s), back on « $v » (start « $debut »)"
fermer_ouverte coquille-reglages
if [ -f "$sauve" ]; then mv -f "$sauve" "$f"; else rm -f "$f"; fi
exit $rouge
