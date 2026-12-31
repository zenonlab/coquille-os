#!/bin/sh
# WHAT RUNS IN A TERMINAL OUTLIVES A CRASH OF THE DESKTOP, WHATEVER OPENED THE TERMINAL (31/12/2026). The script is RUN on
# real pseudo-terminals (tests/outils/terminal-essai.py: desktop killed, window closed, program run by name). And no second
# way exists: a foot started with a command outside terminal-garde.sh, a marker or a « is Hyprland dead? » written outside
# reprise.sh = RED.
# couvre: coquille foot.ini hyprland.lua outils tests/outils/terminal-essai.py *.sh
# sabotage: window closed read as a crash ; foot started with a command beside the door ; foot.ini without its guarded shell ; terminals never brought back ; marker written elsewhere ; the same behind an option
. "$(dirname "$0")/commun.sh"
g=coquille/terminal-garde.sh; r=coquille/reprise.sh
essai() { python3 -I "$racine/tests/outils/terminal-essai.py" "$1" 2>&1 | grep -v '^ok'; }
livres() { find . -type f \( -name '*.sh' -o -name '*.lua' -o -name '*.desktop' -o -path './coquille/src/*.rs' \) ! -path './tests/*' ! -name 'vm_*' ! -path './coquille/proto-*' ! -path '*/target/*' ! -path './.git/*' | sed 's|^[.]/||'; }
porte() {   # porte <files...>: a terminal started with a command, comments aside, that does not go through the door
  grep -nE '(^|[^[:alnum:]_./-])foot(client)?"?,? +(--[a-z-]+(=[^ ]+)? +)*("?-e|[$/~]|[^-|&;>)"#[:space:]]*/|sh |"[$])' "$@" /dev/null | grep -vE ':[0-9]+: *(#|//|--)' | grep -vE 'terminal-garde[.]sh|foot[.]ini|foot "[$]0" reprendre'
}
seul() {   # seul <files...>: the facts of the return after a crash written outside reprise.sh (tests hold the Rust names)
  grep -nE 'coquille-hyprland-(crashes|revenu|annonce|ouvertes|rouvrir)|hyprland[.]lock' "$@" /dev/null | grep -vE "^($r|coquille/src/settings/boot_health[.]rs|coquille/src/dock/places[.]rs|coquille/src/bus/hypr_silent[.]rs):"
}
cd "$racine" || exit 1
f=$(livres)
# shellcheck disable=SC2086 # one word per file name, none holds a space
d=$(essai "$racine/$g"; porte $f; seul $f
  grep -qx 'shell=/usr/lib/coquille/terminal-garde.sh' foot.ini || echo "foot.ini no longer opens the guarded shell"
  has "$(grep -v '^ *--' hyprland.lua)" 'terminal-garde.sh rouvrir' || echo "hyprland.lua no longer brings the terminals back"
  for x in terminal-garde.sh terminal-garde.conf reprise.sh; do has "$(cat coquille/PKGBUILD)" "\$pkgdir/usr/lib/coquille/$x" || echo "the package no longer ships $x"; done
  has "$(cat "$racine/$g")" '*/app.slice/*.service)' && grep -q '^  [$]hors tmux ' "$racine/$g" || echo "the work of a startup app stays in its unit: failed the day its terminal is closed")
[ -z "$d" ] && ok "a terminal's work outlives the desktop, one door for all" || ko "terminals: $(printf '%s' "$d" | tr '\n' ';')"
t=$(mktemp -d); cp coquille/reprise.sh coquille/terminal-garde.conf "$t/"
sed 's/ && hyprland_vivant; then/; then/' "$g" > "$t/s1.sh"; [ -n "$(essai "$t/s1.sh")" ] && ok "work ended with the desktop seen red" || ko "guard BLIND: work ended with the desktop"
sed 's/ && hyprland_vivant; then/ \&\& false; then/' "$g" > "$t/s2.sh"; [ -n "$(essai "$t/s2.sh")" ] && ok "window closed read as a crash seen red" || ko "guard BLIND: window closed read as a crash"
printf 'foot -e htop\n' > "$t/s3.sh"; [ -n "$(porte "$t/s3.sh")" ] && ok "a terminal beside the door seen red" || ko "guard BLIND: a terminal beside the door"
printf '["foot", "-e", "htop"]\n' > "$t/s4.rs"; [ -n "$(porte "$t/s4.rs")" ] && ok "the same in Rust seen red" || ko "guard BLIND: a terminal beside the door, in Rust"
printf 'rm $XDG_RUNTIME_DIR/coquille-hyprland-revenu\n' > "$t/s5.sh"; [ -n "$(seul "$t/s5.sh")" ] && ok "a second marker seen red" || ko "guard BLIND: second marker"
printf 'Exec=foot --working-directory=/home/x $HOME/.local/bin/claude\n' > "$t/s6.sh"; [ -n "$(porte "$t/s6.sh")" ] && ok "the same behind an option seen red" || ko "guard BLIND: a terminal beside the door, behind an option"
rm -rf "$t"
exit $rouge
