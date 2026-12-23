# AN ARCH ROOT IS LET GO OF BY demonter (lieux.sh) ALONE (23/12/2026). `pacstrap -K` leaves a gpg-agent alive in the
# mounted root. Stopping it is a REQUEST: the unmount that follows at once finds it still there on a fast machine
# (« target is busy », code 32, GitHub runs 50952712491 then 51282113706). Two halves:
#  1. no script that calls pacstrap unmounts a root by its own `umount -R`;
#  2. demonter is PLAYED on a real mount held by an agent that takes 0.3 s to die, then on one held by a stranger.
# couvre: *.sh
# sabotage: a bare umount -R after pacstrap ; an agent asked to stop, its death not awaited
. "$(dirname "$0")/commun.sh"
nus() { grep -lE '^[^#]*pacstrap ' "$@" | while read -r f; do appelle "$f" '(^|[;&|{(])[[:space:]]*umount -R' && echo "$f"; done; }
t=$(mktemp -d); m=$t/racine; mkdir "$m"
liste=$(cd "$racine" && git ls-files '*.sh' | grep -v '^tests/statique/')
n=$(cd "$racine" && grep -lE '^[^#]*pacstrap ' $liste | wc -l)
[ "$n" -ge 2 ] || ko "Arch roots: only $n script calling pacstrap found, nothing judged"
v=$(cd "$racine" && nus $liste)
[ -z "$v" ] && ok "Arch roots: $n scripts call pacstrap, none unmounts by itself" || ko "bare umount -R after pacstrap (use demonter, lieux.sh): $v"
printf 'pacstrap -K "$m" base\numount -R "$m"\n' > "$t/nu.sh"
[ -n "$(nus "$t/nu.sh")" ] && ok "seen red: a bare umount -R after pacstrap" || ko "guard 205 BLIND: bare umount -R"
# joue <file holding the two functions> <command line of the holder>: is the root let go of?
joue() {
  mount -t tmpfs racine-205 "$m" || { echo "no mount"; return; }
  mkfifo "$t/pret"
  # DECLARED time: the 0.3 s are the fault itself, an agent slow to die; the 0.05 s step only keeps the fake alive.
  bash -c 'exec -a "$1" bash -c "cd \"\$1\"; trap \"sleep 0.3; exit 0\" TERM; echo pret > \"\$2\"; while :; do sleep 0.05; done" x "$2" "$3"' \
    x "$2" "$m" "$t/pret" > /dev/null 2>&1 &   # DECLARED time: see above
  tenant=$!; read -r x < "$t/pret"; rm "$t/pret"
  sh -c '. "$1"; demonter "$2"' x "$1" "$m" 2>&1
  mountpoint -q "$m" && echo "still mounted" || echo "let go"
  kill "$tenant" 2>/dev/null; wait "$tenant" 2>/dev/null
  ! mountpoint -q "$m" || umount "$m"
}
sed -n '/^finir_agents() {/,/^}/p; /^demonter() {/,/^}/p' "$racine/coquille/outils/lieux.sh" > "$t/vrai"
grep -v 'tail --pid' "$t/vrai" > "$t/sans-attente"
r=$(joue "$t/vrai" "gpg-agent --homedir $m/etc/pacman.d/gnupg")
[ "$r" = "let go" ] && ok "demonter waits for the death of the root's gpg-agent" || ko "demonter: a root held by its own gpg-agent is not let go of: $r"
r=$(joue "$t/sans-attente" "gpg-agent --homedir $m/etc/pacman.d/gnupg")
has "$r" "still mounted" && ok "seen red: an agent asked to stop, its death not awaited" || ko "guard 205 BLIND: the unmount did not need the wait: $r"
r=$(joue "$t/vrai" "stranger")
has "$r" "still mounted, held by: /proc/" && ok "demonter names who holds a root it cannot let go of" || ko "demonter: a refused unmount names nobody: $r"
rm -rf "$t"
exit $rouge
