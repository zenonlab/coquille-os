#!/bin/sh
# PUBLIC COPY of the OS on GitHub, zenonlab/coquille-os (operator, 21/12/2026: « no personal data in the OS, then put
# it on GitHub, free »). It exists so a bench step can run on GitHub's machines (assay C36 `remote`): KVM measured
# usable there on 21/12, absent on the dev server.
# What leaves: the tree of HEAD MINUS every path of publication-privee.txt, as ONE commit on top of the public main,
# author Zenon Lab. The working history (author, dates, messages) NEVER leaves: like `stack publish`.
# 🛑 A listed path missing from HEAD = REFUSED (a dead line protects nothing, a renamed private file would leak).
# 🛑 The excluded paths are checked ABSENT from the tree sent, after it is built, never assumed.
# 🛑 The token travels in the environment only (GIT_CONFIG_* header), never in a command line (visible to every
#    process) nor in a remote URL (written to .git/config). Never --force: the public main only moves forward.
# Usage: COQUILLE_OS_ZENONLAB_PAT=… sh outils/publier-public.sh <message file> [--arbre]
#   --arbre: build and check the public tree, print its id, send nothing.
set -eu
cd "$(dirname "$0")/.."
refus() { echo "REFUSED: $*" >&2; exit 2; }
message=${1:?"message file (English, no personal data)"}; seul_arbre=""; [ "${2:-}" = "--arbre" ] && seul_arbre=1
[ -s "$message" ] || refus "message file $message is empty or missing"
liste=publication-privee.txt
[ -s "$liste" ] || refus "$liste is missing: without it every private file would leave"
prives=$(sed -e 's/#.*//' -e 's/[[:space:]].*//' "$liste" | grep -v '^$' || true)
[ -n "$prives" ] || refus "$liste lists nothing"
for p in $prives; do
  git cat-file -e "HEAD:$p" 2>/dev/null || refus "$liste names $p, absent from HEAD: remove the dead line, or name the file's new path"
done
index=$(mktemp); trap 's=$?; set +e; rm -f "$index"; exit $s' EXIT
GIT_INDEX_FILE=$index git read-tree HEAD
for p in $prives; do GIT_INDEX_FILE=$index git rm -q --cached -- "$p"; done
arbre=$(GIT_INDEX_FILE=$index git write-tree)
for p in $prives; do
  git cat-file -e "$arbre:$p" 2>/dev/null && refus "$p is still in the public tree $arbre"
done
# Names of private projects (27/12/2026: twelve public files named some): the tree sent is searched whole, contents and paths.
noms=noms-prives.txt; [ -s "$noms" ] || refus "$noms is missing: a private project's name could leave unseen"
motifs=$(sed 's/#.*//' "$noms" | grep -v '^[[:space:]]*$' || true); [ -n "$motifs" ] || refus "$noms lists nothing"
code=0; cites=$(git grep -ilwF -e "$motifs" "$arbre") || code=$?
[ "$code" -le 1 ] || refus "the public tree could not be searched for private names (git grep: $code)"
chemins=$(git ls-tree -r --name-only "$arbre") || refus "the public tree could not be listed"
cites="$cites$(echo "$chemins" | MOTIFS=$motifs awk 'BEGIN { n = split(tolower(ENVIRON["MOTIFS"]), m, "\n") } { for (i = 1; i <= n; i++) if (index(tolower($0), m[i])) { print " " $0; next } }')"
[ -z "$cites" ] || refus "a private project is named in: $(echo $cites | sed "s/$arbre://g")"
if [ -n "$seul_arbre" ]; then echo "public tree: $arbre (without: $(echo $prives))"; exit 0; fi
: "${COQUILLE_OS_ZENONLAB_PAT:?REFUSED: COQUILLE_OS_ZENONLAB_PAT is not set (secrets/github-zenonlab-coquille-os.env)}"
: "${COQUILLE_OS_AUTHOR_EMAIL:?REFUSED: COQUILLE_OS_AUTHOR_EMAIL is not set (same secrets file: the public author, never written here)}"
url=https://github.com/zenonlab/coquille-os.git
entete=$(printf 'x-access-token:%s' "$COQUILLE_OS_ZENONLAB_PAT" | base64 | tr -d '\n')
export GIT_TERMINAL_PROMPT=0 GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=http.https://github.com/.extraheader \
  GIT_CONFIG_VALUE_0="AUTHORIZATION: basic $entete"
parent=""
if git ls-remote --exit-code -q "$url" refs/heads/main > /dev/null 2>&1; then
  git fetch -q "$url" main
  parent=$(git rev-parse FETCH_HEAD)
  # `public commit:` = the commit that holds this tree (tests/ci/distant.sh makes its run check out exactly that one).
  [ "$(git rev-parse "$parent^{tree}")" = "$arbre" ] && { echo "public: nothing new (main already holds $arbre)"; echo "public commit: $parent"; exit 0; }
fi
export GIT_AUTHOR_NAME="Zenon Lab" GIT_AUTHOR_EMAIL="$COQUILLE_OS_AUTHOR_EMAIL" GIT_COMMITTER_NAME="Zenon Lab" GIT_COMMITTER_EMAIL="$COQUILLE_OS_AUTHOR_EMAIL"
commit=$(git commit-tree "$arbre" ${parent:+-p "$parent"} -F "$message")
git push -q "$url" "$commit:refs/heads/main"
echo "public: zenonlab/coquille-os main = $(echo "$commit" | cut -c1-7) (tree $arbre, without: $(echo $prives))"
echo "public commit: $commit"
