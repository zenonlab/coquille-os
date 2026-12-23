# A CHECK'S TOOL EXISTS ON A NEW PC (23/12/2026, fake PC: guard 202 uses sgdisk, present in WSL by luck, absent from the
# installed OS: « installer.sh on eight disks » red there, green here, found only by a 20 min trial).
# Every program a static check starts belongs to a package the installed system receives: the installer's list
# (outils/installer.sh --paquets), tests/outils/installer.sh, zenonlab-outils, or a dependency of one of them (pacman's
# own databases). Known, not judged: a program started inside a script the check runs (the fake PC plays those).
# Our own packages (every PKGBUILD of the repository) are on it too, and their names are judged HERE, where they are not
# installed (23/12/2026, fake PC: « coquille is not on a new PC », a red only the installed OS could show).
# couvre: tests/statique tests/outils/installer.sh paquets.txt outils/installer.sh outils/zenonlab-outils/PKGBUILD coquille/PKGBUILD
# sabotage: a tool's package removed from tests/outils/installer.sh ; a dead exception ; our own packages forgotten
. "$(dirname "$0")/commun.sh"
o=$racine/tests/outils/installer.sh
km=$(memo_cle "$racine"/tests/statique/*.sh "$o" "$racine/paquets.txt" "$racine/outils/installer.sh" "$racine/outils/zenonlab-outils/PKGBUILD" "$racine/coquille/PKGBUILD")
[ "$(memo_lire outils-controles "$km")" = vert ] && { ok "tools of the static checks: kept result"; exit $rouge; }
# <program>|<type>|<reason>: `text` = a word of a pattern, never started; `windows` = started only beside Windows (guard 133).
hors='wslpath|windows|guards 111 and 122 ask it under WSL only
jq|text|a word of the patterns of guard 09'
t=$(mktemp -d)
# Pacman's databases as ONE reduced text (name, provides, dependencies), read once: every known package, installed or
# not (WSL and a runner do not install the whole desktop).
{ cat /var/lib/pacman/local/*/desc; for b in /var/lib/pacman/sync/*.db; do [ -f "$b" ] && bsdtar -xOf "$b" '*/desc'; done; } 2>/dev/null \
  | awk '/^%/ { s = ($0 == "%NAME%") ? "N" : ($0 == "%PROVIDES%") ? "P" : ($0 == "%DEPENDS%") ? "D" : ""; next } s != "" && $0 != "" { sub(/[<>=].*/, ""); print s, $0 }' > "$t/base"
maison=$(sed -n 's/^pkgname=//p' "$racine/coquille/PKGBUILD" "$racine/outils/zenonlab-outils/PKGBUILD")
livres() {   # livres <tests/outils/installer.sh>: the packages a new PC has, dependencies followed
  { sh "$racine/outils/installer.sh" --paquets; echo "$maison"; sed -n 's/.*pacman -S --needed --noconfirm \([^>]*\).*/\1/p' "$1"; } | tr ' ' '\n' | sort -u > "$t/racines"
  awk 'NR == FNR { if ($0 != "") q[++k] = $0; next }
    $1 == "N" { n = $2; own[n] = 1 } $1 == "P" && !($2 in prov) { prov[$2] = n } $1 == "D" { dep[n] = dep[n] " " $2 }
    END { for (i = 1; i <= k; i++) { p = (q[i] in own) ? q[i] : (q[i] in prov) ? prov[q[i]] : q[i]; if (vu[p]++) continue
      print p; m = split(dep[p], d, " "); for (j = 1; j <= m; j++) q[++k] = d[j] } }' "$t/racines" "$t/base"
}
# The programs started: first word of a command, single-quoted text left out (an awk or sed program), that exists here.
nous=" $(sed -n 's/^  for b in \(.*\); do ln -s .*/\1/p' "$racine/outils/zenonlab-outils/PKGBUILD") "
grep -hv '^[[:space:]]*#' "$racine"/tests/statique/[0-9]*.sh | sed "s/'[^']*'//g" \
  | grep -oE '(^|[|;&(!{`]|\b(then|do|else|if|while|until|exec|command -v|xargs|timeout [0-9]+))[[:space:]]*[a-z][a-z0-9_.+-]*([[:space:];|)]|$)' \
  | sed -E 's/[[:space:];|)]*$//; s/.*[^a-z0-9_.+-]//' | sort -u | while read -r m; do
    has "$nous" " $m " && continue
    [ -x "/usr/bin/$m" ] && echo "/usr/bin/$m"; done > "$t/progs"
# shellcheck disable=SC2046 # one path per word on purpose
{ LC_ALL=C pacman -Qo $(cat "$t/progs") 2>"$t/sans"; cat "$t/sans"; } | sed -nE 's|^/usr/bin/([^ ]*) is owned by ([^ ]*) .*|\1 \2|p; s|^error: No package owns /usr/bin/(.*)|\1 -|p' > "$t/qui"
for m in $maison; do grep -q "^$m " "$t/qui" || echo "$m $m"; done >> "$t/qui"
defauts() {   # defauts <tests/outils/installer.sh> <exceptions>
  livres "$1" | sort -u > "$t/livres"
  awk 'NR == FNR { l[$1] = 1; next } !($2 in l) { print $1, $2 }' "$t/livres" "$t/qui" > "$t/manque"
  while read -r m p; do case "$2" in *"$m|text|"?*|*"$m|windows|"?*) ;; *) echo "$m (package $p) is not on a new PC: add it to tests/outils/installer.sh" ;; esac; done < "$t/manque"
  echo "$2" | while IFS='|' read -r m _; do grep -q "^$m " "$t/manque" || [ ! -x "/usr/bin/$m" ] || echo "dead exception: $m"; done
}
[ "$(wc -l < "$t/qui")" -ge 80 ] && [ "$(grep -c '^N ' "$t/base")" -ge 200 ] || ko "programs or pacman databases unreadable (blind reading: $(wc -l < "$t/qui") programs)"
d=$(defauts "$o" "$hors"); [ -z "$d" ] && ok "every program a static check starts is on a new PC ($(wc -l < "$t/qui") programs)" || ko "$(echo "$d" | tr '\n' ';')"
sed 's/ gptfdisk / /' "$o" > "$t/s"
a=$(defauts "$t/s" "$hors" | grep -c '^sgdisk '); b=$(defauts "$o" "$hors
grep|text|x" | grep -c '^dead exception: grep')
m=$maison; maison=; c=$(defauts "$o" "$hors" | grep -c '^coquille '); maison=$m
[ "$a" = 1 ] && [ "$b" = 1 ] && [ "$c" = 1 ] && ok "guard of the checks' tools seen red on its three sabotages" || ko "guard 207 BLIND (tool $a, exception $b, our packages $c)"
rm -rf "$t"
[ "$rouge" = 0 ] && memo_garder outils-controles "$km" vert
exit $rouge
