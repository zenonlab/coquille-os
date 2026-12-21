# The checks themselves (tests/statique/NN-*.sh): each reads commun.sh as its first instruction, declares
# `# couvre:` (otherwise the bench does not know when to replay it) and `# sabotage:` (a guard never seen red protects nothing),
# ends with `exit $rouge`, redefines neither ok nor ko, and carries a unique number.
# couvre: tests/statique tests/verifier.sh
# sabotage: a check without headers, that redefines ko, without exit, with a number already taken, that reads HEAD through git archive; a silenced mute check; a verifier.sh that starts by number
. "$(dirname "$0")/commun.sh"
# 🛑 ONE awk pass over ALL the checks, never a file × command loop (05/12/2026: 7 processes × 100 files =
# 4.6 s under the bench's load, critical path of the static step beyond its 5 s). Empty file = everything missing.
defauts() {
  LC_ALL=C awk '
    function fin() {
      if (premier != ". \"$(dirname \"$0\")/commun.sh\"") print n " does not read commun.sh first"
      if (!couvre) print n " without « # couvre: »"
      if (!sabotage) print n " without « # sabotage: »"
      if (dernier != "exit $rouge") print n " does not end with exit $rouge"
      if (redef) print n " redefines ok or ko"
      # .git is on /mnt/c: a git archive costs ~1 s there (04/12: 19-budgets 2.4 s ⇒ 0.2 s with git show / git grep).
      if (lit_arch) print n " reads HEAD through git-archive (1 s on /mnt/c: git show or git grep)"
    }
    FNR == 1 { if (n != "") fin(); n = FILENAME; sub(/.*\//, "", n); vu[n] = 1
      premier = ""; couvre = sabotage = redef = lit_arch = 0 }
    { dernier = $0 }
    premier == "" && !/^#/ && !/^[[:space:]]*$/ { premier = $0 }
    /^# couvre: ./ { couvre = 1 }
    /^# sabotage: ./ { sabotage = 1 }
    /^[[:space:]]*(ok|ko)\(\)/ { redef = 1 }
    !/^[[:space:]]*#/ && /git .*[[:space:]]arch(ive)[[:space:]]/ { lit_arch = 1 }
    END { if (n != "") fin()
      for (i = 1; i < ARGC; i++) { f = ARGV[i]; sub(/.*\//, "", f); if (!(f in vu)) { n = f; premier = dernier = ""; couvre = sabotage = redef = lit_arch = 0; fin() } } }
  ' "$1"/[0-9]*.sh
  ls "$1"/[0-9]*.sh | sed 's|.*/||; s/-.*//' | sort | uniq -d | sed 's/^/duplicate number: /'; }
d=$(defauts "$(dirname "$0")")
[ -z "$d" ] && ok "static checks: $(ls "$(dirname "$0")"/[0-9]*.sh | wc -l), each with commun.sh, couvre, sabotage, exit" || ko "static checks: $(echo "$d" | tr '\n' ';')"
t=$(mktemp -d); printf 'ko() { :; }\n' > "$t/01-a.sh"; printf '# couvre: x\n' > "$t/01-b.sh"
[ "$(defauts "$t" | wc -l)" -ge 8 ] && ok "checks guard seen red on a malformed check" || ko "checks guard BLIND"
printf '. "$(dirname "$0")/commun.sh"\n# couvre: x\n# sabotage: x\ngit -C "$racine" arch''ive HEAD x | tar -x\nexit $rouge\n' > "$t/02-c.sh"
defauts "$t" | grep -q "^02-c.sh reads HEAD through git-arch" && ok "guard seen red on a check that reads HEAD through git archive" || ko "guard BLIND (git archive)"
rm -rf "$t"
# Check exited in error WITHOUT a ROUGE line: verifier.sh MUST name it (30/11: suite red, no check cited).
# 🛑 Its OWN memo store (MEMO): the real one was emptied by this copy (17/12/2026, 284 entries to 0; guard 163).
muet() { t=$(mktemp -d); mkdir -p "$t/statique"; cp "$1" "$t/verifier.sh"; printf 'exit 3\n' > "$t/statique/01-muet.sh"
  MEMO="$t/memo" sh "$t/verifier.sh" 2>&1 | grep -q '^ROUGE  01-muet: exit code 3 without a message' || echo x; rm -rf "$t"; }
v="$racine/tests/verifier.sh"
[ -z "$(muet "$v")" ] && ok "verifier.sh names a mute check (non-zero code without a ROUGE line)" || ko "verifier.sh: a mute check turns the suite red without being named"
s=$(mktemp); grep -v 'without a message' "$v" > "$s"
[ -n "$(muet "$s")" ] && ok "guard seen red on a verifier.sh that hides the mute check" || ko "guard BLIND (mute check)"
rm -f "$s"
# Longest first (03/12): verifier.sh starts in the order of the last measured durations (statique-ms), never
# by number (90-copies started last: 9.9 s for a budget of 5).
# The start line may run only the checks left to play (memo of verifier.sh, 15/12: `ordre $a_jouer`): what is judged is
# that WHATEVER goes to xargs goes through `ordre`, never a list by number.
plus_longs() { grep -q '^[^#]*ordre [^|]*| xargs -P' "$1" && ! grep -q '^[^#]*printf [^|]*| xargs -P' "$1" && grep -q '^[^#]*statique-ms' "$1" && grep -q 'sort -rn' "$1"; }
plus_longs "$v" && ok "verifier.sh starts the longest checks first" || ko "verifier.sh no longer starts the longest first (order of durations)"
s=$(mktemp); sed 's/ordre \([^|]*\)| xargs/printf "%s\\n" \1| xargs/' "$v" > "$s"
plus_longs "$s" && ko "order guard BLIND" || ok "order guard seen red on a start by number"
rm -f "$s"
exit $rouge
