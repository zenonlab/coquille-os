# VM routes: `ydotool key` sends a key CODE, not a character; the character depends on the layout (the
# session is in AZERTY). 01/12: KEY_MINUS (12) types « ) » in AZERTY, Super+- never left (49 red).
# Rule: literal code only if it gives the same thing in AZERTY and in QWERTY (closed list below); otherwise
# a variable computed according to `input:kb_layout` (example: `$moins` of 49-accessibilite.sh).
# couvre: tests/vm
# sabotage: ydotool key 125:1 12:1 12:0 125:0
. "$(dirname "$0")/commun.sh"
# Escape, = , Backspace, Tab, O (24: same key in AZERTY and QWERTY), Enter, Ctrl, H, L (38), Shift, Alt, Space, Caps Lock (58), F1-F10, AltGr, arrows and navigation pad, Super.
SURS=" 1 13 14 15 24 28 29 35 38 42 54 56 57 58 59 60 61 62 63 64 65 66 67 68 97 100 102 103 104 105 106 107 108 109 110 111 125 126 "
fautes() {   # fautes <folder>: literal codes outside the list (comments excluded)
  grep -h 'ydotool key' "$1"/*.sh 2>/dev/null | grep -v '^[[:space:]]*#' | grep -o 'ydotool key [^>|&;]*' \
    | sed 's/ydotool key //' | tr ' ' '\n' | sed -n 's/^\([0-9][0-9]*\):.*/\1/p' | sort -u \
    | while read -r c; do case "$SURS" in *" $c "*) ;; *) echo "$c" ;; esac; done
}
f=$(fautes "$racine/tests/vm" | tr '\n' ' ')
[ -z "$f" ] && ok "ydotool: key codes identical in AZERTY and QWERTY" || ko "ydotool: layout-dependent code: $f(compute according to input:kb_layout)"
t=$(mktemp -d); printf 'ydotool key 125:1 12:1 12:0 125:0 >/dev/null\n' > "$t/01-a.sh"
[ -n "$(fautes "$t")" ] && ok "key codes guard seen red on sabotage" || ko "key codes guard BLIND"
rm -rf "$t"
exit $rouge
