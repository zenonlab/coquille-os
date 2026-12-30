# AN EXPECTED FAILURE NEVER ENDS A `set -e` SCRIPT (18/12/2026): `x=$(cmd 2>/dev/null)` says the author EXPECTS cmd
# to fail (its message is hidden), yet under `set -e` the failed substitution ends the whole script, silently.
# Paid: chantier.sh racine read `avant=$(cat "$zone/.racine" 2>/dev/null)`; with no `.racine` (zone of an unknown
# builder) the script left with code 1 BEFORE dropping our crates' fingerprints: a zone of unknown origin was trusted
# (seen red by guard 12, measured in WSL). Rule: in a `set -e` script, such an assignment carries `|| true` (or
# `|| <fallback>`) inside the substitution or after it.
# couvre: *.sh
# sabotage: chantier.sh's racine without its || true
. "$(dirname "$0")/commun.sh"
juge() {   # juge <file>...: « file:line » of an assignment hiding an expected failure in a set -e script
  awk 'FNR == 1 { e = 0 }
    /^[[:space:]]*#/ { next }
    /^[[:space:]]*set -[a-z]*e/ { e = 1 }
    e && /^[[:space:]]*(local[[:space:]]+)?[A-Za-z_][A-Za-z0-9_]*=\$\([^()]*2>\/dev\/null\)[[:space:]]*(#.*)?$/ { print FILENAME ":" FNR }' "$@"
}
fichiers=$(git -C "$racine" ls-files '*.sh' | sed "s|^|$racine/|")
# shellcheck disable=SC2086
km=$(memo_cle "$0" $fichiers)
if memo_lire 175-substitution "$km" > /dev/null; then ok "set -e substitutions: kept verdict (same scripts)"; exit $rouge; fi
# shellcheck disable=SC2086
d=$(juge $fichiers)
[ -z "$d" ] && ok "set -e scripts: every assignment that expects a failure says what follows it" || ko "set -e script ended by an expected failure (add || true or a fallback): $(echo "$d" | sed "s|$racine/||" | tr '\n' ' ')"
t=$(mktemp); sed 's/^  avant=$(cat "$zone\/.racine" 2>\/dev\/null || true)$/  avant=$(cat "$zone\/.racine" 2>\/dev\/null)/' "$racine/coquille/outils/chantier.sh" > "$t"
[ "$(cat "$t")" != "$(cat "$racine/coquille/outils/chantier.sh")" ] && [ -n "$(juge "$t")" ] && ok "set -e substitution guard seen red on chantier.sh's old racine" || ko "set -e substitution guard BLIND (or sabotage not applied)"
rm -f "$t"
[ "$rouge" = 0 ] && memo_garder 175-substitution "$km" vert
exit $rouge
