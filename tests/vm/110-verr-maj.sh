# couvre: coquille/xkb hyprland.lua coquille/pc.lua
# plafond: 15
# --- CAPS LOCK ON AN AZERTY KEYBOARD, REALLY TYPED (30/12/2026, real PC: caps lock gave no digit, unlike Windows). Guard 234
# compiles the keyboard; here the keys go through the kernel, Hyprland and a terminal, as under the user's fingers.
f=/tmp/verr-maj.txt; rm -f "$f"; arreter foot
hyprctl dispatch "hl.dsp.exec_cmd(\"foot sh -c 'cat > $f'\")" >/dev/null
attendre "[ -e $f ]" && attendre 'hyprctl activewindow | grep -qi "^[[:space:]]*class: foot"' || ko "terminal: never ready to type"
[ "$($HOPT input:kb_layout)" = fr ] || ko "keyboard: this route types on a French one"
# Key 3 is « é » and 2, key 52 is « : » and /, key 16 is a: typed plain, then under caps lock, then plain again.
suite="3:1 3:0 52:1 52:0 16:1 16:0"
# shellcheck disable=SC2086
ydotool key $suite 58:1 58:0 $suite 58:1 58:0 $suite 28:1 28:0
attendre "[ -s $f ]" || ko "keyboard: nothing typed reached the terminal"
v=$(cat "$f")
[ "$v" = "é:a2/Aé:a" ] && vert "caps lock: digits, slash and capitals, plain keys back afterwards" || ko "caps lock typed: $(extrait_fichier "$f" '' 1)"
arreter foot; rm -f "$f"
exit $rouge
