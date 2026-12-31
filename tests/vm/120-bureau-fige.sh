# couvre: coquille/reprise.sh coquille/hyprland-lancer.sh coquille/src/core_frozen.rs coquille/src/bus/hypr.rs coquille/src/bus/hypr_silent.rs coquille/coquille.service
# plafond: 40
# --- THE DESKTOP FREEZES WITHOUT CRASHING (31/12/2026): a still picture for ever, only the power button left. macOS ends its
# WindowServer when it no longer answers. Expected: a Hyprland that answers is left alone; one that is stopped dead is ended,
# and the whole desktop comes back by itself. Here the question the shell asks each minute is asked at once.
_conf=$HOME/.config/coquille/reprise.conf; mkdir -p "$HOME/.config/coquille"; rm -f "$XDG_RUNTIME_DIR/coquille-hyprland-crashes"
_garde=$(cat "$_conf" 2>/dev/null); echo REPRISE_FIGE_S=1 > "$_conf"
_hp=$(hyprland_compositeur); _sig=$HYPRLAND_INSTANCE_SIGNATURE
coquille bureau-fige && [ "$(hyprland_compositeur)" = "$_hp" ] && vert "frozen desktop: one that answers is left alone" || ko "frozen desktop: a healthy desktop accused ($(extrait_fichier /tmp/hypr.log '' 3))"
prlimit --core=1 --pid "$_hp" 2>/dev/null; kill -STOP "$_hp"
_dit=$(coquille bureau-fige 2>&1) && ko "frozen desktop: not seen ($(printf '%s' "$_dit" | extrait '' 3))"
attendre "s=\$(ls -t $XDG_RUNTIME_DIR/hypr | head -1); [ \"\$s\" != '$_sig' ] && HYPRLAND_INSTANCE_SIGNATURE=\$s hyprctl version" 200 \
  || ko "frozen desktop: Hyprland never came back ($(extrait_fichier /tmp/hypr.log '' 3))"
export HYPRLAND_INSTANCE_SIGNATURE=$(ls -t "$XDG_RUNTIME_DIR/hypr" | head -1)
attendre 'hyprctl layers | grep -q "namespace: coquille-barre," && hyprctl layers | grep -q "namespace: coquille-dock,"' 200 \
  && vert "frozen desktop: ended, the whole desktop is back by itself" || ko "frozen desktop: bar or dock never back ($(hyprctl layers 2>&1 | extrait 'namespace' 6))"
if [ -n "$_garde" ]; then printf '%s\n' "$_garde" > "$_conf"; else rm -f "$_conf"; fi
# The shell says it is alive to systemd, which starts it again if it stops saying it.
[ "$(systemctl --user show -p WatchdogUSec --value coquille)" = 3min ] && vert "frozen shell: watched by systemd" || ko "frozen shell: nobody watches it ($(systemctl --user show -p WatchdogUSec coquille 2>&1 | extrait '' 1))"
attendre 'pgrep -x hypridle && pgrep -x hyprsunset' 100 || ko "frozen desktop: idle or evening colours not back ($({ pgrep -a hypr; } 2>&1 | extrait '' 4))"
ouvrir notifications fermer-tout; rm -f "$XDG_RUNTIME_DIR/coquille-hyprland-crashes"
