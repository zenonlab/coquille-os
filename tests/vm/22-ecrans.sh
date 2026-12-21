# couvre: coquille/src/bridge coquille/src/bar vm_demarrer.sh
# plafond: 10
# --- Several screens (VM: two virtual cards, Virtual-1 1280x800 and Virtual-2 1920x1080): one bar per screen,
# screen at 150 % rendered SHARP (buffer at the real size: 1920x48 for 1280x32 logical), screen removed then plugged back.
nb_barres='hyprctl layers | grep -c "namespace: coquille-barre,"'
ecran2() { hyprctl eval "hl.monitor({ output = \"Virtual-2\", mode = \"preferred\", position = \"auto\", $1 })" >/dev/null; }
n0=$(systemctl --user show coquille -p NRestarts --value)
c=$(journalctl --user -n 0 --show-cursor --no-pager 2>/dev/null | sed -n 's/^-- cursor: //p')
journal="journalctl --user -u coquille --after-cursor='$c' --no-pager -o cat"
if hyprctl monitors | grep -q "^Monitor Virtual-2"; then
  attendre "[ \$($nb_barres) = 2 ]" && vert "one bar on each screen (2)" || ko "bars: $({ sh -c "$nb_barres"; } 2>&1 | extrait '' 3) for 2 screens"
  ecran2 "scale = 1.5"
  attendre "$journal | grep -q 'coquille-barre » at scale 180/120, buffer 1920x48'" \
    && vert "screen at 150 %: bar drawn at the real size (1920x48), sharp" || ko "screen at 150 %: no 1920x48 buffer ($(sh -c "$journal" 2>&1 | extrait scale 1))"
  ecran2 "disabled = true"
  attendre "[ \$($nb_barres) = 1 ]" && vert "screen removed: its bar removed" || ko "screen removed: $({ sh -c "$nb_barres"; } 2>&1 | extrait '' 3) bars"
  ecran2 "scale = 1, disabled = false"
  attendre "[ \$($nb_barres) = 2 ]" && vert "screen plugged back: bar back" || ko "screen plugged back: $({ sh -c "$nb_barres"; } 2>&1 | extrait '' 3) bars"
  [ "$(systemctl --user show coquille -p NRestarts --value)" = "$n0" ] && vert "coquille never restarted during the plugging" || ko "coquille restarted during the plugging"
else ko "VM with a single screen: vm_demarrer.sh must place the 2nd card (virtio-gpu-pci)"; fi
ecran2 "scale = 1, disabled = false"
