# Orphan pacman lock (route cut in the middle of an installation) removed BEFORE any installation of the VM and before
# each route, and ONLY if no pacman runs (exact observation, never an inference). Paid on
# 30/11/2026: db.lck left, vm_theme.sh exited with a MUTE code 1, bench red « installation in the VM » three times.
# 04/12: inconsistent Arch archive (aml served in its August 2025 version under the name described by the May 2026 database):
# a file refused for its signature is fetched again from the official mirror then CHECKED AGAIN by pacman (never SigLevel lowered).
# couvre: vm_theme.sh tests/vm/commun.sh
# sabotage: the lock removal without the « no pacman » condition ; the removal missing ; pacman -S mute ; refused file never fetched again ; SigLevel lowered
. "$(dirname "$0")/commun.sh"
L='pgrep -x pacman >/dev/null || sudo -n rm -f /var/lib/pacman/db.lck'
fautes() {   # fautes <vm_theme.sh> <commun.sh>
  for f in "$1" "$2"; do
    grep -v '^[[:space:]]*#' "$f" | grep -qF "$L" || echo "$(basename "$f"): orphan lock never removed"
    grep -v '^[[:space:]]*#' "$f" | grep 'db.lck' | grep -vqF "$L" && echo "$(basename "$f"): db.lck removed without the « no pacman » condition"
  done
  grep -q 'pacman -S --noconfirm --needed .*>/dev/null 2>&1$' "$1" && echo "vm_theme.sh: pacman -S mute (output thrown away, failure without a message)"
  grep -v '^[[:space:]]*#' "$1" | grep -qF 'pacman_s || { for f in $(sed -n' || echo "vm_theme.sh: a package refused by the archive is never fetched again (wayvnc missing, 04/12)"
  grep -v '^[[:space:]]*#' "$1" | grep -qiE 'SigLevel *= *(Never|Optional)|--nodeps --nodeps|pacman -U' && echo "vm_theme.sh: signature check bypassed"
  true
}
v="$racine/vm_theme.sh"; c="$racine/tests/vm/commun.sh"
f=$(fautes "$v" "$c")
[ -z "$f" ] && ok "orphan pacman lock removed under condition; pacman failure named; refused file fetched again and rechecked" || ko "$f"
t=$(mktemp)
sed 's|pgrep -x pacman >/dev/null \|\| sudo -n rm -f|sudo -n rm -f|' "$v" > "$t"
[ -n "$(fautes "$t" "$c")" ] && ok "lock guard seen red on a removal without condition" || ko "lock guard BLIND (condition)"
grep -v 'db.lck' "$c" > "$t"
[ -n "$(fautes "$v" "$t")" ] && ok "lock guard seen red on a missing removal" || ko "lock guard BLIND (missing)"
sed 's/^pacman_s || { for f in .*/pacman_s || { true/' "$v" > "$t"
[ -n "$(fautes "$t" "$c")" ] && ok "guard seen red without fetching the refused file again" || ko "guard BLIND (fetch missing)"
{ cat "$v"; echo "echo 'SigLevel = Never' >> /etc/pacman.conf"; } > "$t"
[ -n "$(fautes "$t" "$c")" ] && ok "guard seen red on bypassed signatures" || ko "guard BLIND (SigLevel)"
rm -f "$t"
exit $rouge
