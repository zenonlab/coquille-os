# A FILE LAUNCHED BY ITS OWN NAME CARRIES THE EXECUTE BIT IN GIT (22/12/2026, run 51027746373: « rustc-couverture.sh
# rustc -vV (never executed): Permission denied »). Windows shows every file executable, so a missing bit is only met on
# a real Linux clone: cargo cannot run its wrapper, and git IGNORES a hook without the bit (no pre-commit check at all).
# Read in git's own records (mode 100755), never on the disk: /mnt/c answers « executable » for everything.
# The wrapper's path is DERIVED from the line of compiler.sh that hands it to cargo.
# couvre: .githooks coquille/outils/compiler.sh coquille/outils/rustc-couverture.sh
# sabotage: the wrapper recorded without its execute bit
# sabotage: a hook recorded without its execute bit
. "$(dirname "$0")/commun.sh"
lances() {   # paths launched by their own name, one per line
  sed -n 's|.*"RUSTC_WRAPPER=$src/\([^"]*\)".*|coquille/\1|p' "$racine/coquille/outils/compiler.sh"
  (cd "$racine" && git ls-files .githooks)
}
sans_droit() {   # $1 = `git ls-files -s` output, $2 = paths: prints each path not recorded 100755
  { echo "$1"; echo ---; echo "$2"; } | awk '$0 == "---" { i = 1; next } !i { m[$4] = $1; next } $0 != "" && m[$0] != "100755"'
}
l=$(lances); s=$(cd "$racine" && git ls-files -s)
has "$l" 'rustc-couverture.sh' && has "$l" '.githooks/pre-commit' && ok "execute bit: the cargo wrapper and the git hooks are found" \
  || ko "execute bit: the list of launched files is incomplete (« $(echo $l) »)"
d=$(sans_droit "$s" "$l")
[ -z "$d" ] && ok "execute bit: every file launched by its own name carries it in git" \
  || ko "execute bit missing in git (git update-index --chmod=+x <file>): $(echo $d)"
for f in coquille/outils/rustc-couverture.sh .githooks/pre-commit; do
  x=$(echo "$s" | awk -v f="$f" '$4 == f { $1 = "100644" } { print }')
  has "$(sans_droit "$x" "$l")" "$f" && ok "execute bit guard seen red on $f" || ko "execute bit guard BLIND to $f"
done
exit $rouge
