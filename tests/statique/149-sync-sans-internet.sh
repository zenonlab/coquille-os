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
# couvre: tests/vm/*.sh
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
rm -rf "$t"
exit $rouge
