#!/bin/sh
# Common part of assay's steps (read by `.`): compiling the coquille, the bench's ONE build call (which system it
# runs on = coquille/outils/lieux.sh's ATELIER, guard 133). Under WSL: relay compiler.ps1 (floors of R: and of the
# PC's RAM, never to be lost). On the OS (native Linux): forge, which runs outils/compiler.sh, the same door the relay
# calls (guard 64).
# 🛑 SINGLE SOURCE of the programme placed in the VM, for the rust step AND the programme step: `--features coquille-foundation/essais`
# MANDATORY (without it, `build --bin coquille` changes the socle's fingerprint and recompiles our 17 crates: 12.9 s, guard 78).
programme_vm="--bin coquille --features coquille-foundation/essais"
# 🛑 The VM round's ONE build = the selection's tests AND the programme. `--bin coquille` needs its package among the
#    `-p`: a selection without `-p coquille` gets it (18/12/2026, pass 1797556608: a mutant's owner `-p
#    coquille-foundation` alone, « no bin target named `coquille` », 5 mutants never built). No selection = every
#    crate, nothing added. Guard 173 executes it.
construction_vm() {
  _a="$*"
  case " $_a " in *" -p "*) case " $_a " in *" -p coquille "*) ;; *) _a="$_a -p coquille" ;; esac ;; esac
  echo "build -j 6 --tests $programme_vm${_a:+ $_a}"
}
# 🛑 The VM round's TESTS carry the programme's features (same build), which cargo refuses when NO selected crate
#    knows coquille-foundation (18/12/2026, sabotage 1797559049: a mutant of i18n.rs judged by its owner
#    `-p coquille-i18n` alone, « does not contain this feature: coquille-foundation/essais », the mutation never built;
#    measured by `cargo tree`: with `-p coquille-bar` beside it, accepted). Such a selection (crates UNDER the
#    foundation) gets each crate's OWN `essais`, the one the foundation's turns on: the same build. Run from the
#    repository's root. Guard 78 executes it on every crate.
traits_tests() {
  _t="${programme_vm#--bin coquille }"
  case " $* " in *" -p "*) ;; *) echo "$_t"; return 0 ;; esac
  _o=
  while [ $# -gt 0 ]; do
    if [ "$1" = -p ] && [ $# -gt 1 ]; then
      shift
      _m=
      for _f in coquille/Cargo.toml coquille/crates/*/Cargo.toml; do
        grep -qx "name = \"$1\"" "$_f" && { _m=$_f; break; }
      done
      [ -n "$_m" ] || { echo "$_t"; return 0; }   # unknown crate: cargo names it, never a silent feature dropped
      if [ "$1" = coquille-foundation ] || grep -q '^coquille-foundation' "$_m"; then echo "$_t"; return 0; fi
      if grep -q '^essais *=' "$_m"; then _o="${_o:+$_o,}$1/essais"; fi
    fi
    shift
  done
  echo "${_o:+--features $_o}"
}
# 🛑 WHICH system = lieux.sh's ATELIER (the ONE decision, guard 133), never a powershell.exe path probed here: under WSL
#    the relay (compiler.ps1 by lieux.sh's POWERSHELL), on the OS forge directly. The body is a SUBSHELL `( )`: lieux.sh's
#    names (ZONE, PAQUETS, ...) never leak into the step that calls it. Its code is the build's code.
compiler_coquille() (
  . "$PWD/coquille/outils/lieux.sh"
  # 🛑 The pass rank (PORTE_RANG=2 of detacher.sh) is ALSO its build's rank: on 19/12 the pass build kept forge.conf's
  # rank 1, the load probe (rank 1, yields only to a higher rank) never gave way, the pass waited 4 h. Unset (background
  # queue) = forge.conf's own rank. Guard 98.
  [ -z "${PORTE_RANG-}" ] || { FORGE_PRIORITY=$PORTE_RANG; valeur_vers_windows FORGE_PRIORITY; }
  _ps=$POWERSHELL
  if [ "$ATELIER" = wsl ]; then "$_ps" -NoProfile -ExecutionPolicy Bypass -File "$(chemin_windows "$PWD/coquille/outils/compiler.ps1")" "$1"
  else command -v forge > /dev/null || { echo "REFUSED: forge not installed (cargo install --git https://github.com/zenonlab/forge forge)"; exit 4; }
    # shellcheck disable=SC2086 # the cargo command is split into words, like compiler.ps1 does
    forge --conf "$PWD/forge.conf" $1; fi
)
g() { git -c safe.directory='*' "$@"; }
