# ONE code for « killed at the door's ceiling » (09/12/2026, operator: « modifying one part must never desync another »).
# lieux.sh holds it (CODE_PLAFOND), compiler.sh and sous_plafond_porte only name the variable, forge reads it from
# forge.conf (`ceiling-exit`, forge's own format: the one place it is written twice). Before: the literal 12 sat in
# three files; changing one left forge reading a kill as an ordinary failure (no disk grown, no restart).
# couvre: forge.conf coquille/outils/lieux.sh coquille/outils/compiler.sh
# sabotage: forge.conf's ceiling-exit changed alone ; a literal 12 back in compiler.sh
. "$(dirname "$0")/commun.sh"
juger() {   # juger <forge.conf> <lieux.sh> <compiler.sh>: prints what drifted, nothing when in step
  f=$(awk '$1 == "ceiling-exit" { print $2 }' "$1")
  l=$(sed -n 's/^CODE_PLAFOND=\([0-9]*\)$/\1/p' "$2")
  [ -n "$l" ] || echo "lieux.sh has no CODE_PLAFOND=<number>"
  [ "$f" = "$l" ] || echo "forge.conf ceiling-exit « $f » differs from lieux.sh CODE_PLAFOND « $l »"
  # The value written as a literal in a code line of the callers = a second copy.
  awk -v c="$l" '/^[[:space:]]*#/ { next } $0 ~ ("(exit|-eq|-ne|code=|_spp_code=) *\"?" c "([^0-9]|$)") { print FILENAME ":" FNR " literal " c }' "$3" "$2"
}
d=$(juger "$racine/forge.conf" "$racine/coquille/outils/lieux.sh" "$racine/coquille/outils/compiler.sh")
[ -z "$d" ] && ok "ceiling code: one value (lieux.sh = forge.conf)" || ko "ceiling code drifted: $d"
t=$(mktemp); sed 's/^ceiling-exit .*/ceiling-exit 13/' "$racine/forge.conf" > "$t"
[ -n "$(juger "$t" "$racine/coquille/outils/lieux.sh" "$racine/coquille/outils/compiler.sh")" ] && ok "ceiling code guard seen red on forge.conf changed alone" || ko "ceiling code guard BLIND to forge.conf"
u=$(mktemp); sed 's/exit "\$CODE_PLAFOND"/exit 12/' "$racine/coquille/outils/compiler.sh" > "$u"
[ -n "$(juger "$racine/forge.conf" "$racine/coquille/outils/lieux.sh" "$u")" ] && ok "ceiling code guard seen red on a literal in compiler.sh" || ko "ceiling code guard BLIND to a literal"
rm -f "$t" "$u"
exit $rouge
