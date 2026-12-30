#!/bin/sh
# NO HUMAN IN SHIM'S DISK PICKER (paid on 11/12/2026 on the real PC): shim 16.1 simple_volume_selector() names the
# volumes it could open but returns the handle at the same index of the UNFILTERED list: « LINUXESP » opened E:.
# The key is staged from Windows instead (outils/mok-depuis-windows.ps1: MokNew + MokAuth, like `mokutil --import`).
# This check refuses:
# - a guide (outils/guide-premier-demarrage*.txt) that sends a human to « Enroll key from disk » or to a volume name;
# - installer-linux.ps1 that no longer stages the key (call of mok-depuis-windows.ps1 with -Appliquer, refusal checked),
#   or that stages a FAKE PC's key (virtual disk) in the HOST's firmware instead of files (16/12/2026: a trial wrote
#   MokNew into the real PC's NVRAM);
# - mok-depuis-windows.ps1 whose MokAuth stops hashing MokNew + the UCS-2 password, or whose password comes as an argument;
# - a second copy of the Linux ESP search outside outils/linux-gpt.ps1 (Find-EspLinux), subfolders read too (28/12/2026: one
#   had grown in essayer-os/, unseen): a script that asks for BOTH an ESP and a Linux
#   partition (27/12/2026: the window's trial reads Windows' ESP alone and was accused; the red stayed unseen for a
#   day, because `couvre` named four scripts while the rule reads them all);
# - prouver-mok.sh (end-to-end proof in a VM) writing the shim URL itself instead of reading poser-shim.sh, or losing its sabotage.
# couvre: tests/banc.sh assay.conf tests/banc/assay/mok.sh outils/prouver-mok.sh outils/mok-ecrans.sh outils/essai-disque.sh outils/guide-premier-demarrage.txt outils/guide-premier-demarrage.fr.txt outils/*.ps1 outils/*.sh
# sabotage: ten seconds again ; picker back in the guide ; staging call removed ; fake PC key into the host's firmware ; password as a parameter ; ESP search copied ; MokManager walk copied ; shim URL copied ; file left out of the bench path ; bench step removed ; mok out of the default steps
. "$(dirname "$0")/commun.sh"
juger() {   # juger <outils folder> <bench mok.sh> <assay.conf> <tests/banc.sh>: shows each defect
  g=$(cat "$1"/guide-premier-demarrage*.txt)
  echo "$g" | grep -qiE 'Enroll key from disk|LINUXESP|MOK\.cer' && echo "guide: a human sent to shim's disk picker"
  has "$g" 'Enroll MOK' || echo "guide: « Enroll MOK » step missing"
  i=$(grep -v '^[[:space:]]*#' "$1/installer-linux.ps1")
  echo "$i" | grep -qE '\$mdp \| & "\$PSScriptRoot\\mok-depuis-windows\.ps1".*-Appliquer' || echo "installer-linux.ps1: key never staged (password on the pipe)"
  has "$i" "Linux's key not staged" || echo "installer-linux.ps1: staging failure not refused"
  echo "$i" | grep -qE 'BusType -eq "File Backed Virtual".*mok-depuis-windows[.]ps1.* -Sortie ' \
    || echo "installer-linux.ps1: a fake PC's key would go into the host's firmware (virtual disk ⇒ -Sortie files)"
  m=$(grep -v '^[[:space:]]*#' "$1/mok-depuis-windows.ps1")
  has "$m" '$mokNew + [Text.Encoding]::Unicode.GetBytes($mdp)' || echo "mok-depuis-windows.ps1: MokAuth is not SHA-256(MokNew || UCS-2 password)"
  has "$m" '$mdp = @($input)[0]' || echo "mok-depuis-windows.ps1: password not read from the pipe"
  has "$m" '[int32]-1' && has "$m" 'N = "MokTimeout"' || echo "mok-depuis-windows.ps1: the blue screen counts down ten seconds again (MokTimeout)"
  has "$i" '"bcdefghknprstuvx"' || echo "installer-linux.ps1: password with letters that move on the firmware's QWERTY keyboard"
  echo "$m" | grep -qiE '^param\(.*mdp|^param\(.*(MotDePasse|Password)' && echo "mok-depuis-windows.ps1: password as an argument"
  c=$(find "$1" -name '*.ps1' ! -name linux-gpt.ps1 -exec grep -l 'TypeEsp' {} + | xargs -r grep -l 'Test-PartitionLinux')
  [ -n "$c" ] && echo "Linux ESP search copied outside linux-gpt.ps1: $c"
  p=$(cat "$1/prouver-mok.sh")
  echo "$p" | grep -q "^url=\|dl.fedoraproject" && echo "prouver-mok.sh: shim URL written twice (read it in poser-shim.sh)"
  has "$p" "--sabotage" || echo "prouver-mok.sh: sabotage lost (the proof could never be seen red)"
  b=$(grep "^chemin=" "$2")
  w=$(grep -lF 'Enroll the key' "$1"/*.sh 2>/dev/null | grep -v '/mok-ecrans\.sh$')
  [ -n "$w" ] && echo "MokManager screens written outside mok-ecrans.sh: $w"
  for f in mok-depuis-windows.ps1 esp-linux.ps1 linux-gpt.ps1 poser-shim.sh prouver-mok.sh mok-ecrans.sh; do has "$b" "outils/$f" || echo "bench step mok: outils/$f never proven when it changes"; done
  grep -qx "step mok" "$3" || echo "assay.conf: no step mok (the proof never runs by itself)"
  grep -qE "^etapes=\"--steps [a-z,]*mok" "$4" || echo "tests/banc.sh: mok not in the default steps (it would run only with --vm)"
}
o="$racine/outils"; m="$racine/tests/banc/assay/mok.sh"; c="$racine/assay.conf"; e="$racine/tests/banc.sh"; d=$(juger "$o" "$m" "$c" "$e")
a=""; t=$(mktemp -d); mkdir "$t/essayer-os"
cp "$o"/prouver-mok.sh "$o"/guide-premier-demarrage*.txt "$o"/installer-linux.ps1 "$o"/mok-depuis-windows.ps1 "$o"/esp-linux.ps1 "$o"/linux-gpt.ps1 "$t/"
echo 'Enroll key from disk' >> "$t/guide-premier-demarrage.txt"; [ -n "$(juger "$t" "$m" "$c" "$e")" ] || a="$a [guide]"
cp "$o/guide-premier-demarrage.txt" "$t/"
grep -v 'mok-depuis-windows.ps1" -Disque' "$o/installer-linux.ps1" > "$t/installer-linux.ps1"; [ -n "$(juger "$t" "$m" "$c" "$e")" ] || a="$a [installer]"
cp "$o/installer-linux.ps1" "$t/"
sed 's/\.Number -Sortie \$Bureau }/.Number -Appliquer }/' "$o/installer-linux.ps1" > "$t/installer-linux.ps1"; [ -n "$(juger "$t" "$m" "$c" "$e")" ] || a="$a [host-firmware]"
cp "$o/installer-linux.ps1" "$t/"
sed 's/^param(/param([string]$MotDePasse, /' "$o/mok-depuis-windows.ps1" > "$t/mok-depuis-windows.ps1"; [ -n "$(juger "$t" "$m" "$c" "$e")" ] || a="$a [argument]"
grep -v MokTimeout "$o/mok-depuis-windows.ps1" > "$t/mok-depuis-windows.ps1"; [ -n "$(juger "$t" "$m" "$c" "$e")" ] || a="$a [countdown]"
cp "$o/mok-depuis-windows.ps1" "$t/"
echo '$x = $p.GptType -eq $TypeEsp -and (Test-PartitionLinux $n)' > "$t/essayer-os/copie.ps1"; [ -n "$(juger "$t" "$m" "$c" "$e")" ] || a="$a [copy]"
rm -f "$t/essayer-os/copie.ps1"; echo '4) vu "Enroll the key" && touches down ret ;;' > "$t/marche.sh"; [ -n "$(juger "$t" "$m" "$c" "$e")" ] || a="$a [walk-copied]"
rm -f "$t/marche.sh"; echo "url=https://dl.fedoraproject.org/x.rpm" >> "$t/prouver-mok.sh"; [ -n "$(juger "$t" "$m" "$c" "$e")" ] || a="$a [url]"
sed "s/ outils\/esp-linux.ps1//" "$m" > "$t/mok.sh"; [ -n "$(juger "$o" "$t/mok.sh" "$c" "$e")" ] || a="$a [bench-path]"
grep -vx "step mok" "$c" > "$t/assay.conf"; [ -n "$(juger "$o" "$m" "$t/assay.conf" "$e")" ] || a="$a [bench-step]"
sed "s/,mok\"/\"/" "$e" > "$t/banc.sh"; [ -n "$(juger "$o" "$m" "$c" "$t/banc.sh")" ] || a="$a [default-steps]"
rm -rf "$t"
[ -z "$d" ] && ok "MOK: staged from Windows, no disk picker in the guide, one ESP search" || ko "MOK: $d"
[ -z "$a" ] && ok "MOK guard seen red on its eleven sabotages" || ko "MOK guard BLIND:$a"
exit $rouge
