# IN-MEMORY MIRROR of the static checks (tests/banc/miroir.sh, 30/11/2026): after a full copy then an
# incremental copy, the mirror is the EXACT state of the tree (modified file, untracked addition, deleted); a
# destination outside memory is refused; a file gone from CRLF to LF (unchanged tree) is copied again.
# couvre: .gitignore tests/banc/miroir.sh tests/banc/assay/statique.sh tests/verifier.sh
# sabotage: a mirror that does not remove deleted files ; a damaged mirror trusted by its marker ; a worktree mirror whose .git is linked as is ; a mirror that keeps a fixed CRLF ; a mirror whose markers count in its tree ; a step that drops the `statique: ` line
. "$(dirname "$0")/commun.sh"
t=$(mktemp -d); dep="$t/dep"; mkdir -p "$dep/a"
gt() { git -C "$dep" -c safe.directory='*' -c user.name=t -c user.email=t@t "$@"; }
arbre() { i=$(mktemp -u); GIT_INDEX_FILE=$i gt add -A; GIT_INDEX_FILE=$i gt write-tree; rm -f "$i"; }
gt init -q; echo '* text=auto eol=lf' > "$dep/.gitattributes"; echo un > "$dep/a/x.sh"; echo deux > "$dep/y.txt"; printf 'z\r\n' > "$dep/z.txt"; echo garde > "$dep/w.txt"; gt add -A; gt commit -qm 1
cr=$(printf '\r')
cas_miroir() {   # cas_miroir <miroir.sh>
  m=/tmp/miroir-essai-$$; rm -rf "$m"; echo un > "$dep/a/x.sh"; echo deux > "$dep/y.txt"; rm -f "$dep/neuf.txt"; printf 'z\r\n' > "$dep/z.txt"
  sh "$1" "$dep" "$(arbre)" "$m"
  echo z > "$dep/z.txt"; echo modifie > "$dep/a/x.sh"; rm "$dep/y.txt"; echo neuf > "$dep/neuf.txt"
  sh "$1" "$dep" "$(arbre)" "$m"
  [ "$(cat "$m/a/x.sh" 2>/dev/null)" = modifie ] || echo "modified file not copied again"
  [ -e "$m/y.txt" ] && echo "deleted file left in the mirror"
  [ "$(cat "$m/neuf.txt" 2>/dev/null)" = neuf ] || echo "untracked file missing"
  [ -d "$m/.git" ] || echo ".git missing from the mirror"
  [ -s "$m/z.txt" ] || echo "z.txt missing from the mirror"
  grep -q "$cr" "$m/z.txt" 2>/dev/null && echo "CRLF fixed in the repository, left in the mirror"
  rm -rf "$m"
}
f="$racine/tests/banc/miroir.sh"
[ -z "$(cas_miroir "$f")" ] && ok "mirror: exact state of the tree after full then incremental copy" || ko "mirror: $(cas_miroir "$f" | tr '\n' ';')"
sh "$f" "$dep" x /var/miroir-essai > /dev/null; [ $? = 2 ] && ok "mirror: destination outside memory refused" || ko "mirror: writes outside /dev/shm or /tmp"
grep -q '^sh tests/banc/miroir.sh "$PWD" "$ASSAY_TREE" /dev/shm/' "$racine/tests/banc/assay/statique.sh" && ok "bench: static checks read on the mirror" || ko "bench: checks read on /mnt/c (5.2 s for 5)"
sed '/--diff-filter=D /d' "$f" > "$t/saborde.sh"
[ -n "$(cas_miroir "$t/saborde.sh")" ] && ok "mirror guard seen red on a sabotage (deleted files kept)" || ko "mirror guard BLIND"
# A DAMAGED mirror (19/12/2026: files gone, marker kept) is copied again in full, never trusted by its marker.
cas_abime() {   # cas_abime <miroir.sh>: empty when a file gone from the mirror comes back on the next copy
  m=/tmp/miroir-abime-$$; rm -rf "$m"; echo un > "$dep/a/x.sh"
  sh "$1" "$dep" "$(arbre)" "$m" 2>/dev/null; rm -f "$m/w.txt"; echo autre > "$dep/a/x.sh"
  sh "$1" "$dep" "$(arbre)" "$m" 2>/dev/null
  [ -s "$m/w.txt" ] || echo "damaged mirror not copied again"
  rm -rf "$m"
}
[ -z "$(cas_abime "$f")" ] && ok "mirror: a damaged mirror is copied again in full" || ko "mirror: $(cas_abime "$f")"
sed '/mirror damaged/d' "$f" > "$t/abime.sh"
[ -n "$(cas_abime "$t/abime.sh")" ] && ok "mirror guard seen red on a sabotage (damaged mirror trusted)" || ko "mirror guard BLIND (damaged mirror)"
grep -v 'grep -rlI --exclude-dir=.git' "$f" > "$t/crlf.sh"
[ -n "$(cas_miroir "$t/crlf.sh")" ] && ok "mirror guard seen red on a fixed CRLF kept" || ko "mirror guard BLIND (CRLF)"
# The mirror measures the SAME tree as what it copies (22/12/2026: its two markers counted, the frozen copy was « not
# HEAD's », the 90 queued routes never left for GitHub).
cas_arbre() {   # cas_arbre <.gitignore>: empty when git measures the copied tree in the mirror
  m=/tmp/miroir-arbre-$$; rm -rf "$m"; cp "$1" "$dep/.gitignore"; voulu=$(arbre)
  sh "$f" "$dep" "$voulu" "$m" 2>/dev/null
  i=$(mktemp -u); GIT_INDEX_FILE=$i git -c safe.directory='*' -C "$m" add -A
  lu=$(GIT_INDEX_FILE=$i git -c safe.directory='*' -C "$m" write-tree); rm -f "$i" "$dep/.gitignore"; rm -rf "$m"
  [ -n "$lu" ] && [ "$lu" = "$voulu" ] || echo "the mirror measures another tree than the one it copies"
}
[ -z "$(cas_arbre "$racine/.gitignore")" ] && ok "mirror: git measures the copied tree in it" || ko "mirror: $(cas_arbre "$racine/.gitignore")"
grep -v 'miroir$' "$racine/.gitignore" > "$t/ignore-sab"
[ -n "$(cas_arbre "$t/ignore-sab")" ] && ok "mirror guard seen red on a sabotage (markers counted in the tree)" || ko "mirror guard BLIND (markers in the tree)"
# A LINKED WORKTREE mirrors like the main folder (18/12/2026): git must read the mirror (HEAD of the worktree).
cas_worktree() {   # cas_worktree <miroir.sh>: empty when git reads the mirror of a real linked worktree
  wt=$t/wt-$$; m=/tmp/miroir-wt-$$; rm -rf "$wt" "$m"
  gt worktree add -q --detach "$wt" HEAD 2>/dev/null || { echo "trial worktree not made"; return; }
  # A RELATIVE gitdir, as the pre-commit writes for a worktree made by Windows git (guard 177): the case that broke.
  printf 'gitdir: %s\n' "$(realpath --relative-to="$wt" "$(sed -n 's/^gitdir: //p' "$wt/.git")")" > "$wt/.git"
  sh "$1" "$wt" "$(git -C "$wt" -c safe.directory='*' rev-parse 'HEAD^{tree}')" "$m" > /dev/null
  [ "$(git -c safe.directory='*' -C "$m" rev-parse HEAD 2>/dev/null)" = "$(gt rev-parse HEAD)" ] || echo "git cannot read the mirror of a worktree"
  rm -rf "$m"; gt worktree remove --force "$wt" 2>/dev/null
}
[ -z "$(cas_worktree "$f")" ] && ok "mirror of a linked worktree readable by git" || ko "mirror: $(cas_worktree "$f")"
sed 's/^if \[ -f "\$r\/.git" \]; then$/if false; then/' "$f" > "$t/wt-sab.sh"
[ -n "$(cas_worktree "$t/wt-sab.sh")" ] && ok "worktree mirror seen red on a sabotage (.git linked as is)" || ko "worktree mirror guard BLIND"
# The step relays verifier.sh's `statique: ` line (the slow step's detail read by `detacher.sh etat`).
relaie() { grep -q "grep -E '^(ROUGE|statique: )'" "$1"; }
sed "s/|statique: )'/)'/" "$racine/tests/banc/assay/statique.sh" > "$t/stat-sab.sh"
relaie "$racine/tests/banc/assay/statique.sh" && grep -q 'statique: %d ms' "$racine/tests/verifier.sh" && ! relaie "$t/stat-sab.sh" \
  && ok "static step relays its time line (sabotage seen red)" || ko "static step drops the \`statique: \` line (or this guard is blind)"
rm -rf "$t"
exit $rouge
