# THE BENCH'S PROGRAMME SURVIVES ITS BUILD ZONE (23/12/2026, pass 1797981653): starting the VM asks the memory door for
# room, the door has the build zone given back, and the programme built 15 s earlier was gone before its placement.
# couvre: coquille/outils/lieux.sh coquille/outils/chantier.sh coquille/outils/compiler.sh tests/banc/assay/rust.sh vm_coquille.sh
# sabotage: the programme gone with its zone ; the copy on D: ignored ; an input gone with WSL called fresh ; a give-back that keeps no programme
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
# The one kept beside the hot copy (25/12/2026: a bench with nothing changed read 4 GB back for its programme). `rendre`
# RUNS on a fake zone; then vm_coquille.sh's own lines: fresh (generated inputs gone with the zone), sent as it is
# (the bytes of the programme), refused once an input is newer, refused once an input is gone.
appelle "$racine/coquille/outils/chantier.sh" 'garder_programme_chaud "[$]Z" "[$]D"' || ko "the give-back keeps no programme on D:"
froid() {   # froid <chantier.sh> <vm_coquille.sh>: « fresh bytes newer gone »
  _z=$(mktemp -d); mkdir -p "$_z/zone/debug" "$_z/d"; echo x > "$_z/a.rs"; echo x > "$_z/zone/gen.rs"; touch -d '2026-01-01 00:00' "$_z/a.rs" "$_z/zone/gen.rs"
  printf 'coquille: %s %s\n' "$_z/a.rs" "$_z/zone/gen.rs" > "$_z/zone/debug/coquille.d"; echo bin > "$_z/zone/debug/coquille"; chmod +x "$_z/zone/debug/coquille"; touch -d '2026-02-01 00:00:00.123456789' "$_z/zone/debug/coquille"
  { echo "set -eu; . '$racine/coquille/outils/lieux.sh'; Z=$_z/zone; D=$_z/d; H=$_z/d/chaud.tar.zst; COPIE_A_JOUR=.copie-a-jour; ARBRE_COMPILE=$_z/none; mountpoint() { :; }; rendre_memoire_hote() { :; }"
    sed -n '/^ARBRE_CHAUD=/p; /^garder_arbre() {/,/^}/p' "$1"; sed -n '/^rendre)$/,/^  ;;$/p' "$1" | sed '1d;$d'; } > "$_z/r.sh"; sh "$_z/r.sh" > "$_z/r.out" 2>&1 || { echo "give-back failed: $(tail -n 2 "$_z/r.out")"; rm -rf "$_z"; return; }
  { echo 'set -eu'; echo "ZONE=$_z/zone; PROGRAMME_GARDE=$_z/aside; BIBLIOTHEQUES_MACHINE=$_z/d"; awk '/^bin=/,/^\[ -z "\$perime" \]/' "$2"; grep '^comprime()' "$2"; echo 'comprime | zstd -dcq'; } > "$_z/f.sh"
  _b=$(sh "$_z/f.sh" 2>/dev/null); _c=$?; touch -d '2100-01-01 00:00' "$_z/a.rs"; sh "$_z/f.sh" > /dev/null 2>&1; _n=$?
  rm "$_z/a.rs"; sh "$_z/f.sh" > /dev/null 2>&1; echo "$_c $_b $_n $?"; rm -rf "$_z"; }
z="$racine/coquille/outils/chantier.sh"; v="$racine/vm_coquille.sh"
c=$(froid "$z" "$v")
[ "$c" = "0 bin 2 2" ] && ok "a zone given back keeps its programme on D:: placed from there, a stale one or one whose input is gone refused" || ko "programme lost with its zone once placed (« $c », wanted « 0 bin 2 2 »)"
grep -v 'BIBLIOTHEQUES_MACHINE' "$v" > "$t/v1"; [ "$(froid "$z" "$t/v1")" = "0 bin 2 2" ] && ko "guard 196 BLIND: the copy on D: ignored"
sed 's/case $f in "$ZONE"[^;]*;; \*) .* esac; if/if/' "$v" > "$t/v2"; has "$(cat "$t/v2")" '! -e "$f"' && ko "guard 196: sabotage of the gone input did not apply"
[ "$(froid "$z" "$t/v2")" = "0 bin 2 2" ] && ko "guard 196 BLIND: an input gone with WSL called fresh"
grep -v 'garder_programme_chaud' "$z" > "$t/z1"; [ "$(froid "$t/z1" "$v")" = "0 bin 2 2" ] && ko "guard 196 BLIND: a give-back that keeps no programme"
rm -rf "$t"
exit $rouge
