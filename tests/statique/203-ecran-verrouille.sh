# Lock screen (23/12/2026): it locks at once. hyprlock photographs the desktop for its fade and waits up to 2 s for that
# picture before it locks (hyprlock 0.9.7, gatherInitialResources): the desktop stays in view, and sleep, which waits for
# the lock, is late by as much. How fast it really locks is judged in the VM by route 103.
# A route that types on a lock waits for the event that opens its keyboard, never for `hyprctl locked` alone (true as soon as
# the lock is asked, hyprlock then still throws keys away: password cut, GitHub run 51283704887).
# couvre: hyprlock.conf hypridle.conf tests/vm
# sabotage: the picture asked again ; the desktop's picture as background ; sleep that no longer locks first ; a password typed as soon as the lock is asked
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
# trop_tot <route…>: each password typed after a wait on `hyprctl locked` with no wait on the keyboard event between them.
trop_tot() { awk 'FNR == 1 { p = 0 } /^[[:space:]]*#/ { next } /attendre .hyprctl locked/ { p = 1 } /attendre "[$]prise"|session got locked[/]/ { p = 0 }
  p && /(^|[;&] *)mdp;/ { print FILENAME ":" FNR; p = 0 }' "$@"; }
f=$(trop_tot $(grep -l 'hyprctl locked' "$racine"/tests/vm/[0-9]*-*.sh))
[ -z "$f" ] && ok "lock screen: a password waits for the lock to take keys" || ko "lock screen: password typed before the lock takes keys: $f"
grep -v 'attendre "[$]prise"' "$racine/tests/vm/103-verrou-veille.sh" > "$t"
[ "$(trop_tot "$t" | wc -l)" -eq 2 ] && ok "lock screen guard seen red (password on the lock asked)" || ko "lock screen guard BLIND (password on the lock asked: $(trop_tot "$t"))"
rm -f "$t"
exit $rouge
