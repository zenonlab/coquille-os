# THE BENCH'S PROGRAMME SURVIVES ITS BUILD ZONE (23/12/2026, pass 1797981653): starting the VM asks the memory door for
# room, the door has the build zone given back, and the programme built 15 s earlier was gone before its placement.
# couvre: coquille/outils/lieux.sh coquille/outils/compiler.sh tests/banc/assay/rust.sh vm_coquille.sh
# sabotage: the programme gone with its zone
. "$(dirname "$0")/commun.sh"
t=$(mktemp -d)
# The zone given back BETWEEN the build and the placement (23/12/2026): the programme set aside is placed, still judged by
# cargo's list. garder_programme and vm_coquille.sh's own lines RUN on a fake zone emptied in between.
appelle "$racine/coquille/outils/compiler.sh" 'garder_programme "[$]zone"' && appelle "$racine/tests/banc/assay/rust.sh" 'COQUILLE_GARDER=1; valeur_vers_windows COQUILLE_GARDER; compiler_coquille' \
  || ko "the bench's build no longer sets its programme aside"
cote() {   # cote <lieux.sh> <vm_coquille.sh>: « fresh stale » codes once the zone is emptied
  _z=$(mktemp -d); mkdir -p "$_z/zone/debug"; echo x > "$_z/a.rs"; touch -d '2026-01-01 00:00' "$_z/a.rs"
  printf 'coquille: %s\n' "$_z/a.rs" > "$_z/zone/debug/coquille.d"; echo bin > "$_z/zone/debug/coquille"; chmod +x "$_z/zone/debug/coquille"
  { echo "PROGRAMME_GARDE=$_z/aside"; sed -n '/^garder_programme() {/,/^}/p' "$1"; echo "garder_programme $_z/zone"; } > "$_z/g.sh"; sh "$_z/g.sh" > /dev/null 2>&1
  rm -rf "$_z/zone/debug"
  { echo 'set -eu'; echo "ZONE=$_z/zone; PROGRAMME_GARDE=$_z/aside"; awk '/^bin=/,/^\[ -z "\$perime" \]/' "$2"; } > "$_z/f.sh"
  sh "$_z/f.sh" > /dev/null 2>&1; _c=$?; touch -d '2100-01-01 00:00' "$_z/a.rs"; sh "$_z/f.sh" > /dev/null 2>&1; echo "$_c $?"; rm -rf "$_z"; }
c=$(cote "$racine/coquille/outils/lieux.sh" "$racine/vm_coquille.sh")
[ "$c" = "0 2" ] && ok "a build zone given back before the placement: the programme set aside is used, a stale one still refused" || ko "programme lost with its zone before the placement (codes « $c », wanted « 0 2 »)"
grep -v 'PROGRAMME_GARDE' "$racine/vm_coquille.sh" > "$t/g"; [ "$(cote "$racine/coquille/outils/lieux.sh" "$t/g")" = "2 2" ] || ko "guard 196 BLIND: the programme gone with its zone"
rm -rf "$t"
exit $rouge
