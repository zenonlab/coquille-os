# couvre: coquille/src/settings
# plafond: 40
# --- Settings > Screens, « Utilisation » of Virtual-2 (Windows: Duplicate / Extend / Show only on), through
# the interface, each choice Applied then Kept: Copy Virtual-1 ⇒ « Extend » ⇒ Off ⇒ back on (Extend).
# 🛑 `hl.monitor` starts again from the existing rule: a missing field KEEPS the value (source 0.57.2). Before 02/12,
# « Extend » did not write `mirror` ⇒ the screen stayed COPIED. The line now writes `mirror = ""`.
f="$HOME/.config/coquille/hyprland.lua"
hyprctl monitors all | grep -q "^Monitor Virtual-2" || { ko "screens: Virtual-2 missing from the VM (2nd virtual card)"; exit 1; }
hyprctl eval 'hl.monitor({ output = "Virtual-2", mode = "preferred", position = "auto", scale = 1, disabled = false, mirror = "" })' >/dev/null
[ -f "$f" ] && sed -i '/^-- coquille:ecran:Virtual-2/,+1d' "$f"
ouvrir reglages ecrans
deplier_avance Virtual-2
# choisir <gesture>: previous/next Utilisation of Virtual-2, Appliquer, Conserver (the trial is kept).
choisir() { cliquer_nom coquille "Utilisation $1 de Virtual-2" || true; cliquer_nom coquille "Appliquer" || true; cliquer_nom coquille "Conserver" || true; }
choisir suivante
# 🛑 `mirrorOf` = NUMBER of the copied screen (« Monitor Virtual-1 (ID 0): »), never its name (measured on 02/12, 0.57.2).
v1=$(hyprctl monitors all | awk '$1 == "Monitor" && $2 == "Virtual-1" {gsub(/[^0-9]/, "", $4); print $4; exit}')
attendre '[ "$(hyprctl monitors all | awk '"'"'$1 == "Monitor" {m = ($2 == "Virtual-2")} m && $1 == "mirrorOf:" {print $2; exit}'"'"')" = "'"$v1"'" ]' \
  && vert "screens: Virtual-2 copies Virtual-1 (mirrorOf $v1)" || ko "screens: copy not applied (mirrorOf $({ ecran_champ Virtual-2 mirrorOf; } 2>&1 | extrait '' 3), Virtual-1 = ID « $v1 »)"
grep -A1 "^-- coquille:ecran:Virtual-2" "$f" | grep -q 'mirror = "Virtual-1"' && vert "screens: the copy is kept (read again at startup)" || ko "screens: copy not kept"
choisir précédente
attendre '[ "$(hyprctl monitors all | awk '"'"'$1 == "Monitor" {m = ($2 == "Virtual-2")} m && $1 == "mirrorOf:" {print $2; exit}'"'"')" = none ]' \
  && vert "screens: « Extend » after « Copy » gives a separate screen (mirrorOf none)" \
  || ko "screens: Extend leaves Virtual-2 copied (mirrorOf $({ ecran_champ Virtual-2 mirrorOf; } 2>&1 | extrait '' 3); kept: $(extrait_fichier "$f" -A1 '^-- coquille:ecran:Virtual-2' 1))"
# 13/12 (measured): « Extend » after « Copy » sent the MIRRORED position 0x0, Virtual-2 over Virtual-1. Extended = side
# by side: the two rectangles of `hyprctl monitors all` never overlap (« WxH@F at XxY », scale 1 in the VM).
cote_a_cote='hyprctl monitors all | awk '"'"'$1 == "Monitor" {n = $2} n ~ /^Virtual-[12]$/ && /^\t[0-9]+x[0-9]+@/ {split($1, s, /[x@]/); split($3, p, "x"); x[n] = p[1]; w[n] = s[1]} END {exit !(x["Virtual-2"] >= x["Virtual-1"] + w["Virtual-1"] || x["Virtual-2"] + w["Virtual-2"] <= x["Virtual-1"])}'"'"''
attendre "$cote_a_cote" && vert "screens: extended Virtual-2 lies beside Virtual-1, never over it" \
  || ko "screens: extended Virtual-2 over Virtual-1 ($({ hyprctl monitors all | grep -E '^Monitor|^\s[0-9]+x[0-9]+@'; } 2>&1 | extrait '' 4))"
choisir précédente
attendre '[ "$(hyprctl monitors all | awk '"'"'$1 == "Monitor" {m = ($2 == "Virtual-2")} m && $1 == "disabled:" {print $2; exit}'"'"')" = true ]' \
  && vert "screens: Virtual-2 off" || ko "screens: Virtual-2 not off (disabled $({ ecran_champ Virtual-2 disabled; } 2>&1 | extrait '' 3))"
choisir suivante
attendre '[ "$(hyprctl monitors all | awk '"'"'$1 == "Monitor" {m = ($2 == "Virtual-2")} m && $1 == "disabled:" {print $2; exit}'"'"')" = false ]' \
  && [ "$(ecran_champ Virtual-2 mirrorOf)" = none ] && vert "screens: Virtual-2 back on, desktop extended" \
  || ko "screens: Virtual-2 not back on (disabled $({ ecran_champ Virtual-2 disabled; } 2>&1 | extrait '' 3), mirrorOf $({ ecran_champ Virtual-2 mirrorOf; } 2>&1 | extrait '' 3))"
config_hypr_ok && vert "screens: the desktop config reads the kept screens again without error" || ko "screens: desktop config in error"
# DELIVERED state put back: no line kept for Virtual-2, screen extended.
sed -i '/^-- coquille:ecran:Virtual-2/,+1d' "$f"
hyprctl eval 'hl.monitor({ output = "Virtual-2", mode = "preferred", position = "auto", scale = 1, disabled = false, mirror = "" })' >/dev/null
fermer_ouverte coquille-reglages
