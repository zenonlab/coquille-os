# THE OS TRIED IN A WINDOW ON WINDOWS (outils/essayer-os.ps1, 23/12/2026): a program from the network runs on somebody's
# Windows, next to their files. Judged here: nothing opened before its sha256 is checked, the memory door, the key only
# read, nothing written outside its own folder, no window when a trial asks for none, a refusal always seen on the screen.
# The INSTALLED Linux in that window (essayer-os/installed-disk.ps1, 26/12/2026): QEMU never holds the person's disk, only a
# composed one where the Linux range alone is real, read back before use; Windows' volume never shown, not even as a photo
# (26/12/2026: photos made and taken back cost the person's own restore point).
# On ANY Windows (27/12/2026): no WSL, no admit needed; every program it brings is pinned; without the door the free memory is
# read first; a Windows that cannot open a virtual PC is told what to tick.
# couvre: outils/essayer-os.ps1 outils/essayer-os/installed-disk.ps1 outils/essayer-os/textes.en.txt outils/essayer-os/textes.fr.txt
# sabotage: opened before the check ; program not pinned ; WSL needed ; memory not read without the door ; Windows not asked for its virtual PCs ; started beside the door ; key written ; registry touched ; trial that shows a window ; refusal said to nobody ; text missing in a language ; administrator asked for without -Installe ; real disk opened by default ; whole disk given to QEMU ; composed disk not read back ; table written on the real disk ; Windows' disk shown ; photo of Windows' volume ; login that renews itself handed over ; login handed to the installed Linux
. "$(dirname "$0")/commun.sh"
f=$racine/outils/essayer-os.ps1; d=$(mktemp -d); a=""
juger() {   # juger <essayer-os.ps1>: what is wrong
  grep -v '^[[:space:]]*#' "$1" | tr -d '\r' > "$d/p"; p=$(cat "$d/p")
  avant "$d/p" 'Get-FileHash .*SHA256.* -ne [$]P[.]Sha.*Stop-Refus' '& [$]Outil x ' || echo "a program is opened before its sha256 is checked"
  [ "$(echo "$p" | grep -c 'https://')" = "$(echo "$p" | grep -cE "Url = .https://.*; Sha = '[0-9a-f]{64}'")" ] || echo "a downloaded program is not pinned"
  echo "$p" | grep -v '^  foreach ([$]f in (Join-Path (Split-Path [$]PSScriptRoot)' | grep -qi 'wsl' && echo "WSL is needed"
  avant "$d/p" '^Assert-Virtualisation' '^Install-Qemu' || echo "Windows is not asked whether it opens virtual PCs"
  avant "$d/p" '^  if [(]-not [(]Test-Place .*Stop-Refus' '^  & "[$]Qemu.[$]programme"' || echo "without the door, the free memory is not read"
  [ "$(echo "$p" | grep -c 'admit[.]exe run')" = 1 ] && [ "$(echo "$p" | grep -v 'admit[.]exe' | grep -cE '^[[:space:]]*(&|Start-Process) .*(programme|qemu-system)')" = 1 ] && avant "$d/p" '^if [(][$]porte[)] [{]' '^  & "[$]Qemu.[$]programme"' || echo "started beside the memory door"
  echo "$p" | grep -F 'file=$Cle' | grep -vq 'readonly=on' && echo "the install key may be written"
  echo "$p" | grep -qiE 'HK(LM|CU)|Set-ItemProperty|New-Service|Register-ScheduledTask|PHYSICALDRIVE' && echo "Windows itself is touched"
  appelle "$d/p" 'claudeAiOauth [|] Select-Object [*] -ExcludeProperty refresh[*]' || echo "the login handed over renews itself"
  appelle "$d/p" '^[}] else [{] [$]Compte = New-CompteDuJour [}]' && [ "$(echo "$p" | grep -c 'New-CompteDuJour')" = 2 ] || echo "the login is handed to another system than the window's own"
  echo "$p" | grep -F 'RunAs' | grep -vq -- ' -Installe ' && echo "administrator asked for without -Installe"
  echo "$p" | grep -q '^[$]linux = if ([$]Installe) ' || echo "the real disk is opened without being asked for"
  echo "$p" | grep -qiE 'id=windows|ShadowCopy|vssadmin|WindowsDisk' && echo "Windows' disk is shown to the window"
  echo "$p" | grep '^function Stop-Refus' | grep -q 'Show-Mot' && has "$p" 'trap { Stop-Refus' || echo "started from the shortcut, a refusal is seen by nobody"
  echo "$p" | grep -F 'if ($SansEcran) { return' | grep -F "'-snapshot'" | grep -qF "'-display', 'none'" || echo "a trial of the script shows a window or keeps what it wrote"
}
juger_disque() {   # juger_disque <installed-disk.ps1>: what is wrong
  grep -v '^[[:space:]]*#' "$1" | tr -d '\r' > "$d/q"; q=$(cat "$d/q")
  [ "$(echo "$q" | grep -c 'FLAT .*[$]real')" = 1 ] && has "$q" '"RW $($e - $s) FLAT `"$real`" $s"' && ! echo "$q" | grep -qE 'filename=.*([$]real|PhysicalDrive)' || echo "QEMU receives more of the real disk than Linux's range"
  avant "$d/q" '^  Assert-Composed [(]' '^  [$]disk$' && has "$q" 'if ($seen -ne $due) { throw' || echo "composed disk used without being read back"
  has "$q" "[IO.File]::Open(\$From, 'Open', 'Read', 'ReadWrite')" && ! echo "$q" | grep 'Copy-Range [$]' | grep -vq 'Copy-Range [$]real [$]hollow ' || echo "something is written on the real disk"
  sed 's/^ *#.*//' "$1" | grep -qiE 'ShadowCopy|vssadmin|DeviceObject' && echo "a photo of Windows' volume: its restore points are lost"
}
langues() {   # langues <folder>: a text the script names, absent in one language
  noms=$(grep -o '[$]Mots[.][a-z_]*' "$f" | cut -d. -f2 | sort -u)
  for x in "$1"/textes.*.txt; do for n in $noms; do grep -q "^$n=." "$x" || echo "$(basename "$x"): $n missing"; done; done
}
t=$racine/outils/essayer-os; v=$(langues "$t"); [ -z "$v" ] && ok "try-out window: every message exists in every language" || ko "$v"
mkdir "$d/t"; cp "$t"/textes.*.txt "$d/t/"; sed '/^waiting=/d' "$t/textes.fr.txt" > "$d/t/textes.fr.txt"
[ -n "$(langues "$d/t")" ] || a="$a [text missing in a language]"
v=$(juger "$f"); [ -z "$v" ] && ok "try-out window: pinned QEMU in its own folder, memory door, key only read, silent trials" || ko "essayer-os.ps1: $(echo "$v" | tr '\n' ';')"
g=$racine/outils/essayer-os/installed-disk.ps1
v=$(juger_disque "$g"); [ -z "$v" ] && ok "installed Linux in the window: only its own range is real, read back, Windows never written" || ko "installed-disk.ps1: $(echo "$v" | tr '\n' ';')"
sab() { sed "$2" "$f" > "$d/s"; [ "$(cat "$d/s")" != "$(cat "$f")" ] && [ -n "$(juger "$d/s")" ] || a="$a [$1]"; }
sab "opened before the check" '/Get-FileHash/d'
sab "started beside the door" 's/^  & admit[.]exe run .* -- /  \& /'
sab "program not pinned" "0,/; Sha = '[0-9a-f]*'/s///"
x=exe; sab "WSL needed" 's/^Install-Qemu$/\& wsl.'$x' -e true\n&/'   # $x: this line is no call of wsl (guard 126)
sab "memory not read without the door" '/if (-not (Test-Place /d'
sab "Windows not asked for its virtual PCs" '/^Assert-Virtualisation/d'
sab "login that renews itself handed over" 's/ -ExcludeProperty refresh[*]//'
sab "login handed to the installed Linux" 's/^[}] else { [$]Compte = \(New-CompteDuJour\) }/}\n$Compte = \1/'
sab "key written" 's/id=cle,format=raw,readonly=on/id=cle,format=raw/'
sab "registry touched" "s/^exit 0/Set-ItemProperty HKCU:\\\\x y 1/"
sab "refusal said to nobody" 's/; Show-Mot (.*); exit 2 }/; exit 2 }/'
sab "trial that shows a window" "s/'-display', 'none'/'-display', 'sdl'/"
sab "administrator asked for without -Installe" '/RunAs/s/ -Installe / /'
sab "real disk opened by default" 's/^[$]linux = if (.Installe) /$linux = if ($true) /'
sabd() { sed "$2" "$g" > "$d/s"; [ "$(cat "$d/s")" != "$(cat "$g")" ] && [ -n "$(juger_disque "$d/s")" ] || a="$a [$1]"; }
sab "Windows' disk shown" 's/^\$Compose = \$null$/$Compose = $null; $a += "id=windows"/'
sabd "photo of Windows' volume" 's/^function New-ComposedDisk(/$x = Get-CimInstance Win32_ShadowCopy\nfunction New-ComposedDisk(/'
sabd "whole disk given to QEMU" 's/^  [$]disk = .*/  $disk = "driver=raw,file.driver=host_device,file.filename=$real"/'
sabd "composed disk not read back" '/^  Assert-Composed (/d'
sabd "table written on the real disk" 's/Copy-Range [$]real [$]hollow 0/Copy-Range $hollow $real 0/'
rm -rf "$d"
[ -z "$a" ] && ok "try-out window guard seen red on its sabotages" || ko "try-out window guard BLIND:$a"
exit $rouge
