# Lock screen (23/12/2026): it locks at once. hyprlock photographs the desktop for its fade and waits up to 2 s for that
# picture before it locks (hyprlock 0.9.7, gatherInitialResources): the desktop stays in view, and sleep, which waits for
# the lock, is late by as much. How fast it really locks is judged in the VM by route 103.
# A route that types on a lock waits for the event that opens its keyboard, never for `hyprctl locked` alone (true as soon as
# the lock is asked, hyprlock then still throws keys away: password cut, GitHub run 51283704887).
# couvre: hyprlock.conf coquille/theme/hyprlock.modele hypridle.conf tests/vm
# sabotage: the picture asked again ; the desktop's picture as background ; sleep that no longer locks first ; sleep that does not wait for the lock ; a password typed as soon as the lock is asked ; a field without its typeface ; a word written by hand
. "$(dirname "$0")/commun.sh"
fautes() {   # fautes <hyprlock.conf> <hypridle.conf>
  awk '/^[[:space:]]*#/ { next } { gsub(/[[:space:]]/, "") } $0 == "disable_screencopy=true" { v = 1 } $0 == "path=screenshot" { print "background waits for a picture of the desktop" }
    END { if (!v) print "hyprlock waits for a picture of the desktop before it locks" }' "$1"
  awk '/^[[:space:]]*#/ { next } /before_sleep_cmd *=.*lock-session/ { s = 1 } /^[[:space:]]*lock_cmd *=.*verrou[.]sh/ { l = 1 } /^[[:space:]]*inhibit_sleep *= *3$/ { i = 1 }
    END { if (!s || !l || !i) print "the PC may sleep before it is locked" }' "$2"; }
# Drawn like the rest of the desktop, in the PC's language (27/12/2026: the field alone had another typeface, and its words
# were French on every PC): each text names its typeface, no word is written by hand.
style() {   # style <hyprlock.conf>
  awk '/^(label|input-field) *[{]/ { b = $1; p = 0 } /^  font_family *= *./ { p = 1 } b && /^}/ { if (!p) print b " without its typeface"; b = "" }
    /^  (placeholder|fail)_text *=/ { n++; if ($3 !~ /^[$][a-z]+$/) print $1 " written by hand" } /^source *= .*hyprlock-words[.]conf$/ { s = 1 }
    END { if (n != 2 || !s) print "its words do not follow the language" }' "$1"; }
f=$(style "$racine/hyprlock.conf"); t=$(mktemp)
[ -z "$f" ] && ok "lock screen: the desktop's typeface and language" || ko "lock screen: $f"
sed '/^input-field/,/^}/{/font_family/d}' "$racine/hyprlock.conf" > "$t"; a=$(style "$t"); sed 's/= [$]password$/= Mot de passe/' "$racine/hyprlock.conf" > "$t"; b=$(style "$t"); rm -f "$t"
[ -n "$a" ] && [ -n "$b" ] && ok "lock screen guard seen red (typeface, words)" || ko "lock screen guard BLIND (typeface: $a; words: $b)"
f=$(fautes "$racine/hyprlock.conf" "$racine/hypridle.conf")
[ -z "$f" ] && ok "lock screen: locks without waiting for a picture, and before sleep" || ko "lock screen: $f"
t=$(mktemp)
vu() { case "$(fautes "$1" "$2")" in *"$3"*) ok "lock screen guard seen red ($4)" ;; *) ko "lock screen guard BLIND ($4)" ;; esac; }
grep -v disable_screencopy "$racine/hyprlock.conf" > "$t"; vu "$t" "$racine/hypridle.conf" 'waits for a picture of the desktop before' "picture asked again"
sed 's/^  path = .*/  path = screenshot/' "$racine/hyprlock.conf" > "$t"; vu "$t" "$racine/hypridle.conf" 'background waits' "desktop as background"
grep -v before_sleep_cmd "$racine/hypridle.conf" > "$t"; vu "$racine/hyprlock.conf" "$t" 'may sleep before' "sleep without lock"
grep -v inhibit_sleep "$racine/hypridle.conf" > "$t"; vu "$racine/hyprlock.conf" "$t" 'may sleep before' "sleep that does not wait for the lock"
# trop_tot <route…>: each password typed after a wait on `hyprctl locked` with no wait on the keyboard event between them.
trop_tot() { awk 'FNR == 1 { p = 0 } /^[[:space:]]*#/ { next } /attendre .hyprctl locked/ { p = 1 } /attendre "[$]_prise"|session got locked[/]/ { p = 0 }
  p && /(^|[;&] *)mdp;/ { print FILENAME ":" FNR; p = 0 }' "$@"; }
f=$(trop_tot $(grep -l 'hyprctl locked' "$racine"/tests/vm/[0-9]*-*.sh))
[ -z "$f" ] && ok "lock screen: a password waits for the lock to take keys" || ko "lock screen: password typed before the lock takes keys: $f"
grep -v 'attendre "[$]_prise"' "$racine/tests/vm/103-verrou-veille.sh" > "$t"
[ "$(trop_tot "$t" | wc -l)" -eq 2 ] && ok "lock screen guard seen red (password on the lock asked)" || ko "lock screen guard BLIND (password on the lock asked: $(trop_tot "$t"))"
rm -f "$t"
exit $rouge
