# A CHECKOUT'S GIT STATE IS ASKED, NEVER WRITTEN `<root>/.git/...` (17/12/2026: assay's mutants copy has a `.git`
# FILE pointing at the real one; vm_coquille.sh wrote `.git/banc/programme-vm` under it, « Not a directory », no mutant
# of the coquille ever placed in the VM). Every script asks `etat_git <root>` (coquille/outils/lieux.sh). Judged: no
# code line of a tracked .sh outside lieux.sh and the guards names `.git/banc` or `.git/assay`; etat_git EXECUTED on a
# folder `.git` (answered without git) and on a `.git` FILE of a real worktree (git's common folder).
# couvre: *.sh coquille/outils/lieux.sh .gitignore
# sabotage: a .git/banc path written in a script ; etat_git answers <root>/.git for a .git file
. "$(dirname "$0")/commun.sh"
cherche() {   # cherche <folder>: code lines naming .git/banc or .git/assay (comments ignored)
  (cd "$1" && git ls-files -co --exclude-standard '*.sh' 2>/dev/null || find . -name '*.sh' | sed 's|^\./||') \
    | grep -v -e '^tests/statique/' -e '^coquille/outils/lieux\.sh$' \
    | (cd "$1" && xargs -r grep -nE '\.git/(banc|assay)' 2>/dev/null) | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#'
}
juge_fn() {   # juge_fn <lieux.sh>: one line per defect of etat_git
  t=$(mktemp -d); ( . "$1" >/dev/null 2>&1; mkdir -p "$t/d/.git"; [ "$(etat_git "$t/d")" = "$t/d/.git" ] || echo "a .git folder: not answered as itself"
    git init -q "$t/m" 2>/dev/null && git -C "$t/m" -c user.email=a@b -c user.name=a commit -q --allow-empty -m x 2>/dev/null \
      && git -C "$t/m" worktree add -q "$t/w" 2>/dev/null
    [ -f "$t/w/.git" ] || echo "could not build a worktree to judge"
    r=$(etat_git "$t/w"); [ "$r" = "$(cd "$t/m/.git" && pwd)" ] || echo "a .git FILE: answered « $r », not the real common folder" )
  rm -rf "$t"
}
v=$(cherche "$racine"); [ -z "$v" ] && ok "no script writes <root>/.git/banc or .git/assay" || ko "git state written by hand (ask etat_git, lieux.sh): $(echo "$v" | head -3 | tr '\n' ' ')"
v=$(juge_fn "$racine/coquille/outils/lieux.sh"); [ -z "$v" ] && ok "etat_git answers a .git folder and a .git file" || ko "etat_git: $v"
# Sabotages
t=$(mktemp -d); mkdir -p "$t/x"; printf 'echo a > "$r/.git/banc/z"\n' > "$t/x/s.sh"
[ -n "$(cherche "$t")" ] && a=1 || a=0
sed 's/^  if \[ -d "\${1:-\.}\/\.git" \]; then/  if true; then/' "$racine/coquille/outils/lieux.sh" > "$t/l.sh"
[ -n "$(juge_fn "$t/l.sh")" ] && b=1 || b=0; rm -rf "$t"
[ "$a" = 1 ] && [ "$b" = 1 ] && ok "guard seen red on its two sabotages" || ko "guard BLIND (hand-written path $a, .git file answered as a folder $b)"
exit $rouge
