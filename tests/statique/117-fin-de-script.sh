# A SHELL SCRIPT NEVER ENDS ON `[ … ] && …` (07/12/2026). The last command gives the script's exit code: a test
# that is false there makes the WHOLE script return 1 although nothing failed. Paid on 07/12: vm_demarrer.sh ended
# on `[ -n "$froid" ] && echo …`, true only on a cold start: on a running VM it returned 1 and every placement
# (emballage, programme, capture) said « preview VM not started ». Write an `if … fi`, or end on an explicit `exit`.
# couvre: *.sh
# sabotage: vm_demarrer.sh's last line put back as `[ -n "${froid:-}" ] && echo …`; a `test -f x && rm x` ending
. "$(dirname "$0")/commun.sh"
# fins <file…>: « file: last line » for each script whose last command is a test joined by && (comments and blank
# lines skipped, a line ending in \ or opening a block is not a last command).
fins() {
  awk 'function juge() { if (f != "" && d ~ /^[ \t]*(\[|test )[^|]*(\]|[^ ])[ \t]*&&/ && d !~ /\|\|/) print f ": " d }
    FNR == 1 { juge(); f = FILENAME; d = "" }
    !/^[ \t]*(#|$)/ { d = $0 }
    END { juge() }' "$@"
}
# shellcheck disable=SC2046 # tracked names hold no blank (guard 00)
r=$(cd "$racine" && fins $(git ls-files '*.sh'))
[ -z "$r" ] && ok "scripts: none ends on a test joined by && (a false test would be the script's exit code)" \
  || ko "scripts ending on \`[ … ] && …\` (false test = exit 1, write an if): $(echo "$r" | head -5 | tr '\n' ';')"
d=$(mktemp -d)
printf '#!/bin/sh\necho start\n[ -n "${froid:-}" ] && echo "VM start: …"\n' > "$d/a.sh"
printf 'f() { :; }\ntest -f x && rm x\n# end\n\n' > "$d/b.sh"
printf 'if [ -n "$x" ]; then echo y; fi\n[ -n "$x" ] && echo y || true\nexit 0\n' > "$d/c.sh"
s=$(fins "$d/a.sh" "$d/b.sh" "$d/c.sh")
[ "$(echo "$s" | grep -c .)" = 2 ] && echo "$s" | grep -q 'a.sh' && echo "$s" | grep -q 'b.sh' \
  && ok "script-ending guard seen red on its two sabotages, an if, a || and an exit left alone" || ko "script-ending guard BLIND ($s)"
rm -rf "$d"
# The same trap one level down (24/12/2026, bench pass 1798105491): a function ending on a loop returns the loop's last
# command; a test joined by && last in the body, false, made a copy that had just answered « failed », in silence.
boucles() {
  awk 'FNR == 1 { p = q = "" }
    /^[ \t]*(#|$)/ { next }
    /^[ \t]*}[ \t]*$/ && p ~ /^[ \t]*done[ \t]*$/ && q ~ /(^|;)[ \t]*(\[|test )[^|]*(\]|[^ ])[ \t]*&&/ && q !~ /\|\|/ { print FILENAME ": " q }
    { q = p; p = $0 }' "$@"
}
# shellcheck disable=SC2046 # tracked names hold no blank (guard 00)
r=$(cd "$racine" && boucles $(git ls-files '*.sh'))
[ -z "$r" ] && ok "functions: none ends on a loop whose last command is a test joined by &&" \
  || ko "functions returning the last test of their loop (false test = failure without a word, write an if): $(echo "$r" | head -5 | tr '\n' ';')"
d=$(mktemp -d)
printf 'f() {\n  until g; do\n    i=$((i + 1)); [ $i -ge 20 ] && { echo red; return 1; }\n  done\n}\n' > "$d/a.sh"
printf 'f() {\n  until g; do\n    i=$((i + 1)); if [ $i -ge 20 ]; then return 1; fi\n  done\n}\nh() {\n  while g; do\n    [ -n "$x" ] && y\n  done\n  return 0\n}\n' > "$d/b.sh"
s=$(boucles "$d/a.sh" "$d/b.sh")
[ "$(echo "$s" | grep -c .)" = 1 ] && has "$s" 'a.sh' \
  && ok "function-ending guard seen red on its sabotage, an if and an explicit return left alone" || ko "function-ending guard BLIND ($s)"
rm -rf "$d"
exit $rouge
