# couvre: coquille/src/settings/fonts.rs coquille/src/settings/fonts_piece.rs coquille/src/settings/keys.rs coquille/src/settings/keys_piece.rs foot.ini gtk-settings.ini
# plafond: 25
# --- Fonts BY THEIR KEY (OS gap 13/21, code of 07/12, doc coquille-polices-connexion.md): `interface-font` writes the
# dconf `font-name` of GTK (« Family 11 »), `terminal-font` the `font=` line of ~/.config/foot/foot.ini (its options
# kept: `:size=11`). The other family is TAKEN from the VM's fc-list (never a name written here: the VM's fonts can
# change). Delivered state put back by the same keys, then checked: gsettings as at the start, foot.ini byte for byte.
gs() { gsettings get org.gnome.desktop.interface font-name; }
foot=$HOME/.config/foot/foot.ini; sauve=/tmp/essai-polices-foot.ini
fermer_fenetre coquille-reglages
g0=$(gs); rm -f "$sauve"; cp "$foot" "$sauve" || ko "fonts: no delivered foot.ini ($foot)"
i0=$(coquille reglage lire interface-font); t0=$(coquille reglage lire terminal-font)
[ -n "$i0" ] && [ -n "$t0" ] || ko "fonts: keys unreadable (interface « $i0 », terminal « $t0 »)"
# Another family, among the ones fonts.rs offers (no ':' ',' '\' '"' in the name); ' left out too (quoting below).
# 🛑 Empty family lines dropped (a font without a family sorts FIRST: red « one family only » on 09-10/12 with 256
# families in the VM); the red names what fc-list gave, never a bare « one family ».
autre() { fc-list --format '%{family[0]}\n' ${2-} | grep -v -e "[:,\\\\\"']" -e '^[[:space:]]*$' | sort -u | grep -vxF "$1" | head -n 1; }
i1=$(autre "$i0"); t1=$(autre "$t0" :spacing=mono)
[ -n "$i1" ] && [ -n "$t1" ] || ko "fonts: one family only in the VM (interface « $i1 », monospaced « $t1 »; fc-list: $(fc-list --format '%{family[0]}\n' | sort -u | wc -l) families, $(fc-list --format '%{family[0]}\n' | grep -c '^$') empty, code $({ fc-list >/dev/null 2>&1; echo $?; } 2>&1 | extrait '' 3))"
[ "$(coquille reglage interface-font "$i1")" = "$i1" ] || ko "fonts: key interface-font « $i1 » not applied ($({ coquille reglage lire interface-font 2>&1; } 2>&1 | extrait '' 3))"
attendre "[ \"\$(gsettings get org.gnome.desktop.interface font-name)\" = \"'$i1 11'\" ]" \
  && vert "fonts: interface-font « $i1 » ⇒ GTK font-name '$i1 11'" || ko "fonts: font-name not changed ($({ gs; } 2>&1 | extrait '' 3))"
[ "$(coquille reglage terminal-font "$t1")" = "$t1" ] || ko "fonts: key terminal-font « $t1 » not applied ($({ coquille reglage lire terminal-font 2>&1; } 2>&1 | extrait '' 3))"
attendre "grep -qxF 'font=$t1:size=11' '$foot'" \
  && vert "fonts: terminal-font « $t1 » ⇒ foot.ini font=$t1:size=11, other lines kept" || ko "fonts: foot.ini font line ($(extrait_fichier "$foot" '^font' 5))"
[ "$(sed '/^font=/d' "$foot")" = "$(sed '/^font=/d' "$sauve")" ] || ko "fonts: foot.ini lines other than font= changed"
# Delivered state, by the same keys.
[ "$(coquille reglage interface-font "$i0")" = "$i0" ] || ko "fonts: interface-font « $i0 » not put back"
[ "$(coquille reglage terminal-font "$t0")" = "$t0" ] || ko "fonts: terminal-font « $t0 » not put back"
attendre "[ \"\$(gsettings get org.gnome.desktop.interface font-name)\" = \"$g0\" ] && cmp -s '$foot' '$sauve'" \
  && vert "fonts: delivered fonts put back by the keys ($g0, foot.ini identical)" \
  || { ko "fonts: delivered state not back by the keys ($({ gs; } 2>&1 | extrait '' 3), $(extrait_fichier "$foot" '^font' 5))"; gsettings set org.gnome.desktop.interface font-name "$(echo "$g0" | tr -d "'")"; cp "$sauve" "$foot"; }
fermer_fenetre coquille-reglages
rm -f "$sauve"
exit $rouge
