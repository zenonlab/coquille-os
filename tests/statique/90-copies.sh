# MANDATORY CENTRALISATION (operator, 02/12/2026: « make decentralisation impossible »): a block of code
# copied from one file to another = RED. Tool = `assay copies` (zenonlab/assay, crate assay-copies: jscpd 4.3.0's
# verdict reproduced token for token, proven on 06/12/2026 on the whole repository at 5 threshold pairs and on planted
# copies), Rust + shell + PowerShell, 5 lines / 50 tokens at least. RATCHET 90-copies.cliquet: the number of copies
# only GOES DOWN (22 measured on 02/12, 0 on 03/12: each copy goes up to the coquille's SOCLE, never a piece that
# copies another). More copies ⇒ RED; fewer ⇒ RED as long as the ratchet has not gone down.
# 🛑 Never raise the ratchet, never widen the exclusions to make it pass: extract the copy.
# Excluded: frozen prototypes (proto-*, commun/), build targets.
# couvre: coquille/src coquille/crates coquille/outils tests outils *.sh *.ps1
# sabotage: assay blind on two identical Rust, shell or PowerShell files ; ratchet judged backwards
. "$(dirname "$0")/commun.sh"
# 🛑 SPEED (MEASURED on 06/12/2026, tmpfs, 12 cores): jscpd 3.5-4.7 s per run (two runs in parallel + a kept result
# were needed to hold the budget); `assay copies` 71-95 ms for EVERYTHING in one run ⇒ no kept result, no node, no npm.
# NEVER bring back a memo here: its key (hash of every scanned file) costs as much as the scan itself.
command -v assay > /dev/null || { ko "copies: assay missing from PATH (cargo install --git https://github.com/zenonlab/assay assay)"; exit $rouge; }
ignore='node_modules,target,proto-*,commun'
d=$(mktemp -d)
# Sabotage material: two identical files per language, cut from real sources of the repository (40 lines each).
for f in coquille/src/png_read.rs tests/verifier.sh outils/installer-linux.ps1; do
  e=${f##*.}; awk 'NR <= 40' "$racine/$f" > "$d/a.$e"; cp "$d/a.$e" "$d/b.$e"
done
cd "$racine" && { assay copies --ignore "$ignore" coquille/src coquille/crates coquille/outils tests outils $(ls *.sh *.ps1 2>/dev/null) > "$d/n" 2> "$d/err" & \
  (cd "$d" && assay copies --list a.rs b.rs a.sh b.sh a.ps1 b.ps1 > "$d/s" 2>&1) & wait; }
n=$(head -1 "$d/n")
juge() {   # juge <mesure> <cliquet>
  case "$1" in *[!0-9]*|'') echo "unreadable measure ($1): assay without \`copies\`? $(head -c 300 "$d/err")"; return;; esac
  [ "$1" -gt "$2" ] && echo "$(( $1 - $2 )) copy(ies) more than the ratchet ($2): extract to the socle, never raise the ratchet"
  [ "$1" -lt "$2" ] && echo "copies down to $1: write $1 in tests/statique/90-copies.cliquet (ratchet that only goes down)"
  return 0
}
c=$(cat "$racine/tests/statique/90-copies.cliquet")
r=$(juge "$n" "$c")
[ -z "$r" ] && ok "copies: $n copied block(s), ratchet $c held (target 0)" || ko "copies: $r"
# Sabotages: the tool sees two identical files in EACH language; the judge refuses more AND fewer than the ratchet.
a=""
for l in rust bash powershell; do grep -q "^$l [ab]\." "$d/s" || a="$a [assay blind on $l]"; done
[ -n "$(juge 23 22)" ] || a="$a [one more copy accepted]"; [ -n "$(juge 21 22)" ] || a="$a [ratchet not lowered accepted]"
rm -rf "$d"
[ -z "$a" ] && ok "copies guard seen red on its sabotages" || ko "copies guard BLIND:$a"
exit $rouge
