# BENCH --vm: the VM's programme is built ONCE, by the rust step, BEFORE the VM starts. Measured on 02/12/2026: socle
# touched, `build --tests` 8.5 s then `build --bin coquille` 5.0 s, together 9.3 s; a bare `build --bin coquille`
# changes the socle's fingerprint (the `essais` feature of the dev-dependencies) and rebuilds our 17 crates (12.9 s):
# both read `$programme_vm` (single source, `--features coquille-foundation/essais`).
# 🛑 Since 08/12 the programme step NEVER compiles: a build there runs next to the bench VM, which the memory door
# counts twice under WSL, and waits until cut at 120 s (07/12 twice, 08/12 once). Freshness of the programme =
# cargo's own input list (dep-info `coquille.d`, vm_coquille.sh), never the dates of whole folders (08/12: a
# test-only file, absent from the binary, called it stale).
# couvre: tests/banc/assay/commun.sh tests/banc/assay/rust.sh tests/banc/assay/programme.sh tests/banc/assay/regles-rust.txt vm_coquille.sh coquille/Cargo.toml coquille/crates/*/Cargo.toml
# sabotage: the Rust step that no longer builds the programme ; tests without the programme's features ; selection without the freshness question ; --frais before the freshness lines ; the source without essais ; the programme step compiling ; freshness by folder dates ; freshness that dies under set -e ; the foundation's features on a crate under it
. "$(dirname "$0")/commun.sh"
juge() {   # juge <commun.sh> <rust.sh> <programme.sh> <vm_coquille.sh>: defects
  grep -qx 'programme_vm="--bin coquille --features coquille-foundation/essais"' "$1" || echo "programme_vm lost its essais feature (socle rebuilt twice)"
  { grep -qF 'compiler_coquille "$(construction_vm "$@")"' "$2" && grep -qF 'echo "build -j 6 --tests $programme_vm${_a:+ $_a}"' "$1"; } \
    || echo "the rust step no longer builds the programme with its tests (before the VM)"
  grep -qF 'compiler_coquille "test -j 6 --no-fail-fast${vm:+ $(traits_tests "$@")}' "$2" || echo "VM bench tests without the programme's features (socle rebuilt between build and test)"
  # traits_tests RUNS (18/12/2026: `-p coquille-i18n` alone got coquille-foundation/essais, cargo refused, mutant unbuilt)
  _f=$(cd "$racine" && eval "$(awk '/^programme_vm=/; /^traits_tests\(\) \{/,/^}/' "$1")" \
    && printf '%s|%s|%s' "$(traits_tests)" "$(traits_tests -p coquille-i18n)" "$(traits_tests -p coquille-i18n -p coquille-bar)")
  [ "$_f" = "--features coquille-foundation/essais|--features coquille-i18n/essais|--features coquille-foundation/essais" ] \
    || echo "test features wrong for a selection under the foundation (cargo refuses them: « $_f »)"
  grep -v '^[[:space:]]*#' "$3" | grep -q 'compiler_coquille' && echo "the programme step compiles (next to the running VM: memory door, cut at 120 s)"
  grep -v '^[[:space:]]*#' "$4" | grep -q 'find .*-newer' && echo "vm_coquille.sh judges freshness by folder dates (use cargo's dep-info)"
  appelle "$4" '^dep=[$]bin[.]d' || echo "vm_coquille.sh no longer reads cargo's input list (dep-info)"
}
# fraicheur <vm_coquille.sh>: its freshness lines RUN under `set -eu` (as the script runs) on fake cargo files: a fresh
# programme goes on, a stale or listless one stops with code 2 (08/12/2026: a fresh programme killed the script in
# silence, `[ … ] && { … }` last in the loop; reading the text never saw it). Defects, empty = right.
fraicheur() {
  _z=$(mktemp -d); mkdir -p "$_z/debug"
  { echo 'set -eu'; echo "ZONE=$_z; PROGRAMME_GARDE=$_z/aside"; awk '/^bin=/,/^\[ -z "\$perime" \]/' "$1"; echo 'echo FRESH'; } > "$_z/f.sh"
  echo x > "$_z/a.rs"; echo x > "$_z/b.rs"; touch -d '2026-01-01 00:00' "$_z/a.rs" "$_z/b.rs"
  printf '%s: %s %s\n' "$_z/debug/coquille" "$_z/a.rs" "$_z/b.rs" > "$_z/debug/coquille.d"; : > "$_z/debug/coquille"; chmod +x "$_z/debug/coquille"
  _o=$(sh "$_z/f.sh" 2>&1); _c=$?; [ "$_c" = 0 ] && [ "${_o##*FRESH}" = "" ] || echo "fresh programme stopped (code $_c, « $_o »)"
  touch "$_z/b.rs"; touch -d '2026-06-01 00:00' "$_z/debug/coquille"; touch -d '2026-07-01 00:00' "$_z/b.rs"
  sh "$_z/f.sh" > /dev/null 2>&1; _c=$?; [ "$_c" = 2 ] || echo "stale programme not refused with code 2 (code $_c)"
  rm "$_z/debug/coquille.d"; sh "$_z/f.sh" > /dev/null 2>&1; _c=$?; [ "$_c" = 2 ] || echo "programme without cargo's input list not refused with code 2 (code $_c)"
  rm -rf "$_z"
}
A="$racine/tests/banc/assay"
d=$(juge "$A/commun.sh" "$A/rust.sh" "$A/programme.sh" "$racine/vm_coquille.sh"; fraicheur "$racine/vm_coquille.sh")
[ -z "$d" ] && ok "bench --vm: programme built once by the rust step before the VM, placed by freshness of cargo's own inputs" \
  || ko "bench --vm programme: $(echo "$d" | tr '\n' ';')"
t=$(mktemp -d)
sed 's/ \$programme_vm\${_a/${_a/' "$A/commun.sh" > "$t/r"; [ -n "$(juge "$t/r" "$A/rust.sh" "$A/programme.sh" "$racine/vm_coquille.sh")" ] || ko "guard 78 BLIND: rust step without the programme"
sed 's/test -j 6 --no-fail-fast${vm:+ $(traits_tests "$@")}/test -j 6 --no-fail-fast/' "$A/rust.sh" > "$t/q"; [ -n "$(juge "$A/commun.sh" "$t/q" "$A/programme.sh" "$racine/vm_coquille.sh")" ] || ko "guard 78 BLIND: tests without the programme's features"
sed 's/^  _t="${programme_vm#--bin coquille }"$/&; echo "$_t"; return 0/' "$A/commun.sh" > "$t/f"; [ -n "$(juge "$t/f" "$A/rust.sh" "$A/programme.sh" "$racine/vm_coquille.sh")" ] || ko "guard 78 BLIND: the foundation's features on a crate under it"
sed 's/^programme_vm=.*/programme_vm="--bin coquille"/' "$A/commun.sh" > "$t/c"; [ -n "$(juge "$t/c" "$A/rust.sh" "$A/programme.sh" "$racine/vm_coquille.sh")" ] || ko "guard 78 BLIND: source without essais"
{ cat "$A/programme.sh"; echo 'compiler_coquille "build $programme_vm"'; } > "$t/p"; [ -n "$(juge "$A/commun.sh" "$A/rust.sh" "$t/p" "$racine/vm_coquille.sh")" ] || ko "guard 78 BLIND: programme step compiling"
{ sed 's/^dep=\$bin\.d$/dep=x/' "$racine/vm_coquille.sh"; echo 'perime=$(find "$ici/coquille/src" -newer "$bin" -print -quit)'; } > "$t/v"; [ -n "$(juge "$A/commun.sh" "$A/rust.sh" "$A/programme.sh" "$t/v")" ] || ko "guard 78 BLIND: freshness by folder dates"
sed 's/if \[ "\$f" -nt "\$bin" \]; then echo "\$f"; break; fi; done)/[ "$f" -nt "$bin" ] \&\& { echo "$f"; break; }; done)/' "$racine/vm_coquille.sh" > "$t/s"
grep -q '&& { echo "$f"; break; }; done)' "$t/s" && [ -n "$(fraicheur "$t/s")" ] || ko "guard 78 BLIND: freshness that dies under set -e"
# Programme gone with its build zone (08/12: forge gives the zone back after 10 idle min; nothing changed, the rust step
# selected nothing, the programme step found no programme: bench RED). The rust step's rules (assay C34) MUST ask
# vm_coquille.sh's own freshness (`--frais`, answered AFTER the freshness lines) when the pass has a vm step, and then
# select the programme's crate.
zone() {   # zone <assay/regles-rust.txt> <vm_coquille.sh>: defects
  appelle "$1" '^fresh-check sh vm_coquille[.]sh --frais$' || echo "rust selection blind to a programme gone with its zone"
  appelle "$1" '^fresh-when vm$' || echo "freshness never asked when the pass has a vm step"
  appelle "$1" '^fresh-select -p coquille$' || echo "a missing programme selects no build"
  awk '/^\[ -z "\$perime" \]/ { p = NR } /--frais \]; then exit 0/ { f = NR } END { if (!p || !f || f < p) print "--frais answered before (or without) the freshness lines" }' "$2"
}
d=$(zone "$A/regles-rust.txt" "$racine/vm_coquille.sh")
[ -z "$d" ] && ok "bench --vm: a programme gone with its build zone is rebuilt by the rust step" || ko "bench --vm zone: $(echo "$d" | tr '\n' ';')"
grep -v 'vm_coquille.sh --frais' "$A/regles-rust.txt" > "$t/z"; [ -n "$(zone "$t/z" "$racine/vm_coquille.sh")" ] || ko "guard 78 BLIND: selection without the freshness question"
awk '/--frais \]; then exit 0/ { next } { print } /^ici=/ { print "if [ \"${1:-}\" = --frais ]; then exit 0; fi" }' "$racine/vm_coquille.sh" > "$t/w"; [ -n "$(zone "$A/regles-rust.txt" "$t/w")" ] || ko "guard 78 BLIND: --frais before the freshness lines"
rm -rf "$t"
ok "single build guard: nine sabotages played"
exit $rouge
