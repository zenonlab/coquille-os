# couvre: coquille/src/capture hyprland.lua paquets.txt
# plafond: 20
# --- Text of a capture (Super+Shift+T, PowerToys' « Text Extractor »): an area drawn on a terminal
# in big characters ⇒ tesseract (fra+eng) ⇒ the TEXT is copied, and the coquille says so (« text copied » notification).
ouvrir notifications fermer-tout; copier_texte 'avant-texte'; pkill -x foot; rm -f /tmp/texte-affiche
# The script marks the text PRINTED (written to the terminal) with /tmp/texte-affiche: the route waits for it.
printf 'printf "BONJOUR TESSERACT\\nfacture numero 42\\n"; : > /tmp/texte-affiche; sleep 60\n' > /tmp/texte-essai.sh
hyprctl dispatch 'hl.dsp.exec_cmd("foot -o font=monospace:size=26 sh /tmp/texte-essai.sh")' >/dev/null
attendre 'hyprctl activewindow | grep -qi "^[[:space:]]*class: foot"' || ko "text of an area: the terminal never got the keyboard"
attendre '[ -e /tmp/texte-affiche ]' || ko "text of an area: the terminal never printed the text (/tmp/texte-affiche missing)"
ouvrir capture texte
if attendre 'hyprctl layers | grep -q "namespace: coquille-capture,"'; then
  attendre "coquille ordi liste coquille-capture 2>/dev/null | grep -q '« Zone »'" || ko "text of an area: frozen screen never shown (no « Zone » under coquille-capture)"
  pointer 20 40; sleep 0.1; ydotool click 0x40 >/dev/null; sleep 0.1; pointer 500 160; sleep 0.1   # DECLARED time: ydotool's moves and press reach Hyprland through uinput (ydotoold), the warps through hyprctl IPC: no event says the uinput queue is drained
  pointer 1000 260; sleep 0.1; ydotool click 0x80 >/dev/null   # DECLARED time: same uinput/IPC ordering, no drained-queue event
  attendre 'wl-paste | grep -qi "bonjour tesseract"' 100 && vert "text of an area: « $(wl-paste | head -1) » copied" \
    || ko "text of an area: clipboard « $(wl-paste 2>&1 | extrait '' 2) »"
  attendre 'journalctl --user -u coquille -n 20 --no-pager -o cat | grep -q "capture: text read"' && vert "text of an area: reading finished and said" || ko "text of an area: no end of reading in the journal"
else ko "text of an area: the frozen screen does not open"; fi
# A normal capture AFTER a cancelled Super+Shift+T copies the IMAGE, never the text (flag reset).
ouvrir capture texte; attendre 'hyprctl layers | grep -q "namespace: coquille-capture,"'
attendre "coquille ordi liste coquille-capture 2>/dev/null | grep -q '« Zone »'" && wtype -k Escape || ko "text of an area: frozen screen never shown before Escape (no « Zone » under coquille-capture)"
attendre '! hyprctl layers | grep -q "namespace: coquille-capture,"'
ouvrir capture ecran
attendre 'wl-paste -l | grep -qx image/png' && vert "capture after a cancelled Super+Shift+T: image copied, not the text" || ko "capture after cancelling: clipboard $(wl-paste -l 2>&1 | extrait '' 1)"
pkill -x foot; ouvrir notifications fermer-tout
