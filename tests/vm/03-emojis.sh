# couvre: coquille/src/launcher emojis-fr.txt
# plafond: 10
# --- Route 2: emoji (Super+.): « fusée » + Enter types EXACTLY 🚀 in the active window ---
rm -f /tmp/emoji-recu
# 🛑 Terminal reading character by character (`stty -icanon`, like dictation): the emoji reaches the file as soon as
# it is typed, and the route WAITS for its arrival. Never Enter + Ctrl+D after a pause: the slowed coquille
# had not typed yet, `cat` closed on an empty line (received « », 2 times out of 6 on 29/11).
hyprctl dispatch 'hl.dsp.exec_cmd("foot sh -c \"stty -icanon -echo; cat > /tmp/emoji-recu\"")' >/dev/null
# 🛑 Any typing waits until ITS window has the keyboard (`activewindow`), never until it exists (tests/statique/13-parcours-vm.sh).
attendre 'hyprctl activewindow | grep -qi "^[[:space:]]*class: foot"'
ouvrir lanceur emojis
attendre 'hyprctl activewindow | grep -qi "^[[:space:]]*class: coquille-lanceur"' && wtype 'fusée'
# Enter only once the launcher's FIRST row is « fusée » (rows are AT-SPI targets, as route 33 reads them).
attendre "coquille ordi liste coquille-lanceur 2>/dev/null | grep -v 'Mode :\|Recherche\|frame' | head -1 | grep -q '« fusée »'" && wtype -k Return \
  || ko "emoji: 1st row never « fusée » ($(coquille ordi liste coquille-lanceur 2>&1 | extrait -v 'Mode :\|Recherche\|frame' 2))"
# Complete emoji = what is typed EQUALS what the coquille copied (a composed emoji arrives as several code points).
attendre '[ -s /tmp/emoji-recu ] && [ "$(cat /tmp/emoji-recu)" = "$(wl-paste -n 2>/dev/null)" ]'
# ⚠️ EXACT equality: the astronaut 🧑‍🚀 CONTAINS 🚀 (a « grep 🚀 » let it through on 28/11).
recu=$(cat /tmp/emoji-recu 2>/dev/null)
[ "$recu" = '🚀' ] && vert "emoji: « fusée » gives exactly 🚀, typed in the active window" || ko "emoji: « fusée » gave « $recu »"
[ "$(wl-paste -n 2>/dev/null)" = '🚀' ] && vert "emoji: also copied" || ko "emoji: not copied to the clipboard"
pkill -x foot
