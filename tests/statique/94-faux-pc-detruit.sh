# FAKE PC DESTROYED ENTIRELY (03/12/2026, paid: plugged bare into WSL for the fake PC bench, `-Detruire` did
# `detach vdisk` without `wsl --unmount`: disk held by WSL, 5.4 GB of R: kept, bench cut « R: libre 276 Mo »).
# essai-faux-pc.ps1 -Detruire MUST unplug the disk from WSL BEFORE detaching it, number read on the image.
# couvre: outils/essai-faux-pc.ps1
# Then the RAM disk is RETRIMMED (08/12/2026: a deleted VHDX left 5 GB held in RamDyn, the next install refused).
# sabotage: unplugging from WSL removed ; unplugging placed after detaching ; retrim removed
. "$(dirname "$0")/commun.sh"
juge() {   # juge <essai-faux-pc.ps1>: empty = compliant
  s=$(grep -v '^[[:space:]]*#' "$1")
  u=$(echo "$s" | grep -n 'wsl.exe --unmount' | head -1 | cut -d: -f1); d=$(echo "$s" | grep -n 'detach vdisk' | head -1 | cut -d: -f1)
  [ -n "$u" ] && [ -n "$d" ] && [ "$u" -lt "$d" ] && has "$s" 'Get-DiskImage' \
    || echo "essai-faux-pc.ps1 -Detruire does not unplug the disk from WSL before detaching it"
  r=$(echo "$s" | grep -n 'Optimize-Volume -DriveLetter \$lettre -ReTrim' | head -1 | cut -d: -f1)
  [ -n "$r" ] && [ -n "$d" ] && [ "$r" -gt "$d" ] || echo "essai-faux-pc.ps1 -Detruire does not retrim the RAM disk after deleting the VHDX (memory kept)"
}
f=$racine/outils/essai-faux-pc.ps1; j=$(juge "$f")
[ -z "$j" ] && ok "fake PC destroyed entirely: unplugged from WSL, then detached" || ko "$j"
t=$(mktemp -d); grep -v 'wsl.exe --unmount' "$f" > "$t/a"
{ grep -v 'wsl.exe --unmount' "$f"; grep 'wsl.exe --unmount' "$f"; } > "$t/b"
grep -v 'Optimize-Volume' "$f" > "$t/c"
a=$(juge "$t/a"); b=$(juge "$t/b"); c=$(juge "$t/c"); rm -rf "$t"
case "$c" in *retrim*) ;; *) ko "destroyed fake PC guard BLIND to the retrim removed" ;; esac
case "$a|$b" in *"before detaching it"*"|"*"before detaching it"*) ok "destroyed fake PC guard seen red on its two sabotages" ;;
  *) ko "destroyed fake PC guard BLIND: « $a » « $b »" ;; esac
exit $rouge
