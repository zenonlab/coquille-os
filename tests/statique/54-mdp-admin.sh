# Typing the administrator password in a VM route = `mdp_admin` of tests/vm/commun.sh ONLY (30/11/2026: the
# same line copied 10 times in 41 to 48, diverging delays and messages). Typing into « Mot de passe » of
# coquille-motdepasse outside commun.sh = RED. TYPED exception, closed list: `agent` (40-motdepasse: the route
# of the agent itself, wrong password then right).
# couvre: tests/vm
# sabotage: the typing copied into a route ; a dead exception
. "$(dirname "$0")/commun.sh"
exceptions="agent 40-motdepasse.sh"
fautes() {   # fautes <routes folder>
  for p in "$1"/[0-9]*.sh; do
    [ -f "$p" ] || continue; b=$(basename "$p")
    grep -v '^[[:space:]]*#' "$p" | grep -Eq 'cliquer_nom coquille-motdepasse "(Mot de passe|Password)"' || continue
    echo "$exceptions" | awk -v f="$b" '$2 == f { t = 1 } END { exit !t }' || echo "$b"
  done
  echo "$exceptions" | while read -r type f; do
    grep -q 'coquille-motdepasse' "$1/$f" 2>/dev/null || echo "dead exception ($type): $f"
  done
}
v="$racine/tests/vm"
f=$(fautes "$v")
[ -z "$f" ] && ok "administrator password: mdp_admin only (typed exception agent)" || ko "password typing copied: $f"
grep -q '^mdp_admin()' "$v/commun.sh" && ok "commun.sh provides mdp_admin" || ko "mdp_admin missing from commun.sh"
t=$(mktemp -d); cp "$v/40-motdepasse.sh" "$t/"
printf 'cliquer_nom coquille-motdepasse "Mot de passe"; wtype "arch"\n' > "$t/99-essai.sh"
[ -n "$(fautes "$t")" ] && ok "password guard seen red on a copied typing" || ko "password guard BLIND (copy)"
rm -f "$t/40-motdepasse.sh" "$t/99-essai.sh"
[ -n "$(fautes "$t")" ] && ok "password guard seen red on a dead exception" || ko "password guard BLIND (dead exception)"
rm -rf "$t"
exit $rouge
