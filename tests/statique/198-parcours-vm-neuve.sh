# A ROUTE PLAYS THE SAME ON ANY VM (23/12/2026, GitHub run 51197720096: 5 reds on a VM made from nothing, green on the PC's):
# host name of one VM written in a route (31), volume moved and never given back (09), a tool present by luck
# (14, 34: `mkfs.vfat: command not found`, and 34 stayed GREEN with a step not played).
# couvre: tests/vm/*.sh
# sabotage: a host name written ; a volume not given back ; a shell error left green ; a job notice taken for an error
. "$(dirname "$0")/commun.sh"
t=$(mktemp -d)
noms() { grep -nE '(^|[^A-Za-z/.-])(archlinux|arch-apercu)( |$|[^A-Za-z.-])' "$@" /dev/null | grep -vE '^[^:]*:[0-9]+:[[:space:]]*#'; }
volumes() { for f; do grep -q 'wpctl set-volume' "$f" || continue
  grep -q '^vol_avant=[$](wpctl get-volume' "$f" && grep -q 'set-volume @DEFAULT_AUDIO_[A-Z]*@ "[$]vol_avant"' "$f" || echo "${f##*/}"; done; }
set -- "$racine"/tests/vm/[0-9][0-9]-*.sh
n=$(noms "$@"); [ -z "$n" ] && ok "routes: no VM's host name written" || ko "host name of ONE VM written in a route (read \`uname -n\`): $n"
v=$(volumes "$@"); [ -z "$v" ] && ok "routes: a moved volume is given back" || ko "volume moved and not given back (vol_avant): $v"
echo "attendre \"\$J | grep -q 'device(s): archlinux (Linked'\"" > "$t/a"; [ -n "$(noms "$t/a")" ] || ko "guard 198 BLIND: host name"
echo 'wpctl set-volume @DEFAULT_AUDIO_SINK@ 0.5' > "$t/b"; [ -n "$(volumes "$t/b")" ] || ko "guard 198 BLIND: volume"
# The launcher's own function, PLAYED with the real assay: a step that did not run turns a green red and is named, a killed
# job's notice does not, a red keeps its code, an assay that cannot answer is a red.
L="$racine/tests/vm/lancer.sh"
joue() { { sed -n '/^creux() {/,/^}/p' "$1"; echo 'creux "$1" 34-x "$2"'; } > "$t/e.sh"; printf '%s\n' "VERT  x" "$2" > "$t/o"
  sh "$t/e.sh" "$t/o" "$3" > "$t/dit" 2>/dev/null; echo "$?$(grep -c '^ROUGE  34-x: ' "$t/dit")"; }
E='bash: ligne 459: mkfs.vfat: command not found'
vu="$(joue "$L" "$E" 0) $(joue "$L" "$E" 124) $(joue "$L" 'bash: line 3:  4567 Killed  x' 0) $(joue "$L" 'VERT  y' 3)"
[ "$vu" = "11 1241 00 30" ] && ok "a shell error in a route is red and named, a job notice is not" || ko "creux of lancer.sh misjudges a route's output ($vu)"
sed 's/assay lane hollow </assay lane unknown-question </' "$L" > "$t/l"; [ "$(joue "$t/l" 'VERT  y' 0)" = 11 ] || ko "an assay that cannot answer leaves a green"
sed 's/|| return 1$/|| return 0/' "$L" > "$t/l"; [ "$(joue "$t/l" "$E" 0)" = 11 ] && ko "guard 198 BLIND: shell error left green"
avant "$L" 'creux "[$]_d/[$]2[.]essai" "[$]2" "[$]c"; c=' 'cat "[$]_d/[$]2[.]essai"' || ko "lancer.sh never judges a route's output, or after printing its symptoms"
rm -rf "$t"
exit $rouge
