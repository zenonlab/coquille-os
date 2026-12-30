# SETTINGS PERSISTENT BY CONSTRUCTION (operator, 01/12/2026: « all settings must survive a restart,
# universal; be sure that each new setting, wherever it comes from, will be persistent »). A Hyprland setting goes
# through `Context::set_hypr` (piece.rs: keeps THEN applies). Any other `eval` (`transient_hypr`, `argv_eval` of bus::hypr) = RED, except a
# PASSING GESTURE of the closed list below (wanted state not kept, with its reason). Dead exception = RED too.
# couvre: coquille/src
# A page of several options keeps ONLY what the user changed (30/12/2026: a mouse speed kept the day's `follow_mouse`, and
# the corrected default never reached the PC): `hypr::config` outside the dialect carries ONE option, a page goes through
# `hypr::config_chosen`.
# sabotage: a hyprctl eval added outside the door ; a dead exception ; a whole page kept by hypr::config
. "$(dirname "$0")/commun.sh"
PASSAGERS="corners/mod.rs:corner gesture (show the desktop), no setting
dictation/mod.rs:Escape shortcut set during dictation then removed
gamemode/mod.rs:game mode full-screen state, put back on exit
dashboard/mod.rs:game mode toggle from the dashboard, passing state
settings/access_piece.rs:accessibility magnifier, passing zoom like Windows'"
defauts() {   # defauts <src folder>
  # Files that apply Lua WITHOUT keeping it (`transient_hypr`, `argv_eval`), outside comments and tests; door and dialect excepted.
  motif='transient_hypr[(]|argv_eval[(]|"eval"'   # [(] and not \( : awk -v eats the backslash
  for f in $(grep -rlE "$motif" "$1" --include='*.rs' | sans_tests "$1"); do
    r=${f#"$1"/}; case $r in piece.rs|bus/hypr.rs) continue ;; esac
    awk -v m="$motif" 'pend && /[^[:space:]]/ { pend = 0; if ($0 ~ /^[[:space:]]*(pub(\([a-z]+\))? )?mod [a-z_0-9]+ *\{/) tests = 1 } /^[[:space:]]*#\[cfg\(test\)\][[:space:]]*$/ { pend = 1 } tests {exit} /^[[:space:]]*\/\// {next} $0 ~ m {t = 1} END {exit !t}' "$f" || continue
    echo "$PASSAGERS" | cut -d: -f1 | grep -qx "$r" || echo "$r: Lua applied OUTSIDE the door (Context::set_hypr: keeps then applies)"
  done
  echo "$PASSAGERS" | cut -d: -f1 | while read -r r; do grep -qE "$motif" "$1/$r" 2>/dev/null || echo "dead exception: $r"; done
  # A TRIAL (attempt_hypr, 01/12) MUST end: the file that opens it also calls `.keep(` AND `.cancel(`.
  for f in $(grep -rl 'attempt_hypr(' "$1" --include='*.rs' | sans_tests "$1"); do
    r=${f#"$1"/}; [ "$r" = piece.rs ] && continue
    grep -q '\.keep(' "$f" && grep -q '\.cancel(' "$f" || echo "$r: setting trial never kept or never cancelled"
  done
}
d=$(defauts "$racine/coquille/src")
[ -z "$d" ] && ok "settings: every Hyprland setting kept then applied through the single door (typed passing gestures)" || ko "settings: $(echo "$d" | tr '\n' ';')"
grep -q 'settings_hypr::set(key, lua.text())' "$racine/coquille/src/piece.rs" && grep -q 'self.launch(&argv_eval(lua))' "$racine/coquille/src/piece.rs" \
  && ok "set_hypr door: keeps THEN applies" || ko "set_hypr door missing or incomplete (piece.rs)"
t=$(mktemp -d); cp -r "$racine/coquille/src" "$t/src"; printf 'fn x(c: &mut C) { c.transient_hypr(&hypr::mode_game(true)); }\n' > "$t/src/bar/fuite.rs"
[ -n "$(defauts "$t/src")" ] && ok "persistent settings guard seen red on Lua applied outside the door" || ko "persistent settings guard BLIND"
rm -rf "$t"
t=$(mktemp -d); cp -r "$racine/coquille/src" "$t/src"; printf 'fn y(c: &mut C) { let e = c.attempt_hypr("k", "a", "b"); e.keep(c); }\n' > "$t/src/bar/essai.rs"
defauts "$t/src" | grep -q 'never kept or never cancelled' && ok "guard seen red on a trial never cancelled" || ko "trials guard BLIND"
rm -rf "$t"
pages() {   # pages <src folder>: shipped `hypr::config(` that carries more than one option, or a list built elsewhere
  for f in $(grep -rl 'hypr::config(' "$1" --include='*.rs' | sans_tests "$1"); do
    r=${f#"$1"/}; [ "$r" = bus/hypr.rs ] && continue
    awk -v r="$r" '/^[[:space:]]*#\[cfg\(test\)\]/ {exit} /^[[:space:]]*\/\// {next} /hypr::config[(]/ && ($0 !~ /hypr::config[(]&[[][(]"[^"]*", [^"]*[)][]][)]/) {print r ": a whole page kept (hypr::config_chosen keeps what the user changed)"}' "$f"
  done
}
v=$(pages "$racine/coquille/src"); [ -z "$v" ] && ok "settings: a page keeps only what the user changed" || ko "settings: $v"
t=$(mktemp -d); mkdir -p "$t/src/bar"; printf 'fn z() { hypr::config(&page(s)) }\n' > "$t/src/bar/page.rs"
printf 'fn z() { hypr::config(&[("a.b", Value::Yes(true)), ("a.c", Value::Yes(true))]) }\n' > "$t/src/bar/deux.rs"
[ "$(pages "$t/src" | wc -l)" = 2 ] && ok "pages guard seen red on a whole page" || ko "pages guard BLIND"
rm -rf "$t"
exit $rouge
