#!/bin/sh
# AN OLD LINUX IS REPLACED, AND NOTHING ELSE IS TOUCHED (28/12/2026: the launcher skipped a disk that held a Linux without a
# word; the only way was to erase partitions by hand, beside the owner's Windows).
#   1. on Windows, Get-BlocLinux (linux-gpt.ps1) PLAYED in PowerShell: Linux's startup partition and all that follows, Linux's
#      alone, or a named refusal; a disk skipped is said, the erasure is asked for (-Remplacer) and shown in the plan;
#   2. on the disk, installer.sh's own lines PLAYED on disks that are files: the Windows partitions keep every byte of their
#      entry, the startup partition comes back at the same place with the same GPT GUID; every doubt = refusal, not a byte written;
#   3. the only erasure of installer.sh is the one linux-a-remplacer.sh allowed, just before the first partition is written;
#   4. the fake PC plays the whole thing (essai-faux-pc.ps1 -Remplacement), in the single launch.
# couvre: outils/linux-a-remplacer.sh outils/linux-gpt.ps1 outils/installer.sh outils/installer-linux.ps1 outils/installer-trouver.sh outils/essai-faux-pc.ps1 tests/banc/faux-pc-porte.sh coquille/outils/lieux.sh
# sabotage: a partition of Windows accepted in the block ; a partition after Linux forgotten ; the GUID of the startup partition lost ; the old Linux left in place ; erased before the last refusal ; the disk skipped in silence ; the GUIDs not handed over ; the fake PC no longer replaces
. "$(dirname "$0")/commun.sh"
. "$racine/coquille/outils/lieux.sh"   # POWERSHELL
o=$racine/outils; km=$(memo_cle "$o/linux-a-remplacer.sh" "$o/linux-gpt.ps1" "$o/installer.sh" "$o/installer-linux.ps1" "$o/installer-trouver.sh" "$o/essai-faux-pc.ps1" "$racine/tests/banc/faux-pc-porte.sh")
if memo_lire linux-remplace "$km" > /dev/null; then ok "an old Linux is replaced alone: kept verdict"; exit $rouge; fi
t=$(mktemp -d); a=""; s() { [ -n "$1" ] || a="$a [$2]"; }
lecture() {   # lecture <folder of the scripts>: what is written, read in the text
  i=$1/installer.sh; lanceur=$1/installer-linux.ps1
  [ "$(grep -c 'efface=.*linux-a-remplacer[.]sh' "$i")" = 1 ] && [ "$(grep -v '^ *#' "$i" | grep -c 'efface=')" = 3 ] || echo "installer.sh: what it erases does not come from linux-a-remplacer.sh alone"
  awk '/sgdisk [$]efface/ && !e { e = NR } /^sgdisk -n/ && !n { n = NR } !/^ *#/ && /refus / && !n { r = NR } /^avant=/ { v = NR } END { exit !(e && n && e > r && e > v && e < n) }' "$i" || echo "installer.sh: the old Linux is erased before the last refusal"
  appelle "$lanceur" 'if [(]-not [$]Remplacer[)] [{] Write-Host .*-Remplacer".*continue' || echo "installer-linux.ps1: a disk that holds a Linux is skipped in silence"
  appelle "$lanceur" "'ERASES the old Linux" || echo "installer-linux.ps1: the plan does not show what is erased"
  appelle "$lanceur" 'installer-trouver[.]sh.* "[$]remplace"' && appelle "$1/installer-trouver.sh" 'REMPLACER="[$][{]remplace#-[}]"' || echo "the partitions to erase never reach installer.sh"
  appelle "$1/essai-faux-pc.ps1" '[@]moi -Installer .*-Remplacer' && appelle "$1/faux-pc-porte.sh" '^job -Remplacement' || echo "the fake PC never replaces its Linux"; }
mkdir "$t/vrai"; cp "$o/installer.sh" "$o/installer-linux.ps1" "$o/installer-trouver.sh" "$o/essai-faux-pc.ps1" "$racine/tests/banc/faux-pc-porte.sh" "$t/vrai/"
v=$(lecture "$t/vrai"); [ -z "$v" ] && ok "replacement: asked for, shown, erased last, tried on the fake PC" || ko "$v"
sab() { rm -rf "$t/s"; cp -r "$t/vrai" "$t/s"; sed "$3" "$t/vrai/$2" > "$t/s/$2"; s "$(lecture "$t/s")" "$1"; }
sab "erased before the last refusal" installer.sh 's/^table=.*/sgdisk $efface "$disque"; &/'
sab "the disk skipped in silence" installer-linux.ps1 's/^    if (-not [$]Remplacer) { Write-Host.*/    if (-not $Remplacer) { continue }/'
sab "the GUIDs not handed over" installer-linux.ps1 's/ "[$]remplace" "[$]ecrans"$/ "$ecrans"/'
sab "the fake PC no longer replaces" faux-pc-porte.sh '/^job -Remplacement/d'
# 2. Disks that are files: 300 GiB, no byte written but their tables. Every one at once: sgdisk sleeps a second per write.
E=11111111-2222-4333-8444-555555555555; R=66666666-7777-4888-8999-AAAAAAAAAAAA; W=BBBBBBBB-CCCC-4DDD-8EEE-FFFFFFFFFFFF
disque() {   # disque <seul|suivi|avant> <file>: Windows (ESP + 100 GiB) then Linux (ESP + root); followed by a Windows one; a Linux before
  truncate -s 300G "$2"; win=EBD0A0A2-B9E5-4433-87C0-68B6B72699C7; lin=4F68BCE3-E8CD-4DB1-96E7-FBCAF984B709; efi=C12A7328-F81F-11D2-BA4B-00A0C93EC93B
  premiere=$win; [ "$1" != avant ] || premiere=$lin
  { echo 'label: gpt'; echo "size=100M, type=$efi"; echo "size=100G, type=$premiere, uuid=$W"
    echo "size=1G, type=$efi, uuid=$E, name=\"Linux ESP\""; echo "size=150G, type=$lin, uuid=$R, name=Arch"
    [ "$1" != suivi ] || echo "size=1G, type=$win"; } | sfdisk -q "$2" > /dev/null 2>&1; }
table() { sfdisk -d "$1" 2>/dev/null | sed -n 's/^[^ ]*\([0-9]\) : /\1 /p'; }
joue() {   # joue <installer.sh> <linux-a-remplacer.sh> <disk> <GUIDs>: « replaced », « refused », or what went wrong
  d=$(mktemp -d "$t/dXXXXXX"); disque "$3" "$d/i"; table "$d/i" > "$d/avant"; av=$(head -c 1048576 "$d/i" | sha256sum)
  cp "$2" "$d/linux-a-remplacer.sh"; : > "$d/disque-gpt.sh"
  { echo 'set -eu; modele=m; disque=$1; cle=""; refus() { echo "REFUSED: $*"; exit 2; }; blockdev() { echo 512; }'; echo "ici=$d"
    awk '/^table=/ { p = 1 } /^partprobe / { p = 0 } p' "$1"; } > "$d/w.sh"
  if REMPLACER=$4 sh "$d/w.sh" "$d/i" > "$d/log" 2>&1; then table "$d/i" > "$d/apres"
    [ "$(sed -n 1,2p "$d/avant")" = "$(sed -n 1,2p "$d/apres")" ] || { echo "WINDOWS CHANGED"; return; }
    [ "$(sed -n 3p "$d/avant")" = "$(sed -n 3p "$d/apres")" ] || { echo "startup partition moved or renamed"; return; }
    if [ "$(grep -c . "$d/apres")" = 4 ] && ! grep -q "$R" "$d/apres"; then echo replaced; else echo "the old Linux is still there"; fi
  elif [ "$av" = "$(head -c 1048576 "$d/i" | sha256sum)" ] && grep -q '^REFUSED: ' "$d/log"; then echo refused
  else echo "TOUCHED OR UNNAMED: $(tail -n 1 "$d/log")"; fi; }
i=$o/installer.sh; l=$o/linux-a-remplacer.sh
sed 's/if ([$]3 != "esp") { [^}]* };/ /; s/else if ([$]3 != "linux") { [^}]* }/ /' "$l" > "$t/l1"
sed 's/^    else if (vu) { [^}]* }/ /' "$l" > "$t/l2"
sed 's/ [$]{guid_esp:+-u "0:[$]guid_esp"}//' "$i" > "$t/i3"; sed 's/^\[ -z "[$]efface" \].*/:/' "$i" > "$t/i4"
n=0
for c in "$i $l seul $E,$R" "$i $l seul $R" "$i $l seul $E" "$i $l seul $W,$E,$R" "$i $l suivi $E,$R" "$i $l avant $E,$R" \
  "$i $t/l1 seul $W,$E,$R" "$t/i3 $l seul $E,$R" "$t/i4 $l seul $E,$R"; do
  # shellcheck disable=SC2086 # four words, none with a space
  n=$((n + 1)); joue $c > "$t/r$(printf %02d $n)" 2>&1 &
done; wait
v=$(cat "$t"/r0[1-6] | tr '\n' ' ')
[ "$v" = "replaced refused refused refused refused refused " ] && ok "replacement: the old Linux alone, same startup partition; five doubtful disks refused untouched" || ko "installer.sh on six disks: « $v »"
[ "$(cat "$t/r07")" != refused ] || a="$a [a partition of Windows accepted in the block]"
# This one alone, without installer.sh: its own refusal (« not at the end of the disk ») hides a blind first lock.
disque suivi "$t/f"; has "$(sh "$l" "$t/f" "$E,$R")" 'lies after the old Linux' || ko "linux-a-remplacer.sh: a partition after the old Linux is not refused"
[ -z "$(sh "$t/l2" "$t/f" "$E,$R" | grep '^REFUSED: ')" ] || a="$a [a partition after Linux forgotten]"
[ "$(cat "$t/r08")" != replaced ] || a="$a [the GUID of the startup partition lost]"
[ "$(cat "$t/r09")" != replaced ] || a="$a [the old Linux left in place]"
# 1. The rule on Windows, on five disks: Linux last; a Windows partition after; a Linux before; two of them; one with a letter.
if [ -z "$POWERSHELL" ]; then ok "Get-BlocLinux NOT RUN here (no Windows: unknown on this system)"
else
  cat > "$t/cas" <<'P'
function P($n, $o, $t, $l) { [pscustomobject]@{ PartitionNumber = $n; Offset = $o * 1GB; Size = 1GB; GptType = $t; DriveLetter = $l; IsBoot = $false; IsSystem = $false } }
$L1 = $TypesLinux[1]; $X = '{ebd0a0a2-b9e5-4433-87c0-68b6b72699c7}'; $w = P 2 1 $X 'E'; $s = P 3 2 $TypeEsp; $r = P 4 3 $L1
$cas = @(@($r, $s, $w), @($w, $s, $r, (P 5 4 $X)), @((P 1 0 $L1), $w, $s, $r), @($w, $s, $r, (P 5 4 $TypeEsp), (P 6 5 $L1)), @($w, $s, (P 4 3 $L1 'F')))
'R ' + (($cas | ForEach-Object { $b = Get-BlocLinux $_; "$($b.Bloc.PartitionNumber -join ',')$(if ($b.Refus) { 'no' })" }) -join ' ')
P
  e=$({ sed '1s/^\xef\xbb\xbf//' "$o/linux-gpt.ps1"; cat "$t/cas"; } | iconv -f UTF-8 -t UTF-16LE | base64 -w0)
  v=$("$POWERSHELL" -NoProfile -NonInteractive -EncodedCommand "$e" 2>&1 | tr -d '\r' | grep '^R ')
  [ "$v" = "R 3,4 no no no no" ] && ok "Windows names the old Linux's partitions, or refuses" || ko "Get-BlocLinux: « $v »"
fi
rm -rf "$t"
[ -z "$a" ] && ok "sabotages seen red" || ko "sabotage not seen:$a"
[ "$rouge" = 0 ] && memo_garder linux-remplace "$km" vert
exit $rouge
