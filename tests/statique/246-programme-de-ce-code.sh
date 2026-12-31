# THE PROGRAMME PLACED IN THE VM COMES FROM THE CODE BEING JUDGED (31/12/2026, pass 1798730746): the compile folder still
# held a defect placed on purpose, its programme was newer than every input there, so it was called fresh and placed: a
# route red on healthy code. entrees_de (lieux.sh) RUN on a real small repository and a compile folder.
# couvre: coquille/outils/lieux.sh coquille/outils/compiler.sh vm_coquille.sh
# sabotage: the trees never compared ; every file compared, not the inputs ; the question not asked before the placement
. "$(dirname "$0")/commun.sh"
t=$(mktemp -d); l="$racine/coquille/outils/lieux.sh"; v="$racine/vm_coquille.sh"
# codes <lieux.sh>: same tree, a file that is no input changed, an input changed, compile folder without its tree
codes() {
  _z=$(mktemp -d); mkdir -p "$_z/r/src/a" "$_z/c"
  ( cd "$_z/r" && git init -q . && echo sound > src/x.rs && echo note > note.md && git add -A && git write-tree > "$_z/t1"
    echo other > note.md && git add -A && git write-tree > "$_z/t2"; echo broken > src/x.rs && git add -A && git write-tree > "$_z/t3" ) 2>/dev/null
  printf 'coquille: %s/c/src/a/../x.rs /zone/gen.rs\n' "$_z" > "$_z/d"
  { echo "ARBRE_COMPILE=$_z/c"; sed -n '/^arbre_de() {/p; /^entrees_de() {/,/^}/p' "$1"; echo "entrees_de $_z/r $_z/d"; } > "$_z/e.sh"
  cp "$_z/t1" "$_z/r/.arbre-miroir"
  for _t in t1 t2 t3 none; do rm -f "$_z/c/.arbre-miroir"; [ $_t = none ] || cp "$_z/$_t" "$_z/c/.arbre-miroir"; if sh "$_z/e.sh" > /dev/null 2>&1; then printf 'same '; else printf 'other '; fi; done
  rm -rf "$_z"; }
juste='same same other other '
c=$(codes "$l"); [ "$c" = "$juste" ] && ok "a programme compiled from another state of the sources is never called fresh; a file it is not made of changes nothing" \
  || ko "the programme's sources are judged wrong (« $c », wanted « $juste »)"
sed 's/^  _m=.*/  return 0/' "$l" > "$t/a"; [ "$(codes "$t/a")" = "$juste" ] && ko "guard 246 BLIND: the trees never compared"
sed 's/ diff --quiet "$_m" "$_a" --/ diff --quiet "$_m" "$_a" -- ./' "$l" > "$t/b"; [ "$(codes "$t/b")" = "$juste" ] && ko "guard 246 BLIND: every file compared, not the inputs"
# asked after the dates, before the answer of --frais: the same answer for the selection of the build and for the placement
ordre() { awk '/^\[ -z "\$perime" \]/ { p = NR } /^[^#]*entrees_de "\$ici" "\$dep"/ { e = NR } /--frais \]; then exit 0/ { f = NR } END { exit !(p && e && f && p < e && e < f) }' "$1"; }
ordre "$v" && ok "asked before the build is chosen and before the placement" || ko "vm_coquille.sh no longer asks what the programme was compiled from"
grep -v 'entrees_de' "$v" > "$t/v"; ordre "$t/v" && ko "guard 246 BLIND: the question not asked before the placement"
appelle "$racine/coquille/outils/compiler.sh" 'arbre=[$][(]arbre_de "[$]racine"[)]' || ko "the build and the question no longer read the tree the same way"
rm -rf "$t"
exit $rouge
