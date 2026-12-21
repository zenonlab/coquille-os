# The official branch `main` only moves forward on the TREE certified by assay's full suite (C12: the suite
# certifies a tree, measured again after each test), never on a commit: 04/12/2026, checks changed DURING the
# suite of a commit, which could have gone to `main` without having been tested entirely.
# couvre: publier.sh assay.conf
# sabotage: publier.sh compared with the commit instead of the tree ; publier.sh that no longer reads the suite's file
. "$(dirname "$0")/commun.sh"
juge() {   # juge <publier.sh>: empty if compliant
  grep -q 'arbre=$("$G" rev-parse "HEAD^{tree}")' "$1" || echo "publier.sh no longer measures HEAD's tree"
  grep -q '\[ "$teste" = "$arbre" \]' "$1" || echo "publier.sh no longer compares the full suite with HEAD's tree"
  grep -q 'read -r teste _ < "$m/full"' "$1" || echo "publier.sh no longer reads assay's full suite (.git/assay/full)"
}
P="$racine/publier.sh"
d=$(juge "$P")
[ -z "$d" ] && ok "publier.sh: main only moves forward on the tree certified by the full suite" || ko "publier.sh: $(echo "$d" | tr '\n' ';')"
t=$(mktemp -d); s=""
sed 's/\[ "$teste" = "$arbre" \]/[ "$teste" = "$tete" ]/' "$P" > "$t/a"; [ -n "$(juge "$t/a")" ] || s="$s [commit instead of the tree]"
sed 's|read -r teste _ < "$m/full"|teste=$tete|' "$P" > "$t/b"; [ -n "$(juge "$t/b")" ] || s="$s [suite not read]"
rm -rf "$t"
[ -z "$s" ] && ok "publier.sh guard seen red on its 2 sabotages" || ko "publier.sh guard BLIND:$s"
exit $rouge
