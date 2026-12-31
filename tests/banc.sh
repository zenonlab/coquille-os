#!/bin/sh
# ANTI-REGRESSION BENCH of arch-config: SINGLE ENTRY POINT (from WSL's Arch, as root). Since 04/12/2026,
# it TRANSLATES its options to `assay` (shared bench framework, github.com/zenonlab/assay); all the project's knowledge
# is in assay.conf (steps, budgets, selection, mutation, background queue, quota) and tests/banc/assay/ (gestures).
#   sh tests/banc.sh                         static + Rust tests of the ONLY pieces touched since the last green
#   sh tests/banc.sh --vm                    + VM preparation (what changed) + touched VM routes
#   sh tests/banc.sh --sabotage <route>      plays THIS route on the sabotaged code: RED expected (nothing is marked)
#   sh tests/banc.sh --sabotages             every route of tests/banc/sabotages.txt not yet seen red, on its real defect
#   sh tests/banc.sh --sabotage auto         the bench ITSELF breaks a line of the retouch, plays the routes that
#                                            go through it, requires a red, puts the code back
#   sh tests/banc.sh --instable-corrige <route> "<cause>"   only way out of a FLAKY one: its cause written
#   sh tests/banc.sh --lignes                every proof tests/banc/a-faire.txt asks of this PC, ONE verdict per line
#                                            (tests/banc/tout-verifier.sh; detached: detacher.sh lancer --lignes)
# Bench longer than 10 s: `sh tests/banc/detacher.sh lancer --vm` then `… etat`.
# 🛑 ZERO REGRESSION of the switch: the rules of the original queue, counter, full-suite and sabotage scripts
# (retired on 20/12/2026) live as assay's oracles, compared on 20,000 cases each (old_bench.rs, assay C20).
# Codes (assay's): 0 green; 1 red; 2 refusal (usage, setting); 3 unknown (VM unreachable); 4 quota empty.
# 🛑 READ WHOLE BEFORE ACTING: the whole script is ONE `{ ... }` block (guard tests/statique/25-lecture-entiere.sh).
{
racine=$(cd "$(dirname "$0")/.." && pwd); cd "$racine" || exit 2
command -v assay > /dev/null || { echo "REFUSED: assay missing from PATH (cargo install --git https://github.com/zenonlab/assay assay)"; exit 2; }
etapes="--steps statique,rust,mok"; mutation=""; again=""   # mok: selected only when the MOK staging path changed (assay.conf)
while [ $# -gt 0 ]; do
  case "$1" in
    --vm) etapes="" ;;
    --sabotage) [ -n "${2:-}" ] || { echo "usage: sh tests/banc.sh --sabotage <route>|auto"; exit 2; }; mutation=$2; etapes=""; shift ;;
    --instable-corrige) [ -n "${2:-}" ] && [ "$(printf '%s' "${3:-}" | wc -w)" -ge 4 ] || { echo "usage: sh tests/banc.sh --instable-corrige <route> \"<cause found and fixed, 4 words or more>\""; exit 2; }
      exec assay flaky-fixed "$2" "$3" ;;
    --sabotages) exec assay run --mutate defects ;;   # every route of sabotages.txt not yet seen red (assay C41; a green --vm pass asks it alone)
    --lignes) exec sh "$racine/tests/banc/tout-verifier.sh" ;;   # every line of a-faire.txt in ONE launch (18/12/2026)
    # --again <step>:<test>[,...]: replay on UNCHANGED code (assay C1, 19/12): a proof whose conditions changed.
    --again) [ -n "${2:-}" ] || { echo "usage: sh tests/banc.sh --again <step>:<test>[,...]"; exit 2; }; again=$2; shift ;;
    --tout) echo "--tout REMOVED (30/11/2026): the full suite goes ALONE into the background queue, never by hand."; exit 2 ;;
    *) echo "unknown option: $1"; exit 2 ;;
  esac; shift
done
# shellcheck disable=SC2086: options split on purpose
exec assay run $etapes ${mutation:+--mutate "$mutation"} ${again:+--again "$again"}
}
