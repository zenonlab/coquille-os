# NO COMMIT BREAKS A CHECK (operator, 07/12/2026: « regressions must be made impossible, otherwise it does not
# scale »). Paid on 07/12: a bare $HOME (10:20) killed every static check in the bench for 5 h, a .ps1 that no
# longer parsed went in too; the pre-commit ran only the stack's gates, nothing judged the files touched.
# Called by .githooks/pre-commit: the static checks whose `# couvre:` names a staged path (`assay select statique`, the
# bench's own selector, C3; « tout » = all), run by verifier.sh, which plays each check in a systemd service's environment.
# Windows (Git Bash): through the Arch of WSL, where the bench runs; Linux: directly. A red = commit refused, named.
# Seconds, never the full suite: the selection is the one the bench makes (guard 115).
set -u
racine=$(git rev-parse --show-toplevel) || exit 1
cd "$racine" || exit 1
fichiers=$(git diff --cached --name-only --diff-filter=ACMRD)
[ -n "$fichiers" ] || exit 0
# 🛑 The checks read the WORKING TREE; the commit takes the INDEX. A staged file changed again after `git add` would be
# judged on a content that is not the one committed (07/12: 32171d4 committed a route that bash refused while its fixed
# copy passed). Such a file = refused by name: stage it again (or stash the rest), never judged on the other version.
ecart=$(git diff --name-only | grep -xF "$fichiers")
[ -z "$ecart" ] || { printf 'pre-commit REFUSED: staged file changed again since `git add` (the checks would judge another content): %s. Stage it again.\n' "$(echo $ecart)" >&2; exit 1; }
choix=$(printf '%s\n' "$fichiers" | assay select statique) || { echo "pre-commit REFUSED: the check selector failed ($choix)" >&2; exit 1; }
case "$choix" in tout) choix= ;; *[0-9]*) ;; *) exit 0 ;; esac   # « tout » = every check; none = nothing to judge
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*)
    w=$(pwd -W | sed 's|^\([A-Za-z]\):|/mnt/\L\1|')
    # 🛑 A linked worktree made by Windows git holds `gitdir: C:/…` in its `.git` FILE, which WSL's git cannot read
    # (18/12/2026: « gitfile does not point to a valid repository », every check unplayable). A RELATIVE gitdir is read
    # by every git on every OS; never `worktree repair --relative-paths` (it sets extensions.relativeWorktrees, which
    # Windows git 2.46 refuses: the whole repository unreadable). Guard 177.
    if [ -f .git ] && grep -q '^gitdir: [A-Za-z]:/' .git; then
      g=$(sed -n 's/^gitdir: //p' .git); rel=$(realpath --relative-to="$(pwd -W)" "$g" 2>/dev/null) && [ -n "$rel" ] && printf 'gitdir: %s\n' "$rel" > .git
    fi
    wsl.exe -d archlinux -u root -e sh "$w/tests/verifier.sh" $choix > "${TMPDIR:-/tmp}/avant-commit.$$" 2>&1 ;;
  *) sh tests/verifier.sh $choix > "${TMPDIR:-/tmp}/avant-commit.$$" 2>&1 ;;
esac
code=$?
f="${TMPDIR:-/tmp}/avant-commit.$$"
if [ $code -ne 0 ]; then
  # 🛑 A refusal ALWAYS names its cause (18/12/2026: refused from a linked worktree with no line at all, verifier.sh had
  # failed before any check): no `ROUGE` line ⇒ the last lines of what the checks printed, code included.
  grep '^ROUGE' "$f" >&2 || { echo "pre-commit: tests/verifier.sh ended with code $code and no ROUGE line; its last lines:" >&2; tail -n 8 "$f" >&2; }
  echo "pre-commit REFUSED: a check covering a staged file is red (above). Fix the file, never the check." >&2
  rm -f "$f"; exit 1
fi
tail -1 "$f"; rm -f "$f"
