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
# The launcher's own judge, PLAYED: a step that did not run is an error, a killed job's notice is not.
L="$racine/tests/vm/lancer.sh"
erreur() { { sed -n '/^erreur_shell() {/p' "$1"; echo 'erreur_shell "$1"'; } > "$t/e.sh"; printf '%s\n' "VERT  x" "$2" > "$t/o"; sh "$t/e.sh" "$t/o" > /dev/null 2>&1; echo $?; }
[ "$(erreur "$L" 'bash: ligne 459: mkfs.vfat: command not found')$(erreur "$L" 'bash: line 3:  4567 Killed  x')$(erreur "$L" 'VERT  y')" = 011 ] \
  && ok "a shell error in a route is seen, a job notice is not" || ko "erreur_shell of lancer.sh misjudges a route's output"
grep -v '^erreur_shell()' "$L" > "$t/l"; [ "$(erreur "$t/l" 'bash: ligne 459: mkfs.vfat: command not found')" = 0 ] && ko "guard 198 BLIND: shell error"
appelle "$L" '_e=[$][(]erreur_shell "[$]_d/[$]2[.]essai"[)]; then c=1' || ko "lancer.sh never turns a shell error into a red"
rm -rf "$t"
exit $rouge
