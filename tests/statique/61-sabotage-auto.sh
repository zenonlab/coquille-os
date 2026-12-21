# AUTOMATIC SABOTAGE (operator, 01/12/2026: « the bench must fight your biases »): assay breaks an ADDED line of the
# change (never a test, never a comment) and ALWAYS puts the code back, at each exit and at the next entry (CONTRACT
# C14). The rule of the original tests/banc script lives as assay's oracle since 20/12/2026 (old_bench.rs, C20).
# couvre: assay.conf
# sabotage: a rust step without `mutation judge` ; a red word reduced to « panicked »
. "$(dirname "$0")/commun.sh"
k=$(memo_cle "$racine/assay.conf")
if memo_lire 61-sabotage "$k" > /dev/null; then ok "sabotage-auto: kept verdict (same assay.conf)"; exit $rouge; fi
# Since 04/12 the bench is assay: sabotaged code put back at EACH exit and at the next entry = assay's CONTRACT C14;
# the chosen line is assay's (oracle of the original saboter.sh: old_bench.rs, C20). The project's part: the RUST tests also judge the break,
# BEFORE the VM (01/12: a pure decision seen red by Rust was announced BLIND) ⇒ the rust step carries
# `mutation judge` and its red word (`red-word test failed`: cargo says it for EVERY failed test, a crash included, never for a build error; 13/12 a stack overflow killed greetd.rs:94 with no « panicked », counted « did not build »), and passes before the vm step.
rust_juge() { awk '/^step / {s = $2; if (s == "vm" && !j) exit 1} s == "rust" && /^mutation judge$/ {m = 1} s == "rust" && /^red-word test failed$/ {w = 1} {j = m && w} END {exit !(m && w)}' "$1"; }
rust_juge "$racine/assay.conf" && ok "auto sabotage: the Rust tests of the broken crate judge before the VM (Rust red = seen)" \
  || ko "auto sabotage: Rust tests missing from the verdict (a line judged by Rust alone would be called BLIND)"
t=$(mktemp -d); grep -v '^mutation judge$' "$racine/assay.conf" > "$t/a.conf"
rust_juge "$t/a.conf" && ko "Rust sabotage guard BLIND" || ok "Rust sabotage guard seen red on a bench without Rust tests"
sed 's/^red-word test failed$/red-word panicked/' "$racine/assay.conf" > "$t/a.conf"
rust_juge "$t/a.conf" && ko "red word guard BLIND (a test that crashes without « panicked » would be « did not build »)" || ok "red word guard seen red on « panicked » alone"
rm -rf "$t"
[ "$rouge" = 0 ] && memo_garder 61-sabotage "$k" vert
exit $rouge
