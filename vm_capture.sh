#!/bin/sh
# CAPTURE OF A WINDOW of the preview VM, ONLY door (guard tests/statique/30-captures.sh). To run in WSL's Arch:
#   sh vm_capture.sh [--compte <name>] [--preparer <script>] <class> <output.png> [<piece> <argument>]
#   ex. : sh vm_capture.sh coquille-reglages /mnt/c/.../reglages.png reglages mises-a-jour
#   <class> = `couche:<name>`: a coquille SURFACE (e.g. couche:coquille-numero), cropped to itself alone
#   (screen 1 only: the screendump is Virtual-1's).
# With <piece>, the window is opened through the coquille's bus (`Ouvrir ss`) then awaited.
# --preparer: local script played in the VM UNDER THE SAME LOCK as the capture (05/12: prepared by vm_run.sh then captured
#    separately, the background queue took the VM in between and closed the window: capture missed, wait for the empty queue).
# 🛑 CONFIDENTIAL: the full screen shows the operator's wallpaper (generated image, never opened by an agent).
#    It is cropped HERE, in WSL, to the window alone, then ERASED (trap): only the crop leaves. Never a
#    screendump elsewhere, never the full screen copied outside /tmp.
# --compte: window of ANOTHER Hyprland than arch's (e.g. greeter: login screen, on the VT shown by
#    greetd). Same rule: geometry read at THAT account, screen cropped to the window then erased.
# 🛑 Window not found ⇒ NAMED refusal (code 3), no image.
set -eu
compte=arch; [ "${1:-}" = --compte ] && { compte=${2:-}; shift 2; }
preparer=""; [ "${1:-}" = --preparer ] && { preparer=${2:-}; shift 2; [ -f "$preparer" ] || { echo "usage: script « $preparer » not found"; exit 2; }; }
case "$compte" in ''|*[!a-z0-9_-]*) echo "usage: account « $compte » refused"; exit 2 ;; esac
[ $# -ge 2 ] || { echo "usage: sh vm_capture.sh [--compte <name>] [--preparer <script>] <class> <output.png> [<piece> <argument>]"; exit 2; }
classe=$1; sortie=$2; ici=$(cd "$(dirname "$0")" && pwd)
# 🛑 Settings > Wallpaper shows the operator's wallpapers as THUMBNAILS (generated images, confidential): never captured
# (05/12: proof of light mode taken there, thumbnail seen). Prove an appearance on another page.
[ "${3:-}" = reglages ] && [ "${4:-}" = fond ] && { echo "REFUSED: Settings > Wallpaper shows the operator's confidential wallpapers: capture another page"; exit 2; }
. "$(dirname "$0")/coquille/outils/lieux.sh"   # VERROU_VM and the other bench facts
exec 9>"$VERROU_VM"; flock -n 9 || sh "$(dirname "$0")/tests/banc/vm-occupee.sh"; flock -w 60 9 || { echo "ERROR: VM busy (bench lock)"; exit 3; }
sh "$ici/vm_demarrer.sh" >/dev/null || { echo "ERROR: preview VM not started"; exit 3; }
ecran=/tmp/vm-capture-$$.png; trap 'rm -f "$ecran"' EXIT
[ -z "$preparer" ] || timeout 60 sh "$ici/vm_ssh.sh" "$(cat "$preparer")" || { echo "ERROR: preparation « $preparer » failed: no capture"; exit 3; }
ouvrir=""
[ $# -ge 4 ] && ouvrir="busctl --user call fr.coquille.Coquille /fr/coquille/Coquille fr.coquille.Coquille Ouvrir ss '$3' '$4' >/dev/null"
# Geometry read by hyprctl (the window's paragraph: `at:`/`size:` BEFORE `class:`). DECLARED time (undecidable):
# the window appears without an event readable from here ⇒ 0.2 s × 25 at most; then 1 s for the first frame.
# `couche:<name>`: coquille SURFACE (layer: « Identifier » numbers), geometry from `hyprctl layers`
# (`xywh: x y l h, a: 1, namespace: <name>,` in 0.57, measured on 02/12), awaited 0.1 s × 25 (passing surface: no second lost).
case "$classe" in
  couche:*) n=${classe#couche:}
    case "$n" in ''|*[!a-z0-9-]*) echo "usage: surface « $n » refused"; exit 2 ;; esac
    lire="i=0; until h layers | grep -q 'namespace: $n,'; do i=\$((i+1)); [ \$i -gt 25 ] && exit 0; sleep 0.1; done
h layers | sed -n 's/.*xywh: \([0-9]*\) \([0-9]*\) \([0-9]*\) \([0-9]*\),.* namespace: $n,.*/\1 \2 \3 \4 /p' | head -1 | tr -d '\n'" ;;
  *) lire="i=0; until h clients | grep -q 'class: $classe\$'; do i=\$((i+1)); [ \$i -gt 25 ] && exit 0; sleep 0.2; done; sleep 1
h clients | grep -B8 'class: $classe\$' | sed -n 's/.*at: \([0-9]*\),\([0-9]*\)/\1 \2/p; s/.*size: \([0-9]*\),\([0-9]*\)/\1 \2/p' | tr '\n' ' '" ;;
esac
# 🛑 LOCKED session (hypridle, VM left 10 min): hyprlock covers the screen, the capture returned the lock
# screen under the name of the requested window (seen on 01/12). Unlocked by SIGUSR1 (documented signal of
# hyprlock, VM only); still there after 6 s ⇒ NO geometry returned ⇒ named refusal below.
geo=$(sh "$ici/vm_ssh.sh" "export XDG_RUNTIME_DIR=/run/user/1000; export HYPRLAND_INSTANCE_SIGNATURE=\$(ls -t \$XDG_RUNTIME_DIR/hypr | head -1)
pkill -USR1 -x hyprlock; i=0; while pgrep -x hyprlock >/dev/null; do i=\$((i+1)); [ \$i -gt 60 ] && exit 0; sleep 0.1; done
$ouvrir
R=/run/user/\$(id -u $compte)
h() { sudo -n -u $compte env XDG_RUNTIME_DIR=\$R HYPRLAND_INSTANCE_SIGNATURE=\$(sudo -n -u $compte ls -t \$R/hypr | head -1) hyprctl \"\$@\"; }
$lire
h monitors | awk '\$1 == \"scale:\" {print \$2; exit}'")
set -- $geo
[ $# -eq 5 ] || { echo "ERROR: window « $classe » not found or session locked in the VM: no capture"; exit 3; }
# 🛑 hyprctl gives LOGICAL coordinates, the received screen is in PIXELS: × scale of the 1st screen (the screendump's).
# Paid on 01/12: at scale 1.25, crop shifted, banner out of frame and a strip of the WALLPAPER (confidential) inside.
set -- $(echo "$*" | awk '{s = $5; printf "%d %d %d %d", $1 * s + 0.5, $2 * s + 0.5, $3 * s + 0.5, $4 * s + 0.5}')
printf 'screendump %s -f png\n' "$ecran" | timeout 5 python3 -c "import socket,sys,time;s=socket.socket(socket.AF_UNIX);s.connect('$VM_MONITEUR');s.sendall(sys.stdin.buffer.read());time.sleep(1.5)"
[ -s "$ecran" ] || { echo "ERROR: VM screen not received"; exit 3; }
magick "$ecran" -crop "${3}x${4}+${1}+${2}" +repage "$sortie"
echo "capture: $sortie (${3}x${4})"
