# WHAT ONE GITHUB RUN KEEPS FOR THE NEXT (22/12/2026: 18 min of preparation for a 10 s route). A kept thing is safe only
# if its NAME moves with everything that made it, and if it carries nothing of the run that made it (its throw-away
# key). tests/ci/cles.sh is EXECUTED on a small repository: a changed file moves its key and no other.
# couvre: tests/ci/cles.sh tests/ci/file-de-fond.sh .github/workflows/file-de-fond.yml
# sabotage: a script the kept disk is filled by, left out of its key
# sabotage: a published repository that does not answer, accepted
# sabotage: a restored folder that no step saves
# sabotage: the kept disk copied with the VM still running, or with this run's signed repository inside
# sabotage: the kept build tree left named after a tree no other clone has
. "$(dirname "$0")/commun.sh"
k=$racine/tests/ci/cles.sh; c=$racine/tests/ci/file-de-fond.sh; w=$racine/.github/workflows/file-de-fond.yml
t=$(mktemp -d)
# The files each key names, read in cles.sh itself (never a second list): `<key> <path>` lines.
lus() { sed -n 's/^\(outils\|paquet\|base\|plein\)=[$](condense \(.*\))$/\1 \2/p' "$1" | while read -r n l; do for f in $l; do echo "$n $f"; done; done; }
g() { git -C "$t/d" -c user.name=t -c user.email=t@t -c core.autocrlf=false "$@"; }
mkdir -p "$t/d/tests/ci"; git init -q "$t/d"
for f in $(lus "$k" | cut -d' ' -f2) vm_theme.sh; do
  mkdir -p "$t/d/$(dirname "$f")"
  if [ -d "$racine/$f" ]; then mkdir -p "$t/d/$f"; echo x > "$t/d/$f/PKGBUILD"; else echo x > "$t/d/$f"; fi
done
echo 'ARCHIVE=2026/11/29' > "$t/d/vm_theme.sh"; cp "$k" "$t/d/tests/ci/cles.sh"
g add -A; g commit -q -m a
printf '#!/bin/sh\necho "%s	HEAD"\n' 0123456789abcdef0123456789abcdef01234567 > "$t/repond"; printf '#!/bin/sh\nexit 1\n' > "$t/muet"
chmod +x "$t/repond" "$t/muet"
cles() { GIT_LS_REMOTE="$t/repond" sh "$t/d/tests/ci/cles.sh" 2>&1; }
valeur() { printf '%s\n' "$2" | sed -n "s/^$1=//p"; }
a=$(cles)
[ "$(printf '%s\n' "$a" | grep -cE '^(outils|paquet|base|disque)=[a-z0-9-]+$')" = 4 ] && ok "kept names: four keys, one per kept thing" \
  || ko "kept names: cles.sh does not print its four keys: $a"
# One file per key changed in a new commit: its key moves, the keys that do not read it stay.
juge_cle() {  # <key printed> <file> <keys that must not move>
  echo y >> "$t/d/$2"; g add -A; g commit -q -m b; b=$(cles); r=0
  [ "$(valeur "$1" "$a")" != "$(valeur "$1" "$b")" ] || r=1
  for s in $3; do [ "$(valeur "$s" "$a")" = "$(valeur "$s" "$b")" ] || r=1; done
  a=$b; return $r
}
m=
juge_cle outils outils/zenonlab-outils/PKGBUILD "paquet base disque" || m="$m outils"
juge_cle paquet coquille/Cargo.lock "outils base disque" || m="$m paquet"
juge_cle disque vm_session.sh "outils paquet base" || m="$m disque"
juge_cle base outils/image-banc.sh "outils paquet" || m="$m base"
[ -z "$m" ] && ok "kept names: a changed file moves its own key and no other" || ko "kept names: wrong key moved or none for:$m"
refuse() { _s=$(GIT_LS_REMOTE="$t/muet" sh "$1" 2>&1); [ $? = 2 ] && has "$_s" 'does not answer'; }
grep -v 'does not answer' "$k" > "$t/d/tests/ci/sourd.sh"
refuse "$t/d/tests/ci/cles.sh" && ! refuse "$t/d/tests/ci/sourd.sh" && ok "kept names: a silent published repository is refused" \
  || ko "kept names: a silent published repository gives a key, or this check is blind"
# bloc <file> <step>: one step of the CI script (its case branch).
bloc() { awk -v e="$2)" '$0 == e { d = 1; next } d && /^[a-z*]+\)/ { exit } d' "$1"; }
bloc "$c" disque > "$t/disque.sh"; bloc "$c" chantier > "$t/chantier.sh"
# Every script the kept disk is filled by is in its key. vm_bureau.sh only WAITS for the desktop: it leaves nothing.
hors_cle() { l=" $(lus "$1" | sed -n 's/^plein //p' | tr '\n' ' ')"
  for f in $(sed -n 's/^ *dans_vm \([^ ]*\).*/\1/p' "$t/disque.sh"); do [ "$f" = tests/vm_bureau.sh ] || has "$l" " $f " || echo "$f"; done; }
sed 's# tests/vm_materiel[.]sh##' "$k" > "$t/oublie.sh"
[ -s "$t/disque.sh" ] && [ -z "$(hors_cle "$k")" ] && [ -n "$(hors_cle "$t/oublie.sh")" ] \
  && ok "kept disk: every script it is filled by is in its name" || ko "kept disk: filled by a script its name ignores: $(hors_cle "$k") (or this check is blind)"
propre() { avant "$1" 'rm -rf .*DEPOT_LOCAL' 'vm_arreter[.]sh' && avant "$1" 'vm_arreter[.]sh' 'qemu-img convert'; }
grep -v 'vm_arreter[.]sh' "$t/disque.sh" > "$t/allumee.sh"; grep -v 'DEPOT_LOCAL' "$t/disque.sh" > "$t/signee.sh"
propre "$t/disque.sh" && ! propre "$t/allumee.sh" && ! propre "$t/signee.sh" \
  && ok "kept disk: this run's repository removed, VM shut down, then copied" || ko "kept disk: copied from a running VM or with this run's signed repository, or this check is blind"
nomme() { avant "$1" 'miroir[.]sh .*HEAD.*[{]tree[}]' 'tar .*arbre[.]tar' && avant "$1" 'tar .*arbre[.]tar' 'chantier[.]sh rendre'; }
grep -v 'miroir[.]sh' "$t/chantier.sh" > "$t/anonyme.sh"
nomme "$t/chantier.sh" && ! nomme "$t/anonyme.sh" && ok "kept build zone: its tree is named by the commit, known to every clone" \
  || ko "kept build zone: its tree has a name no other clone knows (everything rebuilt), or this check is blind"
# What is restored is saved, at the same path (actions/cache makes the path part of the name).
chemins() { awk -v a="cache/$2@" 'index($0, a) { d = 1 } d && /^ *path: / { print $2; d = 0 }' "$1" | sort | tr '\n' ' '; }
apparie() { [ -n "$(chemins "$1" restore)" ] && [ "$(chemins "$1" restore)" = "$(chemins "$1" save)" ]; }
awk '/name: VM disk kept/ { saute = 1; next } saute && /^      - / { saute = 0 } !saute' "$w" > "$t/perdu.yml"
apparie "$w" && ! apparie "$t/perdu.yml" && ok "kept: each restored folder is saved at the same path" \
  || ko "kept: restored « $(chemins "$w" restore)» against saved « $(chemins "$w" save)», or this check is blind"
rm -rf "$t"
exit $rouge
