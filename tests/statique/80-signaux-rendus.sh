# STARTED PROGRAMME = EMPTY SIGNAL MASK (02/12/2026). The coquille BLOCKS SIGTERM (signalfd, bounded stop) and a child
# inherits the mask at exec: orca started with SigBlk 0x4000 ignored `pkill -TERM` (route 49 RED). std::process does
# NOT reset it. Every `Command::new` of the coquille MUST go through `launching::signals_renders`.
# TYPED exceptions (closed list): essai = test code that never runs in the coquille in service.
# couvre: coquille/src coquille/crates
# sabotage: a bare Command::new added in a piece ; a dead exception
. "$(dirname "$0")/commun.sh"
ESSAIS="dictation/proof.rs:Command::new(&argv[0]) core_tests_compositor.rs:Command::new(\"sleep\") png_written.rs:Command::new(\"python3\")"
defauts() {   # defauts <coquille root>: bare starts, one line each
  grep -rn 'Command::new' "$1/src" "$1/crates" --include=*.rs | grep -v 'signals_renders(' | while IFS= read -r l; do
    ok_e=0
    for e in $ESSAIS; do
      f=${e%%:*}; m=${e#*:}
      case "$l" in *"/$f:"*"$m"*) ok_e=1 ;; esac
    done
    [ $ok_e = 1 ] || echo "$l"
  done
  for e in $ESSAIS; do
    f=${e%%:*}; m=${e#*:}
    grep -qF "$m" "$1/src/$f" 2>/dev/null || echo "dead exception: $e"
  done
}
d=$(defauts "$racine/coquille")
[ -z "$d" ] && ok "coquille: every started programme leaves with an empty signal mask (signals_renders)" \
  || ko "programme started without signals_renders (it will ignore SIGTERM): $(echo "$d" | cut -c1-160 | tr '\n' ';')"
t=$(mktemp -d); mkdir -p "$t/src/bar" "$t/crates" "$t/src/dictation"
cp "$racine/coquille/src/dictation/proof.rs" "$t/src/dictation/"; cp "$racine/coquille/src/core_tests_compositor.rs" "$racine/coquille/src/png_written.rs" "$t/src/"
printf 'fn f() { std::process::Command::new("orca").spawn(); }\n' > "$t/src/bar/mod.rs"
[ -n "$(defauts "$t")" ] && ok "signals guard seen red on a bare start" || ko "signals guard BLIND"
rm "$t/src/bar/mod.rs" "$t/src/png_written.rs"
[ -n "$(defauts "$t")" ] && ok "signals guard seen red on a dead exception" || ko "signals guard BLIND (dead exception)"
rm -rf "$t"
exit $rouge
