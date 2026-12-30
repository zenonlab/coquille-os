# NAMED commands (29/11/2026): every round button and every switch carries `name:`, and every interface that has some
# is plugged into the AT-SPI reading (`export { Targets }` + `targets::callback(` in its piece). Without a name, `coquille ordi` (and
# the AI that uses it) cannot activate it. Paid on 29/11: the touchpad switch and the arrows of the
# displays were mute, route 35 could not touch them; the dashboard was not plugged at all.
# TYPED exception (closed list):
#   barre = layer stuck at the top, clicked by coordinate (same exception as tests/statique/20-clics.sh).
# couvre: coquille/src coquille/theme
# sabotage: a `name:` removed from a switch ; a dashboard without `targets::callback(`
. "$(dirname "$0")/commun.sh"
src="$racine/coquille/src"
muets() {   # muets <.slint file>: ButtonRound/Switch without `name:` at their first level, « file:line »
  awk -v f="${1##*/coquille/}" '
    !dans && match($0, /(^|[^A-Za-z0-9_-])(ButtonRound|Switch)[ 	]*[{]/) {
      dans = 1; debut = NR; prof = 0; corps = ""; $0 = substr($0, RSTART) }
    dans {
      corps = corps " " $0; o = $0; prof += gsub(/[{]/, "", o); o = $0; prof -= gsub(/[}]/, "", o)
      if (prof <= 0) { dans = 0; if (corps !~ /(^|[;{ 	])name[ 	]*:/) print f ":" debut } }'  "$1"
}
defauts() {   # defauts <src folder>: one defect per line
  # Group windows of a piece (settings/<group>/ui.slint, 06/12/2026) count as the piece: p = the TOP folder.
  for f in "$1"/*/ui.slint "$1"/*/*/ui.slint; do
    [ -f "$f" ] || continue
    d=${f#"$1"/}; d="$1/${d%%/*}"
    muets "$f" | sed 's/$/: command without `name:` (invisible to coquille ordi)/'
    p=$(basename "$d")
    [ "$p" = barre ] && continue
    grep -qE '\b(Button|ButtonRound|Switch)[ \t]*\{' "$f" || continue
    grep -q 'export { Targets }' "$f" || echo "$p: interface with commands without \`export { Targets }\`"
    # A password form is plugged by its one door (`password_form!`), as long as that door itself is.
    grep -q 'targets::callback(' "$d"/*.rs || { grep -q 'password_form!(' "$d"/*.rs && grep -q 'targets::callback(' "$1/credentials.rs"; } || echo "$p: piece never plugged into the AT-SPI reading (\`targets::callback(\`)"
  done
}
d=$(defauts "$src")
[ -z "$d" ] && ok "every command is named and plugged into the AT-SPI reading" || ko "mute commands: $d"
t=$(mktemp -d); cp -r "$src/settings" "$src/dashboard" "$src/home" "$src/credentials.rs" "$t/"
sed -i '0,/name: [^;]*"Wi-Fi"[^;]*;/s///' "$t/settings/wifi/ui.slint"   # literal or @tr form
sed -i 's/targets::callback(/targets::forget(/' "$t/dashboard/mod.rs" "$t/credentials.rs"
d=$(defauts "$t")
case "$d" in *"settings/wifi/ui.slint"*) case "$d" in *"dashboard: piece never plugged"*"home: piece never plugged"*) z=ok ;; *) z=ko ;; esac ;; *) z=ko ;; esac
[ $z = ok ] && ok "guard seen red on a switch without a name an unplugged dashboard and an unplugged password door" || ko "guard BLIND: « $d »"
rm -rf "$t"
exit $rouge
