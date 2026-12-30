#!/bin/sh
# WHAT THE FIRST START ON THE REAL PC TAUGHT (30/12/2026): the trial PC had one screen, no Windows junction, no AZERTY caps
# lock, no USB stick, no second card, so none of this could be seen there. Each piece is PLAYED here where it can be.
# - focus: a panel lost the keyboard, hence closed, as soon as the mouse crossed another window;
# - and while a panel is open the hover never takes it, even for a user who chose « the keyboard follows the mouse »;
# - caps lock on AZERTY gives the upper sign of every key of the main block, like Windows, and NO layout may crash
#   libxkbcommon: a compositor whose keyboard crashes has no login screen;
# - the screens stand where Windows had them, found by who they are, never by their plug;
# - whatever stops the copy of the environment, Claude Code is set up;
# - the Wi-Fi stick stays in its first USB mode; a desktop's idle card is not put to sleep, a laptop's is.
# couvre: poser-bureau.sh hyprland.lua coquille/src/launcher coquille/src/dashboard coquille/src/notifications coquille/src/preview coquille/src/settings coquille/pc.lua coquille/accueil.lua outils/claude-demarrage.sh coquille/xkb/evdev.post coquille/xkb/symbols coquille/xkb/compat coquille/modprobe-coquille.conf coquille/80-coquille-cartes.rules outils/repliquer.sh
# sabotage: focus follows the mouse again ; a closing panel missing from the table ; the hover never suspended ; the user's choice never given back ; a group named in the XKB rules ; an AZERTY layout forgotten ; screens told by their order ; two screens of one model on the same place ; the trap of repliquer.sh removed ; laptops kept awake too ; a later choice of the user taken away
. "$(dirname "$0")/commun.sh"
d=$(mktemp -d)
focus() { grep -vE '^[[:space:]]*--' "$1" | grep -q 'follow_mouse = 2, float_switch_override_focus = 0' || echo "the mouse takes the keyboard: every panel closes when it crosses a window"; }
v=$(focus "$racine/hyprland.lua"); [ -z "$v" ] && ok "a panel keeps the keyboard when the mouse crosses a window" || ko "$v"

fermants=$(for f in launcher dashboard notifications preview settings; do
  grep -q 'WindowClosed(id) | Event::WindowLeft(id)' "$racine/coquille/src/$f/mod.rs" && grep -rhoE 'SpecWindow(::fixed\(| \{ app_id: )"coquille-[a-z]+"' "$racine/coquille/src/$f" | grep -o 'coquille-[a-z]*'; done | sort -u)
survol() {   # survol <hyprland.lua>: its own two handlers played on a false compositor, one line « class:hover:clicks » per panel
  { echo 'local v, f, k = 1, {}, 0; coquille_gestes = { suivre_clics = function (oui) k = oui and 1 or 0 end }'
    echo 'hl = { on = function (n, g) f[n] = g end, get_config = function () return v end, config = function (c) v = c.input.follow_mouse end }'
    sed -n '/^local panneaux = /,/^hl.window_rule/p' "$1" | sed '$d'
    echo 'for c in io.lines() do local a, b = { class = c, address = "a" }, { class = "coquille-lanceur", address = "b" }'
    echo '  v = 1; f["window.open_early"](a); local p, s = v, k; f["window.open_early"](b); f["window.close"](a); local q, t = v, k; f["window.close"](b)'
    echo '  io.write(c, ":", p, q, v); v = 2; f["window.open_early"](a); f["window.close"](a); io.write(v, ":", s, t, k, "\n") end'; } > "$d/s.lua"
  printf '%s\ncoquille-motdepasse\n' "$fermants" | lua "$d/s.lua" 2>&1 | grep -v ':2212:110$'; }
[ "$(echo "$fermants" | grep -c .)" -ge 4 ] || ko "closing panels not found any more: « $fermants »"
v=$(survol "$racine/hyprland.lua"); [ -z "$v" ] && ok "an open panel suspends the hover, then the user's choice comes back" || ko "hover while a panel is open: $(echo "$v" | tr '\n' ' ')"

clavier() {   # clavier <evdev.post>: what is wrong
  rm -rf "$d/x"; mkdir -p "$d/x/coquille/rules" "$d/x/coquille/compat" "$d/x/coquille/symbols"
  cp "$1" "$d/x/coquille/rules/evdev.post"; cp "$racine/coquille/xkb/compat" "$d/x/coquille/compat/coquille"; cp "$racine/coquille/xkb/symbols" "$d/x/coquille/symbols/coquille"
  grep -v '^//' "$1" | grep -q '[$]' && echo "a group named in evdev.post (libxkbcommon crashes on it)"
  a=$(sed -n 's/^! *[$]azerty *= *//p' /usr/share/xkeyboard-config-2/rules/evdev | tr -s ' ' '\n' | sort | tr '\n' ' ')
  n=$(sed -n 's/^ *\([a-z]*\) <none> = +coquille(azerty_caps)$/\1/p' "$1" | sort | tr '\n' ' ')
  [ -n "$a" ] && [ "$a" = "$n" ] || echo "AZERTY layouts: « $n » here, « $a » in xkeyboard-config"
  for l in "fr" "be" "us" "de" "us,ru" "fr --variant bepo" "fr --options coquille:sticky"; do
    # shellcheck disable=SC2086
    XKB_CONFIG_UNVERSIONED_EXTENSIONS_PATH=$d/x xkbcli compile-keymap --layout $l > "$d/k" 2>/dev/null || { echo "keyboard « $l » does not compile"; continue; }
    c=$(sed -n '/xkb_symbols/,$p' "$d/k" | grep -A1 '<AE02>' | grep -c FOUR_LEVEL_SEMIALPHABETIC)
    case $l in fr|be|*sticky) [ "$c" = 1 ] || echo "$l: caps lock does not give the digit";; *bepo) ;; *) [ "$c" = 0 ] || echo "$l: caps lock changed on a keyboard that is not AZERTY";; esac
  done 2>/dev/null
}
v=$(clavier "$racine/coquille/xkb/evdev.post" 2>/dev/null)
[ -z "$v" ] && ok "caps lock on AZERTY like Windows, 7 keyboards compiled" || ko "keyboard: $(echo "$v" | tr '\n' ';')"

ecrans() {   # ecrans <pc.lua>: the rules given to Hyprland for two screens plugged in the « wrong » order, and an unknown one
  rm -rf "$d/s"; mkdir -p "$d/s/card7-DP-1" "$d/s/card7-HDMI-A-1" "$d/s/card7-DP-2"
  printf '\000\377\377\377\377\377\377\000\001\002\003\004\005\006\007\010....' > "$d/s/card7-DP-1/edid"
  printf '\000\377\377\377\377\377\377\000\021\022\023\024\025\026\027\030....' > "$d/s/card7-HDMI-A-1/edid"; : > "$d/s/card7-DP-2/edid"
  printf '1112131415161718 2560x1440@144 0x0\n0102030405060708 1920x1080@59 -1920x0\nbad line }) evil(\n' > "$d/e"
  sed "s|/etc/coquille/ecrans|$d/e|; s|/sys/class/drm/|$d/s/|g" "$1" > "$d/pc.lua"
  lua -e "for _, e in ipairs(dofile('$d/pc.lua').ecrans) do io.write(e.output, ' ', e.mode, ' ', e.position, ';') end" 2>&1
}
attendu='DP-1 1920x1080@59.5 -1920x0;HDMI-A-1 2560x1440@144.5 0x0;'
v=$(ecrans "$racine/coquille/pc.lua"); [ "$v" = "$attendu" ] && ok "each screen stands where Windows had it, whatever its plug" || ko "screens: « $v »"
jumeaux() {   # jumeaux <pc.lua>: two screens of one model carry the same bytes; each must get ITS place, a third none
  cp "$d/s/card7-DP-1/edid" "$d/s/card7-HDMI-A-1/edid"; cp "$d/s/card7-DP-1/edid" "$d/s/card7-DP-2/edid"
  printf '0102030405060708 2560x1440@144 0x0\n0102030405060708 2560x1440@144 -2560x0\n' > "$d/e"
  sed "s|/etc/coquille/ecrans|$d/e|; s|/sys/class/drm/|$d/s/|g" "$1" > "$d/pc.lua"
  lua -e "for _, e in ipairs(dofile('$d/pc.lua').ecrans) do io.write(e.position, ';') end" 2>&1
}
v=$(jumeaux "$racine/coquille/pc.lua"); [ "$v" = "0x0;-2560x0;" ] && ok "two screens of one model never share a place" || ko "twin screens: « $v »"
for f in hyprland.lua coquille/accueil.lua; do
  avant "$racine/$f" 'position = "auto"' 'ipairs[(]pc[.]ecrans[)]' || ko "$f never places the screens of Windows (or before its own default, which would win)"; done

claude() {   # claude <repliquer.sh>: the script cut short in its first step still sets Claude up
  rm -rf "$d/h"; mkdir -p "$d/h/.local/bin"; : > "$d/h/.local/bin/claude"; chmod +x "$d/h/.local/bin/claude"
  { echo "set -eu; ici=$racine/outils"; sed -n '/^claude_fait=$/,/ EXIT$/p' "$1"; echo 'exit 23'; } > "$d/r.sh"
  HOME=$d/h sh "$d/r.sh" >/dev/null 2>&1; echo "$? $([ -s "$d/h/.config/autostart/claude-code.desktop" ] && [ -x "$d/h/.local/bin/claude-demarrage" ] && echo opens)"
}
v=$(claude "$racine/outils/repliquer.sh"); [ "$v" = "23 opens" ] && ok "a copy that stops keeps its code and Claude opens all the same" || ko "copy stopped: « $v »"

ancien() {   # ancien <poser-bureau.sh>: an old kept line turned to the click once, a later choice of the user kept
  rm -rf "$d/h"; mkdir -p "$d/h/.config/coquille"; l=$d/h/.config/coquille/hyprland.lua; echo 'input = { follow_mouse = 1 }' > "$l"
  { echo 'set -e'; awk '/^(entier|ancien_focus)\(\) /,/^}/' "$1"; echo ancien_focus; } > "$d/f.sh"
  HOME=$d/h sh "$d/f.sh"; grep -o '= [12]' "$l"; echo 'input = { follow_mouse = 1 }' > "$l"; HOME=$d/h sh "$d/f.sh"; grep -o '= [12]' "$l"
}
v=$(ancien "$racine/poser-bureau.sh" | tr -d '\n'); [ "$v" = "= 2= 1" ] && ok "old kept focus turned to the click once, a later choice kept" || ko "kept focus: « $v »"

grep -qx 'options rtw88_usb switch_usb_mode=N' "$racine/coquille/modprobe-coquille.conf" && ok "Wi-Fi stick kept in its first USB mode" || ko "Wi-Fi stick moved to USB 3 again"
veille() {   # veille <rules>: the chassis types kept awake that are a portable's (SMBIOS 7.4.1), or no desktop at all
  t=$(sed -n 's/.*RESULT=="\([0-9|]*\)".*/|\1|/p' "$1"); has "$t" '|3|' || echo "no desktop"
  for p in 8 9 10 11 14 30 31 32; do has "$t" "|$p|" && echo "portable $p"; done; }
v=$(veille "$racine/coquille/80-coquille-cartes.rules"); [ -z "$v" ] && ok "idle graphics card: awake on a desktop, asleep on a laptop" || ko "cards: $v"

a=""; t=$d/t
sed 's/follow_mouse = 2/follow_mouse = 1/' "$racine/hyprland.lua" > "$t"; [ -n "$(focus "$t")" ] || a="$a [focus]"
sed 's/ \["coquille-tableau"\] = true,//' "$racine/hyprland.lua" > "$t"; [ -n "$(survol "$t")" ] || a="$a [panel forgotten]"
sed 's/{ follow_mouse = 2 } })$/{} })/' "$racine/hyprland.lua" > "$t"; [ -n "$(survol "$t")" ] || a="$a [hover kept]"
sed 's/follow_mouse = survol_choisi/follow_mouse = 2/' "$racine/hyprland.lua" > "$t"; [ -n "$(survol "$t")" ] || a="$a [choice kept away]"
sed 's/^  fr <none>/  $azerty <none>/' "$racine/coquille/xkb/evdev.post" > "$t"; [ -n "$(clavier "$t" 2>/dev/null)" ] || a="$a [group]"
grep -v '^  be <none>' "$racine/coquille/xkb/evdev.post" > "$t"; [ -n "$(clavier "$t" 2>/dev/null)" ] || a="$a [layout]"
sed 's/o:sub(9)/o:sub(1, 8)/' "$racine/coquille/pc.lua" > "$t"; [ "$(ecrans "$t")" != "$attendu" ] || a="$a [screens]"
sed 's/table.remove(memes, 1)/memes[1]/' "$racine/coquille/pc.lua" > "$t"; [ "$(jumeaux "$t")" != "0x0;-2560x0;" ] || a="$a [twins]"
sed "s/ EXIT\$/ USR1/" "$racine/outils/repliquer.sh" > "$t"; echo "x EXIT" >> "$t"; [ "$(claude "$t")" != "23 opens" ] || a="$a [trap]"
sed 's/|13|/|10|13|/' "$racine/coquille/80-coquille-cartes.rules" > "$t"; [ -n "$(veille "$t")" ] || a="$a [laptop]"
sed 's/^  : > "[$]fait"$//' "$racine/poser-bureau.sh" > "$t"; [ "$(ancien "$t" | tr -d '\n')" != "= 2= 1" ] || a="$a [choice lost]"
rm -rf "$d"
[ -z "$a" ] && ok "real PC guard seen red on its sabotages" || ko "real PC guard BLIND:$a"
exit $rouge
