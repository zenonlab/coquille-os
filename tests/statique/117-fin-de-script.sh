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
exit $rouge
