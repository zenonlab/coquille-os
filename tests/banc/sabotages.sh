#!/bin/sh
# EVERY ROUTE OF sabotages.txt SEEN RED on its real defect (24/12/2026). Paid: from 20/12 to 24/12 the launch called
# `--sabotage <route>` WITHOUT placing any defect and read exit 1 as « seen red », while assay answers 1 for BLIND and
# 0 for SEEN RED: thirteen routes were written proven by thirteen blind answers.
#   sh tests/banc.sh --sabotages      (detached: detacher.sh lancer --sabotages)
#   sh tests/banc/sabotages.sh poser <file> <old> <new>     one defect placed, refused unless <old> is there exactly once
# Played in a copy of its own, never the working folder nor the copy the background queue plays. A route seen red is
# written `sabotage:<route>` in lignes-prouvees and never played again.
# 🛑 The proof is assay's own sentence `MUTATION SEEN RED (<route>)` AND its code 0, never a code alone (guard 176).
# Exit: 0 every route seen red, 1 one is not.
{
poser() {
  VIEUX=$2 NEUF=$3 awk '
    { n = n (NR > 1 ? "\n" : "") $0 }
    END { v = ENVIRON["VIEUX"]; i = index(n, v); if (!i || index(substr(n, i + length(v)), v)) exit 1
      print substr(n, 1, i - 1) ENVIRON["NEUF"] substr(n, i + length(v)) }' "$1" > "$1.defaut" \
    && cat "$1.defaut" > "$1"; _s=$?; rm -f "$1.defaut"; return "$_s"
}
if [ "${1:-}" = poser ]; then poser "$2" "$3" "$4"; exit $?; fi
r=$(cd "$(dirname "$0")/../.." && pwd); cd "$r" || exit 2
. "$r/coquille/outils/lieux.sh"
prouvees=$(etat_git "$r")/banc/lignes-prouvees; mkdir -p "${prouvees%/*}"; touch "$prouvees"
arbre=$(git rev-parse 'HEAD^{tree}') || { echo "ROUGE: no committed tree"; exit 2; }
copie=${SABOTAGES_COPIE:-/dev/shm/arch-config-sabotages}
sh "$r/tests/banc/miroir.sh" "$r" "$arbre" "$copie" || { echo "ROUGE: copy for the defects not made"; exit 2; }
aveugles=0
while IFS= read -r l <&3; do
  case "$l" in ''|'#'*) continue ;; esac
  n=${l%% @@ *}; l=${l#* @@ }; f=${l%% @@ *}; l=${l#* @@ }
  grep -q "^sabotage:$n " "$prouvees" && { echo "MUTATION $n: seen red before, not replayed"; continue; }
  cp "$copie/$f" "$copie.intact"
  if ! poser "$copie/$f" "${l%% @@ *}" "${l#* @@ }"; then echo "ROUGE: $n: its defect is no longer placeable in $f"; aveugles=$((aveugles + 1)); continue; fi
  # 🛑 BROKEN = NO LONGER THE COMMIT'S TREE: the mark that says so goes with the first defect (24/12/2026: compiler.sh
  # believed it and compiled the commit, 42 and 43 were judged on the HEALTHY programme and called blind; only the shell
  # defects reached the VM). Without it the tree is asked to git, defect included. Guard 176.
  rm -f "$copie/.arbre-miroir"
  sh "${SABOTAGES_BANC:-$copie/tests/banc.sh}" --sabotage "$n" > "$copie.log" 2>&1 < /dev/null; c=$?
  cat "$copie.intact" > "$copie/$f"
  # 🛑 A CUT PROVES NOTHING (24/12/2026: 47 « seen red » by « cut: no end after 75 s », which a frozen VM says too): the red
  # must come from what the route checks. The lines before the cut are shown: they name where it hung. Guard 176.
  if grep -aq "^ROUGE  $n cut: " "$copie.log"; then
    aveugles=$((aveugles + 1)); echo "ROUGE: $n: CUT, no proof: $(grep -a -B 4 "^ROUGE  $n cut: " "$copie.log" | tr '\n' '|' | cut -c1-600)"
  elif [ "$c" -eq 0 ] && grep -qF "MUTATION SEEN RED ($n)" "$copie.log"; then
    printf 'sabotage:%s %s %s\n' "$n" "$arbre" "$(date +%F)" >> "$prouvees"
    echo "MUTATION $n: seen red: $(grep -a -m1 '^ROUGE  ' "$copie.log" | cut -c1-200)"
  else
    aveugles=$((aveugles + 1)); echo "ROUGE: $n: NOT seen red (code $c): $(grep -aE '^(MUTATION|REFUSED|ROUGE|BENCH|UNKNOWN)' "$copie.log" | tail -n 2 | tr '\n' ' ' | cut -c1-300)"
  fi
done 3< "${SABOTAGES_TABLE:-$r/tests/banc/sabotages.txt}"
rm -rf "$copie" "$copie.intact" "$copie.log"
echo "MUTATION routes: $aveugles not seen red"
[ "$aveugles" -eq 0 ]; exit $?
}
