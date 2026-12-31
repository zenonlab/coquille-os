#!/bin/sh
# REHEARSAL, the side INSIDE the installed Linux: handed by outils/repetition.ps1 through the firmware's table (systemd credential),
# laid in /run, never on the disk. Judges the real session from the login screen to a full memory; each verdict goes out on
# the serial console: « REHEARSAL green|RED: <fact> », « REHEARSAL KEYS <word> » (the host types), « REHEARSAL PHOTO <name> »
# (the host takes the screen), « REHEARSAL FIN <number of reds> », then the machine turns itself off.
# 🛑 The owner's own pictures are taken out of sight BEFORE any screen: the shipped wallpaper, empty picture folders.
u=$(awk -F: '$3 >= 1000 && $3 < 60000 { print $1; exit }' /etc/passwd); h=$(getent passwd "$u" | cut -d: -f6); id=$(id -u "$u")
if [ "${1:-}" = hide ]; then
  c=$h/.config/hypr
  rm -f "$c/fond.png" "$c/fond-verrou.png"; ln -s fond-livre.jpg "$c/fond.png"; chown -h "$u:" "$c/fond.png"
  for d in "$h/Images" "$h/Pictures" "$h/Captures" "$h/.cache/awww"; do [ ! -d "$d" ] || mount -t tmpfs -o size=8m none "$d"; done
  exit 0
fi
exec >/dev/ttyS0 2>&1
reds=0
ok() { echo "REHEARSAL green: $1"; }
ko() { reds=$((reds + 1)); echo "REHEARSAL RED: $1"; }
judge() { if eval "$2" >/dev/null 2>&1; then ok "$1"; else ko "$1${3:+: $(eval "$3" 2>&1 | tail -n 4 | tr '\n' ' ' | cut -c1-500)}"; fi; }
wait_for() { _i=0; until eval "$1" >/dev/null 2>&1; do _i=$((_i + 1)); [ $_i -ge $(($2 * 5)) ] && return 1; sleep 0.2; done; }
as() { runuser -u "$u" -- env XDG_RUNTIME_DIR="/run/user/$id" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$id/bus" "$@"; }
hy() { as env HYPRLAND_INSTANCE_SIGNATURE="$(ls -t "/run/user/$id/hypr" 2>/dev/null | sed -n 1p)" hyprctl "$@"; }
welcome() { _g=$(id -u greeter); runuser -u greeter -- env XDG_RUNTIME_DIR="/run/user/$_g" HYPRLAND_INSTANCE_SIGNATURE="$(ls -t "/run/user/$_g/hypr" | sed -n 1p)" hyprctl activewindow | grep -q 'class: coquille-accueil$'; }
open_piece() { as busctl --user call fr.coquille.Coquille /fr/coquille/Coquille fr.coquille.Coquille Ouvrir ss "$1" "$2"; }
photo() {
  sleep 1 # DECLARED time: no event says that a frame was drawn
  echo "REHEARSAL PHOTO $1"
  sleep 2 # DECLARED time: the host takes the screen, it has no way to answer
}
desktop() { hy layers | grep -q 'namespace: coquille-barre,' && hy layers | grep -q 'namespace: coquille-dock,'; }
shown() { hy clients | grep -c 'class: coquille-'; hy layers | grep -c 'namespace: coquille-'; }
terminals() { hy clients | grep -c 'class: foot$'; }
first=$h/.local/state/finir-installation.log

echo "REHEARSAL start: $(pacman -Q coquille), kernel $(uname -r)"
[ "$(readlink "$h/.config/hypr/fond.png")" = fond-livre.jpg ] || { ko "the owner's pictures are not out of sight: stopped"; echo "REHEARSAL FIN $reds"; systemctl poweroff; exit 1; }
if wait_for welcome 90; then ok "login screen shown, keyboard on it"; photo login; echo "REHEARSAL KEYS password"; else ko "login screen never shown"; fi
if wait_for desktop 60; then ok "desktop shown (bar and dock)"; else ko "no desktop: $(journalctl -b --no-pager -o cat -g 'greeter:|Hyprland' | tail -n 4 | tr '\n' ' ' | cut -c1-500)"; fi
judge "coquille service alive" "wait_for 'as systemctl --user is-active -q coquille.service' 30" "as systemctl --user status coquille.service --no-pager"
judge "Hyprland reads its settings without an error" "[ -z \"\$(hy configerrors | tr -d '[:space:]')\" ]" "hy configerrors"
judge "Claude Code open in its terminal" "wait_for 'pgrep -u $u -x claude && [ \$(terminals) -ge 1 ]' 200" "cat $first"
judge "Claude Code still alive after its first screen" "pgrep -u $u -x claude" "hy clients"
[ ! -f "$first" ] || judge "every step of the first session at 0" "! grep -a ' code ' $first | grep -qv ' code 0\$'" "tail -n 12 $first"
# What the first session placed listens: an address nobody answers is seen by the person as an error in Claude.
said() { as systemctl --user --no-pager -n 0 status "$1" "${1%.socket}.service"; ss -ltnp; as journalctl --user -b --no-pager -o cat -u "$1" -u "${1%.socket}.service"; }
for s in $(as systemctl --user list-unit-files --no-legend --state=enabled '*.socket' | awk '{ print $1 }'); do
  judge "$s listens" "as systemctl --user is-active -q $s" "said $s"
done
n=$(terminals); echo "REHEARSAL KEYS terminal"
judge "Windows + Enter opens a terminal" "wait_for '[ \$(terminals) -gt $n ]' 10" "hy clients"
photo claude
for p in 'lanceur applications' 'lanceur alimentation' 'reglages son' 'reglages ecrans' 'tableau processus' 'notifications historique'; do
  before=$(shown); open_piece "${p% *}" "${p#* }" >/dev/null
  judge "panel « $p » opens" "wait_for '[ \"\$(shown)\" != \"$before\" ]' 8" "hy clients | grep class"
  photo "$(echo "$p" | tr ' ' '-')"; echo "REHEARSAL KEYS close"
  wait_for "[ \"\$(shown)\" = \"$before\" ]" 3
done
# The owner's own saved networks, never their key shown: a second simulated radio plays the box (same name, same key, its file
# copied), the first one must join it ALONE. Proves the saved key and « nothing to type », not the PC's own Wi-Fi key.
nets=/etc/NetworkManager/system-connections
echo "REHEARSAL saved networks: $(ls $nets/*.nmconnection 2>/dev/null | wc -l), read by NetworkManager: $(nmcli -t -f TYPE connection show | grep -c wireless)"
modprobe mac80211_hwsim radios=2; wait_for '[ $(nmcli -t -f TYPE,STATE device | grep -cE "^wifi:(disconnected|conn)") -ge 2 ]' 20
set -- $(nmcli -t -f DEVICE,TYPE device | sed -n 's/:wifi$//p')
for f in $nets/*.nmconnection; do
  [ -f "$f" ] && [ $# -ge 2 ] || { ko "Wi-Fi: no saved network, or no simulated radio"; break; }
  t=$nets/rehearsal-box.nmconnection
  { printf '[connection]\nid=rehearsal-box\ntype=wifi\ninterface-name=%s\nautoconnect=false\n' "$2"; sed -n '/^\[wifi\]/,$p' "$f" | sed '/^mode=/d; /^\[ip/,$d; s/^\[wifi\]/&\nmode=ap\nband=bg/'; printf '[ipv4]\nmethod=manual\naddress1=10.9.9.1/24\n[ipv6]\nmethod=disabled\n'; } > $t; chmod 600 $t
  nmcli connection reload; box=$(nmcli connection up rehearsal-box 2>&1) || echo "REHEARSAL the box did not start: $box"; nmcli device wifi rescan ifname "$1" 2>/dev/null
  judge "saved Wi-Fi network joined alone, nothing to type" "wait_for 'iw dev $1 link | grep -q ^Connected || nmcli -g GENERAL.STATE device show $1 | grep -qE \"^(70|80|90|100) \"' 45" "nmcli -g GENERAL.STATE,GENERAL.REASON device show $1; nmcli -g GENERAL.STATE,GENERAL.REASON device show $2"
  nmcli connection down rehearsal-box >/dev/null 2>&1; nmcli connection delete rehearsal-box >/dev/null 2>&1
done
modprobe -r mac80211_hwsim
# Asked of Claude's own first prompt, BEFORE anything here speaks to the service: a check that calls it first would wake it, and
# hide a first prompt left without an answer (30/12/2026).
heard=$(as systemctl --user show -p Listen --value ctxroute-http.socket 2>/dev/null | awk 'NR == 1 { print $1 }')
if [ -n "$heard" ]; then
  state=$(sed -n 's/^ *"stateDir": *"\(.*\)".*/\1/p' "$h/.config/ctxroute/ctxroute-config.json")
  judge "Claude's first prompt reached the knowledge service" "as systemctl --user is-active -q ctxroute-http.service && [ -d '$state' ] && ! find '$state' -type f -newer /proc/1/comm -exec grep -l '\"refused\":true' {} + | grep -q ." "said ctxroute-http.socket"
  judge "the knowledge service answers" "curl -s -m 5 -o /dev/null -d '{}' http://$heard/pretool" "said ctxroute-http.socket"
fi
judge "spare memory compressed in RAM is on" "swapon --show=NAME --noheadings | grep -q zram" "systemctl status systemd-zram-setup@zram0 --no-pager"
judge "memory guard watches the applications" "oomctl | grep -q app.slice" "oomctl"
# Judged on ITS unit, never on a program's name (anyone may run a `tail`): the manager wrote that it was killed, and its group
# empties in its own time (31/12/2026: looked at once, red on programs that were dying).
greedy=rehearsal-greedy.scope
killed() { journalctl -b --no-pager -o cat USER_UNIT=$greedy -g 'killed' | grep -q . && [ -z "$(find /sys/fs/cgroup/user.slice -type d -name $greedy)" ]; }
hp=$(hy instances | sed -n 's/^[[:space:]]*pid: *//p' | tail -n 1); cp=$(as systemctl --user show -p MainPID --value coquille.service)
timeout 60 runuser -u "$u" -- env XDG_RUNTIME_DIR="/run/user/$id" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$id/bus" \
  systemd-run --user --scope -q --collect --slice=app.slice --unit=$greedy sh -c 'tail /dev/zero & tail /dev/zero & wait' >/dev/null 2>&1
judge "memory filled for real: the greedy program is gone" "wait_for killed 20" "journalctl -b --no-pager -o cat USER_UNIT=$greedy; find /sys/fs/cgroup/user.slice -type d -name $greedy; oomctl | grep -i swap"
judge "memory filled for real: the desktop never moved" "[ -n '$hp' ] && [ -d /proc/$hp ] && [ \"\$(as systemctl --user show -p MainPID --value coquille.service)\" = '$cp' ] && desktop"
judge "no system service failed" "[ -z \"\$(systemctl --failed --no-legend --plain)\" ]" "systemctl --failed --no-legend --plain"
judge "no service of the session failed" "[ -z \"\$(as systemctl --user --failed --no-legend --plain)\" ]" "as systemctl --user --failed --no-legend --plain; as journalctl --user -b --no-pager -o cat -u coquille-sante.service"
judge "no program crashed" "[ -z \"\$(journalctl -b --no-pager -o cat -g 'dumped core|segfault')\" ]" "journalctl -b --no-pager -o cat -g 'dumped core|segfault'"
echo "REHEARSAL health: $(as env HYPRLAND_INSTANCE_SIGNATURE="$(ls -t "/run/user/$id/hypr" | sed -n 1p)" coquille sante --rapport 2>&1 | tail -n 12 | tr '\n' ';' | cut -c1-900)"
echo "REHEARSAL errors of this start:"; journalctl -b -p err --no-pager -o cat | sort | uniq -c | sort -rn | sed -n 1,25p | cut -c1-200
# THE CRASHES, on the owner's own system (31/12/2026: the real card restarted, Hyprland fell, the work died with it and the desktop
# asked for commands). Last, and after « no program crashed »: these are wanted. Nobody touches anything between them.
compositor() { hy instances | sed -n 's/^[[:space:]]*pid: *//p' | tail -n 1; }
card() { hy gpu-survival | cut -d' ' -f2; }
work=$(pgrep -u "$u" -x claude | tr '\n' ' '); hp=$(compositor); lost=$(card)
hy gpu-survival lose >/dev/null
judge "graphics card lost: the same Hyprland draws again" "[ -n '$lost' ] && wait_for '[ \"\$(card)\" -gt \"$lost\" ]' 10 && [ \"\$(compositor)\" = '$hp' ] && desktop" "hy gpu-survival; ls -l /usr/lib/coquille/hyprland-gpu-survival.so; journalctl -b --no-pager -o cat -g gpu-survival"
since=$(date +%s); prlimit --core=1 --pid "$hp"; kill -ABRT "$hp"
judge "Hyprland killed: the desktop comes back alone" "wait_for '[ ! -d /proc/$hp ] && desktop' 40" "hy layers; journalctl -b --no-pager -o cat -g 'yprland' | tail -n 4"
judge "Hyprland killed: no safe mode" "n=\$(compositor); [ -n \"\$n\" ] && ! tr '\\0' ' ' < /proc/\$n/cmdline | grep -q -- --safe-mode" "hy instances"
judge "Hyprland killed: the same Claude goes on, its terminal on screen" "[ -n '$work' ] && kill -0 $work && wait_for '[ \$(terminals) -ge 1 ]' 20" "pgrep -u $u -a claude; hy clients | grep class"
photo after-a-crash
# The way out told to the owner when the screen stays black: this command from a console, then the usual login.
systemctl restart greetd
if wait_for welcome 60; then
  ok "login screen back after « systemctl restart greetd »"; echo "REHEARSAL KEYS password"
  judge "desktop back after the second login" "wait_for desktop 60" "hy layers"
  # Two returns, two health checks: what died with a desktop is never said as a sickness of the next one (31/12/2026).
  said() { as journalctl --user -u coquille-sante.service --since "@$since" --no-pager -o cat | grep -c "sante: $1"; }
  judge "both returns said healthy, no false alarm" "wait_for '[ \$(said healthy) -ge 2 ]' 30 && [ \"\$(said sick)\" = 0 ]" "as journalctl --user -u coquille-sante.service --since @$since --no-pager -o cat"
else ko "no login screen after « systemctl restart greetd »: $(systemctl status greetd --no-pager -n 4 | tail -n 4 | tr '\n' ' ' | cut -c1-500)"; fi
photo end
echo "REHEARSAL FIN $reds"
systemctl poweroff
