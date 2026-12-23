# Orphan pacman lock (route cut in the middle of an installation) removed BEFORE any installation of the VM and before
# each route, and ONLY if no pacman runs (exact observation, never an inference). Paid on
# 30/11/2026: db.lck left, vm_theme.sh exited with a MUTE code 1, bench red « installation in the VM » three times.
# 04/12: inconsistent Arch archive (aml served in its August 2025 version under the name described by the May 2026 database):
# a file refused for its signature is fetched again from the official mirror then CHECKED AGAIN by pacman (never SigLevel lowered).
# couvre: vm_theme.sh tests/vm/commun.sh
# sabotage: a transaction with nothing to install ; a missing package not installed ; the lock removal without the « no pacman » condition ; the removal missing ; pacman -S mute ; refused file never fetched again ; its fetch tried once ; refusal without the package's name ; SigLevel lowered
. "$(dirname "$0")/commun.sh"
L='pgrep -x pacman >/dev/null || sudo -n rm -f /var/lib/pacman/db.lck'
fautes() {   # fautes <vm_theme.sh> <commun.sh>
  for f in "$1" "$2"; do
    grep -v '^[[:space:]]*#' "$f" | grep -qF "$L" || echo "$(basename "$f"): orphan lock never removed"
    grep -v '^[[:space:]]*#' "$f" | grep 'db.lck' | grep -vqF "$L" && echo "$(basename "$f"): db.lck removed without the « no pacman » condition"
  done
  grep -q 'pacman -S --noconfirm --needed .*>/dev/null 2>&1$' "$1" && echo "vm_theme.sh: pacman -S mute (output thrown away, failure without a message)"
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
# The installation block EXECUTED on a fake pacman and a fake curl (22/12/2026, GitHub run 51087187302: one failed fetch,
# in silence, lost the run). The archive's aml is refused until the mirror's copy is in the cache.
z=$(mktemp -d)
cat > "$z/faux.sh" <<'E'
T=$Z; mkdir -p "$Z/pkg"; echo aml > "$Z/paquets.txt"; echo 0 > "$Z/appels"
sudo() { shift; "$@"; }
pacman() { [ "$(cat "$Z/pkg/aml-1.pkg" 2>/dev/null)" = mirror ] && return 0
  rm -f "$Z/pkg/aml-1.pkg"; echo ":: File $Z/pkg/aml-1.pkg is corrupted (invalid or corrupted package (PGP signature))."; echo "error: failed to commit transaction"; return 1; }
curl() { _n=$(($(cat "$Z/appels") + 1)); echo "$_n" > "$Z/appels"; [ "$_n" -gt "$RATES" ] || return 22
  while [ $# -gt 0 ]; do [ "$1" = -o ] && _o=$2; shift; done; echo mirror > "$_o"; }
E
pose() {   # pose <vm_theme.sh> <failed fetches>: its installation block played; prints its output, returns its code
  rm -rf "$z/pkg"; { cat "$z/faux.sh"; sed -n '/^_pkg=/,/^poste paquets/p' "$1" | sed -e '$d' -e "s|/tmp/|$z/|g" -e "s|/var/cache/pacman/pkg|$z/pkg|"; echo 'echo installed'; } > "$z/joue.sh"
  Z=$z RATES=$2 sh "$z/joue.sh" 2>&1
}
reprise_tenue() { has "$(pose "$1" 0)" installed && has "$(pose "$1" 5)" installed; }
refus_nomme() { _s=$(pose "$1" 999); _c=$?; [ "$_c" = 1 ] && ! has "$_s" installed && has "$_s" 'aml-1.pkg is corrupted' && has "$_s" 'not served by the official mirrors'; }
reprise_tenue "$v" && ok "a package the archive serves wrong is fetched from the mirrors, failed fetches included" || ko "a refused package is not fetched again: $(pose "$v" 5 | tail -n 2)"
refus_nomme "$v" && ok "a package no mirror serves is refused under its name" || ko "a lasting refusal does not name its package: $(pose "$v" 999 | tail -n 2)"
sed 's/^  for f in \$_f; do reprendre .*/  :/' "$v" > "$t"
reprise_tenue "$t" && ko "guard BLIND (fetch missing)" || ok "guard seen red without fetching the refused file again"
sed 's/"\$_essais" -gt 3/"$_essais" -gt 1/' "$v" > "$t"
reprise_tenue "$t" && ko "guard BLIND (one round only)" || ok "guard seen red on a single round"
sed 's/\$(sed -n .s.^:: File [^"]*"; exit 1/"; exit 1/' "$v" > "$t"
refus_nomme "$t" && ko "guard BLIND (package not named)" || ok "guard seen red on a refusal without its package"
# Everything already there ⇒ no transaction at all; one name missing ⇒ the real call (23/12/2026: 1.9 s for nothing).
appels_s() {   # appels_s <vm_theme.sh> <installed names>: how many `pacman -S` its block runs
  { printf 'T=%s/n; mkdir -p $T; printf "# c\\nfoot\\nthunar\\n-mako\\n" > $T/paquets.txt\nsudo() { shift; "$@"; }\npacman() { case "$1" in -Qq) printf "%s" ;; -S) echo call >> $T/s ;; esac; }\n: > $T/s\n' "$z" "$2"
    sed -n '/^_pkg=/,/^poste paquets/p' "$1" | sed -e '$d' -e "s|/tmp/|$z/|g"; echo 'wc -l < $T/s'; } > "$z/n.sh"; sh "$z/n.sh" 2>&1 | tr -d ' '; }
{ [ "$(appels_s "$v" 'foot\nthunar\n')" = 0 ] && [ "$(appels_s "$v" 'foot\n')" = 1 ]; } && ok "pacman -S only when a package is missing" \
  || ko "pacman -S: $(appels_s "$v" 'foot\nthunar\n') call(s) with everything installed, $(appels_s "$v" 'foot\n') with one missing"
sed 's/^pacman_s() { \[ -n "$(manquants)" \] || return 0;/pacman_s() {/' "$v" > "$t"; [ "$(appels_s "$t" 'foot\nthunar\n')" = 1 ] && ok "needless transaction seen red" || ko "guard BLIND (needless transaction)"
sed 's/^manquants() {.*/manquants() { :; }/' "$v" > "$t"; [ "$(appels_s "$t" 'foot\n')" = 0 ] && ok "missing package left out seen red" || ko "guard BLIND (missing package)"
rm -rf "$z"
{ cat "$v"; echo "echo 'SigLevel = Never' >> /etc/pacman.conf"; } > "$t"
[ -n "$(fautes "$t" "$c")" ] && ok "guard seen red on bypassed signatures" || ko "guard BLIND (SigLevel)"
rm -f "$t"
exit $rouge
