# SINGLE DOOR OF THE DESKTOP (01/12/2026): poser-bureau.sh places the desktop files for the VM (vm_theme.sh) AND for
# the real installation. A copy of its lines elsewhere would diverge at the first change.
# couvre: poser-bureau.sh vm_theme.sh vm_copier_theme.sh outils/premier-demarrage.sh tests/banc/assay/bureau.sh
# sabotage: vm_theme.sh that copies a gsettings ; vm_theme.sh that no longer calls the door; vm_theme.sh without its last timed stage; bureau.sh without its remainder ; poser-bureau.sh that copies in place, rewrites an unchanged file, writes a generated one in place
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
# A file placed appears WHOLE, and an unchanged one is not touched (24/12: the wallpaper read while it was copied over stayed
# black for the session). The door's own functions PLAYED: a reader that already opened the file keeps all of the old one.
entiere() {   # entiere <poser-bureau.sh>: shows each defect
  z=$(mktemp -d); mkdir "$z/la"; echo old > "$z/un"; echo two > "$z/deux"
  { echo 'set -e'; awk '/^(entier|cp)\(\) /,/^}/' "$1"; echo 'cp "$1/un" "$1/deux" "$1/la/"'; } > "$z/f.sh"
  sh "$z/f.sh" "$z"; i=$(stat -c %i "$z/la/un" "$z/la/deux"); sh "$z/f.sh" "$z"
  [ "$i" = "$(stat -c %i "$z/la/un" "$z/la/deux")" ] || echo "an unchanged file is written again"
  echo new > "$z/un"; exec 7< "$z/la/un"; sh "$z/f.sh" "$z"; lu=$(cat <&7); exec 7<&-
  [ "$lu" = old ] || echo "a reader sees the file change under it (« $lu »)"
  [ "$(cat "$z/la/un" "$z/la/deux" | tr '\n' ,)" = new,two, ] || echo "file not placed"
  [ "$(ls "$z/la" | wc -l)" = 2 ] || echo "leftover beside the files"
  rm -rf "$z"
  grep -v '^[[:space:]]*#' "$1" | grep -E '[^>]> ?(~|\$H)/' | grep -v '[.]nouveau;' | sed 's/^/written in place: /'
}
e=$(entiere "$racine/poser-bureau.sh"); [ -z "$e" ] && ok "desktop files: placed whole, an unchanged one never touched" || ko "poser-bureau.sh: $e"
t=$(mktemp); a=
sed '/^cp() {/,/^}/d' "$racine/poser-bureau.sh" > "$t"; [ -n "$(entiere "$t")" ] || a="$a [copied in place]"
sed 's/^  if \[ -f "\$2" \].*then rm -f "\$1"; else/  if false; then :; else/' "$racine/poser-bureau.sh" > "$t"; [ -n "$(entiere "$t")" ] || a="$a [unchanged file rewritten]"
sed 's/gtk[.]nouveau; entier .*/gtk.css/' "$racine/poser-bureau.sh" > "$t"; [ -n "$(entiere "$t")" ] || a="$a [generated file written in place]"; rm -f "$t"
[ -z "$a" ] && ok "whole-file guard seen red on its sabotages" || ko "whole-file guard BLIND:$a"
exit $rouge
