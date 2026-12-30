# THE PROJECTS go to Linux and their Linux work comes back (outils/repliquer-projets.sh, 23/12/2026): the script is
# PLAYED on two throwaway homes, new clone, update, work on both sides, return. What it must never do: lose a commit,
# leave a hook path of Windows (dead guards in silence), bring a key file without the operator's yes, keep silent about
# what stays behind.
# couvre: outils/repliquer-projets.sh outils/repliquer.sh outils/passage-linux.sh
# sabotage: copy without git that keeps the project out ; hooks path left as Windows wrote it ; key file brought without the yes ; own commits overwritten ; uncommitted files kept silent ; tag of this side erased ; return that moves a branch of Windows ; disk of another account refused ; clone cut halfway taken for a finished one ; step removed from repliquer.sh ; one way missing from the hand-over ; the installer's copy kept in place of the owner's ; work done in it lost ; a file of the home written over ; commits left without a name ; the home's commits not brought back
. "$(dirname "$0")/commun.sh"
command -v git >/dev/null || { ko "git missing (paquets.txt: git)"; exit $rouge; }
s="$racine/outils/repliquer-projets.sh"
jouer() {   # jouer <repliquer-projets.sh>: defects, one name per line
  (
  h=$(mktemp -d); w=$h/w; l=$h/l; mkdir -p "$w/Desktop/pro/.githooks" "$w/Desktop/vide" "$w/Apps" "$l"
  printf '[safe]\n\tdirectory = *\n' > "$h/c"
  export HOME="$l" GIT_CONFIG_GLOBAL="$h/c" GIT_CONFIG_SYSTEM=/dev/null GIT_AUTHOR_NAME=a GIT_AUTHOR_EMAIL=a@example.com GIT_COMMITTER_NAME=a GIT_COMMITTER_EMAIL=a@example.com
  p=$w/Desktop/pro; q=$l/Desktop/pro
  git init -q -b master "$p"; git init -q "$w/Desktop/vide"
  git -C "$p" config core.hooksPath 'C:\Users\w\Desktop\pro\.githooks'
  printf '#!/bin/sh\n' > "$p/.githooks/pre-commit"; chmod +x "$p/.githooks/pre-commit"
  printf '.env\nbuild/\n' > "$p/.gitignore"; echo 1 > "$p/f"; git -C "$p" add -A; git -C "$p" commit -q -m one
  git -C "$p" branch side; git -C "$p" tag t1
  echo key > "$p/.env"; mkdir "$p/build"; echo big > "$p/build/out"; echo draft > "$p/draft"
  git -C "$p" worktree add -q "$w/Desktop/linked" -b linked >/dev/null 2>&1
  # Windows' disk belongs to another account than the one that reads it (only root can lay that out here).
  [ "$(id -u)" != 0 ] || chown -R 65534 "$w"
  o=$(sh "$1" "$w" 'C:\Users\w' 2>&1) || echo "first pass failed: $o"
  [ "$(cat "$q/f" 2>/dev/null)" = 1 ] || { echo "files not brought"; rm -rf "$h"; exit 0; }
  [ -z "$(git -C "$q" status --porcelain 2>&1)" ] || echo "new clone not clean"
  [ "$(git -C "$q" config core.hooksPath)" = "$q/.githooks" ] || echo "hooks path dead"
  git -C "$q" rev-parse -q --verify side >/dev/null || echo "second branch not brought"
  [ ! -e "$q/.env" ] || echo "key file without the yes"
  [ ! -e "$q/build" ] || echo "build output brought"
  has "$o" '1 uncommitted file(s)' || echo "uncommitted files kept silent"
  has "$o" 'linked copy' || echo "linked copy kept silent"
  has "$o" 'no commit yet' || echo "empty repository kept silent"
  # Work on both sides: master forward on Windows, side moved under Linux, a tag of Linux.
  echo 2 > "$p/f"; git -C "$p" commit -q -a -m two
  git -C "$q" tag mine; git -C "$q" checkout -q side; echo linux > "$q/l"; git -C "$q" add l; git -C "$q" commit -q -m mine --no-verify
  own=$(git -C "$q" rev-parse side); git -C "$q" checkout -q master
  git -C "$q" config core.hooksPath 'C:\Users\w\Desktop\pro\.githooks'   # an old copy
  o=$(sh "$1" --avec-secrets "$w" 'C:\Users\w' 2>&1) || echo "update failed: $o"
  [ "$(git -C "$q" config core.hooksPath)" = "$q/.githooks" ] || echo "old copy with dead hooks"
  [ "$(cat "$q/f")" = 2 ] || echo "update not brought"
  [ "$(git -C "$q" rev-parse side)" = "$own" ] || echo "own commit lost"
  git -C "$q" rev-parse -q --verify refs/tags/mine >/dev/null || echo "own tag erased"
  [ "$(stat -c %a "$q/.env" 2>/dev/null)" = 600 ] || echo "key file not brought with the yes, or readable by others"
  # Diverged: both kept, said.
  echo 3 > "$p/f"; git -C "$p" commit -q -a -m three; echo 4 > "$q/g"; git -C "$q" add g; git -C "$q" commit -q -m four --no-verify
  own=$(git -C "$q" rev-parse master); o=$(sh "$1" "$w" 'C:\Users\w' 2>&1)
  [ "$(git -C "$q" rev-parse master)" = "$own" ] && has "$o" 'commits on both sides of master' || echo "diverged branch lost or silent"
  # Cut halfway at its first arrival: made again whole.
  c=$l/Desktop/cut; git clone -q "$p" "$w/Desktop/cut"; git init -q "$c"; : > "$c/.git/being-brought"
  sh "$1" "$w" 'C:\Users\w' >/dev/null 2>&1; [ -f "$c/f" ] && [ -z "$(git -C "$c" status --porcelain 2>&1)" ] || echo "half clone kept"
  # An older copy without git does not keep the project out, and nothing of it is lost.
  c=$l/Desktop/late; git clone -q "$p" "$w/Desktop/late"; mkdir "$c"; echo kept > "$c/old"
  o=$(sh "$1" "$w" 'C:\Users\w' 2>&1)
  [ -f "$c/f" ] && [ "$(cat "$c.without-git/old" 2>/dev/null)" = kept ] && has "$o" 'set aside in late.without-git' || echo "copy without git keeps the project out, or is lost"
  # The installer's copy, on a history of its own: it gives way untouched, never once somebody worked in it.
  for c in given worked; do
    git clone -q "$p" "$w/Desktop/$c"; git init -q -b master "$l/Desktop/$c"; echo key > "$l/Desktop/$c/f"; echo key > "$l/Desktop/$c/only"
    git -C "$l/Desktop/$c" add -A; git -C "$l/Desktop/$c" commit -q -m key; git -C "$l/Desktop/$c" config coquille.delivered "$(git -C "$l/Desktop/$c" rev-parse HEAD)"
  done
  c=$l/Desktop/worked; echo work > "$c/f"; git -C "$c" commit -q -a -m work; own2=$(git -C "$c" rev-parse HEAD)
  sh "$1" "$w" 'C:\Users\w' >/dev/null 2>&1
  [ "$(git -C "$c" rev-parse HEAD)" = "$own2" ] || echo "work done in the delivered copy lost"
  c=$l/Desktop/given; [ "$(git -C "$c" rev-parse HEAD)" = "$(git -C "$w/Desktop/given" rev-parse HEAD)" ] && [ ! -e "$c/only" ] && [ -z "$(git -C "$c" status --porcelain 2>&1)" ] || echo "delivered copy kept in place of the owner's"
  # The home itself: its history arrives over files the copy already laid; none is written over, the missing ones come.
  git init -q -b master "$w"; mkdir -p "$w/.claude" "$w/.githooks" "$l/.claude"
  printf 'C:/Users/w\n' > "$w/.claude/settings"; printf 'rule\n' > "$w/.claude/rule"; echo tool > "$w/tool"; echo gone > "$w/gone"
  printf '#!/bin/sh\n' > "$w/.githooks/pre-commit"; chmod +x "$w/.githooks/pre-commit"
  git -C "$w" add .claude .githooks tool gone; git -C "$w" commit -q -m rules; rm "$w/gone"
  git -C "$w" config core.hooksPath 'C:\Users\w\.githooks'; git config -f "$w/.gitconfig" user.name w; git config -f "$w/.gitconfig" user.email w@example.com
  git config -f "$l/.gitconfig" user.email mine@example.com
  echo "$l" > "$l/.claude/settings"; printf 'rule\r\n' > "$l/.claude/rule"; echo own > "$l/own"
  o=$(sh "$1" --avec-secrets --maison "$w" 'C:\Users\w' 2>&1) || echo "home failed: $o"
  [ "$(cat "$l/.claude/settings")" = "$l" ] && [ "$(cat "$l/own")" = own ] && [ -f "$q/f" ] || echo "file of the home written over"
  [ "$(git -C "$l" rev-parse HEAD 2>&1)" = "$(git -C "$w" rev-parse HEAD)" ] || echo "home history not brought"
  [ -x "$l/.githooks/pre-commit" ] && [ -f "$l/tool" ] && [ ! -e "$l/gone" ] && [ "$(git -C "$l" config core.hooksPath)" = "$l/.githooks" ] || echo "home guards dead, or a removed file back"
  [ "$(git -C "$l" status --porcelain --untracked-files=no | tr '\n' ,)" = ' M .claude/settings, D gone,' ] || echo "home shown as changed by its copy"
  [ "$(git config -f "$l/.gitconfig" user.name)-$(git config -f "$l/.gitconfig" user.email)" = w-mine@example.com ] || echo "commits left without a name, or ours replaced"
  # Again, once Windows went on: the branch moves forward, the files here still wait for the copy.
  echo more > "$w/more"; git -C "$w" add more; git -C "$w" commit -q -m more --no-verify
  sh "$1" --maison "$w" 'C:\Users\w' >/dev/null 2>&1
  [ "$(git -C "$l" rev-parse HEAD)" = "$(git -C "$w" rev-parse HEAD)" ] && [ "$(cat "$l/.claude/settings")" = "$l" ] || echo "home not moved forward, or file of the home written over"
  git -C "$l" commit -q -m here --no-verify .claude/settings; ownh=$(git -C "$l" rev-parse HEAD)
  # The way back: Windows' branches do not move, the Linux commits are there and said.
  loin=$(git -C "$p" rev-parse master); o=$(sh "$1" --retour "$l" "$w" 2>&1) || echo "return failed: $o"
  [ "$(git -C "$p" rev-parse master)" = "$loin" ] || echo "return moved a branch of Windows"
  [ "$(git -C "$p" rev-parse -q --verify refs/remotes/linux/master)" = "$own" ] && has "$o" 'made under Linux on master' || echo "Linux commits not brought back, or silent"
  [ "$(git -C "$w" rev-parse -q --verify refs/remotes/linux/master)" = "$ownh" ] && [ "$(cat "$w/.claude/settings")" = C:/Users/w ] || echo "home commits not brought back"
  rm -rf "$h"
  )
}
k=$(memo_cle "$s" "$racine/outils/repliquer.sh" "$racine/outils/passage-linux.sh")-$(git --version | sha256sum | cut -c1-16)-$(id -u)
if memo_lire 215-projets "$k" > /dev/null; then ok "projects: kept verdict (same script, same git)"; exit $rouge; fi
d=$(jouer "$s")
[ -z "$d" ] && ok "projects brought, updated and given back, no commit lost" || ko "projects: $(echo "$d" | tr '\n' ';')"
j=$(mktemp -d)
sab() {   # sab <n> <defect expected> <sed expression>
  sed "$3" "$s" > "$j/$1.sh"
  [ "$(sha256sum < "$j/$1.sh")" != "$(sha256sum < "$s")" ] || { echo "$2 (sabotage changes nothing)" > "$j/$1.v"; return; }
  has "$(jouer "$j/$1.sh")" "$2" || echo "$2" > "$j/$1.v"
}
sab 1 'hooks path dead' 's/v=$but${v2#"$win"}/:/' &
sab 2 'key file without the yes' 's/\[ -z "$secrets" \] || \[ "$r" = . \] || cles/cles/' &
sab 3 'own commit lost' 's/elif g -C "$1" merge-base --is-ancestor "$loin" "refs\/heads\/$b"; then/elif g -C "$1" update-ref "refs\/heads\/$b" "$loin"; then/' &
sab 4 'uncommitted files kept silent' 's/else u=$(non_commis "$s")/else u=0/' &
sab 5 'own tag erased' 's/fetch -q --no-tags --update-shallow "$s" "refs\/tags/fetch -q --prune --no-tags --update-shallow "$s" "refs\/tags/' &
sab 6 'return moved a branch of Windows' 's/^    elif \[ -n "$retour" \]; then/    elif [ -n "$retour" ] \&\& g -C "$1" update-ref "refs\/heads\/$b" "$loin"; then/' &
sab 9 'old copy with dead hooks' 's/if \[ -z "$neuf$retour" \]; then/if false; then/' &
sab 10 'copy without git keeps the project out' 's/^      mv "$d" "$d.without-git" .*/      return 0/' &
sab 8 'half clone kept' 's/if \[ -f "$marque" \]/if false/' &
sab 11 "delivered copy kept" 's/\[ -z "$neuf$retour" \] && livre "$d"/false/' &
sab 12 "work done in the delivered copy lost" 's/ && \[ "$l" = "$(g -C "$1" rev-parse HEAD)" \]//' &
sab 13 "file of the home written over" 's/^  g -C "$2" reset -q$/  g -C "$2" reset -q --hard/' &
sab 14 "commits left without a name" 's/^  identite "$src"; projet/  projet/' &
sab 15 "home commits not brought back" "s/|| printf '[.].0'/|| :/" &
[ "$(id -u)" != 0 ] || sab 7 "first pass failed" 's/directory = [*]/directory = nowhere/' &
wait
a=$(cat "$j"/*.v 2>/dev/null | tr '\n' ';'); rm -rf "$j"
[ -z "$a" ] && ok "projects guard seen red on its sabotages" || ko "projects guard BLIND: $a"
appelle "$racine/outils/repliquer.sh" 'repliquer-projets[.]sh' && ok "repliquer.sh brings the projects" || ko "repliquer.sh no longer brings the projects"
avant "$racine/outils/repliquer.sh" '^echo "3/6' 'repliquer-projets[.]sh" --maison' && ok "repliquer.sh brings the home's history, after its files" || ko "repliquer.sh: the home's history no longer follows its files"
avant "$racine/outils/passage-linux.sh" '^projets --retour' '^projets --existants' && ok "hand-over: the Linux commits go back first, then the projects move forward" || ko "passage-linux.sh: the projects no longer travel both ways, the return first"
[ "$rouge" = 0 ] && memo_garder 215-projets "$k" vert
exit $rouge
