# Scripts of the coquille (run as root by pkexec, their exit CODE is read by Réglages): a loop that ends with
# `[ … ] && command; done` gives the code of the LAST test. Test false at the last turn ⇒ code 1 although the work is
# done (camera.sh, 30/11/2026: camera off, page that said « could not be changed »). Allowed form: `if`.
# couvre: coquille
# sabotage: a loop ended by a test && command
. "$(dirname "$0")/commun.sh"
fautes() {   # fautes <folder>: `] && …; done` outside comments
  for f in "$1"/*.sh; do
    grep -nE '\][[:space:]]*&&[^|]*;[[:space:]]*done' "$f" 2>/dev/null | grep -v '^[0-9]*:[[:space:]]*#' | sed "s|^|$(basename "$f"):|"
  done
}
f=$(fautes "$racine/coquille")
[ -z "$f" ] && ok "coquille: no loop that gives back a test's code (if form)" || ko "loop ended by a test && command (wrong exit code): $(echo "$f" | cut -c1-160)"
t=$(mktemp -d); printf 'for d in /dev/x*; do [ -e "$d" ] && setfacl -b "$d"; done\n' > "$t/a.sh"
[ -n "$(fautes "$t")" ] && ok "end-of-loop test guard seen red on sabotage" || ko "end-of-loop test guard BLIND"
printf 'for d in /dev/x*; do if [ -e "$d" ]; then setfacl -b "$d"; fi; done\n' > "$t/a.sh"
[ -z "$(fautes "$t")" ] && ok "end-of-loop test guard: the if form passes" || ko "end-of-loop test guard refuses the if form"
rm -rf "$t"
exit $rouge
