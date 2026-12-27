# A FROZEN COPY COMPILES FROM THE ONE STABLE FOLDER, AND A CHANGED FILE IS ALWAYS NEWER THAN ANY ARTIFACT (19/12/2026).
# Paid: pass 1797693700, rust step 85 s for 60, « 53 crate(s) rebuilt » in 43 s: each frozen copy had its own folder,
# `chantier.sh racine` dropped all our crates' fingerprints at every pass. Rules: compiler.sh sends a copy (marked by
# `.arbre-miroir`) to $ARBRE_COMPILE BEFORE `chantier.sh racine`; miroir.sh stamps every file it writes NOW (`tar -m`):
# an unchanged file keeps its date (cargo keeps the crate), a changed one is newer than any artifact (cargo rebuilds
# it, never trusts an artifact built from another content). miroir.sh EXECUTED on a real two-commit repository.
# couvre: coquille/outils/chantier.sh coquille/outils/compiler.sh tests/banc/miroir.sh coquille/outils/lieux.sh coquille/outils/chantier.json
# sabotage: redirect to ARBRE_COMPILE removed ; tar without -m ; working folder compiled in place ; hot copy without its sources' dates ; sources put back beside a live zone ; an older tree left beside a newer zone
. "$(dirname "$0")/commun.sh"
cd "$racine" || exit 1
c=coquille/outils/compiler.sh
ordre() { awk '/exec sh "\$ARBRE_COMPILE\/coquille\/outils\/compiler.sh"/ { r = NR } /chantier.sh racine/ && !/^[[:space:]]*#/ { c = NR } END { print (r && c && r < c) ? "ok" : "ko" }' "$1"; }
[ "$(ordre "$c")" = ok ] && ok "a frozen copy compiles from ARBRE_COMPILE, before the zone's tree check" \
  || ko "compiler.sh compiles a frozen copy from its own folder: every pass drops our crates (53 rebuilt in 43 s)"
grep -q '^: "${ARBRE_COMPILE:=/dev/shm/' coquille/outils/lieux.sh && ok "ARBRE_COMPILE declared once, in memory (lieux.sh)" \
  || ko "ARBRE_COMPILE not declared in lieux.sh (or outside /dev/shm)"
t=$(mktemp -d)
grep -v 'exec sh "$ARBRE_COMPILE' "$c" > "$t/c.sh"
[ "$(ordre "$t/c.sh")" = ko ] && ok "redirect guard seen red on its sabotage" || ko "redirect guard BLIND"
# miroir.sh EXECUTED: commit 1 mirrored, both files dated in the past, b changed in commit 2, mirrored again.
dates() {   # $1 = miroir.sh to run ⇒ « <a kept> <b newer> »
  rm -rf "$d"; m=$1
  sh "$m" "$t/r" "$a1" "$d" > /dev/null 2>&1
  touch -d '2020-01-01' "$d/a" "$d/b" "$t/r/a" "$t/r/b"
  sh "$m" "$t/r" "$a2" "$d" > /dev/null 2>&1
  echo "$( [ "$(stat -c %Y "$d/a")" -lt 1600000000 ] && echo kept || echo touched ) $( [ "$(stat -c %Y "$d/b")" -ge "$debut" ] && echo newer || echo old )"
}
mkdir "$t/r"; g() { git -C "$t/r" -c user.name=t -c user.email=t@t -c safe.directory='*' "$@"; }
g init -q; echo 1 > "$t/r/a"; echo 1 > "$t/r/b"; g add -A; g commit -qm 1; a1=$(g rev-parse 'HEAD^{tree}')
echo 2 > "$t/r/b"; g add -A; g commit -qm 2; a2=$(g rev-parse 'HEAD^{tree}')
debut=$(date +%s); d=/dev/shm/garde180-$$
v=$(dates tests/banc/miroir.sh)
[ "$v" = "kept newer" ] && ok "miroir.sh: unchanged file keeps its date, changed file stamped now" \
  || ko "miroir.sh dates wrong: « $v » (« kept newer » expected): cargo would rebuild for nothing or trust an old artifact"
sed 's/tar -xmf/tar -xf/g' tests/banc/miroir.sh > "$t/m.sh"
v=$(dates "$t/m.sh")
[ "$v" != "kept newer" ] && ok "date guard seen red on its sabotage (tar without -m: « $v »)" || ko "date guard BLIND"
# EVERY TREE goes through ARBRE_COMPILE (20/12/2026: a build from the working folder after a bench pass dropped all our
# crates). compiler.sh EXECUTED up to its redirect (cut before cargo) from a fake WORKING folder: no `.arbre-miroir`,
# one uncommitted edit (a mutant); it must build from ARBRE_COMPILE, the edit there, stamped now; the edit undone, the
# file comes back with its old content stamped now again (18/12 rule: never an artifact of another content trusted).
f=$t/f; mkdir -p "$f/coquille/outils" "$f/tests/banc"
cp coquille/outils/lieux.sh "$f/coquille/outils/"; cp tests/banc/miroir.sh "$f/tests/banc/"
coupe() { awk '/^BIBLIOTHEQUES=/ { print "echo \"built from $src\"; exit 0" } { print }' "$1" > "$f/coquille/outils/compiler.sh"; }
gf() { git -C "$f" -c user.name=t -c user.email=t@t -c safe.directory='*' "$@"; }
gf init -q; echo original > "$f/coquille/i18n.rs"; gf add -A; gf commit -qm 1
ac=/dev/shm/garde180-c-$$
construit() { ARBRE_COMPILE=$ac sh "$f/coquille/outils/compiler.sh" 2>/dev/null | grep '^built from'; }
coupe "$c"; echo mutant > "$f/coquille/i18n.rs"; debut=$(date +%s)
v=$(construit)
[ "$v" = "built from $ac/coquille" ] && [ "$(cat "$ac/coquille/i18n.rs" 2>/dev/null)" = mutant ] && [ "$(stat -c %Y "$ac/coquille/i18n.rs")" -ge "$debut" ] \
  && ok "a working folder (uncommitted edit) compiles from ARBRE_COMPILE, its edit there stamped now" \
  || ko "a working folder compiles elsewhere (« $v ») or its edit is missing: the zone drops our crates at each switch, or builds stale content"
touch -d '2020-01-01' "$ac/coquille/i18n.rs"; echo original > "$f/coquille/i18n.rs"; v=$(construit)
[ "$v" = "built from $ac/coquille" ] && [ "$(cat "$ac/coquille/i18n.rs")" = original ] && [ "$(stat -c %Y "$ac/coquille/i18n.rs")" -ge "$debut" ] \
  && ok "the edit undone: old content back in ARBRE_COMPILE, stamped now (no artifact of the mutant trusted)" \
  || ko "the edit undone, ARBRE_COMPILE keeps the mutant or an old date: cargo would trust the mutant's artifact"
sed 's|^if \[ "$racine" != "$ARBRE_COMPILE" \]; then|if [ -f "$racine/.arbre-miroir" ] \&\& [ "$racine" != "$ARBRE_COMPILE" ]; then|' "$c" > "$t/c2.sh"
coupe "$t/c2.sh"; v=$(construit)
[ "$v" = "built from $f/coquille" ] && ok "working-folder guard seen red on its sabotage (frozen copies only: « $v »)" || ko "working-folder guard BLIND (« $v »)"
# THE HOT COPY CARRIES ITS SOURCES (23/12/2026: WSL restarted, every source dated now, everything rebuilt, 60 s passed).
# chantier.sh EXECUTED: folder saved, lost, put back with its dates to the nanosecond; NEVER beside a zone still alive
# (its artifacts may be newer than that tree), and no old tree survives a save that could not read the folder.
o=$t/o; mkdir -p "$o/outils" "$t/d" "$t/z"; cp coquille/outils/chantier.json "$o/outils/"; sed "s|^ZONE=.*|ZONE=$t/z|" coquille/outils/lieux.sh > "$o/outils/lieux.sh"
z() { ARBRE_COMPILE=$ac BIBLIOTHEQUES=$t/d sh "$o/outils/chantier.sh" "$1" 2>&1; }
arbre() {   # arbre <chantier.sh>: empty if compliant
  cp "$1" "$o/outils/chantier.sh"; rm -rf "$ac" "$t/z/debug"; mkdir -p "$ac"; echo t > "$ac/.arbre-miroir"; echo x > "$ac/s"
  touch -d '2020-01-01 00:00:00.123456789' "$ac/s"; : > "$t/d/chaud.tar.zst"
  z arbre-garder; rm -rf "$ac"; mkdir "$t/z/debug"; z arbre-chaud > /dev/null
  [ -e "$ac" ] && echo "sources put back beside a live zone"
  rm -rf "$ac" "$t/z/debug"; z arbre-chaud > /dev/null
  [ "$(stat -c %y "$ac/s" 2>/dev/null | cut -c1-29)" = "2020-01-01 00:00:00.123456789" ] || echo "sources not put back with their dates"
  rm -rf "$ac"; z arbre-garder; [ -e "$t/d/arbre.tar.zst" ] && echo "an old tree survives a save without a folder"
}
r=$(arbre coquille/outils/chantier.sh); [ -z "$r" ] && ok "the hot copy carries its sources, dates kept, never beside a live zone" || ko "hot copy's sources: $(echo "$r" | tr '\n' ';')"
appelle "$c" 'chantier[.]sh. arbre-chaud' && avant "$c" 'arbre-chaud' 'tests/banc/miroir[.]sh. .[$]racine' && ok "compiler.sh puts the sources back before mirroring" || ko "compiler.sh never puts the hot copy's sources back before the mirror"
n=0; for s in 's/ --format=posix -C/ -C/' 's/ && restauration_due && \[ -f "$H" \] && / \&\& /' 's/^  rm -f "$ARBRE_CHAUD"$//'; do
  sed "$s" coquille/outils/chantier.sh > "$t/s.sh"; n=$((n + 1))
  [ "$(cat "$t/s.sh")" = "$(cat coquille/outils/chantier.sh)" ] && ko "sabotage without effect: $s"
  [ -n "$(arbre "$t/s.sh")" ] && ok "hot sources guard seen red on its sabotage $n" || ko "hot sources guard BLIND on: $s"
done
rm -rf "$ac" "$ac.verrou"
rm -rf "$t" "$d"
exit $rouge
