# couvre: coquille/src/launcher coquille/src/apps.rs hyprland.lua
# plafond: 10
# --- Route 1: application launcher (Super+Space): floating NORMAL WINDOW (rounded and bordered by
# Hyprland, never a square layer surface), « foot » then Enter opens a terminal, and the launcher is gone ---
arreter foot; ouvrir lanceur applications
attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: coquille-lanceur"'
info=$(fenetre coquille-lanceur)
# Expected centre = centre of the screen's free area (under the bar: `reserved: left top right bottom`).
centre=$(hyprctl monitors | awk '/^\t[0-9]+x[0-9]+@/ {split($1, a, "[x@]"); w=a[1]; h=a[2]} /reserved:/ {print "at: " int((w-720)/2) "," $3 + int((h-$3-$5-528)/2); exit}')
printf '%s' "$info" | grep -q 'floating: 1' && printf '%s' "$info" | grep -q 'size: 720,528' && printf '%s' "$info" | grep -q "$centre" && ! couche coquille-lanceur \
  && vert "launcher: floating normal window 720×528 centred (class coquille-lanceur)" || ko "launcher: not a floating window 720×528 centred ($centre): $(printf '%s' "$info" 2>&1 | extrait -E 'floating|size|at:' 5)"
# Enter only on a STABLE list: `chercher_lanceur` waits for the keyboard, types, then waits for the end of the file search.
chercher_lanceur 'foot' && wtype -k Return || ko "launcher: search « foot » never finished or keyboard lost ($(hyprctl activewindow 2>&1 | extrait class: 5))"
attendre 'pgrep -x foot' && vert "launcher: « foot » + Enter opens the terminal" || ko "launcher: the app does not open"
attendre '! hyprctl clients | grep -qi "^[[:space:]]*class: coquille-lanceur"' && vert "launcher: closed after the choice" || ko "launcher still open after the choice"
# Tools that only came along as a part of another program (fltk's FLUID, v4l-utils' QV4L2) are not offered; the
# browser and the text editor of mimeapps.list are, and answer for a link and a text file.
for _f in fluid1.3 qv4l2; do [ -f /usr/share/applications/$_f.desktop ] || ko "launcher: $_f no longer installed, this check proves nothing"; done
arreter foot; ouvrir lanceur applications
chercher_lanceur 'qv4l2'; coquille ordi liste coquille-lanceur > /tmp/lanceur-parasite.txt 2>&1
grep -q '« Recherche »' /tmp/lanceur-parasite.txt && ! grep -qi '« [^»]*qt v4l2\|« qv4l2' /tmp/lanceur-parasite.txt \
  && vert "launcher: a tool that came along with ffmpeg is not offered" || ko "launcher: parasite offered ($(extrait_fichier /tmp/lanceur-parasite.txt -i v4l2 3))"
fermer_fenetre coquille-lanceur
for _p in x-scheme-handler/https:firefox.desktop text/html:firefox.desktop text/plain:org.xfce.mousepad.desktop; do
  gio mime "${_p%%:*}" 2>/dev/null | head -1 | grep -q "${_p#*:}" && [ -f "/usr/share/applications/${_p#*:}" ] \
    && vert "default application of ${_p%%:*}: ${_p#*:}" || ko "default application of ${_p%%:*}: not ${_p#*:} ($(gio mime "${_p%%:*}" 2>&1 | extrait '' 2))"
done
# Another window takes the keyboard (a new window receives the focus) ⇒ the launcher closes, like the Start menu.
ouvrir lanceur applications; attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: coquille-lanceur"'
hyprctl dispatch 'hl.dsp.exec_cmd("foot")' >/dev/null
attendre '! hyprctl clients | grep -qi "^[[:space:]]*class: coquille-lanceur"' && vert "launcher: closed when another window takes the keyboard" || ko "launcher: still open after losing the keyboard"
arreter foot
