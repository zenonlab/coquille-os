# couvre: coquille/verrou.sh coquille/hyprland-lancer.sh hyprland.lua hypridle.conf
# plafond: 40
# --- A CRASH WHILE THE SCREEN IS LOCKED (31/12/2026). Hyprland used to come back locked with no lock screen, asking for
# commands in a console. Expected: the lock screen killed comes back; Hyprland killed comes back LOCKED (the desktop never
# shows), its lock screen with it, and the password typed on the keyboard opens the usual desktop.
_mort() { hyprctl locked; pgrep -a hyprlock; hyprctl layers; }
rm -f "$XDG_RUNTIME_DIR/coquille-hyprland-crashes"
ydotool key 125:1 38:1 38:0 125:0 >/dev/null   # Super+L
attendre 'hyprctl locked | grep -qi true && pgrep -x hyprlock' 60 || ko "locked crash: Super+L never locked ($(_mort 2>&1 | extrait '' 6))"
_ecran=$(pgrep -x hyprlock); kill -9 "$_ecran"
attendre "pgrep -x hyprlock | grep -vqx '$_ecran'" 60 && hyprctl locked | grep -qi true \
  && vert "locked crash: a lock screen that dies comes back" || ko "locked crash: no lock screen left ($(_mort 2>&1 | extrait '' 6))"
_sig=$HYPRLAND_INSTANCE_SIGNATURE; _hp=$(hyprland_compositeur); repere_prise
prlimit --core=1 --pid "$_hp" 2>/dev/null; kill -ABRT "$_hp"
attendre "s=\$(ls -t $XDG_RUNTIME_DIR/hypr | head -1); [ \"\$s\" != '$_sig' ] && HYPRLAND_INSTANCE_SIGNATURE=\$s hyprctl version" 200 \
  || ko "locked crash: Hyprland never came back ($(extrait_fichier /tmp/hypr.log '' 3))"
export HYPRLAND_INSTANCE_SIGNATURE=$(ls -t "$XDG_RUNTIME_DIR/hypr" | head -1)
hyprctl locked | grep -qi true && vert "locked crash: back LOCKED, the desktop never shows" || ko "locked crash: the session came back OPEN ($(_mort 2>&1 | extrait '' 6))"
# The VM's 2nd screen draws nothing (ecran2.sh): the lock would wait 5 s for it.
hyprctl eval 'hl.monitor({ output = "Virtual-2", mode = "preferred", position = "auto", disabled = true })' >/dev/null
attendre 'pgrep -x hyprlock' 100 && vert "locked crash: its lock screen is there" || ko "locked crash: nothing to type the password in ($(_mort 2>&1 | extrait '' 6))"
attendre "$_prise" 100 || ko "locked crash: the lock takes no key ($(journalctl --user -b -t coquille-verrou --no-pager -o cat 2>&1 | extrait '' 4))"
mdp
attendre '! pgrep -x hyprlock && hyprctl locked | grep -qi false' 60 && vert "locked crash: the password opens" || ko "locked crash: the password does not open ($(_mort 2>&1 | extrait '' 6))"
attendre 'hyprctl layers | grep -q "namespace: coquille-barre," && hyprctl layers | grep -q "namespace: coquille-dock,"' 200 \
  && vert "locked crash: usual desktop behind it" || ko "locked crash: bar or dock never back ($(hyprctl layers 2>&1 | extrait namespace 6))"
hyprctl eval 'hl.monitor({ output = "Virtual-2", mode = "preferred", position = "auto", scale = 1, disabled = false })' >/dev/null
attendre 'hyprctl monitors | grep -q "^Monitor Virtual-2"' || ko "locked crash: the 2nd screen did not come back ($(hyprctl monitors 2>&1 | extrait '^Monitor' 3))"
ouvrir notifications fermer-tout; rm -f "$XDG_RUNTIME_DIR/coquille-hyprland-crashes"
