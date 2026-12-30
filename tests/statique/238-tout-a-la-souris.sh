#!/bin/sh
# EVERYTHING THE KEYBOARD DOES, THE MOUSE DOES TOO (30/12/2026, operator: most people use a mouse). Each `-- aide:`
# sentence of a shortcut names here the visible place that does the same: a file of the shell and a text it shows. A new
# shortcut without its button = RED. Closed list of TYPED exceptions: `pointer` (the mouse does it by itself, by pointing
# or dragging), `app` (the button belongs to the application shown).
# couvre: hyprland.lua coquille/src/bar coquille/src/dashboard/ui.slint coquille/src/settings/input/ui.slint coquille/src/settings/display/ui.slint
# sabotage: a shortcut added without a button ; a button removed from the bar ; a dead line of the table
. "$(dirname "$0")/commun.sh"
table='Launch an application (key alone)|bar/ui.slint|"Applications"
Launch an application|bar/ui.slint|"Applications"
Search for an application|bar/ui.slint|"Applications"
Run an application|bar/ui.slint|"Applications"
Open a terminal|bar/ui.slint|"Applications"
Open files|bar/ui.slint|"Applications"
See all open windows|bar/menus.rs|"See all open windows"
Switch to the next window|bar/menus.rs|"See all open windows"
Magnifier: zoom in|settings/input/ui.slint|"Magnifier"
Magnifier: zoom out|settings/input/ui.slint|"Magnifier"
Screen reader (turn on or off)|settings/input/ui.slint|"Screen reader"
On-screen keyboard (open or close)|settings/input/ui.slint|"On-screen keyboard"
Live captions (turn on or off)|settings/input/ui.slint|"Live captions"
Show this help|bar/menus.rs|"Keyboard shortcuts"
Close the window|bar/ui.slint|"Close"
Float or tile the window|bar/menus.rs|"Floating window"
Full screen|app|
Maximise the window (the bar stays)|bar/ui.slint|"Maximise"
Restore or float the window|bar/ui.slint|"Restore"
Snap the window to the left|bar/menus.rs|"Move to the left"
Snap the window to the right|bar/menus.rs|"Move to the right"
Snap the window to the top|pointer|
Snap the window to the bottom|pointer|
Send the window to the left screen|bar/menus.rs|"Send to the other screen"
Send the window to the right screen|bar/menus.rs|"Send to the other screen"
Go to the window on the left|pointer|
Go to the window on the right|pointer|
Go to the window above|pointer|
Go to the window below|pointer|
Show the desktop (and come back)|bar/menus.rs|"Show the desktop"
Previous desktop|bar/ui.slint|"Desktop {}"
Next desktop|bar/ui.slint|"Desktop {}"
New empty desktop|bar/menus.rs|"New desktop"
Close the desktop (windows to the previous one)|bar/menus.rs|"Close this desktop"
Go to desktop 1 to 10 (Super + digit)|bar/ui.slint|"Desktop {}"
Send the window to desktop 1 to 10 (Super + Shift + digit)|bar/menus.rs|"Send to a desktop"
Lock, log out, restart, shut down|bar/ui.slint|"Power"
Lock the screen|bar/ui.slint|"Power"
Clipboard history|bar/menus.rs|"Clipboard history"
Insert an emoji|bar/menus.rs|"Insert an emoji"
Notification centre|bar/ui.slint|"Notifications"
Do not disturb|bar/menus.rs|"Do not disturb"
Quick settings|bar/menus.rs|"Dashboard"
Dashboard|bar/menus.rs|"Dashboard"
Start or stop screen recording|bar/menus.rs|"Record the screen"
Task manager|bar/menus.rs|"Task manager"
Open settings|bar/menus.rs|"Settings"
Display settings|bar/menus.rs|"Settings"
Drop-down terminal|bar/menus.rs|"Drop-down terminal"
Capture an area, a window or the screen|bar/menus.rs|"Capture the screen"
Capture the whole screen|bar/menus.rs|"Capture the screen"
Copy the text of a screen area|bar/menus.rs|"Copy text from the screen"
Capture the active window|bar/menus.rs|"Capture this window"
Dictate text (Esc stops)|bar/menus.rs|"Dictate text"
Volume up|bar/ui.slint|"Volume"
Volume down|bar/ui.slint|"Volume"
Mute|bar/ui.slint|"Volume"
Brightness up|settings/display/ui.slint|"Brightness of {}"
Brightness down|settings/display/ui.slint|"Brightness of {}"
Play or pause|bar/ui.slint|"Play or pause: {}"
Next track|dashboard/ui.slint|"Next track"
Previous track|dashboard/ui.slint|"Previous track"
Move with the mouse (Super + left click)|bar/ui.slint|"Window menu: {}"
Resize with the mouse (Super + right click)|pointer|'
defauts() {   # defauts <hyprland.lua> <table> <coquille/src>: one fault per line. ONE awk: files, sentences and table read once.
  { printf '%s\n' "$2" | sed 's/^/T|/'
    sed -n '/^[[:space:]]*hl[.]bind(/s/.*-- aide: */A|/p' "$1"
    for f in $(printf '%s\n' "$2" | cut -d'|' -f2 | sort -u); do case "$f" in pointer|app) ;; *) grep -oE 'tr[!]?\("[^"]*"|(open|on_window|item|ticked)\((tr!\()?"[^"]*"' "$3/$f" 2>/dev/null | sed "s|[^\"]*|V\|$f\||" ;; esac; done
  } | awk -F'|' '
    $1 == "T" { f[$2] = $3; t[$2] = $4; next }
    $1 == "A" { if (!vue[$2]++) o[++n] = $2; next }
    { montre[$2 "|" $3] = 1 }
    END { for (i = 1; i <= n; i++) if (!(o[i] in f)) print "« " o[i] " » only exists on the keyboard: give it a button, then its line in the table"
      for (p in f) if (!(p in vue)) print "« " p " »: dead line, no shortcut says it"
        else if (f[p] != "pointer" && f[p] != "app" && !((f[p] "|" t[p]) in montre)) print "« " p " »: " f[p] " no longer shows " t[p] }'; }
src="$racine/coquille/src"
d=$(defauts "$racine/hyprland.lua" "$table" "$src")
[ -z "$d" ] && ok "every shortcut has its way with the mouse ($(printf '%s\n' "$table" | grep -c .) sentences)" || ko "mouse: $(printf '%s' "$d" | tr '\n' ';')"
t=$(mktemp -d); mkdir -p "$t/bar"
cp "$racine/hyprland.lua" "$t/h.lua"; printf 'hl.bind("X", f) -- aide: Something new\n' >> "$t/h.lua"
has "$(defauts "$t/h.lua" "$table" "$src")" '« Something new » only exists on the keyboard' && ok "a shortcut without a button seen red" || ko "guard BLIND: shortcut without a button"
grep -v '"Power"' "$src/bar/ui.slint" > "$t/bar/ui.slint"
has "$(defauts "$racine/hyprland.lua" 'Lock the screen|bar/ui.slint|"Power"' "$t")" 'no longer shows "Power"' && ok "a removed button seen red" || ko "guard BLIND: removed button"
has "$(defauts "$racine/hyprland.lua" "$table
Gone|pointer|" "$src")" '« Gone »: dead line' && ok "a dead line seen red" || ko "guard BLIND: dead line"
rm -rf "$t"
exit $rouge
