#!/bin/sh
# BENCH RUST STEP: every run, with the VM or without, prints ONE « rust: build <duration>, N crate(s) rebuilt: ... »
# line into the bench journal (05/12/2026: without the VM the build happened inside `cargo test` and the journal never
# said what was rebuilt, so a slow rust step could not be explained). The summary is computed on a real cargo output.
# couvre: tests/banc/assay/rust.sh
# sabotage: the summary only on the VM path ; the summary that no longer counts the crates ; tests that stop at the first red crate ; a red test run without its cause ; a red build without its cause ; Windows unreachable called red ; what the step waited on no longer printed after the test results
. "$(dirname "$0")/commun.sh"
R="$racine/tests/banc/assay/rust.sh"
juge() {   # juge <rust.sh>: both paths summed up, and the summary right on a sample cargo output
  grep -q 'resume /tmp/banc-rust-construction.txt' "$1" && grep -q '\[ -n "\$vm" \] || resume /tmp/banc-rust.txt' "$1" || return 1
  # Every red test named by ONE bench (09/12/2026): cargo test without --no-fail-fast stops at the first red crate.
  grep -q '^compiler_coquille "test -j 6 --no-fail-fast' "$1" || return 1
  # A red test run names its cause (20/12/2026: forge code 4, no line matched): the tail line is EXECUTED.
  f=$(mktemp); printf 'x\r\nforge: refused by the memory door\r\n' > "$f"
  l=$(grep '^\[ \$c -eq 0 \] || tail -n 3 /tmp/banc-rust.txt' "$1" | sed "s|/tmp/banc-rust.txt|$f|" | { echo c=4; cat; } | sh)
  rm -f "$f"; [ "$(echo "$l" | tail -n 1)" = "rust test exit 4: forge: refused by the memory door" ] || return 1
  # A red BUILD names its cause too, and a dead channel to Windows is UNKNOWN (23/12/2026): the block is EXECUTED.
  f=$(mktemp); sed -n '/^  \[ "\$c_rust" = 0 \] ||/,/exit 1; }$/p' "$1" | sed "s|/tmp/banc-rust-construction.txt|$f|g" > "$f.sh"
  printf 'x\r\nstrange last line\r\n' > "$f"; l=$(c_rust=1 sh "$f.sh"); k=$?
  printf '<3>WSL ERROR: UtilAcceptVsock:281: accept4 failed 110\n' > "$f"; m=$(c_rust=1 sh "$f.sh"); n=$?
  rm -f "$f" "$f.sh"
  [ $k = 1 ] && [ "$(echo "$l" | tail -n 1)" = "rust build exit 1: strange last line" ] || return 1
  [ $n = 3 ] && has "$m" 'reparer-canal' || return 1
  f=$(mktemp); printf '   Compiling coquille-sizes v0.1.0 (/x)\r\n   Compiling coquille v0.1.0 (/x)\r\n    Finished `test` profile [unoptimized + debuginfo] target(s) in 4.21s\r\n' > "$f"
  l=$(sed -n '/^resume()/,/; }$/p' "$1" | { cat; echo "resume $f"; } | sh)
  rm -f "$f"
  [ "$l" = "rust: build 4.21s, 2 crate(s) rebuilt: coquille-sizes coquille" ] || return 1
  # What the step waited on, EXECUTED on a real door + restore output, and printed after the test results (20/12/2026).
  f=$(mktemp); printf 'forge: not admitted yet (refused for now by the memory door: x)\r\nhot zone restored from D: in 5854 ms\r\n' > "$f"
  l=$(sed -n '/^attente()/,/; }$/p' "$1" | { cat; echo "attente $f"; } | sh)
  rm -f "$f"; [ "$l" = "rust: waited: zone restored 1 time(s) (ms: 5854), memory door refused 1 time(s)" ] || return 1
  awk '/grep -a .\^test result./ {t = NR} /^attente \$\{vm:\+/ {a = NR} END {exit !(t && a > t)}' "$1"
}
juge "$R" && ok "bench rust step: one « rust: build » line with or without the VM" \
  || ko "bench rust step: the « rust: build » line is missing on a path, or wrong ($R)"
t=$(mktemp)
for s in 's/^attente \${vm:+.*$//' 's/^\[ -n "\$vm" \] || resume \/tmp\/banc-rust.txt$//' 's/n++; //' 's/ --no-fail-fast//' 's/^\[ \$c -eq 0 \] || tail/: || tail/' 's/ || tail -n 3 .tmp.banc-rust-construction.*$//' '/WSL ERROR.*&& {/d'; do
  sed "$s" "$R" > "$t"
  [ "$(md5sum < "$t")" = "$(md5sum < "$R")" ] && ko "sabotage without effect: $s"
  juge "$t" && ko "rust summary guard BLIND on: $s" || ok "guard seen red on its sabotage: $s"
done
rm -f "$t"
exit $rouge
