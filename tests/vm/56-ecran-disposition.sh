# couvre: coquille/src/settings
# plafond: 40
# --- Settings > Screens at the level of Windows 11 (02/12): layout (named position, the same as dragging in
# the preview: ecrans::aimanter, Rust test), « Identifier » (one number per screen, 3 s, then nothing at rest), main
# screen (`default = true` workspace rule kept + workspace 1 moved at once). Everything BY NAME (AT-SPI).
f="$HOME/.config/coquille/hyprland.lua"
hyprctl monitors all | grep -q "^Monitor Virtual-2" || { ko "screens: Virtual-2 missing from the VM (2nd virtual card)"; exit 1; }
remise() {   # DELIVERED state: no screen line kept (« Conserver » keeps EVERY screen, Virtual-1 too: 14/12, Virtual-1
  # left at 2944x0, 6 routes red after it), Virtual-1 at 0x0, Virtual-2 extended, workspace 1 on Virtual-1.
  [ -f "$f" ] && sed -i '/^-- coquille:ecran/,+1d' "$f"
  hyprctl eval 'hl.monitor({ output = "Virtual-1", mode = "preferred", position = "0x0", scale = 1, disabled = false, transform = 0, mirror = "" })' >/dev/null
  hyprctl eval 'hl.monitor({ output = "Virtual-2", mode = "preferred", position = "auto", scale = 1, disabled = false, mirror = "" })' >/dev/null
  hyprctl eval 'hl.workspace_rule({ workspace = "1", monitor = "Virtual-1", default = true })' >/dev/null
  hyprctl dispatch 'hl.dsp.workspace.move({ workspace = "1", monitor = "Virtual-1" })' >/dev/null
}
remise
ouvrir reglages ecrans
# Position: « Position suivante » from « À droite de Virtual-1 » (set by `auto`) = « À gauche de Virtual-1 »
# (ordre de `ecrans::Cote::ALL` : droite, gauche, dessus, dessous).
l2=$(hyprctl monitors all | awk '$1 == "Monitor" {m = ($2 == "Virtual-2")} m && /^\t[0-9]+x[0-9]+@/ {split($1, t, "x"); print t[1]; exit}')
cliquer_nom coquille "Position suivante de Virtual-2" || true
cliquer_nom coquille "Appliquer" || true
cliquer_nom coquille "Conserver" || true
attendre "hyprctl monitors all | awk '\$1 == \"Monitor\" {m = (\$2 == \"Virtual-2\")} m && /^\t[0-9]+x[0-9]+@/ {print \$3; exit}' | grep -qx -- '-${l2}x0'" \
  && vert "screens: Virtual-2 placed left of Virtual-1 by its name (-${l2} × 0)" \
  || ko "screens: position not applied ($({ hyprctl monitors all | awk '$1 == "Monitor" {m = ($2 == "Virtual-2")} m && /^\t[0-9]+x[0-9]+@/ {print $0; exit}'; } 2>&1 | extrait '' 3))"
grep -A1 "^-- coquille:ecran:Virtual-2" "$f" | grep -q "position = \"-${l2}x0\"" && vert "screens: position kept (read again at startup)" || ko "screens: position not kept"
# Identifier: one number per screen on (2), then nothing more.
cliquer_nom coquille "Identifier" || true
attendre '[ "$(hyprctl layers | grep -c "namespace: coquille-numero,")" -eq 2 ]' && vert "screens: « Identifier » places a number on each screen" \
  || ko "screens: Identifier: $(hyprctl layers | grep -c 'namespace: coquille-numero,') number(s) instead of 2"
attendre '[ "$(hyprctl layers | grep -c "namespace: coquille-numero,")" -eq 0 ]' 50 && vert "screens: numbers removed after 3 s (nothing at rest)" || ko "screens: numbers left on the screen"
# Main screen: Virtual-2 ⇒ workspace 1 moves there at once, the rule is kept.
# 🛑 `hyprctl workspaces` writes « workspace 1 (1) on monitor X: », without « ID » (measured on 02/12, 0.57.2).
cliquer_nom coquille "Écran principal Virtual-2" || true
attendre "hyprctl workspaces | grep -q '^workspace 1 (1) on monitor Virtual-2:'" && vert "screens: main screen Virtual-2, workspace 1 is there" \
  || ko "screens: workspace 1 stayed ($(hyprctl workspaces 2>&1 | extrait '^workspace 1 (' 5))"
grep -A1 "^-- coquille:ecran-principal" "$f" | grep -q 'monitor = "Virtual-2", default = true' && vert "screens: main screen kept (read again at startup)" || ko "screens: main screen not kept"
config_hypr_ok && vert "screens: the desktop config reads layout and main screen again without error" || ko "screens: desktop config in error"
remise
fermer_ouverte coquille-reglages
