# THE INSTALLED SYSTEM IS ITS OWNER'S (23/12/2026: every PC got the operator's name, Paris and a French keyboard; an
# American could not type their own password). Name, time zone and keyboard are READ on Windows (pc-depuis-windows.ps1),
# translated by the systems that know (Windows' ICU, xkeyboard-config, kbd-model-map), refused before any write, and the
# desktop reads its keyboard on the PC (coquille/pc.lua). Everything is PLAYED here, nothing judged by its wording.
# couvre: outils/clavier-xkb.sh outils/pc-depuis-windows.ps1 outils/installer-linux.ps1 outils/installer-trouver.sh outils/installer.sh coquille/pc.lua coquille/accueil.lua hyprland.lua coquille/outils/lieux.sh
# sabotage: Canada given a British layout ; Russian without US first ; French written back in pc.lua's readers ; empty argument passed by the launcher ; malformed zone accepted ; system account accepted ; keyboard asked after the disk is shrunk
. "$(dirname "$0")/commun.sh"
. "$racine/coquille/outils/lieux.sh"   # POWERSHELL (empty on the OS itself)
o=$racine/outils
km=$(memo_cle "$o/clavier-xkb.sh" "$o/pc-depuis-windows.ps1" "$o/installer-linux.ps1" "$o/installer-trouver.sh" "$o/installer.sh" \
  "$racine/coquille/pc.lua" "$racine/coquille/accueil.lua" "$racine/hyprland.lua" /usr/share/systemd/kbd-model-map)-$(xkbcli list 2>/dev/null | sha256sum | cut -c1-16)
[ "$(memo_lire pc-de-l-utilisateur "$km")" = vert ] && { ok "the owner's name, zone and keyboard: kept result"; exit $rouge; }
d=$(mktemp -d)
# 1. The keyboard: Windows' name => layout/variant/options/console.
claviers() {   # claviers <clavier-xkb.sh>
  n=0
  while IFS='|' read -r l r i nom veut; do
    n=$((n + 1)); { v=$(sh "$1" "$l" "$r" "$i" "$nom") || v=refused; [ "$v" = "$veut" ] || echo "$nom ($l $r $i): « $v » instead of « $veut »"; } &
  done << 'FIN'
fra|FR|0000040c|French Legacy AZERTY|fr///fr
eng|US|00000409|US|us///us
eng|US|00010409|United States Dvorak|us/dvorak//dvorak
fra|CH|0000100c|Swiss French|ch/fr//fr_CH
deu|CH|00000807|Swiss German|ch///sg
eng|GB|00000809|United Kingdom|gb///uk
eng|CA|00011009|Canadian Multilingual Standard|ca/eng//cf
spa|MX|0000080a|Latin American|latam///la-latin1
rus|RU|00000419|Russian|us,ru//grp:alt_shift_toggle/us
ltz|LU|0000046e|Luxembourgish|refused
FIN
  wait
}
v=$(claviers "$o/clavier-xkb.sh")
[ -z "$v" ] && ok "keyboards: 9 countries translated, an unknown one refused" || ko "keyboards: $(echo "$v" | tr '\n' ';')"
# 2. The desktop and the login screen read the PC's keyboard and language.
lit() {   # lit <vconsole.conf text> <locale.conf text>: « layout variant options lang »
  printf '%b' "$1" > "$d/v"; printf '%b' "$2" > "$d/l"
  sed "s|/etc/vconsole.conf|$d/v|; s|/etc/locale.conf|$d/l|" "$racine/coquille/pc.lua" > "$d/pc.lua"
  lua -e "local p = dofile('$d/pc.lua'); print(p.layout .. '|' .. p.variant .. '|' .. p.options .. '|' .. p.lang)" 2>&1
}
v="$(lit 'KEYMAP=us\nXKBLAYOUT=us,ru\nXKBVARIANT=\nXKBOPTIONS=grp:alt_shift_toggle\n' 'LANG=ru_RU.UTF-8\n') $(lit 'KEYMAP=fr-latin1\n' '') $(lit 'XKBLAYOUT="de"\nXKBVARIANT=x" }) evil(\n' '')"
[ "$v" = "us,ru||grp:alt_shift_toggle|ru_RU.UTF-8 fr|||C.UTF-8 de|||C.UTF-8" ] \
  && ok "pc.lua: keyboard and language of the PC, an older system by its console keymap, a strange line ignored" || ko "pc.lua gave « $v »"
bureau() {   # bureau <lua file>: nothing of one PC written in the configuration, and pc.lua is what it reads
  grep -vE '^[[:space:]]*--' "$1" > "$d/b"
  grep -nE 'kb_(layout|variant|options) *= *"|env\("LANG", *"' "$d/b" && echo "a keyboard or a language written in $(basename "$1")"
  grep -q 'kb_layout = pc\.layout' "$d/b" && grep -q '/usr/lib/coquille/pc\.lua' "$d/b" || echo "$(basename "$1") does not read pc.lua"
}
v=$(bureau "$racine/hyprland.lua"; bureau "$racine/coquille/accueil.lua")
[ -z "$v" ] && ok "session and login screen take the keyboard of the PC" || ko "$(echo "$v" | tr '\n' ';')"
# 3. installer.sh refuses, before its first write, what is malformed; its checks are run as they are written.
refuse() {   # refuse <installer.sh> <zone> <keyboard> <user>: « ok » or « refused »
  { echo 'refus() { echo refused; exit 2; }'; echo 'utilisateur=$3; FUSEAU=$1; CLAVIER=$2'
    awk '/^fuseau=/ { p = 1 } /^table=/ { p = 0 } p' "$1"; echo 'echo ok'; } > "$d/r.sh"
  sh "$d/r.sh" "$2" "$3" "$4" 2>&1 | tail -1
}
suite() { for c in 'Europe/Paris fr///fr alice' 'America/Argentina/Buenos_Aires us,ru//grp:alt_shift_toggle/us bob' 'Europe/../x fr///fr alice' 'Etc/UTC fr;x///fr alice' 'Etc/UTC us///us root' 'Etc/UTC us///us Alice'; do
    # shellcheck disable=SC2086
    printf '%s ' "$(refuse "$1" $c)"; done; }
attendu="ok ok refused refused refused refused "
v=$(suite "$o/installer.sh"); [ "$v" = "$attendu" ] && ok "installer.sh: malformed zone, keyboard and name, system account: refused before any write" || ko "installer.sh checks gave « $v »"
v="$(ECRANS=0102030405060708_1920x1080@60_-1920x0,1112131415161718_800x600@75_0x0 refuse "$o/installer.sh" Etc/UTC us///us bob) $(ECRANS='x;y' refuse "$o/installer.sh" Etc/UTC us///us bob)"
[ "$v" = "ok refused" ] && ok "installer.sh: the screens' places taken, a malformed one refused" || ko "installer.sh on the screens gave « $v »"
avant "$o/installer.sh" '^fuseau=' '^sgdisk -n' || ko "installer.sh checks the owner's settings after its first write"
# 4. The launcher: nothing of the operator by default, keyboard asked before the disk changes, never an empty argument.
lanceur() {   # lanceur <installer-linux.ps1> <installer-trouver.sh>
  grep -vE '^[[:space:]]*#' "$1" | tr -d '\r' > "$d/p"
  grep -qE '\$(Utilisateur|Fuseau|Clavier) = "[^"]' "$d/p" && echo "a name, a zone or a keyboard written as the default"
  avant "$1" 'clavier-xkb[.]sh' 'Resize-Partition -DiskNumber' || echo "keyboard refused only after the disk was shrunk"
  grep -qF "} else { '-' }" "$d/p" && grep -qF "if (-not \$cartes) { \$cartes = '-' }" "$d/p" || echo "an empty argument reaches wsl.exe (PowerShell drops it, the next one takes its place)"
  # The finder, PLAYED up to its call: « - » becomes empty, the others arrive in their place.
  { awk '/^wifi=/' "$2"; grep '^sous_plafond_porte env' "$2" | sed 's/^sous_plafond_porte env/env -i/; s/ sh "$ici\/installer.sh".*/ \/usr\/bin\/env/'; } > "$d/t.sh"
  r=$(modele=m part_depot=p sh "$d/t.sh" g u p fr_FR.UTF-8 - - Europe/Paris fr///fr - 0102_1x1 2>&1 | grep -E '^(WIFI|CARTES|ECRANS|FUSEAU|CLAVIER)' | sort | tr '\n' ' ')
  [ "$r" = "CARTES_MODALIAS= CLAVIER=fr///fr ECRANS=0102_1x1 FUSEAU=Europe/Paris WIFI_EXPORT= " ] || echo "installer-trouver.sh hands over « $r »"
}
nl=$(lanceur "$o/installer-linux.ps1" "$o/installer-trouver.sh")
[ -z "$nl" ] && ok "launcher: owner read on the PC, keyboard refused before the disk changes, « - » for nothing" || ko "launcher: $(echo "$nl" | tr '\n' ';')"
# 5. The Windows half, run in Windows' PowerShell (as guard 151: one -EncodedCommand). ICU and CultureInfo answer.
if [ -z "$POWERSHELL" ]; then ok "pc-depuis-windows.ps1 NOT RUN here (no Windows: unknown on this system)"
else
  e=$({ cat "$o/pc-depuis-windows.ps1"; cat << 'FIN'
$z = "Zo" + [char]0xE9 + " Van-Dyk 2"
"R " + ((ConvertTo-FuseauIana 'Romance Standard Time' 'FR'), (ConvertTo-FuseauIana 'Romance Standard Time' 'BE'), "[$(ConvertTo-FuseauIana 'Nowhere Time' 'FR')]", (ConvertTo-ClavierPc '0000100c' 'Swiss (French)'), (ConvertTo-NomLinux $z), (ConvertTo-NomLinux ([string][char]0x418)) -join '|')
FIN
  } | iconv -f UTF-8 -t UTF-16LE | base64 -w0)
  v=$("$POWERSHELL" -NoProfile -NonInteractive -EncodedCommand "$e" 2>&1 | tr -d '\r' | grep '^R ')
  [ "$v" = "R Europe/Paris|Europe/Brussels|[]|fra CH 0000100c Swiss French|zoevan-dyk2|user" ] && ok "pc-depuis-windows.ps1: zones by country, keyboard, names" || ko "pc-depuis-windows.ps1 gave « $v »"
fi
# Sabotages.
a=""; s() { [ -n "$1" ] || a="$a [$2]"; }
sed 's/(lay == tolower(reg)) ? 90 : 80/80/' "$o/clavier-xkb.sh" > "$d/k"; s "$(claviers "$d/k")" "Canada given a British layout"
sed 's/^if \[ -z "$latin" \]/if false/' "$o/clavier-xkb.sh" > "$d/k"; s "$(claviers "$d/k")" "Russian without US first"
sed 's/kb_layout = pc.layout/kb_layout = "fr"/' "$racine/hyprland.lua" > "$d/h.lua"; s "$(bureau "$d/h.lua")" "French written back"
sed "s/else { '-' }/else { '' }/" "$o/installer-linux.ps1" > "$d/i"; s "$(lanceur "$d/i" "$o/installer-trouver.sh")" "empty argument"
awk '/clavier-xkb[.]sh/ { k = $0; next } { print } /^if \(\$p\.Reduire\) \{ Resize/ { print k }' "$o/installer-linux.ps1" > "$d/i"; s "$(lanceur "$d/i" "$o/installer-trouver.sh")" "keyboard asked after the shrink"
grep -v '"\$fuseau" | grep' "$o/installer.sh" > "$d/i"; [ "$(suite "$d/i")" != "$attendu" ] || a="$a [malformed zone]"
grep -v 'is a system account' "$o/installer.sh" > "$d/i"; [ "$(suite "$d/i")" != "$attendu" ] || a="$a [system account]"
rm -rf "$d"
[ -z "$a" ] && ok "owner's PC guard seen red on its sabotages" || ko "owner's PC guard BLIND:$a"
[ "$rouge" = 0 ] && memo_garder pc-de-l-utilisateur "$km" vert
exit $rouge
