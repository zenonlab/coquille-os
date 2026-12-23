# Lock screen (23/12/2026): it locks at once. hyprlock photographs the desktop for its fade and waits up to 2 s for that
# picture before it locks (hyprlock 0.9.7, gatherInitialResources): the desktop stays in view, and sleep, which waits for
# the lock, is late by as much. How fast it really locks is judged in the VM by route 103.
# couvre: hyprlock.conf hypridle.conf
# sabotage: the picture asked again ; the desktop's picture as background ; sleep that no longer locks first
. "$(dirname "$0")/commun.sh"
fautes() {   # fautes <hyprlock.conf> <hypridle.conf>
  awk '/^[[:space:]]*#/ { next } { gsub(/[[:space:]]/, "") } $0 == "disable_screencopy=true" { v = 1 } $0 == "path=screenshot" { print "background waits for a picture of the desktop" }
    END { if (!v) print "hyprlock waits for a picture of the desktop before it locks" }' "$1"
  awk '/^[[:space:]]*#/ { next } /before_sleep_cmd *=.*lock-session/ { s = 1 } /^[[:space:]]*lock_cmd *=.*hyprlock/ { l = 1 } /inhibit_sleep/ { i = 1 }
    END { if (!s || !l || i) print "the PC may sleep before it is locked" }' "$2"; }
f=$(fautes "$racine/hyprlock.conf" "$racine/hypridle.conf")
[ -z "$f" ] && ok "lock screen: locks without waiting for a picture, and before sleep" || ko "lock screen: $f"
t=$(mktemp)
vu() { case "$(fautes "$1" "$2")" in *"$3"*) ok "lock screen guard seen red ($4)" ;; *) ko "lock screen guard BLIND ($4)" ;; esac; }
grep -v disable_screencopy "$racine/hyprlock.conf" > "$t"; vu "$t" "$racine/hypridle.conf" 'waits for a picture of the desktop before' "picture asked again"
sed 's/^  path = .*/  path = screenshot/' "$racine/hyprlock.conf" > "$t"; vu "$t" "$racine/hypridle.conf" 'background waits' "desktop as background"
grep -v before_sleep_cmd "$racine/hypridle.conf" > "$t"; vu "$racine/hyprlock.conf" "$t" 'may sleep before' "sleep without lock"
rm -f "$t"
exit $rouge
