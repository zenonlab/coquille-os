# AN EXIT TRAP NEVER CHANGES THE SCRIPT'S RESULT (08/12/2026): under `set -e` the trap's commands run with errexit
# too: the first one that fails ENDS the trap (the next cleanup never runs) and its code REPLACES the script's.
# Paid: outils/passage-linux.sh said « PASSAGE OK » then ended in code 32 (a detached `git gc` kept the disk busy,
# umount failed, rmdir skipped); the hand-over would have been refused. Same form found in revenir.sh (code read by
# Settings) and depot-paquets.sh. Rule: in a `set -e` script, a trap with more than one command starts with `set +e`
# (`s=$?; set +e; ...; exit $s` keeps the result, or an explicit refusal).
# couvre: *.sh
# sabotage: revenir.sh's trap without set +e
. "$(dirname "$0")/commun.sh"
juge() {   # juge <file>...: « file:line » of a multi-command EXIT trap without set +e in a set -e script
  awk 'FNR == 1 { e = 0 }
    /^[[:space:]]*#/ { next }
    /^[[:space:]]*set -[a-z]*e/ { e = 1 }
    e && /trap \x27[^\x27]*[;&][^\x27]*\x27 [A-Z0-9 ]*EXIT/ {
      b = $0; sub(/.*trap \x27/, "", b); sub(/\x27.*/, "", b)
      if (b !~ /^(s=\$\?; )?set \+e;/) print FILENAME ":" FNR
    }' "$@"
}
fichiers=$(git -C "$racine" ls-files '*.sh' | sed "s|^|$racine/|")
k=$(memo_cle "$0" $fichiers)
if memo_lire 125-piege "$k" > /dev/null; then ok "EXIT traps: kept verdict (same scripts)"; exit $rouge; fi
d=$(juge $fichiers)
[ -z "$d" ] && ok "EXIT traps: every multi-command trap of a set -e script starts with set +e" || ko "EXIT trap that can end early and change the result: $(echo "$d" | sed "s|$racine/||" | tr '\n' ' ')"
t=$(mktemp); sed "s|^trap 's=\$?; set +e; umount \"\$t\" && rmdir \"\$t\"; exit \$s' EXIT$|trap 'umount \"\$t\"; rmdir \"\$t\"' EXIT|" "$racine/outils/revenir.sh" > "$t"
grep -q "^trap 'umount" "$t" && [ -n "$(juge "$t")" ] && ok "EXIT trap guard seen red on revenir.sh's old trap" || ko "EXIT trap guard BLIND (or sabotage not applied)"
rm -f "$t"
[ "$rouge" = 0 ] && memo_garder 125-piege "$k" vert
exit $rouge
