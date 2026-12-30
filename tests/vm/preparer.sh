#!/bin/sh
# PREPARATION of the VM, played ONCE by tests/vm/lancer.sh before the routes (text sent through SSH).
# 🛑 Measured on 29/11/2026: VM left 3 h, hypridle locked it; hyprlock 0.9.7 quit neither on SIGUSR1 nor on
#   `loginctl unlock-session` (doc: hyprlock wiki 404, README silent). Typing would then go into the lock
#   screen. Remedy: graphical session restarted (getty@tty1, like vm_session.sh), then wait until Hyprland and the
#   coquille answer. VM only: never on the real machine.
export XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus
pret() {
  s=$(ls -t "$XDG_RUNTIME_DIR/hypr" 2>/dev/null | head -1)
  [ -n "$s" ] && HYPRLAND_INSTANCE_SIGNATURE=$s hyprctl version >/dev/null 2>&1 \
    && [ "$(systemctl --user is-active coquille.service)" = active ] \
    && busctl --user call fr.coquille.Coquille /fr/coquille/Coquille fr.coquille.Coquille Pieces >/dev/null 2>&1
}
attendre() { _e2_attendre "$@"; }   # tests/vm/ecran2.sh, sent in front of this text by lancer.sh
# 🛑 BENCH SSH = session of class `background` (measured on 02/12, systemd 262): in class `user`, logind ELECTS the
# SSH connection that plays the route as the user's « display » as soon as the graphical session closes
# (`user_elect_display`, logind-user.c: `SESSION_CLASS_CAN_DISPLAY`), and the new tty1 session does not dethrone it
# (same rank while it is `tty`, no re-election when moving to `wayland`). The password agent then followed the
# SSH: 54-session-relancee red 3 times. The real machine has no SSH: `background` keeps the VM faithful. Applies to
# the NEXT connections (pam_systemd reads XDG_SESSION_CLASS set by pam_env, doc pam_systemd(8) and pam_env.conf(5)).
# VM only. Guard: tests/statique/13-parcours-vm.sh.
_pam=/etc/security/banc-ssh.conf
[ "$(cat $_pam 2>/dev/null)" = 'XDG_SESSION_CLASS DEFAULT=background' ] || echo 'XDG_SESSION_CLASS DEFAULT=background' | sudo -n tee $_pam >/dev/null
grep -q "conffile=$_pam" /etc/pam.d/sshd || sudo -n sed -i "/^session *include *system-remote-login/i session   optional  pam_env.so readenv=0 user_readenv=0 conffile=$_pam" /etc/pam.d/sshd
grep -q "conffile=$_pam" /etc/pam.d/sshd || { echo "ROUGE  preparation: bench SSH in class user (/etc/pam.d/sshd not set): login1's display would be stolen"; exit 1; }
# 🛑 systemd-networkd keeps ONLY the VM's real card (its SSH): the image's 80-dhcp.network matches `Name=en*`, and
# systemd matches ALTERNATIVE names too, so every virtual card a route makes (bnep « enx… », veth) was taken for DHCP.
# MEASURED 15/12/2026 (route 91): networkd pulled the phone's bnep0 out of its bridge 6 ms after BlueZ placed it, no
# address. Rule: no PCI path (systemd.network(5) `Path=`, `!` inverts) ⇒ `Unmanaged=yes`. Placed here (every series,
# rewritten only if different): a VM rebuilt from its image gets it back without any manual step. VM only.
_nd=/etc/systemd/network/05-vm-essai-virtuel.network; _nr='[Match]
Path=!pci-*

[Link]
Unmanaged=yes'
[ "$(cat $_nd 2>/dev/null)" = "$_nr" ] || { printf '%s\n' "$_nr" | sudo -n tee $_nd >/dev/null && sudo -n networkctl reload; } \
  || { echo "ROUGE  preparation: systemd-networkd rule for virtual cards not placed ($_nd)"; exit 1; }
# 🛑 ACTIVE TERMINAL = tty1 (MEASURED on 03/12/2026: 51-connexion left on tty2 (greetd --vt 2), its `chvt 1` without
# effect; logind then NEVER makes the tty1 session active ⇒ Hyprland gives up in 5 s (aquamarine « Session could
# not be activated in time »), 241 crashes in a loop, coquille in start-limit, 53, 54 then the whole bench red with no
# apparent link). Put back here before each series, coquille disarmed of its restart limit; otherwise NAMED RED.
_vt=$(cat /sys/class/tty/tty0/active)
if [ "$_vt" != tty1 ]; then
  echo "preparation: active terminal $_vt instead of tty1 ⇒ chvt 1"
  sudo -n chvt 1
  attendre '[ "$(cat /sys/class/tty/tty0/active)" = tty1 ]' 50 || { echo "ROUGE  preparation: active terminal $(cat /sys/class/tty/tty0/active) instead of tty1: the graphical session cannot activate"; exit 1; }
  systemctl --user reset-failed coquille.service 2>/dev/null
fi
pkill -USR1 -x hyprlock
if pgrep -x hyprlock >/dev/null && ! attendre '! pgrep -x hyprlock' 20; then
  echo "preparation: session locked, hyprlock deaf to unlocking ⇒ session restarted"
  sudo -n systemctl restart getty@tty1
  # Ceiling 30 s (full start of Hyprland in software rendering + coquille): reason « undecidable » (no single
  # « desktop ready » signal; we observe the compositor and the bus).
  attendre '! pgrep -x hyprlock' 300
fi
# DELIVERED STATE = no failed unit before the first route (MEASURED 15/12, pass 1797299792: thunar,
# xdg-desktop-portal-gtk and coquille-maj-auto already failed at the series' first probe, so 98 « healthy VM said
# healthy » went red on the bench's own leftovers). Cause: the bench's SSH keeps the user manager alive across the
# session restarts of the deploy (a real logout stops it and forgets), and graphical-session.target is not cycled
# (ActiveEnter 19 s after boot, measured). Each unit is NAMED, never cleared in silence; a unit failing DURING a
# route is still judged by the probe (`failed=`, repairs-red) and by 98.
for _f in $(systemctl --user --failed --plain --no-legend | awk '{print $1}'); do
  echo "preparation: user unit $_f failed before the series (left by the deploy or a previous pass) ⇒ reset-failed"
  systemctl --user reset-failed "$_f"
done
for _f in $(systemctl --failed --plain --no-legend | awk '{print $1}'); do
  echo "preparation: system unit $_f failed before the series ⇒ reset-failed"
  sudo -n systemctl reset-failed "$_f"
done
# Simulated keyboard and pointer driver (ydotoold, placed by tests/vm_materiel.sh), ONCE for all the routes:
# its socket is exported by commun.sh. Lost at each restart of the VM (/tmp).
s=/tmp/.ydotool_socket
pgrep -x ydotoold >/dev/null || sudo -n systemd-run -q ydotoold --socket-path=$s --socket-own=1000:1000
attendre "[ -S $s ]" 50 || { echo "ROUGE  preparation: ydotoold without a socket ($s): no typing possible"; exit 1; }
# SIMULATED battery (test_power module) ONCE for all the routes, never removed (removal = 10 s of kernel
# sleep; helpers `regler_batterie`/`rendre_batterie` of commun.sh, guard 21). Lost at the VM's restart.
[ -d /sys/module/test_power ] || sudo -n modprobe test_power || { echo "ROUGE  preparation: simulated battery (test_power) refused"; exit 1; }
# 🛑 /run/user/1000 (tmpfs, 196 MB) FULL on 01/12: hyprland.log at 197 MB (aquamarine writes « no renderer » at each
# screen setting, the VM has no EGL; `debug:disable_logs` does NOT cut aquamarine's connection, Compositor.cpp
# 0.57.2). Effect: dconf dead ⇒ gsettings without effect ⇒ 5 red routes with no apparent link. VM remedy: journal emptied
# beyond 20 MB (`: >`, Hyprland keeps its descriptor), then room required; otherwise NAMED RED, never a diffuse red.
for _j in "$XDG_RUNTIME_DIR"/hypr/*/hyprland.log; do
  [ -f "$_j" ] && [ "$(du -k "$_j" | cut -f1)" -gt 20480 ] && : > "$_j" && echo "preparation: hyprland.log emptied (> 20 MB, VM)"
done
_pc=$(df --output=pcent "$XDG_RUNTIME_DIR" | tail -1 | tr -dc 0-9)
[ "$_pc" -lt 80 ] || { echo "ROUGE  preparation: $XDG_RUNTIME_DIR full at $_pc % ($(du -ax "$XDG_RUNTIME_DIR" 2>/dev/null | sort -rn | sed -n 2p)): dconf and gsettings dead"; exit 1; }
[ -f /tmp/theme/phrase-dictee.wav ] || { echo "preparation: /tmp/theme empty (VM restarted): theme copied again"; exit 4; }
n=0; until pret || [ $n -ge 300 ]; do sleep 0.1; n=$((n+1)); done
pret || { echo "ROUGE  preparation: desktop not ready in 30 s"; exit 1; }
# 🛑 SCREEN 2 LOOP (cold VM, measured on 01/12/2026): remedy in tests/vm/ecran2.sh, the ONE copy (also run by
# lancer.sh after a route that restarts Hyprland). Loop that survives the cycle = NAMED RED.
ecran2_rode || { echo "ROUGE  preparation: Hyprland still loops on the copy to Virtual-2 after turning it off and on"; exit 1; }
# 🛑 SCREEN 1 IN ITS DELIVERED STATE (scale 1, landscape) before EACH route. Paid on 01/12: a screen trial (Settings,
# 15 s automatic revert) survives the VM's lock; 02-lanceur and 15-capture ran at scale 1.25 (reds
# ×1.25 with no apparent link). Put back AND said (never silently). Guard: tests/statique/60-vm-ecran2.sh.
export HYPRLAND_INSTANCE_SIGNATURE="$(ls -t "$XDG_RUNTIME_DIR/hypr" | head -1)"
# POSITION too (14/12: 56 kept « Virtual-1 at 2944x0 » in the shell's settings; 02, 15, 24, 25, 26, 28 red, the
# launcher opened at x 3224). A kept screen line (`-- coquille:ecran…` of ~/.config/coquille/hyprland.lua) is NOT the
# delivered state either: removed, or the next Hyprland start would put the screen back where the route left it.
etat_ecran1='hyprctl monitors | awk '"'"'$1 == "Monitor" {m = $2} m == "Virtual-1" && $1 == "scale:" {s = $2} m == "Virtual-1" && $1 == "transform:" {t = $2} m == "Virtual-1" && $1 ~ /^[0-9]+x[0-9]+@/ {p = $3} END {print s + 0, t + 0, p}'"'"
_g="${HOME:-$(getent passwd "$(id -u)" | cut -d: -f6)}/.config/coquille/hyprland.lua"
if [ -f "$_g" ] && grep -q '^-- coquille:ecran' "$_g"; then
  sed -i '/^-- coquille:ecran/,+1d' "$_g"
  echo "preparation: kept screen lines removed (left by the previous gesture)"
fi
_e=$(sh -c "$etat_ecran1")
if [ "$_e" != "1 0 0x0" ]; then
  hyprctl eval 'hl.monitor({ output = "Virtual-1", mode = "preferred", position = "0x0", scale = 1, disabled = false, transform = 0, mirror = "" })' >/dev/null
  hyprctl eval 'hl.monitor({ output = "Virtual-2", mode = "preferred", position = "auto", scale = 1, disabled = false, mirror = "" })' >/dev/null
  attendre "[ \"\$($etat_ecran1)\" = '1 0 0x0' ]" 50 || { echo "ROUGE  preparation: Virtual-1 not put back to scale 1, landscape, at 0x0 (scale, rotation, position: $(sh -c "$etat_ecran1"))"; exit 1; }
  echo "preparation: Virtual-1 put back to its delivered state (left by the previous gesture, scale, rotation, position: $_e)"
fi
# 🛑 NO WINDOW OPEN before EACH route: the delivered state. Paid on 30/12: a terminal left by a manual capture became the
# state to give back, 113 red for having closed it. Closed politely, AND said.
_w=$(hyprctl clients | sed -n 's/^Window \([0-9a-f]*\) .*/\1/p')
if [ -n "$_w" ]; then
  _wc=$(hyprctl clients | sed -n 's/^[[:space:]]*class: //p' | paste -sd,)
  for _wa in $_w; do hyprctl dispatch "hl.dsp.window.close({ window = \"address:0x$_wa\" })" >/dev/null; done
  attendre '! hyprctl clients | grep -q "^Window "' 50 || { echo "ROUGE  preparation: windows left open by the previous gesture ($_wc)"; exit 1; }
  echo "preparation: windows of the previous gesture closed ($_wc)"
fi
# 🛑 DESKTOP 1 ON VIRTUAL-1, FOCUS INCLUDED, before EACH route. Paid on 04/12: focus left on Virtual-2 (desktop
# 2 active, measured) ⇒ launcher and centre opened on the 2nd screen (02, 08 red: x = 1280 + 600), desktop 1 missing at
# the time of 56 (« bureau 1 resté () »), 53 red. Put back AND said; impossible ⇒ RED that names the active desktop.
_b=$(hyprctl activeworkspace | head -1)
if [ "$_b" != "workspace 1 (1) on monitor Virtual-1:" ]; then
  hyprctl dispatch 'hl.dsp.focus({ workspace = "1" })' >/dev/null
  hyprctl dispatch 'hl.dsp.workspace.move({ workspace = "1", monitor = "Virtual-1" })' >/dev/null
  attendre '[ "$(hyprctl activeworkspace | head -1)" = "workspace 1 (1) on monitor Virtual-1:" ]' 50 \
    || { echo "ROUGE  preparation: desktop 1 not given back on Virtual-1 (active: $(hyprctl activeworkspace | head -1))"; exit 1; }
  echo "preparation: desktop 1 given back on Virtual-1 with the focus (left: $_b)"
fi
# 🛑 PROXY IN ITS DELIVERED STATE (off) before EACH series. Paid on 04/12: a fake proxy set by a measurement
# (dconf + set-environment) survived; the coquille restarted by a route INHERITED its 6 variables
# (/proc/<pid>/environ), checkupdates went through a nonexistent proxy (code 1) ⇒ 41 and 63 red with no apparent link.
# The FOUR audiences put back (dconf, systemd, Hyprland, the coquille itself, restarted only if it carries a
# variable) AND said, never silently. Guard: tests/statique/60-vm-ecran2.sh.
_pxv='^(http|https|no|HTTP|HTTPS|NO)_(proxy|PROXY)=.'
_pxg=~/.config/coquille/hyprland.lua
_pxc=$(tr '\0' '\n' < "/proc/$(pgrep -x coquille | head -1)/environ" 2>/dev/null | grep -cE "$_pxv")
_pxs=$(systemctl --user show-environment | grep -cE "$_pxv")
_pxm=$(gsettings get org.gnome.system.proxy mode)
if [ "$_pxm" != "'none'" ] || [ "$_pxs" -gt 0 ] || [ "$_pxc" -gt 0 ] || grep -q '^-- coquille:proxy$' "$_pxg" 2>/dev/null; then
  dconf reset -f /system/proxy/
  [ -f "$_pxg" ] && sed -i '/^-- coquille:proxy$/,+1d' "$_pxg"
  systemctl --user unset-environment http_proxy https_proxy no_proxy HTTP_PROXY HTTPS_PROXY NO_PROXY
  hyprctl eval 'hl.env("http_proxy", ""); hl.env("https_proxy", ""); hl.env("no_proxy", ""); hl.env("HTTP_PROXY", ""); hl.env("HTTPS_PROXY", ""); hl.env("NO_PROXY", "")' >/dev/null
  [ "$_pxc" -gt 0 ] && systemctl --user restart coquille.service
  n=0; until pret || [ $n -ge 300 ]; do sleep 0.1; n=$((n+1)); done
  _pxc2=$(tr '\0' '\n' < "/proc/$(pgrep -x coquille | head -1)/environ" 2>/dev/null | grep -cE "$_pxv")
  [ "$(gsettings get org.gnome.system.proxy mode)" = "'none'" ] && [ "$_pxc2" = 0 ] \
    || { echo "ROUGE  preparation: proxy not put back to its delivered state (mode $(gsettings get org.gnome.system.proxy mode), coquille: $_pxc2 variable(s))"; exit 1; }
  echo "preparation: proxy put back to its delivered state (left: mode $_pxm, systemd $_pxs, coquille $_pxc variable(s))"
fi
echo "preparation: desktop unlocked, coquille ready"
