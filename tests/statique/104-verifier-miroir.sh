# verifier.sh run by hand on the Windows disk (/mnt/*) hands itself over to the in-memory mirror BEFORE any check
# starts. Paid on 05/12/2026: every check read its files across 9p (guard 100: 15 s instead of 1.5 s), the run was
# RED for slowness, and its durations were written over the bench's ordering file.
# couvre: tests/verifier.sh tests/banc/miroir.sh coquille/outils/lieux.sh
# sabotage: the /mnt hand-over removed ; a worktree sharing the main mirror ; the hand-over placed after the checks start ; the hand-over runs the /mnt copy again ; a working tree read as HEAD ; the real index used
. "$(dirname "$0")/commun.sh"
juger() {   # juger <verifier.sh> : empty when the hand-over comes first, else the reason
  awk '
    /^[[:space:]]*\/mnt\/\*\)/ && !lance { cas = NR }
    /exec sh "\$m"\/tests\/verifier\.sh "\$@"/ && cas && !lance { exec = NR }
    /\[ -f "\$r\/\.git" \] && m=\$m-/ { wt = 1 }
    /xargs -P/ { lance = NR }
    END {
      if (!cas) print "no /mnt/* hand-over before the checks start"
      else if (!exec) print "the /mnt/* hand-over does not exec the mirror copy before the checks start"
      if (!wt) print "a worktree copy shares the main mirror (no mirror per copy)"
    }' "$1"
}
r=$(juger "$racine/tests/verifier.sh")
[ -z "$r" ] && ok "verifier.sh on /mnt hands over to the in-memory mirror before any check" || ko "verifier.sh: $r"
d=$(mktemp -d)
grep -v '/mnt/\*)' "$racine/tests/verifier.sh" > "$d/a"
awk '{ print } /^ici=/ { print "ordre \"$@\" | xargs -P 4 sh   # checks started before the hand-over" }' "$racine/tests/verifier.sh" > "$d/b"
sed 's|exec sh "$m"/tests/verifier.sh|exec sh "$r"/tests/verifier.sh|' "$racine/tests/verifier.sh" > "$d/c"
grep -v 'm=$m-' "$racine/tests/verifier.sh" > "$d/w"
[ -n "$(juger "$d/a")" ] && [ -n "$(juger "$d/w")" ] && [ -n "$(juger "$d/b")" ] && [ -n "$(juger "$d/c")" ] \
  && ok "verifier.sh hand-over: removed, shared, late and self-looping hand-overs seen RED" || ko "verifier.sh hand-over judge BLIND"
rm -rf "$d"
# The working tree is read by `arbre_travail` (lieux.sh: Windows git for a repository on /mnt, 0.39 s against 1.0 to
# 4.9 s). It MUST give Linux git's tree, see a modified and an untracked file, and leave the real index untouched. The
# trial repository lives beside the real .git (on the Windows disk under WSL: the git.exe path is the one judged).
. "$racine/coquille/outils/lieux.sh"
# KEPT RESULT (commun.sh memo, 07/12/2026): this trial is the long pole of the warm static run (3 to 5 s under load:
# git init, commit and git.exe on the Windows disk). Its verdict is a pure function of lieux.sh, this check, commun.sh
# and the two git versions: same bytes and versions = same verdict, never replayed. A red is never kept.
g=$(programme_windows git.exe 2>/dev/null); k=$({ memo_cle "$racine/coquille/outils/lieux.sh"; git --version; [ -n "$g" ] && "$g" --version 2>&1; } | sha256sum | cut -c1-16)
if memo_lire arbre-travail "$k" > /dev/null; then
  ok "arbre_travail: Linux git's tree, changes seen, real index untouched (kept: same inputs)"
  ok "arbre_travail judge seen RED on a HEAD tree and on the real index used (kept: same inputs)"
  exit $rouge
fi
d="$(readlink -f "$(git -C "$racine" rev-parse --absolute-git-dir)")/essai-arbre.$$"
mkdir -p "$d"; git -C "$d" init -q; echo a > "$d/a"; git -C "$d" add a
git -C "$d" -c user.name=t -c user.email=t@t commit -qm a; echo b > "$d/a"; printf 'c\r\n' > "$d/c"
juger_arbre() {   # empty when the tree is right and the index untouched, else the reason
  i0=$(cksum < "$d/.git/index"); t=$(arbre_travail "$d"); l=$(arbre_linux "$d")
  [ "$(cksum < "$d/.git/index")" = "$i0" ] || echo "real index modified"
  # Seen ONCE on 05/12 under the full parallel run, never reproduced: the red names the entries that differ.
  [ -n "$t" ] && [ "$t" = "$l" ] || echo "tree « $t » differs from Linux git's « $l »: $(git -C "$d" diff-tree -r "$l" "$t" 2>&1 | tr '\n' ' ')"
  [ "$t" != "$(git -C "$d" rev-parse 'HEAD^{tree}')" ] || echo "modified and untracked files not seen"
}
r=$(juger_arbre)
[ -z "$r" ] && ok "arbre_travail: Linux git's tree, changes seen, real index untouched" || ko "arbre_travail: $(echo "$r" | tr '\n' ';')"
arbre_travail() { git -C "$1" rev-parse 'HEAD^{tree}'; }; s1=$(juger_arbre)
arbre_travail() { (cd "$1" && git add -A && git write-tree); }; s2=$(juger_arbre)
[ -n "$s1" ] && [ -n "$s2" ] && ok "arbre_travail judge seen RED on a HEAD tree and on the real index used" || ko "arbre_travail judge BLIND"
rm -rf "$d"
[ -z "$r" ] && [ -n "$s1" ] && [ -n "$s2" ] && memo_garder arbre-travail "$k" vert
exit $rouge
