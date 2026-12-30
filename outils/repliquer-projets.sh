#!/bin/sh
# THE PROJECTS follow their owner from Windows to this Linux, and the work done here goes back (operator, 23/12/2026:
# « really work with our real workspace »; until then repliquer.sh brought Claude and its tools, never the projects).
# Usage: sh outils/repliquer-projets.sh [--avec-secrets] [--existants] <Windows home, mounted> <Windows home, as written>
#          every git repository of its Desktop and Apps, into the same place of $HOME. Replayable: again = update.
#          --existants: only the ones already here (hand-over: quick, the disk is lent for seconds).
#        sh outils/repliquer-projets.sh --retour <Linux home, mounted> <Windows home, mounted>
#          the commits made under Linux, laid in Windows' repositories under linux/<branch>. No working file touched.
#        sh outils/repliquer-projets.sh --maison <Windows home, mounted> <Windows home, as written>
#          the home ITSELF when it is a repository (29/12/2026: rules, docs and hooks are kept there; without it a rule
#          changed under Linux had no history and its commit guards never ran), and the name commits are signed with.
#          🛑 AFTER the copy of repliquer.sh: git brings the history, the copy brings the files (paths rewritten). A file
#          already here is NEVER written over; a tracked one the copy did not take is laid if Windows still has it.
# 🛑 Repositories are FOUND (a `.git` folder), never listed: a project created tomorrow follows by itself.
# 🛑 Through git ONLY, never a copy of the folder: measured on 23/12, 53 repositories = 32 GB of folders (ignored
#    renders, models, build outputs, Windows venvs) for about 3 GB of history and sources.
# 🛑 A commit is NEVER lost: a branch only moves forward (fast-forward). Commits on both sides = both kept, the other
#    side readable under windows/<branch> or linux/<branch>, said by name. Never a merge, never a reset of an old clone.
#    Only a copy the INSTALLER delivered (coquille.delivered = its commit, nothing changed since) gives way: the key's one
#    has a neutral history of one commit, and its owner found it in place of their own (27/12/2026).
# 🛑 What does not travel is SAID: uncommitted files, linked copies (worktrees), submodules, a setting naming a Windows path.
# Guard: tests/statique/215-repliquer-projets.sh (played both ways on throwaway homes).
set -eu
secrets=; existants=; retour=; maison=; un=; suivi=${PROJETS_SUIVI:-}
while :; do case ${1:-} in
  --avec-secrets) secrets=1;; --existants) existants=1;; --retour) retour=1;; --maison) maison=1;; --un) un=$2; shift;; *) break;;
esac; shift; done
src=${1:?"home the projects come from (mounted)"}; vers=${2:?"home they go to (--retour), or the Windows home as written (C:/Users/name)"}
[ -d "$src" ] || { echo "REFUSED: $src not found"; exit 2; }
command -v git >/dev/null || { echo "REFUSED: git missing (paquets.txt: git)"; exit 2; }
if [ -n "$retour" ]; then cote=linux; but=$vers; [ -d "$but" ] || { echo "REFUSED: $but not found"; exit 2; }
else cote=windows; but=${HOME:-$(getent passwd "$(id -u)" | cut -d: -f6)}; win=$(printf %s "$vers" | tr '\\' /); fi

# gc.auto=0, maintenance.auto=false: a detached `git gc` would keep a lent disk busy (measured 08/12, passage-linux.sh).
# 🛑 safe.directory by a FILE, never by -c: a fetch starts git again in the source, which drops the -c settings, and a
#    disk owned by another account was then refused (« dubious ownership »).
reglage=$(mktemp); trap 's=$?; set +e; rm -f "$reglage"; exit $s' EXIT
printf '[safe]\n\tdirectory = *\n' > "$reglage"; export GIT_CONFIG_GLOBAL="$reglage"
g() { git -c gc.auto=0 -c maintenance.auto=false "$@"; }
dire() { case $r in .) echo "  home: $*";; *) echo "  $r: $*";; esac; }

# Uncommitted files of the side we come from. checkStat=minimal and trustctime=false: size and date are enough, so git
# does not read every file again because the inode numbers differ between Windows' view and ours. The disk may be read-only.
non_commis() {
  if [ -n "$retour" ]; then crlf=false; else crlf=true; fi
  case $r in .) crlf=input; neufs_aussi=no;; *) neufs_aussi=normal;; esac   # a home is full of files that are no project
  GIT_OPTIONAL_LOCKS=0 g -C "$1" -c core.checkStat=minimal -c core.trustctime=false -c core.fileMode=false -c core.symlinks=false \
    -c core.autocrlf=$crlf -c core.safecrlf=false status --porcelain --untracked-files=$neufs_aussi 2>/dev/null | grep -c . || true
}

# The settings a clone does not carry, hooks first: without core.hooksPath every guard of the project is dead IN SILENCE.
reglages() {   # reglages <source repository> <new clone>
  g config -f "$1/.git/config" --list | while IFS= read -r l; do
    k=${l%%=*}; v=${l#*=}
    case $k in core.hookspath) ;; core.*|extensions.*|credential.*|safe.*) continue;; esac
    v2=$(printf %s "$v" | tr '\\' /)
    case $v2 in
      "$win"|"$win"/*) v=$but${v2#"$win"};;
      [A-Za-z]:/*) dire "setting $k names a Windows folder, left out"; continue;;
      *://*:*@*) [ -n "$secrets" ] || { dire "setting $k carries a password, left out (--avec-secrets)"; continue; };;
    esac
    g -C "$2" config --add "$k" "$v"
  done
}

# Key files git ignores (same names as repliquer.sh): only with the operator's yes, readable by their owner alone.
cles() {   # cles <source repository> <clone>
  g -C "$1" ls-files -oi --exclude-standard --directory | while IFS= read -r f; do
    case ${f##*/} in .env|*.env|.secrets.json|token*.json|credentials*.json) ;; *) continue;; esac
    [ ! -e "$2/$f" ] || [ "$1/$f" -nt "$2/$f" ] || continue
    install -D -m 600 "$1/$f" "$2/$f"
  done
}

branches() {   # branches <clone>: each branch moves forward, or says why it does not
  ici=$(g -C "$1" symbolic-ref -q --short HEAD || true)
  g -C "$1" for-each-ref --format='%(refname:lstrip=3)' "refs/remotes/$cote" | while IFS= read -r b; do
    loin=refs/remotes/$cote/$b
    if ! g -C "$1" rev-parse -q --verify "refs/heads/$b" >/dev/null; then
      [ -n "$retour" ] && dire "branch $b made under Linux: here as $cote/$b"
      [ -n "$retour" ] || g -C "$1" update-ref "refs/heads/$b" "$loin"
    elif g -C "$1" merge-base --is-ancestor "$loin" "refs/heads/$b"; then
      k=$(g -C "$1" rev-list --count "$loin..refs/heads/$b")
      [ -n "$retour" ] || [ "$k" = 0 ] || dire "$k commit(s) of its own on $b, kept"
    elif [ -n "$retour" ]; then
      dire "$(g -C "$1" rev-list --count "refs/heads/$b..$loin") commit(s) made under Linux on $b: git merge $cote/$b"
    elif ! g -C "$1" merge-base --is-ancestor "refs/heads/$b" "$loin"; then
      dire "commits on both sides of $b, both kept: git merge $cote/$b"
    elif [ "$b" = "$ici" ] && [ "$r" = . ]; then g -C "$1" reset -q "$loin"
    elif [ "$b" = "$ici" ]; then
      g -C "$1" merge -q --ff-only "$loin" >/dev/null 2>&1 || dire "$b not moved forward: uncommitted files here are in the way"
    else g -C "$1" update-ref "refs/heads/$b" "$loin"; fi
  done
}

# livre <clone> <source>: the clone is as the installer delivered it, on a history the source does not know.
livre() {
  l=$(g -C "$1" config --local coquille.delivered) && [ "$l" = "$(g -C "$1" rev-parse HEAD)" ] && ! g -C "$1" merge-base --is-ancestor HEAD "refs/$cote/HEAD" &&
    [ -z "$(g -C "$1" status --porcelain --untracked-files=no)" ] && [ "$(g -C "$1" for-each-ref refs/heads | grep -c .)" = 1 ]
}

# The home's files: those the copy did not take, from git, when Windows still has them. checkout-index never writes over.
poser_maison() {   # poser_maison <Windows home> <home>
  # Its files were copied from Windows' disk: neither their rights nor their line ends are a change.
  g -C "$2" config core.fileMode false; g -C "$2" config core.autocrlf input
  g -C "$2" reset -q
  g -C "$2" ls-files -d | while IFS= read -r f; do [ ! -e "$1/$f" ] || printf '%s\n' "$f"; done | g -C "$2" checkout-index -q --stdin
}

# The name commits are signed with lives in ~/.gitconfig, which names Windows' programs too: these keys alone, never over ours.
identite() {   # identite <Windows home>
  [ -f "$1/.gitconfig" ] || return 0
  for k in user.name user.email init.defaultbranch; do
    v=$(git config -f "$1/.gitconfig" --get "$k") || continue
    env -u GIT_CONFIG_GLOBAL git config --global --get "$k" >/dev/null || env -u GIT_CONFIG_GLOBAL git config --global "$k" "$v"
  done
}

projet() {   # projet <path under the home>: one repository, from its fetch to what it left behind
  r=$1; s=$src/$r; d=$but/$r
  if [ -f "$s/.git" ]; then [ -n "$existants$retour" ] || dire "linked copy of another repository, not brought (its branches are)"; return 0; fi
  [ -d "$s/.git" ] || return 0
  if ! e=$(g -C "$s" rev-parse --git-dir 2>&1); then echo failed >> "$suivi"; dire "FAILED, git cannot read it: $(printf %s "$e" | head -n 1)"; return 0; fi
  if ! tete=$(g -C "$s" rev-parse -q --verify HEAD 2>/dev/null); then dire "no commit yet, not brought"; return 0; fi
  neuf=
  # A clone cut halfway (power, disk full) carries this mark: it is made again from the start, never taken for a finished one.
  marque=$d/.git/being-brought
  if [ -f "$marque" ]; then rm -rf "${d:?}/.git"; g init -q "$d"; : > "$marque"; neuf=1
  elif [ ! -d "$d/.git" ]; then
    if [ -n "$retour" ]; then dire "exists only under Linux, NOT brought back: clone it by hand"; return 0; fi
    [ -z "$existants" ] || return 0
    # An older hand-over copied some projects WITHOUT their git (seen on 23/12/2026): such a copy would keep
    # the project itself out for good. It is set aside whole, never erased; a second one is left to the operator.
    if [ "$r" != . ] && [ -e "$d" ] && [ -n "$(ls -A "$d")" ]; then
      if [ -e "$d.without-git" ]; then dire "a folder without git is already there, left as it is"; return 0; fi
      mv "$d" "$d.without-git" && dire "a copy without git was there: set aside in $(basename "$d").without-git"
    fi
    g init -q "$d"; : > "$marque"; neuf=1
  fi
  # The work that comes from the other side, under its own name: nothing here moves yet. A new clone also takes what the
  # source knew of its own remotes (origin/…): its first `git status` is right without the network.
  # 🛑 --prune sees the branches ALONE: with the tags in the same call it would erase a tag created on this side.
  if ! e=$(g -C "$d" fetch -q --no-tags --prune --update-shallow "$s" "+refs/heads/*:refs/remotes/$cote/*" "+HEAD:refs/$cote/HEAD" 2>&1); then
    echo failed >> "$suivi"; dire "FAILED: $(printf %s "$e" | tail -n 1)"
    [ -z "$neuf" ] || rm -rf "${d:?}/.git"
    return 0
  fi
  [ -z "$neuf" ] || g -C "$d" fetch -q --no-tags --update-shallow "$s" "+refs/remotes/*:refs/remotes/*" 2>/dev/null || dire "what it knew of its remotes not brought"
  g -C "$d" fetch -q --no-tags --update-shallow "$s" "refs/tags/*:refs/tags/*" 2>/dev/null || dire "a tag differs on the two sides, the one here kept"
  if [ -z "$neuf$retour" ] && livre "$d"; then
    # Replaced file by file, never emptied: the first startup is running from this very folder.
    b=$(g -C "$s" symbolic-ref -q HEAD || echo refs/heads/master); a=$(g -C "$d" symbolic-ref -q HEAD || true)
    g -C "$d" reset -q --hard "refs/$cote/HEAD"; g -C "$d" update-ref "$b" HEAD; g -C "$d" symbolic-ref HEAD "$b"
    [ -z "$a" ] || [ "$a" = "$b" ] || g -C "$d" update-ref -d "$a"
    ! g -C "$d" remote | grep -qx origin || g -C "$d" remote remove origin
    g -C "$d" config --local --unset coquille.delivered; reglages "$s" "$d"; dire "the installer's copy gave way to yours"
  fi
  branches "$d"
  if [ -n "$neuf" ]; then
    reglages "$s" "$d"
    # A clone made two lines above: nothing of anyone's to lose, HEAD is laid where the source has it, then the files.
    if b=$(g -C "$s" symbolic-ref -q HEAD); then g -C "$d" symbolic-ref HEAD "$b"; else g -C "$d" update-ref --no-deref HEAD "$tete"; fi
    if [ "$r" = . ]; then poser_maison "$s" "$d"; else g -C "$d" reset -q --hard; fi
    rm -f "$marque"
    [ ! -f "$d/.gitmodules" ] || dire "submodules not brought: git submodule update --init"
    h=$(g -C "$d" config core.hooksPath || true)
    case $h in ''|/*) ;; *) h=$d/$h;; esac
    if [ -n "$h" ] && [ ! -d "$h" ]; then dire "its hooks are built by npm ci: run it before the first commit"
    elif [ -n "$h" ]; then for f in "$h"/pre-commit "$h"/pre-push; do [ ! -f "$f" ] || [ -x "$f" ] || dire "$(basename "$f") is not executable: DEAD guard under Linux"; done; fi
  fi
  # Copies made before 23/12 came with Windows' own settings file: hooks path in C:\, every guard of the project dead.
  if [ -z "$neuf$retour" ]; then
    h=$(g -C "$d" config --local core.hooksPath | tr '\\' / || true)
    case $h in "$win"/*) g -C "$d" config --local core.hooksPath "$but${h#"$win"}"; dire "hooks path of an old copy repaired";; esac
  fi
  [ -z "$secrets" ] || [ "$r" = . ] || cles "$s" "$d"
  ! g -C "$s" rev-parse -q --verify refs/stash >/dev/null || dire "work set aside (git stash) stayed on the other side"
  # Reading the state of every file is the long part: not while the disk is only lent (hand-over).
  if [ -n "$existants$maison" ]; then u=0; else u=$(non_commis "$s"); fi; [ "$u" = 0 ] || dire "$u uncommitted file(s) stayed on the other side"
  if [ -n "$neuf" ]; then echo new; else echo old; fi >> "$suivi"
}

# One project per process, as many at a time as there are cores: they share nothing, and the time goes to reading small
# files one by one (measured on 23/12 through WSL's bridge: 5 minutes for a third of them, one after the other). Each
# speaks once, at its end.
if [ -n "$un" ]; then
  set +e; o=$(set -e; projet "$un" 2>&1); c=$?
  [ "$c" = 0 ] || { echo failed >> "$suivi"; o="$o
  $un: FAILED, stopped halfway: play this again"; }
  [ -z "$o" ] || printf '%s\n' "$o"
  exit 0
fi
if [ -n "$maison" ]; then
  suivi=$(mktemp); trap 's=$?; set +e; rm -f "$reglage" "$suivi"; exit $s' EXIT
  identite "$src"; projet .
  ! grep -q failed "$suivi" || exit 4
  exit 0
fi
PROJETS_SUIVI=$(mktemp); export PROJETS_SUIVI; suivi=$PROJETS_SUIVI
trap 's=$?; set +e; rm -f "$reglage" "$suivi"; exit $s' EXIT
o=; [ -z "$secrets" ] || o="$o --avec-secrets"; [ -z "$existants" ] || o="$o --existants"; [ -z "$retour" ] || o="$o --retour"
# From a copy: this script's own folder may be replaced on the way (livre).
moi=$(mktemp); cat "$0" > "$moi"; trap 's=$?; set +e; rm -f "$reglage" "$suivi" "$moi"; exit $s' EXIT
# shellcheck disable=SC2086
{ [ -z "$retour" ] || [ ! -d "$src/.git" ] || printf '.\0'
  for s in "$src"/Desktop/* "$src"/Apps/*; do [ ! -e "$s/.git" ] || printf '%s\0' "${s#"$src"/}"; done; } |
  xargs -0 -r -P "$(nproc)" -I '{}' sh "$moi" $o --un '{}' "$src" "$vers"
n=$(grep -cE 'new|old' "$suivi" || true); neufs=$(grep -c new "$suivi" || true); rates=$(grep -c failed "$suivi" || true)
if [ -n "$retour" ]; then echo "PROJECTS BACK: $n repositories read, $rates failed"
else echo "PROJECTS: $n repositories up to date ($neufs new), $rates failed"; fi
[ "$rates" = 0 ] || exit 4
