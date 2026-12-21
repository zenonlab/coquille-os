# A WINDOWS PROGRAM IS NEVER CALLED BY ITS BARE NAME FROM WSL (08/12/2026): a systemd unit (bench, background
# queue, trial units) has no Windows PATH. Paid twice: 06/12 `fsutil.exe` « command not found », zone image wiped;
# 08/12 `git.exe` missing, so arbre_travail fell back to Linux git across drvfs (4 019 ms instead of 180 in a unit:
# the bench's static step red at 9.1 s for 5). Rule: `programme_windows <name.exe>` (lieux.sh, Windows' own `where`
# through cmd.exe by absolute path) or "$SYSTEM32/<name>.exe". Typed exception only: `windows-shell` (a script branch
# that runs under Git Bash on Windows, where the Windows PATH exists).
# couvre: *.sh
# sabotage: arbre_travail's git.exe looked up on the PATH again ; programme_windows without its Windows lookup
. "$(dirname "$0")/commun.sh"
# Typed exceptions: <file> <type> <reason>
exceptions='tests/banc/avant-commit.sh windows-shell the MINGW branch of the pre-commit runs under Git Bash'
juge() {   # juge <file>...: « file:line » of a bare *.exe command (or a PATH lookup of one) outside comments
  awk '/^[[:space:]]*#/ { next }
    /(^|[;&|(`]|\$\()[[:space:]]*[A-Za-z0-9_-]+\.exe([[:space:]]|$)/ || /command -v [A-Za-z0-9_-]+\.exe/ { print FILENAME ":" FNR }' "$@"
}
fichiers=$(git -C "$racine" ls-files '*.sh' | sed "s|^|$racine/|")
km=$(memo_cle "$0" $fichiers)-$(grep -ci microsoft /proc/version 2>/dev/null)
if memo_lire 126-exe "$km" > /dev/null; then ok "Windows programs: kept verdict (same scripts)"; exit $rouge; fi
d=$(juge $fichiers | sed "s|$racine/||" | while IFS=: read -r f l; do
  echo "$exceptions" | awk -v f="$f" '$1 == f { found = 1 } END { exit !found }' || echo "$f:$l"; done)
[ -z "$d" ] && ok "Windows programs: none called by its bare name from WSL (programme_windows or \$SYSTEM32)" || ko "Windows program called by its bare name (no Windows PATH in a systemd unit): $(echo "$d" | tr '\n' ' ')"
for e in $(echo "$exceptions" | awk '{ print $1 }'); do
  [ -n "$(juge "$racine/$e")" ] || ko "dead exception: $e"
done
li="$racine/coquille/outils/lieux.sh"; t=$(mktemp)
x=exe; sed "s#_g=\$(programme_windows git.$x) ||#command -v git.$x >/dev/null 2>\&1 ||#" "$li" > "$t"   # $x: this line is no finding
s1=$(juge "$t")
sed '/^  programme_windows() {/,/^  }/s|^    _pw=.*|    _pw=|' "$li" > "$t"
s2=$(. "$t" 2>/dev/null; PATH=/usr/bin:/bin programme_windows definitely-absent-xyz.exe)
r=$(. "$li" 2>/dev/null; PATH=/usr/bin:/bin programme_windows cmd.exe)
rm -f "$t"
if grep -qi microsoft /proc/version 2>/dev/null; then
  [ -x "$r" ] && ok "programme_windows finds cmd.exe without any Windows PATH ($r)" || ko "programme_windows blind without the Windows PATH (got « $r »)"
fi
[ -n "$s1" ] && [ -z "$s2" ] && ok "Windows program guard seen red on arbre_travail's old PATH lookup" || ko "Windows program guard BLIND"
[ "$rouge" = 0 ] && memo_garder 126-exe "$km" vert
exit $rouge
