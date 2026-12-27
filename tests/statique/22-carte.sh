# COVERAGE MAP of the bench (tests/banc/carte.sh impact): a change of the socle replays ONLY the routes that
# executed the changed lines; a line without a counter (constant, type, addition outside a function) ⇒ everything; comment or
# tests module ⇒ nothing; route never measured ⇒ always replayed. Toy repository in a temporary folder.
# couvre: tests/banc tests/ci .github/workflows/file-de-fond.yml coquille/outils/lieux.sh
# sabotage: a copy of carte.sh that no longer looks at the executed lines (every measured route ignored) ; a git per route ; a map that no longer tells a missing programme from a programme without counters ; a counters witness on a renamed file ; a map that looks for a remote run's counters on this machine ; a map that judges a file that never ships
. "$(dirname "$0")/commun.sh"
t=$(mktemp -d)
mkdir -p "$t/tests/vm" "$t/tests/banc" "$t/coquille/src" "$t/coquille/outils"
cp "$racine/coquille/outils/lieux.sh" "$t/coquille/outils/"   # ZONE, read by carte.sh beside it
for p in 01-a 02-b 03-c; do : > "$t/tests/vm/$p.sh"; done
gt() { git -C "$t" -c safe.directory='*' -c user.name=t -c user.email=t@t "$@"; }
gt init -q
# x.rs: 1 const; 3-5 fn a (executed by 01-a); 7-9 fn b (executed by 02-b); 11 tests.
cat > "$t/coquille/src/x.rs" <<'FIN'
const DELAI: u32 = 5;
// commentaire
fn a() {
    un();
}
// autre
fn b() {
    deux();
}
#[cfg(test)]
mod tests { fn t() {} }
FIN
gt add -A; gt commit -qm a; A=$(gt rev-parse HEAD^{tree})
mkdir -p "$t/.git/banc/carte"
printf 'coquille/src/x.rs %s\n' 3 4 5 7 8 9 > "$t/.git/banc/carte/instr-$A"
{ echo "$A"; printf 'coquille/src/x.rs %s\n' 3 4 5; } > "$t/.git/banc/carte/01-a"
{ echo "$A"; printf 'coquille/src/x.rs %s\n' 7 8 9; } > "$t/.git/banc/carte/02-b"
cp "$racine/tests/banc/carte.sh" "$t/tests/banc/carte.sh"
# impact <line> <new text>: replaces a line of x.rs, gives the selection on one line
impact() {
  git -C "$t" -c safe.directory='*' show "$A:coquille/src/x.rs" | awk -v n="$1" -v s="$2" 'NR == n {print s; next} {print}' > "$t/coquille/src/x.rs"
  t2=$(mktemp -u); GIT_INDEX_FILE=$t2 gt add -A; B=$(GIT_INDEX_FILE=$t2 gt write-tree); rm -f "$t2"
  sh "$t/tests/banc/carte.sh" impact "$t" "$B" | tr '\n' ' ' | sed 's/ $//'
}
cas() {
  [ "$(impact 4 '    un_autre();')" = "01-a 03-c" ] || echo "body of a: « $(impact 4 '    un_autre();') » instead of « 01-a 03-c »"
  [ "$(impact 8 '    deux_bis();')" = "02-b 03-c" ] || echo "body of b: « $(impact 8 '    deux_bis();') »"
  [ "$(impact 2 '// changed comment')" = "03-c" ] || echo "comment: « $(impact 2 '// changed comment') »"
  [ "$(impact 1 'const DELAI: u32 = 6;')" = "tout" ] || echo "constant: « $(impact 1 'const DELAI: u32 = 6;') » instead of tout"
  [ "$(impact 11 'mod tests { fn t2() {} }')" = "03-c" ] || echo "tests module: « $(impact 11 'mod tests { fn t2() {} }') »"
  # A file assay names as never shipped (one path per line) is set aside; another file's name sets nothing aside.
  [ "$(jamais_livre)" = "03-c" ] || echo "file never shipped: « $(jamais_livre) » instead of « 03-c »"
  # A NEW file and its `mod` line run nothing by themselves (only a changed call site reaches them); `use` stays everything.
  [ "$(nouveau 'mod y;')" = "03-c" ] || echo "new file + mod: « $(nouveau 'mod y;') » instead of « 03-c »"
  [ "$(nouveau 'pub(crate) mod y;')" = "03-c" ] || echo "new file + pub mod: « $(nouveau 'pub(crate) mod y;') »"
  [ "$(nouveau 'use y::nouveau;')" = "tout" ] || echo "use line: « $(nouveau 'use y::nouveau;') » instead of tout"
}
# The line without a counter (everything), in a file named second among those that never ship.
jamais_livre() { ASSAY_TESTS_ONLY=$(printf 'coquille/src/z.rs\ncoquille/src/x.rs') impact 1 'const DELAI: u32 = 6;'; }
# nouveau <line put first in x.rs>: adds the new file y.rs, gives the selection, removes y.rs
nouveau() {
  git -C "$t" -c safe.directory='*' show "$A:coquille/src/x.rs" | awk -v s="$1" 'NR == 1 {print s} {print}' > "$t/coquille/src/x.rs"
  printf '%s\n' 'fn nouveau() {' '    trois();' '}' > "$t/coquille/src/y.rs"
  t2=$(mktemp -u); GIT_INDEX_FILE=$t2 gt add -A; B=$(GIT_INDEX_FILE=$t2 gt write-tree); rm -f "$t2" "$t/coquille/src/y.rs"
  sh "$t/tests/banc/carte.sh" impact "$t" "$B" | tr '\n' ' ' | sed 's/ $//'
}
d=$(cas)
[ -z "$d" ] && ok "map: only the routes that execute the line; constant = everything; comment, tests, never shipped = nothing; not measured = always" || ko "map: $(echo "$d" | tr '\n' ';')"
sed 's/^    (\$0 in avant) /    (0) /' "$racine/tests/banc/carte.sh" > "$t/tests/banc/carte.sh"
# The FIRST case alone decides (it asks which route executed a changed line): the 7 others would replay the same red.
[ "$(impact 4 '    un_autre();')" != "01-a 03-c" ] && ok "map guard seen red on a map that ignores the executed lines" || ko "map guard BLIND"
sed 's/saute = neuf/saute = 0/' "$racine/tests/banc/carte.sh" > "$t/tests/banc/carte.sh"
[ "$(nouveau 'mod y;')" = "tout" ] && ok "new file guard seen red on a map that judges a new file" || ko "new file guard BLIND"
sed 's/ || (fic in jamais)//' "$racine/tests/banc/carte.sh" > "$t/tests/banc/carte.sh"
[ "$(jamais_livre)" = "tout" ] && ok "never shipped guard seen red on a map that judges such a file" || ko "never shipped guard BLIND"
# 🛑 The git calls never grow with the ROUTES (23/12/2026, pass 1797995399: 2 git per route on Windows' disk = 17 min
# before the first route): counted by a `git` put first on the PATH, for 3 routes then for 30 of the same measured tree.
vrai=$(command -v git); mkdir -p "$t/bin"
printf '#!/bin/sh\necho x >> "%s/appels"\nexec "%s" "$@"\n' "$t" "$vrai" > "$t/bin/git"; chmod +x "$t/bin/git"
appels() { : > "$t/appels"; PATH="$t/bin:$PATH" sh "$t/tests/banc/carte.sh" impact "$t" "$B" > "$t/choix"; wc -l < "$t/appels"; }
pente() {
  rm -f "$t"/tests/vm/[4-9]*.sh "$t"/.git/banc/carte/[4-9]*; _trois=$(appels)
  for k in $(seq 40 66); do : > "$t/tests/vm/$k-x.sh"; cp "$t/.git/banc/carte/01-a" "$t/.git/banc/carte/$k-x"; done; _trente=$(appels)
  echo "$_trois $_trente $(wc -l < "$t/choix")"
}
cp "$racine/tests/banc/carte.sh" "$t/tests/banc/carte.sh"; impact 4 '    un_autre();' > /dev/null
t2=$(mktemp -u); GIT_INDEX_FILE=$t2 gt add -A; B=$(GIT_INDEX_FILE=$t2 gt write-tree); rm -f "$t2"
set -- $(pente)
[ "$1" -gt 0 ] && [ "$1" = "$2" ] && [ "$3" = 29 ] && ok "map: $1 git calls for 3 routes as for 30" || ko "map: $1 git calls for 3 routes, $2 for 30 ($3 routes chosen instead of 29): a git per route is minutes on a real map"
sed 's/^while read -r p; do /&g cat-file -e "$arbre" < \/dev\/null; /' "$racine/tests/banc/carte.sh" > "$t/tests/banc/carte.sh"
set -- $(pente); [ "$1" != "$2" ] && ok "git count guard seen red on a git per route" || ko "git count guard BLIND"
rm -f "$t"/tests/vm/[4-9]*.sh "$t"/.git/banc/carte/[4-9]*
# Build programme: MISSING ⇒ map not updated, code 0 (03/12); PRESENT without counters ⇒ RED (29/11).
enr() { CARTE_PROGRAMME=$1 sh "$2" enregistrer "$t" x /dev/null 2>&1; echo " code $?"; }
cp "$racine/tests/banc/carte.sh" "$t/tests/banc/carte.sh"
a=$(enr "$t/absent" "$t/tests/banc/carte.sh"); s=$(enr /bin/true "$t/tests/banc/carte.sh")
case "$a|$s" in *"missing"*"code 0|"*"WITHOUT counters"*"code 1") ok "map: missing programme = not updated, without counters = RED" ;; *) ko "map: missing « $a », without counters « $s »" ;; esac
grep -v 'build programme missing' "$racine/tests/banc/carte.sh" > "$t/tests/banc/carte.sh"
case "$(enr "$t/absent" "$t/tests/banc/carte.sh")" in *"code 0") ko "missing programme guard BLIND" ;; *) ok "missing programme guard seen red on a sabotage" ;; esac
# Routes played on ANOTHER machine (23/12/2026: 82 maps deleted at the return of the GitHub queue): its maps are taken
# under THIS tree's name, a route it did not map loses its own; no map came back = every map known here is kept.
retour() {   # retour <carte.sh> <with|without maps>: « 01-a's header|its lines|02-b there|03-c's header »
  rm -rf "$t/ram" "$t/.git/banc/carte"; mkdir -p "$t/ram/distant-7" "$t/.git/banc/carte"
  sed "s|^VM_COUVERTURE=.*|VM_COUVERTURE=$t/ram|" "$racine/coquille/outils/lieux.sh" > "$t/coquille/outils/lieux.sh"
  for p in 01-a 02-b 03-c; do printf 'aaaa\nold 1\n' > "$t/.git/banc/carte/$p"; done; echo 'old 1' > "$t/.git/banc/carte/instr-aaaa"
  [ "$2" = without ] || { printf 'ffff\nnew 2\n' > "$t/ram/distant-7/01-a"; echo 'new 2' > "$t/ram/distant-7/instr"; }
  printf 'remote: GitHub run 7\n-- 01-a\n-- 02-b\n' > "$t/sortie"
  CARTE_PROGRAMME=/bin/true sh "$1" enregistrer "$t" bbbb "$t/sortie" > /dev/null 2>&1
  ( cd "$t/.git/banc/carte" && echo "$(tr '\n' ' ' 2>/dev/null < 01-a)|$([ -e 02-b ] && echo there)|$(head -1 03-c 2>/dev/null)|$(ls instr-* 2>/dev/null | tr '\n' ' ')" )
}
cp "$racine/tests/banc/carte.sh" "$t/tests/banc/carte.sh"
a=$(retour "$t/tests/banc/carte.sh" with); s=$(retour "$t/tests/banc/carte.sh" without)
[ "$a" = "bbbb new 2 ||aaaa|instr-aaaa instr-bbbb " ] && [ "$s" = "aaaa old 1 |there|aaaa|instr-aaaa " ] && ok "map: a remote run's maps are taken, none brought back = none lost" || ko "map: remote run, with maps « $a », without « $s »"
sed 's/^  run=.*/  run=/' "$racine/tests/banc/carte.sh" > "$t/tests/banc/carte.sh"
[ "$(retour "$t/tests/banc/carte.sh" with)" = "$a" ] && ko "remote map guard BLIND to maps left aside" || ok "remote map guard seen red on a map that looks for the counters here"
sed '/brought no map back/s/exit 0;/:;/' "$racine/tests/banc/carte.sh" > "$t/tests/banc/carte.sh"
[ "$(retour "$t/tests/banc/carte.sh" without)" = "$s" ] && ko "remote map guard BLIND to deleted maps" || ok "remote map guard seen red on maps deleted when none came back"
# One name on both sides: what the workflow hands over is what distant.sh asks for.
n=$(sed -n '/upload-artifact@/,/retention/s/^ *name: //p' "$racine/.github/workflows/file-de-fond.yml")
[ -n "$n" ] && grep -q "artifacts?name=$n\"" "$racine/tests/ci/distant.sh" && ok "map: artifact « $n » asked by its name" || ko "map: the workflow hands « $n », distant.sh asks another name"
cp "$racine/coquille/outils/lieux.sh" "$t/coquille/outils/"
# The counters witness names a REAL source file (05/12: src/noyau.rs renamed core.rs, every bench RED « WITHOUT counters »).
temoin() { grep -o "SF:\.\*/src/[a-z_]*\\\\\.rs" "$1" | sed 's|SF:\.\*/||' | tr -d '\\'; }
w=$(temoin "$racine/tests/banc/carte.sh")
[ -n "$w" ] && [ -f "$racine/coquille/$w" ] && ok "map: counters witness coquille/$w exists" || ko "map: counters witness « $w » is not a file of coquille/"
sed 's|/src/core|/src/noyau|' "$racine/tests/banc/carte.sh" > "$t/tests/banc/carte.sh"
w=$(temoin "$t/tests/banc/carte.sh"); [ -f "$racine/coquille/$w" ] && ko "counters witness guard BLIND" || ok "counters witness guard seen red on a renamed file"
rm -rf "$t"
exit $rouge
