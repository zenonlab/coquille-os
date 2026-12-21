# A SECOND COPY OF THE REPOSITORY WORKS FROM EVERY OS (18/12/2026): a linked worktree made by Windows git writes
# `gitdir: C:/…` in its `.git` file; WSL's git cannot read it (« gitfile does not point to a valid repository »), every
# check of the pre-commit was unplayable, and the refusal said nothing. Rules held here:
# (1) the pre-commit (Windows branch) turns such a gitdir into a RELATIVE one before WSL reads the copy;
# (2) nothing runs `worktree repair --relative-paths` or sets `useRelativePaths`: it writes extensions.relativeWorktrees,
#     which Windows git 2.46 refuses, and the WHOLE repository becomes unreadable from Windows;
# (3) a pre-commit refusal with no ROUGE line prints the checks' last lines (never a mute refusal).
# couvre: tests/banc/avant-commit.sh *.sh
# sabotage: the relative rewrite removed; a relative-paths repair added; the mute refusal put back
. "$(dirname "$0")/commun.sh"
ac=$racine/tests/banc/avant-commit.sh
juge() {   # juge <pre-commit> <file>...: one line per broken rule
  grep -q "grep -q '^gitdir: \[A-Za-z\]:/' .git" "$1" && grep -q 'realpath --relative-to=' "$1" || echo "the pre-commit does not make a Windows gitdir relative"
  grep -q "|| { echo \"pre-commit: tests/verifier.sh ended with code" "$1" || echo "a pre-commit refusal can be mute (no ROUGE line, nothing printed)"
  shift
  grep -nE '^[^#]*(worktree repair[^#]*--relative-paths|useRelativePaths)' "$@" 2>/dev/null | sed 's/^/relative-paths repair (Windows git refuses the repository): /'
}
fichiers=$(git -C "$racine" ls-files '*.sh' | grep -v '^tests/statique/177-' | sed "s|^|$racine/|")
# shellcheck disable=SC2086
d=$(juge "$ac" $fichiers)
[ -z "$d" ] && ok "a worktree copy is readable from WSL, never by a relative-paths repair, refusals named" || ko "$(echo "$d" | tr '\n' ';')"
t=$(mktemp -d)
grep -v 'realpath --relative-to=' "$ac" > "$t/a"; juge "$t/a" | grep -q 'Windows gitdir' && ok "relative rewrite removed: seen red" || ko "guard BLIND to a Windows gitdir"
sed 's/|| { echo "pre-commit: tests\/verifier.sh ended with code.*$//' "$ac" > "$t/b"; juge "$t/b" | grep -q 'mute' && ok "mute refusal: seen red" || ko "guard BLIND to a mute refusal"
echo 'git worktree repair --relative-paths "$x"' > "$t/c.sh"; juge "$ac" "$t/c.sh" | grep -q 'relative-paths repair' && ok "relative-paths repair: seen red" || ko "guard BLIND to a relative-paths repair"
rm -rf "$t"
exit $rouge
