# COQUILLE INDEPENDENT OF HYPRLAND (operator, 01/12/2026: « as long as we can do everything »): everything specific to
# Hyprland (`hyprctl`, socket `.socket.sock`/`.socket2.sock`, requests `j/…`, Lua `hl.…`) lives in the bus's hypr
# module (`bus/hypr.rs`, `bus/hypr_help.rs`, `bus/hypr_shortcuts.rs`) or the settings door (`settings_hypr.rs`, `piece.rs`). Replacing Hyprland
# (module of another compositor, or home-made engine on Smithay) = rewriting these files only. A piece goes through
# `Reading`, `Lua` (opaque: only bus::hypr makes some) and the Contexte's doors. Comments and tests ignored.
# TYPED exception (closed list, dead = RED): programs.rs, the CLOSED list of started programmes (hyprctl is
# named there because bus::hypr's argv start it).
# couvre: coquille/src
# sabotage: a `"hyprctl"` placed in a piece ; an option name placed in a piece ; a JSON field read in a piece ; a dead exception
. "$(dirname "$0")/commun.sh"
PERMIS="bus/hypr.rs bus/hypr_help.rs bus/hypr_shortcuts.rs bus/hypr_window.rs bus/hypr_place.rs bus/hypr_silent.rs bus/monitors.rs settings_hypr.rs piece.rs"
EXCEPTIONS="programs.rs:closed list of started programmes (hyprctl, started by bus::hypr's argv)"
# + Hyprland OPTION name (`"input:…"`, 02/12: typed readings, `bus::hypr::OptionHypr` alone names them)
# + Hyprland JSON field read (`field("activeWorkspace")`…: screens, windows, desktops arrive TYPED through the Context).
motif='hyprctl|[.]socket2?[.]sock|"j/|hl[.][a-z_]+[.(]|"(input|cursor|animations|general|decoration|misc|binds|gestures):|field[(]"(address|workspace|activeWorkspace|specialWorkspace|mapped|focusHistoryID|availableModes|mirrorOf|stableId|refreshRate|currentFormat)"'   # [.] and not \. : awk -v eats the backslash
fuites() {   # fuites <src folder>
  for f in $(grep -rlE "$motif" "$1" --include='*.rs' | sans_tests "$1"); do
    r=${f#"$1"/}
    case " $PERMIS " in *" $r "*) continue ;; esac
    l=$(awk -v m="$motif" 'pend && /[^[:space:]]/ { pend = 0; if ($0 ~ /^[[:space:]]*(pub(\([a-z]+\))? )?mod [a-z_0-9]+ *\{/) tests = 1 } /^[[:space:]]*#\[cfg\(test\)\][[:space:]]*$/ { pend = 1 } tests {exit} /^[[:space:]]*\/\// {next} { x = $0; sub(/\/\/.*/, "", x) } x ~ m {print NR; exit}' "$f")
    [ -n "$l" ] || continue
    echo "$EXCEPTIONS" | cut -d: -f1 | grep -qx "$r" || echo "$r:$l: Hyprland-specific call outside the bus's hypr module"
  done
  echo "$EXCEPTIONS" | cut -d: -f1 | while read -r r; do grep -qE "$motif" "$1/$r" 2>/dev/null || echo "dead exception: $r"; done
}
d=$(fuites "$racine/coquille/src")
[ -z "$d" ] && ok "Hyprland isolated: no Hyprland-specific call outside bus::hypr and the settings door" || ko "Hyprland isolated: $(echo "$d" | tr '\n' ';')"
t=$(mktemp -d); cp -r "$racine/coquille/src" "$t/src"; printf 'fn x(c: &mut C) { c.launch(&["hyprctl", "dispatch", "x"]); }\n' > "$t/src/bar/fuite.rs"
fuites "$t/src" | grep -q 'bar/fuite.rs' && ok "isolated Hyprland guard seen red on a hyprctl in a piece" || ko "isolated Hyprland guard BLIND"
rm -rf "$t"
t=$(mktemp -d); cp -r "$racine/coquille/src" "$t/src"; printf 'const O: &str = "input:sensitivity";\n' > "$t/src/settings/fuite.rs"
fuites "$t/src" | grep -q 'settings/fuite.rs' && ok "isolated Hyprland guard seen red on an option name in a piece" || ko "isolated Hyprland guard BLIND (option name)"
rm -rf "$t"
t=$(mktemp -d); cp -r "$racine/coquille/src" "$t/src"; printf 'fn f(m: &Json) -> Option<&Json> { m.field("activeWorkspace") }\n' > "$t/src/dock/fuite.rs"
fuites "$t/src" | grep -q 'dock/fuite.rs' && ok "isolated Hyprland guard seen red on a JSON field read in a piece" || ko "isolated Hyprland guard BLIND (JSON field)"
rm -rf "$t"
t=$(mktemp -d); cp -r "$racine/coquille/src" "$t/src"; sed -i '/"hyprctl",/d' "$t/src/programs.rs"
fuites "$t/src" | grep -q 'dead exception: programs.rs' && ok "isolated Hyprland guard seen red on a dead exception" || ko "dead exceptions guard BLIND"
rm -rf "$t"
exit $rouge
