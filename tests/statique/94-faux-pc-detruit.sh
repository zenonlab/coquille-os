# FAKE PC DESTROYED ENTIRELY (03/12/2026, paid: plugged bare into WSL for the fake PC bench, `-Detruire` did
# `detach vdisk` without `wsl --unmount`: disk held by WSL, 5.4 GB of R: kept, bench cut « R: libre 276 Mo »).
# essai-faux-pc.ps1 -Detruire MUST unplug the disk from WSL BEFORE detaching it, number read on the image.
# couvre: outils/essai-faux-pc.ps1
# Then the RAM disk is RETRIMMED (08/12/2026: a deleted VHDX left 5 GB held in RamDyn, the next install refused).
# A retrim refused never fails the destruction, and the lease's pid goes last (28/12/2026: a lease of 5,700 MB on a file gone).
# sabotage: unplugging from WSL removed ; unplugging placed after detaching ; retrim removed ; retrim fatal ; lease forgotten first
. "$(dirname "$0")/commun.sh"
juge() {   # juge <essai-faux-pc.ps1>: empty = compliant
  s=$(grep -v '^[[:space:]]*#' "$1")
  u=$(echo "$s" | grep -n 'wsl.exe --unmount' | head -1 | cut -d: -f1); d=$(echo "$s" | grep -n 'detach vdisk' | head -1 | cut -d: -f1)
  [ -n "$u" ] && [ -n "$d" ] && [ "$u" -lt "$d" ] && has "$s" 'Get-DiskImage' \
    || echo "essai-faux-pc.ps1 -Detruire does not unplug the disk from WSL before detaching it"
  r=$(echo "$s" | grep -n 'Optimize-Volume -DriveLetter \$lettre -ReTrim' | head -1 | cut -d: -f1)
  [ -n "$r" ] && [ -n "$d" ] && [ "$r" -gt "$d" ] || echo "essai-faux-pc.ps1 -Detruire does not retrim the RAM disk after deleting the VHDX (memory kept)"
  has "$(echo "$s" | sed -n "${r:-1}p")" 'try {' || echo "a retrim refused fails the destruction (lease kept on nothing)"
  p=$(echo "$s" | grep -n 'Remove-Item \$fichierBail' | head -1 | cut -d: -f1)
  [ -n "$p" ] && [ -n "$r" ] && [ "$p" -gt "$r" ] || echo "the lease's pid is forgotten before the destruction is over"
}
f=$racine/outils/essai-faux-pc.ps1; j=$(juge "$f")
[ -z "$j" ] && ok "fake PC destroyed entirely: unplugged from WSL, then detached" || ko "$j"
t=$(mktemp -d); grep -v 'wsl.exe --unmount' "$f" > "$t/a"
{ grep -v 'wsl.exe --unmount' "$f"; grep 'wsl.exe --unmount' "$f"; } > "$t/b"
grep -v 'Optimize-Volume' "$f" > "$t/c"
sed 's/try { Optimize-Volume/Optimize-Volume/' "$f" > "$t/d"
{ grep 'Remove-Item \$fichierBail' "$f"; grep -v 'Remove-Item \$fichierBail' "$f"; } > "$t/e"
a=$(juge "$t/a"); b=$(juge "$t/b"); c=$(juge "$t/c"); d=$(juge "$t/d"); e=$(juge "$t/e"); rm -rf "$t"
has "$d" 'lease kept on nothing' && has "$e" 'forgotten before' || ko "destroyed fake PC guard BLIND: « $d » « $e »"
case "$c" in *retrim*) ;; *) ko "destroyed fake PC guard BLIND to the retrim removed" ;; esac
case "$a|$b" in *"before detaching it"*"|"*"before detaching it"*) ok "destroyed fake PC guard seen red on its two sabotages" ;;
  *) ko "destroyed fake PC guard BLIND: « $a » « $b »" ;; esac
exit $rouge
