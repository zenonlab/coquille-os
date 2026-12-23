#!/bin/sh
# COVERAGE MAP of the bench (WSL's Arch, as root): which lines of the coquille each VM route EXECUTES.
# Goal (operator, 29/11/2026: « we cannot wait 82 s at each change of the common base »): a change of the
# SOCLE replays only the routes that go through the changed lines (selection by measured coverage, like Google's and
# Microsoft's « test impact analysis »), never a list written by hand.
#   sh tests/banc/carte.sh enregistrer <root> <tree> <output of lancer.sh>   after the routes (banc.sh)
#   sh tests/banc/carte.sh impact <root> <tree>                              routes to replay for the changed socle
# Measure: development programme with counters (coquille/outils/rustc-couverture.sh); tests/vm/lancer.sh resets them
# before each route (`Couverture zero`) and writes them after (`/tmp/couverture/<route>.profraw`).
# Storage: .git/banc/carte/<route> (1st line = git tree measured, then « path line » executed) and
# .git/banc/carte/instr-<tree> (lines carrying counters). Ceiling: one file per route + one per tree
# still cited (the others deleted at each recording); ~100 KB per route.
# 🛑 RULES (in doubt, the route is REPLAYED; « tout » rather than a hole):
#   - route without a map (never measured, red, coquille restarted during it, programme without counters) ⇒ replayed;
#   - changed line executed by it ⇒ replayed; changed line WITHOUT a counter (type, constant, object signature, `use`,
#     addition outside a function, macro) ⇒ « tout »; comments, blank lines and final `#[cfg(test)]` module ⇒ ignored;
#   - file named by $ASSAY_TESTS_ONLY (assay `tests-only`: never in the shipped programme) ⇒ ignored; not set = none;
#   - NEW file and hunks that only add `mod x;` ⇒ ignored (reached only through a changed call site, judged above).
#   Tests of this file: tests/statique/22-carte.sh (fixed cases + sabotage).
set -u
action=$1; racine=$2; arbre=$3
g() { git -C "$racine" -c safe.directory='*' "$@"; }
. "$(dirname "$0")/../../coquille/outils/lieux.sh"   # ZONE (read beside THIS script: 22-carte plays it on a fake root)
carte="$(etat_git "$racine")/banc/carte"; mkdir -p "$carte"
bin=${CARTE_PROGRAMME:-$ZONE/debug/coquille}   # other programme: proof of the red only

# lcov (llvm-cov export) ⇒ « path line count », paths relative to the root (crates/x/../../src normalised).
# Only OUR sources are exported (16/12/2026, full pass 7,429 ms for 5,000): third-party crates, the standard library and
# per-function records are skipped by llvm-cov itself (`--ignore-filename-regex`, `--skip-functions`), never written
# then dropped by `lignes`, which keeps coquille/src only anyway.
TIERS='/\.cargo/|/rustc/|/registry/|/git/checkouts/'
lignes() { awk -F'[:,]' '/^SF:/ {f=$0; sub(/^SF:/, "", f); sub(/.*\/coquille\/(crates\/[^\/]+\/\.\.\/\.\.\/)?/, "coquille/", f); ok=(f ~ /^coquille\/src\//)} ok && /^DA:/ {print f, $2, $3}' "$1"; }

if [ "$action" = enregistrer ]; then
  sortie=$4
  joues() { sed -n 's/^-- \([0-9][0-9]*-[a-z0-9-]*\).*/\1/p' "$sortie" | sort -u; }   # routes PLAYED
  # Ceiling: only the instr-<tree> still cited remain.
  menage() {
    for f in "$carte"/instr-*; do
      [ -f "$f" ] || continue
      a=${f##*/instr-}; grep -qlx "$a" "$carte"/[0-9]*-* 2>/dev/null || rm -f "$f"
    done
  }
  # 🛑 Played on ANOTHER machine (tests/ci/distant.sh says « remote: GitHub run N »): the counters stayed there, THIS
  # machine's say nothing about it. 23/12/2026: they were looked for here, not found, and 82 maps were deleted at the
  # queue's return: every later change of the socle would have replayed 83 routes. The run makes its maps with this same
  # script and distant.sh brings them into $VM_COUVERTURE/distant-N; none came = the maps known here are KEPT (each one
  # is judged from its own tree). Guard 22.
  run=$(sed -n 's/^remote: GitHub run \([0-9][0-9]*\)$/\1/p' "$sortie" | head -1)
  if [ -n "$run" ]; then
    d=$VM_COUVERTURE/distant-$run
    [ -s "$d/instr" ] || { echo "map: run $run brought no map back, the maps known here are kept"; exit 0; }
    n=0
    for p in $(joues); do
      if [ -s "$d/$p" ]; then
        # Its first line named the PUBLIC copy's tree: the same sources, named here by this repository's tree.
        { echo "$arbre"; sed 1d "$d/$p"; } > "$carte/$p.neuf" && mv "$carte/$p.neuf" "$carte/$p" && n=$((n + 1))
      else rm -f "$carte/$p"; fi
    done
    mv "$d/instr" "$carte/instr-$arbre"; rm -rf "$d"; menage
    echo "map: $n routes measured by run $run"
    exit 0
  fi
  # Build programme MISSING (zone emptied, recreated at the next compilation: 03/12, « WITHOUT counters » announced
  # wrongly, bench RED on 10 green routes): same case as « VM programme different », the map is not updated,
  # so nothing is skipped (route without a map = replayed). Never a red for a missing file.
  [ -f "$bin" ] || { echo "map: build programme missing ($bin, zone emptied), map not updated"; exit 0; }
  # 🛑 Counters PRESENT in the socle (paid on 29/11: cargo did not see the wrapper, socle without counters, silent
  # map). Missing ⇒ RED, never an empty map taken for « no route goes there ».
  llvm-cov export --format=lcov --empty-profile "$bin" 2>/dev/null | grep -q '^SF:.*/src/core\.rs$' \
    || { echo "ROUGE  map: programme WITHOUT counters in the socle (coquille/outils/couverture-zone.sh)"; exit 1; }
  # Programme placed = build programme? Otherwise the lines do not match: nothing is recorded.
  # 🛑 Routes play on THROW-AWAY copies of the frozen VM (vm_instantane.sh, 15/12/2026): lancer.sh fetched each copy's
  # counters and the program's md5 into $VM_COUVERTURE before throwing it away; the VM itself is stopped.
  ici_md5=$(md5sum "$bin" 2>/dev/null | cut -c1-32)
  vm_md5=$(cat "$VM_COUVERTURE/coquille.md5" 2>/dev/null)
  [ -n "$ici_md5" ] && [ "$ici_md5" = "$vm_md5" ] || { echo "map: VM programme different from the build zone's, map not updated"; exit 0; }
  t=$(mktemp -d)
  # 🛑 MOVED, never copied: $VM_COUVERTURE is in RAM (30/11: the VM's /tmp 100 % full of counters, 8 routes red). Guard 23.
  mv "$VM_COUVERTURE"/*.profraw "$t/" 2>/dev/null
  instr="$carte/instr-$arbre"
  # Pieces `<route>+<name>.profraw`: written BY a route that kills the coquille on purpose (17-dictee: before the
  # crash, then the coquille restarted), merged with the normal profile (30/11: 17-dictee had no map).
  profils() { for f in "$t/$1.profraw" "$t/$1+"*.profraw; do [ -f "$f" ] && echo "$f"; done; }
  un() {   # un <route>: its map, or its deletion (red, without counters, coquille restarted without pieces = always replayed)
    if [ "$(grep -cE "^vert +$1 " "$sortie")" = 1 ] && [ -n "$(profils "$1")" ] && llvm-profdata merge -sparse $(profils "$1") -o "$t/$1.profdata" 2>/dev/null \
       && llvm-cov export --num-threads=1 --format=lcov --skip-functions --ignore-filename-regex="$TIERS" --instr-profile="$t/$1.profdata" "$bin" > "$t/$1.lcov" 2>/dev/null; then
      lignes "$t/$1.lcov" > "$t/$1.l"
      { echo "$arbre"; awk '$3 > 0 {print $1, $2}' "$t/$1.l" | sort -u; } > "$carte/$1.neuf" && mv "$carte/$1.neuf" "$carte/$1"
    else
      rm -f "$carte/$1"
    fi
  }
  # As many at a time as the system has processors, asked to the system (0.1 s each in series = 5.7 s for 32 routes on
  # 29/11; batches of nproc = 7,429 ms for every route on 15/12, budget 5 s: each batch waited for its slowest route).
  # 🛑 A POOL, never batches: a token per processor in a FIFO, a route takes one and gives it back when it ends, so a
  # processor never idles behind the slowest of a batch; each llvm-cov runs ONE thread (`--num-threads=1`), the
  # parallelism is the routes', never nproc processes each wanting every processor.
  np=$(nproc 2>/dev/null || echo 4)
  mkfifo "$t/jetons"; exec 3<>"$t/jetons"
  k=0; while [ $k -lt "$np" ]; do echo >&3; k=$((k + 1)); done
  for p in $(joues); do
    read -r _ <&3
    { un "$p"; echo >&3; } &
  done
  wait
  exec 3>&-
  l=$(ls "$t"/*.l 2>/dev/null | head -1)
  [ -f "$instr" ] || { [ -n "$l" ] && awk '{print $1, $2}' "$l" | sort -u > "$instr"; }
  n=$(ls "$t"/*.l 2>/dev/null | wc -l)
  rm -rf "$t"; menage
  echo "map: $n routes measured"
  exit 0
fi

[ "$action" = impact ] || { echo "unknown action: $action"; exit 2; }
# Output: « tout », or one route per line (nothing = no route goes through the changed lines).
# 🛑 ONE reading per file and two git per VERSION OF THE SOURCES (25 measured trees held a few), never a git nor an awk per ROUTE (23/12/2026, pass 1797995399:
# 2 git + 1 awk for each of 100 routes, on Windows' disk, asked for each of 12 bases = 17 min before the first route).
# A route is REPLAYED unless a verdict says otherwise: no map, empty map, tree or counters gone, git failing.
# Guard 22 counts the git calls: the same for 3 routes and for 30.
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
: > "$t/avec"; : > "$t/juges"
for v in "$racine"/tests/vm/[0-9]*-*.sh; do p=${v##*/}; echo "${p%.sh}"; done > "$t/parcours"
while read -r p; do [ -s "$carte/$p" ] && echo "$p"; done < "$t/parcours" > "$t/avec"
# « tree route » of every measured route (1st line of its map), read in one go.
[ -s "$t/avec" ] && (cd "$carte" && awk 'FNR == 1 { if ($1 ~ /^[0-9a-f]+$/) print $1, FILENAME; nextfile }' $(cat "$t/avec")) > "$t/arbres"
cut -d' ' -f1 "$t/arbres" 2>/dev/null | sort -u > "$t/mesures"
# The sources of each measured tree, in one git: trees with the same sources share one diff (a missing tree: no line).
sed 's|$|:coquille/src|' "$t/mesures" | g cat-file --batch-check='%(objectname)' 2>/dev/null | paste -d' ' "$t/mesures" - | awk 'NF == 2' > "$t/sources"
while read -r a src; do
  instr="$carte/instr-$a"; [ -f "$instr" ] || continue
  d="$t/diff-$src"; m="$t/tests-$src"
  if [ ! -f "$m" ]; then
    g diff -U0 "$a" "$arbre" -- coquille/src > "$d" 2>/dev/null < /dev/null || continue
    # Start of the final tests module of each changed file, in the measured version: « path line », the last one wins.
    sed -n 's/^+++ b\///p' "$d" | sort -u > "$t/fichiers"
    { [ -s "$t/fichiers" ] && g grep -n '^#\[cfg(test)\]' "$a" -- $(cat "$t/fichiers") 2>/dev/null < /dev/null; } | awk -F: '{ print $2, $3 }' > "$m"
  fi
  awk -v a="$a" '$1 == a { print $2 }' "$t/arbres" > "$t/groupe"
  (cd "$carte" && awk -v tm="$m" -v instr="$instr" -v diff="$d" '
    function vide(s) { return s ~ /^[[:space:]]*(\/\/.*)?$/ }
    # The lines a hunk changes, in order: the counters decide below, once for every route.
    function juger(   i) {
      if (!h) return
      h = 0
      if (seul_commentaires || seul_mod || saute) return
      if (test[fic] > 0 && a >= test[fic]) return
      if (b > 0) { for (i = 0; i < b; i++) if (!vide(moins[i])) cles[nl++] = fic " " (a + i) }
      else { cles[nl++] = fic " " a; cles[nl++] = fic " " (a + 1) }
    }
    # 🛑 A NEW file (`--- /dev/null`) and a hunk that only ADDS `mod x;` lines run nothing by themselves: Rust has no
    # code before main, new code is reached only through a CHANGED call site, judged by its own counters (16/12: one
    # new socle file replayed every route). `use` and every other declaration stay « tout ». Guard 22.
    function lire(l,   o, s) {
      if (l ~ /^\+\+\+ /) { juger(); fic = substr(l, 7); saute = neuf || (fic in jamais) }
      else if (l ~ /^--- /) neuf = (l == "--- /dev/null")
      else if (l ~ /^@@ /) { juger(); split(l, s, " "); b = split(s[2], o, ",") > 1 ? o[2] + 0 : 1; a = substr(o[1], 2) + 0
        h = 1; seul_commentaires = 1; seul_mod = 1; m = 0; delete moins }
      else if (l ~ /^-/) { moins[m++] = substr(l, 2); if (!vide(substr(l, 2))) { seul_commentaires = 0; seul_mod = 0 } }
      else if (l ~ /^\+/) { l = substr(l, 2); if (!vide(l)) seul_commentaires = 0
        if (!vide(l) && l !~ /^[[:space:]]*(pub(\([a-z]+\))?[[:space:]]+)?mod[[:space:]]+[a-z_0-9]+;[[:space:]]*$/) seul_mod = 0 }
    }
    BEGIN {
      n = split(ENVIRON["ASSAY_TESTS_ONLY"], z, "\n"); for (i = 1; i <= n; i++) jamais[z[i]] = 1
      while ((getline l < tm) > 0) { split(l, z, " "); test[z[1]] = z[2] }
      while ((getline l < diff) > 0) lire(l)
      juger()
      for (i = 0; i < nl; i++) voulu[cles[i]] = 1
      while ((getline l < instr) > 0) if (l in voulu) has[l] = 1
      # `avant`: the changed lines met BEFORE the first one without a counter. A route that runs one of them is replayed
      # alone; a route that runs none meets the line without a counter: everything.
      for (i = 0; i < nl && !sans; i++) if (cles[i] in has) avant[cles[i]] = 1; else sans = 1
    }
    function rendre() { if (route != "") print route, (touche ? "joue" : sans ? "tout" : "rien") }
    FNR == 1 { rendre(); route = FILENAME; touche = 0; next }
    ($0 in avant) { touche = 1 }
    END { rendre() }
  ' $(cat "$t/groupe")) >> "$t/juges" || { echo tout; exit 0; }
  grep -q ' tout$' "$t/juges" && break   # everything is replayed: the other trees cannot change it
done < "$t/sources"
awk 'FILENAME == ARGV[1] { v[$1] = $2; if ($2 == "tout") tout = 1; next } tout { exit } v[$1] != "rien" { print } END { if (tout) print "tout" }' "$t/juges" "$t/parcours"
