# A place known by more than one script (bench lock, VM stop log, bench start marker, build zone, package depot…)
# is written ONCE: coquille/outils/lieux.sh, as `X=/path` or `: "${X:=/path}"` (`:=` lets a guard pass a fake).
# Every other script reads `$X`. Paid on 10/12/2026: `/tmp/banc-vm.lock` written in 9 scripts, `/tmp/vm-arrets.log`
# in 2, `/tmp/banc-vm-demarre` in 2: changing one = a silent divergence (two players on the VM, a lost trace).
# Refused: an absolute path that lieux.sh assigns, written outside a comment in any other script.
# Allowed, TYPED: tests/statique (sabotages rewrite the literal on purpose) and `oracle` below (a route that
# ASSERTS the value lieux.sh gave). A dead exception is red.
# couvre: *.sh
# sabotage: a script writes the bench lock path by hand ; a dead oracle exception
. "$(dirname "$0")/commun.sh"
d=$(mktemp -d)
# oracle <file> <fact> : the route checks that lieux.sh produced THIS value (native workshop = plain tmpfs zone).
ORACLES='tests/vm/96-atelier-natif.sh /run/chantier-coquille'
faits() { sed -nE 's/^(: "\$\{[A-Z_]+:=|[A-Z_]+=)(\/[A-Za-z0-9._/-]+).*/\2/p' "$1" | sort -u; }
# juger <root> : one line per literal copy of a fact, exceptions applied.
juger() {
  faits "$1/coquille/outils/lieux.sh" > "$d/faits"
  [ -s "$d/faits" ] || { echo "lieux.sh: no fact read (pattern broken)"; return; }
  find "$1" -name '*.sh' -not -path '*/.git/*' -not -path "$1/tests/statique/*" -not -path "$1/coquille/outils/lieux.sh" -print0 \
    | xargs -0 grep -nHFf "$d/faits" 2>/dev/null | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' | sed "s|^$1/||" \
    | while IFS= read -r l; do
        f=${l%%:*}; ok_=
        printf '%s\n' "$ORACLES" | { while read -r of ov; do [ "$f" = "$of" ] && case "$l" in *"$ov"*) exit 0 ;; esac; done; exit 1; } && ok_=1
        [ -n "$ok_" ] || printf '%s\n' "$l" | cut -c1-160
      done
  printf '%s\n' "$ORACLES" | while read -r of ov; do
    grep -qF "$ov" "$1/$of" 2>/dev/null || echo "dead oracle exception: $of $ov"
  done
}
r=$(juger "$racine")
[ -z "$r" ] && ok "places shared by scripts: written once, in lieux.sh" || ko "fact copied outside lieux.sh: $(echo "$r" | tr '\n' ';' | cut -c1-600)"
# Sabotages, on a small copy of the tree (lieux.sh + one consumer + the oracle route).
s="$d/arbre"; mkdir -p "$s/coquille/outils" "$s/tests/vm"
cp "$racine/coquille/outils/lieux.sh" "$s/coquille/outils/"; cp "$racine/tests/vm/96-atelier-natif.sh" "$s/tests/vm/"
sed 's|"\$VERROU_VM"|/tmp/banc-vm.lock|' "$racine/vm_run.sh" > "$s/vm_run.sh"
grep -q 'exec 9>/tmp/banc-vm.lock' "$s/vm_run.sh" || ko "sabotage 1 not applied (vm_run.sh changed: update this guard)"
[ -n "$(juger "$s")" ] && ok "seen red: a script writes the bench lock by hand" || ko "guard BLIND: bench lock written by hand"
cp "$racine/vm_run.sh" "$s/vm_run.sh"
[ -z "$(juger "$s")" ] || ko "control: the clean copy is accused ($(juger "$s" | head -1))"
sed -i 's|/run/chantier-coquille|/run/autre|g' "$s/tests/vm/96-atelier-natif.sh"
juger "$s" | grep -q 'dead oracle' && ok "seen red: a dead oracle exception" || ko "guard BLIND: dead oracle exception"
rm -rf "$d"
exit $rouge
