#!/bin/sh
# assay's rust step: sh tests/banc/assay/rust.sh [-p crate ...] (nothing = every crate).
. tests/banc/assay/commun.sh
# 🛑 FIRST: a ROUND begins here. Its build comes BEFORE its demarrer step, the VM is idle (no route plays), so the
# « this bench started its VM » marker is cleared: make-room may then give the VM's memory to this build when it does
# not fit, and demarrer starts it again (placements redone by boot_id, guard 101). Paid 13/12/2026: --sabotage auto
# replays every step once per mutant under ONE banc-vm InvocationID; from the 2nd mutant on the marker of the 1st
# round's demarrer still matched, the door refused 5 builds (« did not build the mutation »), the proof stayed partial.
# NEVER move this after the build nor drop it (guard 64).
rm -f "$(. "$PWD/coquille/outils/lieux.sh"; echo "$BANC_VM_DEMARRE")"   # subshell: lieux.sh's names never leak here
# TYPED exception « rust-dependances »: ONLY when a Cargo.toml/Cargo.lock changed since the last green (or
# base unknown): cargo redoes EVERYTHING (30.3 s on 02/12). A change of the SOCLE keeps the rust budget: DO NOT widen it.
b=$(cat "$ASSAY_STATE/rust" 2>/dev/null)
if [ -z "$b" ] || ! g cat-file -e "$b" 2>/dev/null \
   || g diff --name-only "$b" "$ASSAY_TREE" | grep -qE '^coquille/(Cargo\.(toml|lock)|crates/[^/]+/Cargo\.toml)$'; then
  echo "assay-budget rust-dependances"; fi
# 🛑 VM requested ⇒ tests AND programme in ONE cargo command (02/12: 8.5 s + 5.0 s apart, 9.3 s together): the
# programme step finds an up-to-date programme. DO NOT split (guard 78).
# Output of the build in ITS file, summed up on one line (04/12: rust 30.1 s, output overwritten by the tests,
# cause not measurable): an overrun names the slow part (build or tests) and the crates redone.
# 🛑 EVERY run prints ONE « rust: build <duration>, N crate(s) rebuilt: ... » line, VM or not (05/12: without the VM
# the build happened inside `cargo test` and no line said what was rebuilt). Summed from the output that holds the
# build: never a second cargo call for it. Guard 112.
resume() { tr -d '\r' < "$1" | awk '/Compiling/{n++; c=c" "$2} /Finished/{f=$NF}
    END{printf "rust: build %s, %d crate(s) rebuilt:%s\n", f, n, c}'; }
# 🛑 What the step WAITED on, printed LAST (20/12/2026, pass 1797805034: rust 37 s for 20 with 0 crate rebuilt; the
#    time was two zone restores from D: and two refusals at the memory door, written mid-output, never on the SLOW
#    line, cause found by hand). The bench's « said » lines are the LAST ones: this line is the last. Guard 112.
attente() { cat "$@" 2>/dev/null | tr -d '\r' | awk '/restored from D: in [0-9]+ ms/{r++; m=m" "$(NF-1)} /not admitted yet/{d++}
    END{if (r || d) printf "rust: waited: zone restored %d time(s) (ms:%s), memory door refused %d time(s)\n", r, m, d}'; }
# No vm step: the idle bench VM STAYS ON. The build passes forge's memory door, whose make-room stops it only when
# the build does not fit (forge.conf « vm-idle-stop.sh bench short »). NEVER stop it here unconditionally (07/12/2026:
# it cost the next --vm bench the VM's restart, 18 s of the replay round; guard 64).
case " $ASSAY_STEPS " in *" vm "*) vm=1 ;; *) vm= ;; esac
# 🛑 The door's lines go out LIVE (20/12/2026: step killed at its limit with « no output », the build's file read only
#    at its end: 1 job granted, cause invisible). Like a CI log: a kill shows the last of them as its cause.
# 🛑 COQUILLE_GARDER: the programme is set aside, the VM's start may have the build zone given back (guard 196).
[ -n "$vm" ] && { { ( . "$PWD/coquille/outils/lieux.sh"; COQUILLE_GARDER=1; valeur_vers_windows COQUILLE_GARDER; compiler_coquille "$(construction_vm "$@")" ) 2>&1; echo $? > /tmp/banc-rust-code; } \
    | tee /tmp/banc-rust-construction.txt | grep --line-buffered -aE '^forge: |waiting for room|GAVE WAY|REFUSED'
  c_rust=$(cat /tmp/banc-rust-code)
  [ "$c_rust" = 0 ] || {
  # 🛑 A red build is never mute: no known word in its output = its last lines (23/12/2026: « no output » while the file
  #    said « WSL ERROR: UtilAcceptVsock », Windows unreachable from the unit). That one is the machine's, never the
  #    code's: UNKNOWN. Guard 112 plays both.
  grep -m 20 -aE '^error|REFUSED|CUT:|gave up after' /tmp/banc-rust-construction.txt || tail -n 3 /tmp/banc-rust-construction.txt | tr -d '\r' | sed "s/^/rust build exit $c_rust: /"
  grep -aq 'WSL ERROR' /tmp/banc-rust-construction.txt && { echo "UNKNOWN: Windows unreachable from this unit: sh tests/banc/detacher.sh reparer-canal"; exit 3; }
  # forge 3 = gave up waiting at the door (the Trinity): UNKNOWN (unknown-code 3), never RED.
  [ "$c_rust" = 3 ] && exit 3; exit 1; }
  resume /tmp/banc-rust-construction.txt
  # TYPED exception « programme-zone-neuve » (operator's agreement, 01/12): tmpfs zone RESTORED in THIS build (WSL
  # restarted) ⇒ everything recompiles, once per start. Here since 08/12: the programme step never compiles any more.
  grep -q 'libraries restored' /tmp/banc-rust-construction.txt && echo "assay-budget programme-zone-neuve"; }
# 🛑 VM bench: the tests carry the programme's features too (08/12/2026: `-p coquille` alone, selected because the
# programme had left with its zone, tested WITHOUT `coquille-foundation/essais` while the build had it: the socle was
# rebuilt, rust 26.6 s for 20). Same features in both commands = one build. Guard 78.
# 🛑 --no-fail-fast: ONE bench names EVERY red test (09/12/2026: cargo stopped at the first failing crate, the
#    next red only showed one bench later, two benches for two one-line fixes). Guard 112.
compiler_coquille "test -j 6 --no-fail-fast${vm:+ $(traits_tests "$@")}${*:+ $*}" > /tmp/banc-rust.txt 2>&1; c=$?
[ -n "$vm" ] || resume /tmp/banc-rust.txt
grep -m 20 -aE 'FAILED|panicked|^error|REFUSED|CUT:' /tmp/banc-rust.txt
tr -d '\r' < /tmp/banc-rust.txt | grep -a '^test result'
attente ${vm:+/tmp/banc-rust-construction.txt} /tmp/banc-rust.txt
# 🛑 A red names its cause (20/12/2026, pass 1797776891: « BENCH RED: rust (exit code 4) » with no line, forge's own
#    refusal matched none of the words above). Any non-zero code prints the last lines of the run. Guard 112.
[ $c -eq 0 ] || tail -n 3 /tmp/banc-rust.txt | tr -d '\r' | sed "s/^/rust test exit $c: /"
exit $c
