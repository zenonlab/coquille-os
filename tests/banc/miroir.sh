#!/bin/sh
# IN-MEMORY MIRROR of the repository for the static checks (30/11/2026, measured: 45 checks 5.2-5.7 s read on
# /mnt/c (drvfs) against 2.7 s on a tmpfs copy; step budget 5 s). INCREMENTAL copy: only the files
# changed since the tree of the last mirror are copied again (git diff between both trees), deleted ones removed.
#   sh tests/banc/miroir.sh <root> <tree> <destination>   ⇒ destination = exact state of <tree>, .git as a link
# 🛑 The mirror MUST reflect the bench's tree: tracked AND untracked non-ignored files (same list as `git add -A`).
#    Destination outside /dev/shm or /tmp = refused (never a write on an SSD). Guard: tests/statique/46-miroir.sh.
{
r=$1; a=$2; d=$3
case "$d" in /dev/shm/*|/tmp/*) ;; *) echo "REFUSED: mirror outside memory ($d)"; exit 2 ;; esac
g() { git -c safe.directory='*' -C "$r" "$@"; }
anc=$(cat "$d/.arbre-miroir" 2>/dev/null)
# 🛑 A mirror whose CONTENT is no longer what its marker names (19/12/2026: every file gone but `.arbre-miroir`, the
# incremental copy then laid only the changed files, a commit refused by 3 checks « commun.sh: No such file »; who emptied
# it was no longer measurable). Its file count is written beside the tree and checked before any incremental copy: a
# damaged mirror is copied again in full, and says so. Never trust the marker alone. Guard 46 (sabotage: check removed).
compte() { find "$d" -path "$d/.git" -prune -o -type f ! -name .arbre-miroir ! -name .fichiers-miroir -print 2>/dev/null | wc -l; }
[ -n "$anc" ] && [ "$(compte)" != "$(cat "$d/.fichiers-miroir" 2>/dev/null)" ] && { echo "mirror damaged ($(compte) files, $(cat "$d/.fichiers-miroir" 2>/dev/null || echo none) recorded): copied again in full" >&2; anc=; }
if [ -n "$anc" ] && [ -d "$d" ] && g cat-file -e "$anc" 2>/dev/null; then
  # 🛑 Line endings: going from CRLF to LF does NOT change the tree (git normalises, eol=lf) ⇒ invisible to the diff AND to
  # the « same tree » exit. Every mirror file still in CRLF is therefore copied again from the repository, BEFORE that exit.
  # Paid on 30/11/2026: .gitignore fixed in the repository, left in CRLF in the mirror, guard 58 red by mistake.
  (cd "$d" && grep -rlI --exclude-dir=.git "$(printf '\r')" . 2>/dev/null) | (cd "$r" && tar -T - -cf - 2>/dev/null) | tar -xmf - -C "$d"
  [ "$anc" = "$a" ] && exit 0
  g diff --no-renames --name-only --diff-filter=D "$anc" "$a" | while IFS= read -r f; do rm -f "$d/$f"; done
  (cd "$r" && g diff --no-renames --name-only --diff-filter=d -z "$anc" "$a" | tar --null -T - -cf - 2>/dev/null) | tar -xmf - -C "$d"
else
  rm -rf "$d"; mkdir -p "$d"
  (cd "$r" && g ls-files -co --exclude-standard -z | tar --null -T - -cf - 2>/dev/null) | tar -xmf - -C "$d"
fi
# 🛑 THE ONE place a copy is tied to its repository (18/12/2026): a main folder's `.git` is a directory (linked), a
# linked worktree's `.git` is a FILE with a path relative to ITS folder, meaningless from /dev/shm (« gitfile does not
# point to a valid repository », every check unplayable). The copy then gets a `.git` file naming the ABSOLUTE git
# directory, asked to git itself, never rebuilt by hand. Every copy door (verifier.sh, copie-fond.sh) goes through
# here. Guard 46.
if [ -f "$r/.git" ]; then
  gd=$(g rev-parse --absolute-git-dir) || { echo "REFUSED: git directory of the worktree $r unreadable"; exit 1; }
  rm -rf "$d/.git"; printf 'gitdir: %s\n' "$gd" > "$d/.git"
else
  ln -sfn "$(readlink -f "$r/.git")" "$d/.git"   # resolved: a copy of a copy must outlive the first copy
fi
compte > "$d/.fichiers-miroir"
echo "$a" > "$d/.arbre-miroir"
}
