# WINDOWS' DISKS AND EACH PROJECT'S OWN WORKSHOP (25/12/2026): outils/disques-windows.sh and outils/repliquer-ateliers.sh
# are PLAYED on a throwaway table and home. What must never happen: a Windows disk writable, a startup held back by one,
# a line lost or doubled in the table, a project that stops the others or fails in silence, a disk that a plain user
# cannot read answered « nothing on it » (the first startup said « no Windows on this PC » from 20/12 to 25/12/2026).
# couvre: outils/disques-windows.sh outils/repliquer-ateliers.sh outils/disque-gpt.sh outils/repliquer.sh coquille/outils/lieux.sh
# sabotage: disk mounted writable ; volume read at startup ; line doubled at the second pass ; last line of the table swallowed ; a stopped project stops the others ; failure kept silent ; packages asked again although present ; unreadable disk answered empty ; folder lent by the host writable ; folder lent forgotten
. "$(dirname "$0")/commun.sh"
fausse() {   # fausse <folder>: a root with the real lieux.sh, and stand-ins for the programs that touch the PC
  mkdir -p "$1/r/outils" "$1/r/coquille/outils" "$1/bin"; cp "$racine/coquille/outils/lieux.sh" "$1/r/coquille/outils/"
}
disques() {   # disques <disques-windows.sh>: defects, one per line
  h=$(mktemp -d); fausse "$h"; cp "$1" "$h/r/outils/disques-windows.sh"
  printf '%s\n' "printf '/dev/a1\\tBasic data\\tntfs\\n/dev/a2\\tArch\\tbtrfs\\n/dev/b1\\t\\tntfs\\n'" > "$h/r/outils/disque-gpt.sh"
  printf '#!/bin/sh\nfor p; do :; done\necho "ID-${p##*/}"\n' > "$h/bin/blkid"; chmod +x "$h/bin/blkid"
  printf 'UUID=x / btrfs rw 0 0\nUUID=y /efi vfat rw 0 2' > "$h/fstab"
  # A folder of Windows lent by the PC that runs this one (its name ends with a null byte), beside one that is not Windows'.
  mkdir -p "$h/k/v1" "$h/k/v2"; printf 'windows-c\0' > "$h/k/v1/mount_tag"; printf 'echange\0' > "$h/k/v2/mount_tag"
  for _ in 1 2; do o=$(CONFIES=$h/k FSTAB=$h/fstab DISQUES_WINDOWS=$h/windows PATH="$h/bin:$PATH" sh "$h/r/outils/disques-windows.sh" 1000 2>&1) || echo "pass failed: $o"; done
  [ "$o" = "$h/windows/ID-a1
$h/windows/ID-b1
$h/windows/windows-c" ] || echo "volumes not named: $o"
  [ "$(awk '$3 == "ntfs3"' "$h/fstab" | wc -l)" = 2 ] || echo "not one line per volume"
  [ "$(grep -c '^UUID=y /efi vfat rw 0 2$' "$h/fstab")" = 1 ] || echo "line of the table swallowed"
  v=$(awk '$3 == "ntfs3" { o = "," $4 ","; if (o !~ /,ro,/ || o ~ /,rw,/) print "writable"; if (o !~ /,noauto,/ || o !~ /,x-systemd[.]automount,/ || o !~ /,nofail,/) print "read at startup"; if (o !~ /,uid=1000,umask=077,/) print "open to every account" }' "$h/fstab" | sort -u)
  [ -z "$v" ] || echo "$v"
  [ "$(awk '$3 == "9p" && $1 == "windows-c" && ("," $4 ",") ~ /,ro,access=1000,/ && $4 ~ /nofail,noauto,x-systemd[.]automount/' "$h/fstab" | wc -l)" = 1 ] || echo "folder lent by the host: not one read-only line for its reader"
  rm -rf "$h"
}
ateliers() {   # ateliers <repliquer-ateliers.sh>: defects, one per line
  h=$(mktemp -d); fausse "$h"; cp "$1" "$h/r/outils/repliquer-ateliers.sh"
  mkdir -p "$h/l/Desktop/a/outils" "$h/l/Apps/b/outils" "$h/l/Desktop/plain"
  printf '# tools\nhave\nmissing  # why\n' > "$h/l/Desktop/a/outils/paquets-arch.txt"; echo missing > "$h/l/Apps/b/outils/paquets-arch.txt"
  echo 'exit 3' > "$h/l/Desktop/a/outils/vers-linux.sh"
  echo 'echo "$* $DISQUES_WINDOWS" > "$HOME/played"' > "$h/l/Apps/b/outils/vers-linux.sh"
  printf '#!/bin/sh\n[ "$1" = -T ] || { echo "$*" >> "%s/installed"; exit 0; }\nshift; c=0\nfor p; do [ "$p" = have ] || { echo "$p"; c=127; }; done\nexit $c\n' "$h" > "$h/bin/pacman"
  printf '#!/bin/sh\n[ "$1" != -n ] || shift\nexec "$@"\n' > "$h/bin/sudo"; chmod +x "$h/bin/"*
  o=$(HOME=$h/l DISQUES_WINDOWS=/w PATH="$h/bin:$PATH" sh "$h/r/outils/repliquer-ateliers.sh" --avec-secrets /m/Users/x C:/Users/x 2>&1 </dev/null) && echo "a project that failed ends green"
  [ "$(cat "$h/installed" 2>/dev/null)" = "-S --needed --noconfirm missing" ] || echo "packages: $(cat "$h/installed" 2>/dev/null)"
  [ "$(cat "$h/l/played" 2>/dev/null)" = "--avec-secrets /m/Users/x C:/Users/x /w" ] || echo "a project stops the others, or is badly called"
  has "$o" 'DATA of a not brought whole' || echo "failure kept silent"
  rm -rf "$h"
}
illisible() {   # illisible <disque-gpt.sh>: says so when a plain user gets an answer about a disk it cannot read
  h=$(mktemp -d); chmod 755 "$h"; mkdir "$h/bin"; cp "$1" "$h/s.sh"; : > "$h/part"; chmod 000 "$h/part"
  printf '#!/bin/sh\necho "%s/part part"\n' "$h" > "$h/bin/lsblk"; chmod -R a+rX "$h/bin" "$h/s.sh"; chmod +x "$h/bin/lsblk"
  if [ "$(id -u)" = 0 ]; then u='setpriv --reuid 65534 --regid 65534 --clear-groups'; else u=; fi
  # shellcheck disable=SC2086 # a word list on purpose
  if PATH="$h/bin:$PATH" $u sh "$h/s.sh" partitions x >/dev/null 2>&1; then echo "unreadable disk answered empty"; fi
  rm -rf "$h"
}
w=$racine/outils/disques-windows.sh; p=$racine/outils/repliquer-ateliers.sh; g=$racine/outils/disque-gpt.sh
d="$(disques "$w")$(ateliers "$p")$(illisible "$g")"
appelle "$racine/outils/repliquer.sh" 'repliquer-ateliers[.]sh' || d="$d repliquer.sh no longer asks the projects"
a=; t=$(mktemp)
sed 's/ntfs3 ro,/ntfs3 rw,/' "$w" > "$t"; [ -n "$(disques "$t")" ] || a="$a [writable]"
sed 's/noauto,//' "$w" > "$t"; [ -n "$(disques "$t")" ] || a="$a [startup]"
sed 's/END { exit !t }/END { exit 1 }/' "$w" > "$t"; [ -n "$(disques "$t")" ] || a="$a [doubled]"
sed '/tail -c 1/d' "$w" > "$t"; [ -n "$(disques "$t")" ] || a="$a [swallowed]"
sed 's/ 9p ro,/ 9p rw,/' "$w" > "$t"; [ -n "$(disques "$t")" ] || a="$a [lent writable]"
sed 's/in $(dossiers_confies)/in/' "$w" > "$t"; [ -n "$(disques "$t")" ] || a="$a [lent forgotten]"
sed 's/ || { echo "  DATA of.*$//' "$p" > "$t"; [ -n "$(ateliers "$t")" ] || a="$a [stops-others]"
sed 's/not brought whole"; code=1/not brought whole"/' "$p" > "$t"; [ -n "$(ateliers "$t")" ] || a="$a [silent]"
sed 's/pacman -T \$voulus/echo $voulus/' "$p" > "$t"; [ -n "$(ateliers "$t")" ] || a="$a [asked-again]"
sed '/^      lisible /d' "$g" > "$t"; [ -n "$(illisible "$t")" ] || a="$a [unreadable]"
rm -f "$t"
[ -z "$d" ] && ok "Windows' disks read-only and never at startup; each project asked for its packages and data" || ko "disks and projects: $(echo "$d" | tr '\n' ';')"
[ -z "$a" ] && ok "disks and projects guard seen red on its ten sabotages" || ko "disks and projects guard BLIND:$a"
exit $rouge
