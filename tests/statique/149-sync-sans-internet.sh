#!/bin/sh
# A VM ROUTE NEVER SYNCS THE PACKAGE DATABASES FROM THE INTERNET (14/12/2026). On 10/12 route 93 was red at « synchronizing
# package lists » (pacman code 1), the network fine the next morning: a hiccup of archive.archlinux.org became a red of
# OUR code. `archive_locale on|off` (tests/vm/commun.sh) syncs core/extra from a local copy of the VM's own frozen
# databases. Every route that syncs (`pacman -Sy…` without `--dbpath`, the update pass `maj-auto.sh`, the « Tout mettre
# à jour » button) MUST call `archive_locale on` BEFORE its first sync and `archive_locale off` after its last one.
# A sync on a private `--dbpath` (route 58's altered repository) touches no mirror of the system: not judged.
# PACKAGES TOO (14/12/2026): route 43's « Nettoyer » empties /var/cache/pacman/pkg, so 41 (ffmpegthumbnailer from an
# archive URL) and 42 (mousepad) downloaded again at each pass. A route that installs (`sudo -n pacman -S`/`-Sw`, the
# « Installer … » button) MUST call `paquet_reserve` and `archive_locale on` before; `pacman -U` NEVER takes a URL,
# written or through a variable assigned to one (the reserve's file: "$_RESERVE/${V##*/}").
# 🛑 THE RESERVE IS PLACED, NEVER FETCHED BY A ROUTE (23/12/2026, GitHub run 51283704887: a disk made from nothing had an
# empty reserve, route 41 fetched from the archive, one failure = a red of OUR code). ONE list, tests/donnees/paquets-essai.txt:
# vm_theme.sh places it (EXECUTED here on a fake pacman and a fake curl), paquet_reserve only checks.
# couvre: tests/vm/*.sh vm_theme.sh tests/donnees/paquets-essai.txt
# sabotage: paquet_reserve that downloads ; a package a route installs, not listed ; a listed one nobody installs ; one fetch without a retry ; a lasting failure accepted ; the list placed again at each bureau
# sabotage: a route that runs `pacman -Syu` without archive_locale ; one that turns it on only AFTER the sync ; an install without paquet_reserve ; pacman -U of a URL variable
. "$(dirname "$0")/commun.sh"
fautes() {   # fautes <routes...>: route:line of a sync or an install with no `archive_locale on` (and reserve) before it,
             # a pacman -U of a URL, or archive_locale never turned off
  awk '/^[[:space:]]*#/ { next }
    FNR == 1 { if (prev != "" && on_seen && !off_seen) print prev ": archive_locale never turned off"; prev = FILENAME; on = 0; on_seen = 0; off_seen = 0; res = 0; split("", url) }
    /^[A-Za-z_][A-Za-z0-9_]*=["\047]?https?:/ { v = $0; sub(/=.*/, "", v); url[v] = 1 }
    /pacman[^|;&]* -U/ { bad = ($0 ~ /-U[^|;&]*https?:/)
      for (v in url) if (index($0, "\"$" v "\"") || index($0, "\"${" v "}\"") || $0 ~ ("[$]" v "([^A-Za-z0-9_]|$)") && !index($0, "${" v "##")) bad = 1
      if (bad) print FILENAME ":" FNR ": pacman -U of a URL (download during the route)" }
    /paquet_reserve/ { t = $0; sub(/paquet_reserve.*/, "", t); if (t !~ /sudo -n pacman/) res = 1 }
    ((/sudo -n pacman[^|;&]* -Sw?[[:space:]]/ && !/--dbpath/) || /"Installer [^"]*"/) {
      t = $0; sub(/(paquet_reserve|archive_locale on).*/, "", t)
      if (!(on && res) && !(t != $0 && t !~ /pacman|Installer/ && /paquet_reserve/ && /archive_locale on/) && !(t != $0 && t !~ /pacman|Installer/ && res && /archive_locale on/))
        print FILENAME ":" FNR ": install with no paquet_reserve + archive_locale on before it" }
    /archive_locale on/ { on = 1; on_seen = 1 }
    /archive_locale off/ { if (!(/archive_locale on/)) off_seen = 1 }
    ((/pacman[^|;&]* -Sy/ && !/--dbpath/) || /maj-auto\.sh/ || /Tout mettre à jour/) {
      t = $0; sub(/archive_locale on.*/, "", t)
      if (!on && !(t != $0 && t !~ /pacman|maj-auto|Tout mettre/)) print FILENAME ":" FNR ": sync before archive_locale on" }
    END { if (prev != "" && on_seen && !off_seen) print prev ": archive_locale never turned off" }' "$@"
}
d=$(fautes "$racine"/tests/vm/[0-9]*.sh)
[ -z "$d" ] && ok "every VM route syncs the databases from the local frozen copy (archive_locale)" \
  || ko "route syncing from the Internet: $(echo "$d" | sed "s|$racine/||" | tr '\n' ';')"
t=$(mktemp -d)
printf 'sudo -n pacman -Syu --noconfirm\n' > "$t/10-a.sh"
[ -n "$(fautes "$t/10-a.sh")" ] && ok "seen red: a route that runs pacman -Syu without archive_locale" || ko "guard BLIND: sync without archive_locale"
printf 'sudo -n pacman -Sy\narchive_locale on\narchive_locale off\n' > "$t/11-b.sh"
[ -n "$(fautes "$t/11-b.sh")" ] && ok "seen red: archive_locale turned on only after the sync" || ko "guard BLIND: archive_locale after the sync"
printf 'archive_locale on\ncliquer_nom coquille-reglages "Tout mettre à jour"\n' > "$t/12-c.sh"
[ -n "$(fautes "$t/12-c.sh")" ] && ok "seen red: archive_locale never turned off" || ko "guard BLIND: archive_locale left on"
printf 'sudo -n pacman -S --noconfirm mousepad\narchive_locale on\narchive_locale off\n' > "$t/14-e.sh"
[ -n "$(fautes "$t/14-e.sh")" ] && ok "seen red: an install with no paquet_reserve before it" || ko "guard BLIND: install without the reserve"
printf 'archive_locale on\ncliquer_nom coquille-reglages "Installer mousepad"\narchive_locale off\n' > "$t/15-f.sh"
[ -n "$(fautes "$t/15-f.sh")" ] && ok "seen red: the Installer button with archive_locale but no reserve" || ko "guard BLIND: Installer without the reserve"
printf 'A=https://archive.archlinux.org/packages/f/x/x-1-1-x86_64.pkg.tar.zst\nsudo -n pacman -U --noconfirm "$A"\n' > "$t/16-g.sh"
[ -n "$(fautes "$t/16-g.sh")" ] && ok "seen red: pacman -U of a variable holding a URL" || ko "guard BLIND: pacman -U of a URL variable"
printf 'A=https://a/x-1-1-x86_64.pkg.tar.zst\npaquet_reserve x "$A"\nsudo -n pacman -U --noconfirm "$_RESERVE/${A##*/}"\npaquet_reserve y && archive_locale on && sudo -n pacman -Sw --noconfirm y\narchive_locale off\n' > "$t/17-h.sh"
[ -z "$(fautes "$t/17-h.sh")" ] && ok "the reserve file of a URL and a reserved install on one line pass" || ko "false red: $(fautes "$t/17-h.sh")"
printf '# pacman -Syu in a comment\nsudo -n pacman --dbpath $e/db -Sy\n  && archive_locale on && sudo -n pacman -Sy >/dev/null\narchive_locale off\n' > "$t/13-d.sh"
[ -z "$(fautes "$t/13-d.sh")" ] && ok "a comment, a private --dbpath and a sync after archive_locale on the same line pass" \
  || ko "false red: $(fautes "$t/13-d.sh")"
# --- the reserve
L=$racine/tests/donnees/paquets-essai.txt; C=$racine/tests/vm/commun.sh; V=$racine/vm_theme.sh
telecharge() { sed -n '/^paquet_reserve() {/,/^  done; }/p' "$1" | grep -qE 'curl|wget|pacman -S[^p]'; }
{ [ -n "$(sed -n '/^paquet_reserve() {/,/^  done; }/p' "$C")" ] && ! telecharge "$C"; } && ok "the route reserve is checked by a route, never fetched" || ko "paquet_reserve downloads (or was not found)"
sed 's/^paquet_reserve() {/&\n  curl -sfO "$1"/' "$C" > "$t/c.sh"; telecharge "$t/c.sh" && ok "seen red: a reserve that downloads" || ko "guard BLIND: a reserve that downloads"
# Every package a route asks (a variable read in the same route) against the list, both ways.
demandes() { awk 'FNR == 1 { split("", v) } /^[A-Z_]+=[^ ]*[.]pkg[.]tar/ { i = index($0, "="); v[substr($0, 1, i - 1)] = substr($0, i + 1) }
  /^[[:space:]]*#/ { next }
  match($0, /paquet_reserve [^&|;]*/) { n = split(substr($0, RSTART + 15, RLENGTH - 15), m, " ")
    for (i = 1; i <= n; i++) { x = m[i]; gsub(/["$]/, "", x); print (x in v) ? v[x] : x } }' "$@" | sort -u; }
ecart() { sed -n 's/^[^#]/&/p' "$1" | sed 's|.*/||' | sort -u > "$t/listes"; shift; demandes "$@" > "$t/demandes"
  { cat "$t/listes"; echo ---; cat "$t/demandes"; } | awk '$0 == "---" { d = 1; next } !d { l[$0]; next } { q[$0]; if (!($0 in l)) print $0 " installed by a route, not listed" } END { for (x in l) if (!(x in q)) print x " listed, installed by no route" }'; }
e=$(ecart "$L" "$racine"/tests/vm/[0-9]*.sh); [ -z "$e" ] && [ -s "$t/demandes" ] && ok "test packages: the list is exactly what the routes install" || ko "test packages: $e"
grep -v '^l3afpad' "$L" > "$t/moins"; { cat "$L"; echo mousepad; } > "$t/plus"
has "$(ecart "$t/moins" "$racine"/tests/vm/[0-9]*.sh)" 'l3afpad installed by a route, not listed' && has "$(ecart "$t/plus" "$racine"/tests/vm/[0-9]*.sh)" 'mousepad listed, installed by no route' \
  && ok "seen red: a package not listed, a listed one nobody installs" || ko "guard BLIND: list against routes"
# The placing block of vm_theme.sh EXECUTED: <script> <fetches that fail first>; twice, on the same reserve.
cat > "$t/faux.sh" <<'E'
T=$Z/theme; ARCHIVE=2026/01/01; mkdir -p "$T"; printf '# c\nun\nhttps://a/vieux-1.pkg.tar.zst\n' > "$T/paquets-essai.txt"
poste() { :; }
sudo() { shift; "$@"; }
rate() { _k=$(($(cat "$Z/appels") + 1)); echo "$_k" > "$Z/appels"; [ "$_k" -le "$RATES" ]; }
pacman() { ! rate || { echo "error: failed retrieving file"; return 1; }; : > "$Z/res/un-1.pkg.tar.zst"; }
curl() { ! rate || { echo "curl: (22) error 503" >&2; return 22; }; while [ $# -gt 0 ]; do [ "$1" = -o ] && _o=$2; shift; done; : > "$_o"; }
E
place() { { cat "$t/faux.sh"; sed -n '/^_res=/,/^poste reserve/p' "$1" | sed -e "s|/tmp/|$t/z/|g" -e "s|/var/lib/banc-paquets|$t/z/res|"; echo 'echo placed'; } > "$t/z/joue.sh"
  echo 0 > "$t/z/appels"; Z=$t/z RATES=$2 sh -e "$t/z/joue.sh" 2>&1; }
neuf() { rm -rf "$t/z"; mkdir -p "$t/z"; }
tenace() { neuf; has "$(place "$1" 3)" placed && [ -f "$t/z/res/un-1.pkg.tar.zst" ] && [ -f "$t/z/res/vieux-1.pkg.tar.zst" ]; }
une_fois() { neuf; place "$1" 0 > /dev/null; place "$1" 0 > /dev/null; [ "$(cat "$t/z/appels")" = 0 ]; }
nomme() { neuf; _s=$(place "$1" 999); [ $? = 1 ] && ! has "$_s" placed && has "$_s" 'test package un not fetched' && [ ! -e "$t/z/res/.liste" ]; }
tenace "$V" && une_fois "$V" && nomme "$V" && ok "test packages: placed despite failed fetches, asked once, a lasting failure named" \
  || ko "test packages: the placing block of vm_theme.sh does not hold: $(neuf; place "$V" 3 | tail -n 2)"
sed 's/"\$_n" -le 5/"$_n" -le 1/' "$V" > "$t/seul.sh"; sed '/_n" -le 5/s/exit 1;/break;/' "$V" > "$t/tait.sh"; sed 's/^\[ "$(cat "$_res\/.liste" 2>\/dev\/null)" = "$_voulu" \] || {/{/' "$V" > "$t/encore.sh"
! tenace "$t/seul.sh" && ! nomme "$t/tait.sh" && ! une_fois "$t/encore.sh" && ok "seen red: no retry, a failure accepted, the list placed at each bureau" || ko "guard BLIND: placing block"
rm -rf "$t"
exit $rouge
