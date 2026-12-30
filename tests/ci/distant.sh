#!/bin/sh
# THE BENCH'S REMOTE TEMPLATE FOR GITHUB (assay C36, 21/12/2026): `sh tests/ci/distant.sh <line>` plays <line> (a bench
# step line, `{run}` of the remote template) on GitHub's Linux machine through .github/workflows/file-de-fond.yml,
# then prints what the line printed there and exits with ITS code: assay writes the verdicts HERE, as for a local run.
# The remote machine plays the PUBLIC copy (zenonlab/coquille-os) of THIS tree: the tree assay tests (ASSAY_TREE, or
# the working tree) MUST be HEAD's, published first by outils/publier-public.sh (« nothing new » when it already is).
# 🛑 A tree that is not committed cannot be sent (the public copy is built from HEAD only): UNKNOWN (3), never a
#    verdict about another tree. Every failure before the line ran (token, publication, dispatch, machine) = UNKNOWN.
# Token and author: the secrets file beside the repository key (cle_depot, lieux.sh), never written here, sent by
# curl's header from a file descriptor (never an argument: `ps` would show it).
# Called off (assay `remote-superseded`: a newer tree waits, 28/12/2026) or given up: the run of THIS call, and no other, is
# cancelled there, so the next one starts at once instead of 17 minutes later.
# 🛑 NO MACHINE THERE = PLAYED HERE (31/12/2026: GitHub's runners in an outage, a run queued 94 minutes, 105 routes waiting
# for nothing). A dispatch refused, a run that never appears or still has no machine after $FILE_GITHUB_MAX_S: it is
# cancelled and the SAME line runs on this machine, its code returned as is. « remote: GitHub run N » is said only once the
# run is over: tests/banc/carte.sh reads it as « played elsewhere ».
# Waiting: GitHub tells this machine nothing when a run ends; the run is ASKED every 20 s, bounded (3 h).
set -u
cd "$(dirname "$0")/../.."
. coquille/outils/lieux.sh
inconnu() { echo "UNKNOWN: remote: $*"; exit 3; }
ligne=${1:?"bench line to play remotely"}
tete=$(git -c safe.directory='*' rev-parse 'HEAD^{tree}') || inconnu "HEAD unreadable"
arbre=${ASSAY_TREE:-$(git -c safe.directory='*' write-tree 2> /dev/null)}
[ "$arbre" = "$tete" ] || inconnu "tree $arbre is not HEAD's ($tete): commit it, only HEAD can be published"
s=$(dirname "$(cle_depot)")/github-zenonlab-coquille-os.env
[ -r "$s" ] || inconnu "secrets file missing ($s)"
. "$s"
[ -n "${COQUILLE_OS_ZENONLAB_PAT:-}" ] || inconnu "COQUILLE_OS_ZENONLAB_PAT missing in the secrets file"
m=$(mktemp); parti=; run=
annuler() {   # what this call started and nobody will read any more
  [ -n "$parti" ] || return 0
  [ -n "$run" ] || run=$(trouver)
  [ -n "$run" ] || { echo "remote: run $id not found, not cancelled"; return 0; }
  appel --max-time 5 -X POST "$api/actions/runs/$run/cancel" > /dev/null && echo "remote: GitHub run $run cancelled" || echo "remote: GitHub run $run not cancelled"
}
FILE_GITHUB_MAX_S=${FILE_GITHUB_MAX_S:-300}
ici() {   # $* why GitHub plays nothing: gives its run back, then plays the line here
  annuler; parti=
  rm -f "$(etat_git "$PWD")/assay/background-away"   # a load HERE again: the memory door may stop it (guard 206)
  echo "remote: $*: played on this machine"
  sh -c "$ligne"; exit $?
}
trap 's=$?; set +e; annuler; rm -f "$m"; exit $s' EXIT
trap 'exit 143' TERM INT
printf 'Bench remote run\n' > "$m"
pub=$(sh outils/publier-public.sh "$m") || inconnu "publication refused (outils/publier-public.sh)"
# 🛑 The run plays THIS commit, never `main` as it is when its machine starts: another publication may have moved it
#    in between, and its verdict would be written for a tree it never played (spec/Remote.tla, RemoteFromMain).
sha=$(printf '%s\n' "$pub" | sed -n 's/^public commit: \([0-9a-f]\{40\}\)$/\1/p')
[ -n "$sha" ] || inconnu "the publication named no commit"
api=https://api.github.com/repos/zenonlab/coquille-os
appel() { curl -fsSL -H @/dev/fd/3 -H 'Accept: application/vnd.github+json' "$@" 3<<EOF
Authorization: Bearer $COQUILLE_OS_ZENONLAB_PAT
EOF
}
trouver() { appel --max-time 10 "$api/actions/runs?event=workflow_dispatch&per_page=20" | jq -r --arg i "$id" 'first(.workflow_runs[] | select(.display_title | endswith($i)) | .id)'; }
etat_run() { appel --max-time 10 "$api/actions/runs/$run" | jq -r .status; }
sans_machine() { case $1 in queued | waiting | pending | requested) [ "$2" -ge "$FILE_GITHUB_MAX_S" ] ;; *) false ;; esac; }   # $1 status, $2 seconds
id=$(cat /proc/sys/kernel/random/uuid)
corps=$(jq -nc --arg l "$ligne" --arg i "$id" --arg s "$sha" '{ref:"main",inputs:{run:$l,id:$i,sha:$s}}')
appel -X POST "$api/actions/workflows/file-de-fond.yml/dispatches" -d "$corps" > /dev/null || ici "dispatch refused"
parti=1; t0=$(date +%s)
until [ -n "$run" ]; do
  [ $(( $(date +%s) - t0 )) -lt 300 ] || ici "run $id never appeared"
  sleep 5   # DECLARED time: distant (GitHub sends this machine no event when a dispatched run is created)
  run=$(trouver)
done
until [ "$(etat_run)" = completed ]; do
  sans_machine "$(etat_run)" $(( $(date +%s) - t0 )) && ici "no machine for run $run after $FILE_GITHUB_MAX_S s"
  [ $(( $(date +%s) - t0 )) -lt 10800 ] || inconnu "run $run still running after 3 h"
  sleep 20   # DECLARED time: distant (GitHub sends this machine no event when a run ends)
done
parti=   # over: nothing left to cancel
echo "remote: GitHub run $run"
job=$(appel "$api/actions/runs/$run/jobs" | jq -r '.jobs[0].id')
appel "$api/actions/jobs/$job/logs" | sed 's/^[0-9TZ:.-]* //' | tr -d '\r' > "$m" || inconnu "log of run $run unreadable"
grep -q '^assay-remote-begin$' "$m" || inconnu "run $run ended before the line ran: $(grep -m1 '##\[error\]' "$m")"
grep -qx "assay-remote-commit: $sha" "$m" || inconnu "run $run did not play the published commit $sha"
sed -n '/^assay-remote-begin$/,/^assay-remote-exit: /p' "$m" | sed '1d;$d'
# The coverage maps this run made (file-de-fond.sh jouer), for tests/banc/carte.sh. Never a verdict: without them the
# maps known here are kept, and it is said.
d=$VM_COUVERTURE/distant-$run
url=$(appel --max-time 30 "$api/actions/runs/$run/artifacts?name=coverage-map" | jq -r '.artifacts[0].archive_download_url // empty')
if [ -n "$url" ] && mkdir -p "$d" && appel --max-time 120 -o "$d/zip" "$url" && bsdtar -xOf "$d/zip" carte.tar.gz | tar -xz -C "$d" \
   && mv "$d"/instr-* "$d/instr"; then rm -f "$d/zip"; else rm -rf "$d"; echo "map: none brought back from run $run"; fi
code=$(sed -n 's/^assay-remote-exit: \([0-9]*\)$/\1/p' "$m")
[ -n "$code" ] || inconnu "run $run: no exit code of the line"
exit "$code"
