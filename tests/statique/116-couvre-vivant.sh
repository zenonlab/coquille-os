# EVERY `# couvre:` PATTERN NAMES AT LEAST ONE FILE (07/12/2026). A pattern that matches nothing makes its check
# BLIND: never chosen by assay's selector, so never run at commit (avant-commit.sh) nor in the bench. Paid on 07/12: guard
# 113 declared `.ps1` (no file is named that), a broken installer-linux.ps1 was COMMITTED through the pre-commit.
# Same matching as assay's `select covers`: shell pattern `$c` or folder `$c/*` against paths relative to the root (`*` crosses /).
# couvre: tests/statique tests/vm
# sabotage: a check covering « .ps1 » (113's dead pattern) must be named
. "$(dirname "$0")/commun.sh"
fichiers() { (cd "$1" && find . -path ./.git -prune -o -type f -print | sed 's|^\./||'); }
morts() {   # morts <root> <file list>: « check: pattern » per dead pattern
  grep -H '^# couvre: ' "$1"/tests/statique/[0-9]*.sh "$1"/tests/vm/[0-9]*.sh 2>/dev/null \
    | sed 's|^.*/tests/\([a-z]*\)/\([^/]*\)\.sh:# couvre: |\1/\2 |' \
    | awk -v F="$2" '
      BEGIN { while ((getline l < F) > 0) f[++n] = l }
      function rx(g,  r) { r = g; gsub(/[.+^$(){}|]/, "[&]", r); gsub(/\?/, ".", r); gsub(/\*/, ".*", r); return "^" r "(/.*)?$" }
      { for (i = 2; i <= NF; i++) { c = $i; if (c == "tout") continue; r = rx(c); vu = 0
          for (k = 1; k <= n; k++) if (f[k] ~ r) { vu = 1; break }
          if (!vu) print $1 ": " c } }'
}
l=$(mktemp); fichiers "$racine" > "$l"
m=$(morts "$racine" "$l")
[ -z "$m" ] && ok "every « # couvre: » pattern names at least one file" || ko "dead « # couvre: » patterns (check never chosen): $(echo "$m" | tr '\n' ';')"
# Sabotage: 113's dead pattern, replayed in a copy.
t=$(mktemp -d); mkdir -p "$t/tests/statique" "$t/tests/vm" "$t/outils"
printf '# couvre: .ps1\n' > "$t/tests/statique/01-x.sh"; printf '# couvre: *.ps1\n' > "$t/tests/statique/02-y.sh"; : > "$t/outils/a.ps1"
fichiers "$t" > "$l"; s=$(morts "$t" "$l"); rm -rf "$t" "$l"
[ "$s" = "statique/01-x: .ps1" ] && ok "dead-pattern guard seen red on « .ps1 », green on « *.ps1 »" || ko "dead-pattern guard BLIND (got: $s)"
exit $rouge
