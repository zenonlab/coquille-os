# SINGLE DOOR OF THE DESKTOP (01/12/2026): poser-bureau.sh places the desktop files for the VM (vm_theme.sh) AND for
# the real installation. A copy of its lines elsewhere would diverge at the first change.
# couvre: poser-bureau.sh vm_theme.sh vm_copier_theme.sh outils/premier-demarrage.sh tests/banc/assay/bureau.sh
# sabotage: vm_theme.sh that copies a gsettings ; vm_theme.sh that no longer calls the door; vm_theme.sh without its last timed stage; bureau.sh without its remainder
. "$(dirname "$0")/commun.sh"
defauts() {   # defauts <vm_theme.sh>: shows each defect
  c=$(grep -v '^[[:space:]]*#' "$1")
  echo "$c" | grep -qE 'gsettings set|xfconf-query|cp \$T/hyprland.lua' && echo "line of poser-bureau.sh copied"
  echo "$c" | grep -q 'poser-bureau.sh' || echo "the door poser-bureau.sh is no longer called"
}
d=$(defauts "$racine/vm_theme.sh")
grep -q 'poser-bureau.sh' "$racine/vm_copier_theme.sh" || d="$d ; poser-bureau.sh not copied into the VM"
grep -v '^[[:space:]]*#' "$racine/outils/premier-demarrage.sh" | grep -q 'poser-bureau.sh' || d="$d ; premier-demarrage.sh without the door"
[ -z "$d" ] && ok "desktop placed through ONE door (poser-bureau.sh), VM and real installation" || ko "desktop: $d"
t=$(mktemp); { cat "$racine/vm_theme.sh"; echo 'gsettings set a b c'; } > "$t"; a=$(defauts "$t")
sed 's/poser-bureau.sh/autre.sh/' "$racine/vm_theme.sh" > "$t"; b=$(defauts "$t"); rm -f "$t"
[ -n "$a" ] && [ -n "$b" ] && ok "desktop door guard seen red on its two sabotages" || ko "desktop door guard BLIND"
# Stage times (05/12: a cold 17.8 s bureau could not be split): vm_theme.sh times each stage up to the session
# restart, bureau.sh shows them on its « deployed » line.
etapes() { grep -v '^[[:space:]]*#' "$1" | grep -qx 'poste session' || echo "vm_theme.sh no longer times its last stage"; }
e=$(etapes "$racine/vm_theme.sh")
grep -q "s/^poste / /p' /tmp/banc-theme.txt" "$racine/tests/banc/assay/bureau.sh" || e="$e ; bureau.sh no longer shows the stage times"
# 05/12: 1.25 s outside every stage, unnamed. The remainder (lock, SSH, remote shell) is shown as « outside-stages ».
reste() { grep -v '^[[:space:]]*#' "$1" | grep -q 'outside-stages \$hors' || echo "bureau.sh no longer names the time outside the stages"; }
r=$(reste "$racine/tests/banc/assay/bureau.sh"); [ -n "$r" ] && e="$e ; $r"
t=$(mktemp); sed 's/ outside-stages \$hors//' "$racine/tests/banc/assay/bureau.sh" > "$t"; r=$(reste "$t"); rm -f "$t"
[ -n "$r" ] && ok "remainder guard seen red on its sabotage" || ko "remainder guard BLIND"
[ -z "$e" ] && ok "bureau: time of each vm_theme.sh stage shown" || ko "bureau: $e"
t=$(mktemp); grep -vx 'poste session' "$racine/vm_theme.sh" > "$t"; s=$(etapes "$t"); rm -f "$t"
[ -n "$s" ] && ok "stage-time guard seen red on its sabotage" || ko "stage-time guard BLIND"
exit $rouge
