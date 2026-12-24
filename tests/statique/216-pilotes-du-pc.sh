#!/bin/sh
# IS THIS PC SUPPORTED, said BEFORE installing (24/12/2026, doc coquille-pilotes-du-pc.md): outils/pilotes-du-pc.sh is
# PLAYED on a fake PC (sysfs tree) with a fake kernel, and the key's assistant must show its answer before « Install ».
# Refused: a part without driver kept silent; a network card whose firmware is not shipped called good; a false alarm
# (second function of a card, host bridge, sound module with optional firmware); firmware packages dropped from the list.
# couvre: outils/pilotes-du-pc.sh outils/couverture-materiel.awk outils/materiel-public.txt outils/materiel-sans-pilote.txt outils/cle-usb/assistant.sh outils/cle-usb.sh paquets.txt
# sabotage: firmware rule dropped ; radio behind a bridge not asked ; second function announced ; firmware judged for sound ; answer not shown ; table not made ; firmware package dropped ; lost model kept silent ; bridge taken for a driver ; class ignored ; comparison not made
. "$(dirname "$0")/commun.sh"
p=$racine/outils/pilotes-du-pc.sh; d=$(mktemp -d); a=""
piece() { mkdir -p "$d/sys/bus/pci/devices/$1"; echo "$2" > "$d/sys/bus/pci/devices/$1/class"; echo "$3" > "$d/sys/bus/pci/devices/$1/modalias"; echo 0x1111 > "$d/sys/bus/pci/devices/$1/vendor"; echo "0x$4" > "$d/sys/bus/pci/devices/$1/device"; }
piece 00:00.0 0x060000 nobody 0001     # host bridge: no driver on any PC, never an alarm
piece 00:02.0 0x030000 good 0002       # graphics, and its second function without driver
piece 00:02.1 0x038000 nobody 0003
piece 01:00.0 0x028000 nofirmware 0004 # Wi-Fi taken by a module whose firmware is not shipped
piece 02:00.0 0x028000 bridge 0005     # Wi-Fi card that is a bus: its radio has no firmware
mkdir -p "$d/sys/bus/pci/devices/02:00.0/bcma0:1"; echo "bcma:m04BFid0812rev2Acl00" > "$d/sys/bus/pci/devices/02:00.0/bcma0:1/modalias"
piece 03:00.0 0x028000 two 0006        # Wi-Fi taken by two modules, one of them complete
piece 04:00.0 0x040300 optional 0007   # sound: its module can do without the firmware it names
piece 05:00.0 0x010802 nobody 0008     # disk controller nobody drives
mkdir -p "$d/table/lib/modules/9.1"
cat > "$d/modprobe" <<'FIN'
#!/bin/sh
[ "$4" = 9.1 ] || exit 1
case "$6" in good) echo m_good ;; nofirmware) echo m-bare ;; bridge) echo m_bridge ;; two) echo m-bare; echo m_good ;;
  optional) echo m_sound ;; bcma:*id0812*) echo m-bare ;; *) exit 1 ;; esac
FIN
chmod +x "$d/modprobe"
printf '%s\n' 'm-bare x/one.bin' 'm-bare x/two.bin' 'm_good y/old.bin' 'm_good y/new.bin' 'm_sound z/a.bin' 'm_star w/b*.bin' > "$d/veut"
printf '%s\n' y/new.bin w/b7.bin > "$d/livre"
juge() {   # juge <pilotes-du-pc.sh>: what differs from the truth
  sh "$1" sans-micrologiciel "$d/veut" "$d/livre" > "$d/table/sans-micrologiciel" 2>&1
  v="$(tr '\n' ' ' < "$d/table/sans-micrologiciel")| $(MODPROBE="$d/modprobe" sh "$1" manquants "$d/table" "$d/sys" 2>&1 | tr '\t\n' '  ')"
  [ "$v" = "m_bare m_sound | wifi 1111:0004 wifi 1111:0005 disques 1111:0008 " ] || echo "$v"
}
v=$(juge "$p"); [ -z "$v" ] && ok "hardware: each part without driver or firmware named, no false alarm" || ko "pilotes-du-pc.sh: « $v »"
sed 's/^      case $2 in wifi .*/      return 0/' "$p" > "$d/s"; [ -n "$(juge "$d/s")" ] || a="$a [firmware rule dropped]"
sed 's/[*]id0812[*])/nothing)/' "$p" > "$d/s"; [ -n "$(juge "$d/s")" ] || a="$a [radio behind a bridge not asked]"
sed 's/"$genre" && bon=1$/"$genre" \&\& bon=0/' "$p" > "$d/s"; [ -n "$(juge "$d/s")" ] || a="$a [second function announced]"
sed 's/case $2 in wifi | reseau)/case $2 in wifi | reseau | son)/' "$p" > "$d/s"; [ -n "$(juge "$d/s")" ] || a="$a [firmware judged for sound]"
# A table that cannot be read is said, never taken for « everything has its driver ».
if sh "$p" manquants "$d/nowhere" "$d/sys" > /dev/null 2>&1; then ko "no table, yet pilotes-du-pc.sh answers"; else ok "hardware: no table = refused, never « all good »"; fi
montre() {   # montre <assistant.sh>: the answer is asked and shown in the summary, before the confirmation
  awk '/^q_accord\(\)/ { q = 1 } q && /pilotes-du-pc[.]sh" manquants/ { m = NR } q && /t mat_manque/ { x = NR } q && /t mat_inconnu/ { i = NR } q && /gum confirm/ { c = NR } q && /^}/ { exit }
    END { if (!(m && x && i && c && m < x && x < c)) print "the summary does not say what has no driver" }' "$1"
}
v=$(montre "$racine/outils/cle-usb/assistant.sh"); [ -z "$v" ] && ok "key: parts without driver said before « Install »" || ko "assistant.sh: $v"
sed '/t mat_manque/d' "$racine/outils/cle-usb/assistant.sh" > "$d/s"; [ -n "$(montre "$d/s")" ] || a="$a [answer not shown]"
fait() { appelle "$1" 'pilotes-du-pc[.]sh" table "[$]paquets"' || echo "no drivers table on the key"; }
v=$(fait "$racine/outils/cle-usb.sh"); [ -z "$v" ] && ok "key: drivers table made from its own packages" || ko "cle-usb.sh: $v"
sed '/pilotes-du-pc.sh/d' "$racine/outils/cle-usb.sh" > "$d/s"; [ -n "$(fait "$d/s")" ] || a="$a [table not made]"
livres() { for x in sof-firmware linux-firmware-marvell; do grep -qx "$x" "$1" || echo "$x"; done; }
v=$(livres "$racine/paquets.txt"); [ -z "$v" ] && ok "firmware packages Arch keeps apart are shipped" || ko "missing from paquets.txt: $v"
sed '/^sof-firmware$/d' "$racine/paquets.txt" > "$d/s"; [ -n "$(livres "$d/s")" ] || a="$a [firmware package dropped]"
# The public's hardware (linux-hardware.org) against a fake kernel: percent said, and a model that lost its driver refused.
q=$d/q; k=$q/table/lib/modules/9.1; mkdir -p "$k" "$q/outils"; cp "$racine/outils/couverture-materiel.awk" "$q/outils/"
echo m_bare > "$q/table/sans-micrologiciel"
printf '%s\n' 'alias pci:v0000AAAAd00000001sv*sd*bc*sc*i* m-good' 'alias pci:v0000AAAAd00000002sv*sd*bc*sc*i* m-bare' \
  'alias pci:v0000AAAAd00000003sv*sd*bc*sc*i* mybus' 'alias mybus:m04BFid0812rev11cl* m-good' 'alias mybus:m04BFid0812rev12cl* m-bare' \
  'alias pci:v*d*sv*sd*bc02sc00i* m-virtual' 'alias pci:v0000AAAAd00000006sv*sd*bc03sc*i* m-good' > "$k/modules.alias"
printf 'm_disk.alias=pci:v*d*sv*sd*bc01sc08i02*\0m_disk.license=GPL\0' > "$k/modules.builtin.modinfo"
printf '%s\n' '# kind maker model copies radio' 'wifi aaaa 0001 6' 'wifi aaaa 0002 1' 'wifi aaaa 0003 1 mybus:m04BFid0812rev11cl00' \
  'wifi aaaa 0003 1 mybus:m04BFid0812rev12cl00' 'wifi aaaa 0003 1' 'reseau aaaa 0004 5' 'disques aaaa 0005 9' 'carte aaaa 0006 3' 'carte aaaa 0007 1' 'son aaaa 0006 2' > "$q/public"
printf '%s\n' '# known' 'reseau aaaa 0004 5' 'son aaaa 0006 2' 'wifi aaaa 0002 1' 'wifi aaaa 0003 1' 'wifi aaaa 0003 1' > "$q/connu"
grep -v 0002 "$q/connu" > "$q/avant"
compare() {   # compare <pilotes-du-pc.sh> [<awk>]: what differs from the truth
  cp "$1" "$q/outils/p.sh"; cp "${2:-$racine/outils/couverture-materiel.awk}" "$q/outils/couverture-materiel.awk"
  v=$(sh "$q/outils/p.sh" couverture "$q/table" "$q/public" "$q/connu" 2>&1); c=$?
  w=$(sh "$q/outils/p.sh" couverture "$q/table" "$q/public" "$q/avant" 2>&1); e=$?
  v="$c $(echo "$v" | sed 's/^hardware of the public: //; s/ % with.*//' | tr '\n' ' ')| $e $(echo "$w" | tail -n 1)"
  [ "$v" = "0 carte 100.00 disques 100.00 reseau 0.00 son 0.00 wifi 70.00 | 1 wifi aaaa 0002 1" ] || echo "$v"
}
v=$(compare "$p"); [ -z "$v" ] && ok "hardware of the public: a model that loses its driver refuses the key" || ko "couverture: « $v »"
sed 's/^  \[ -s "$t\/perdus" \] || return 0/  return 0/' "$p" > "$d/s"; [ -n "$(compare "$d/s")" ] || a="$a [lost model kept silent]"
sed 's/x\[i\] in bus/0/' "$racine/outils/couverture-materiel.awk" > "$d/s"; [ -n "$(compare "$p" "$d/s")" ] || a="$a [bridge taken for a driver]"
sed 's/if (q\[2\] == classe .*) r = r/r = r/' "$racine/outils/couverture-materiel.awk" > "$d/s"; [ -n "$(compare "$p" "$d/s")" ] || a="$a [class ignored]"
confronte() { appelle "$1" 'pilotes-du-pc[.]sh" couverture' || echo "the key is made without the comparison"; }
v=$(confronte "$racine/outils/cle-usb.sh"); [ -z "$v" ] && ok "key: compared with the public's hardware when made" || ko "cle-usb.sh: $v"
sed '/" couverture /d' "$racine/outils/cle-usb.sh" > "$d/s"; [ -n "$(confronte "$d/s")" ] || a="$a [comparison not made]"
rm -rf "$d"
[ -z "$a" ] && ok "hardware guard seen red on its sabotages" || ko "hardware guard BLIND:$a"
exit $rouge
