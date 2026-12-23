# couvre: coquille/maj-auto.sh coquille/maj-hyprland.sh coquille/maj-auto-retour.sh coquille/src/settings/updates.rs coquille/src/settings/updates/health.rs coquille/src/settings/updates_auto.rs coquille/50-coquille-maj-auto.rules coquille/fr.coquille.maj-auto-retour.policy outils/revenir.sh vm_theme.sh
# plafond: 60
# --- AUTOMATIC UPDATE, HEALTH CHECK then RETURN (« sûr et certain », doc coquille-maj-auto.md). A SABOTAGED package:
# version 1 installed, version 2 in a local test repository; its post_upgrade starts a unit that FAILS. The fixed root
# script maj-auto.sh (as the pass runs it, without pkexec here) must: take the snapshot before, upgrade, print its
# observations (`pre N`, `failed-after <unit>`); `coquille maj-auto sante` (the pass's health step, observations on
# standard input) must name the NEW failed unit and start the return (pkexec maj-auto-retour.sh, wheel without
# password). 🛑 The VM is mounted FLAT: revenir.sh refuses there with its code 3 (nothing touched), so the outcome is
# « rollback-failed »; the real swap of @ is proven by the installer's trial (essai-preuve.sh, `revenir`).
# Package built WITHOUT makepkg (never in the bench): .PKGINFO + files packed by bsdtar, repository by repo-add.
# NO network: core/extra synced from a local copy of the frozen databases (archive_locale of commun.sh, 10/12).
# DELIVERED state given back: test package removed, test repository out of pacman.conf, unit reset, trial and pre
# files removed, outcome file as it was.
d=/var/tmp/essai-maj
u=coquille-essai-maj
st=${XDG_STATE_HOME:-$HOME/.local/state}/coquille/maj-auto
sauve=/tmp/essai-maj-etat
rm -f "$sauve"; [ -f "$st" ] && cp "$st" "$sauve"
sudo -n rm -rf "$d"; sudo -n mkdir -p "$d/repo"; sudo -n chown "$(id -u)" "$d" "$d/repo"
# 🛑 pacman keeps the downloaded test package in its cache; the next pass rebuilds it (other bytes, same name) and
# pacman then refuses the cached copy: « invalid or corrupted package (checksum) ». Paid on 14/12/2026 (red, and 98
# after it). The cache copy goes before AND after, and a copy left behind is RED.
sudo -n rm -f /var/cache/pacman/pkg/$u-*
paquet() {  # paquet <version> [sabotage]: one pacman package, built by hand (pacman reads .PKGINFO, .INSTALL)
  _r=$d/src-$1; mkdir -p "$_r/usr/share/$u"
  echo "$1" > "$_r/usr/share/$u/version"
  printf 'pkgname = %s\npkgbase = %s\npkgver = %s-1\npkgdesc = route 93 test package\narch = any\nsize = 4\n' "$u" "$u" "$1" > "$_r/.PKGINFO"
  _l=".PKGINFO usr"
  if [ -n "${2:-}" ]; then
    mkdir -p "$_r/usr/lib/systemd/system"
    printf '[Unit]\nDescription=route 93 sabotage\n[Service]\nType=oneshot\nExecStart=/usr/bin/false\n' > "$_r/usr/lib/systemd/system/$u.service"
    printf 'post_upgrade() {\n  systemctl daemon-reload\n  systemctl start %s.service\n  true\n}\n' "$u" > "$_r/.INSTALL"
    _l=".PKGINFO .INSTALL usr"
  fi
  (cd "$_r" && bsdtar --zstd -cf "$d/$u-$1-1-any.pkg.tar.zst" $_l)
}
paquet 1 && paquet 2 sabotage || ko "health: test packages not built with bsdtar"
repo-add -q "$d/repo/essai-maj.db.tar.gz" "$d/$u-2-1-any.pkg.tar.zst" >/dev/null 2>&1 && cp "$d/$u-2-1-any.pkg.tar.zst" "$d/repo/" \
  || ko "health: test repository not made by repo-add"
sudo -n pacman -U --noconfirm "$d/$u-1-1-any.pkg.tar.zst" >/dev/null 2>&1 || ko "health: version 1 of the test package not installed"
archive_locale on || ko "health: local copy of the frozen databases not set (archive_locale)"
printf '# essai-maj (route 93)\n[essai-maj]\nSigLevel = Never\nServer = file://%s/repo\n# fin essai-maj\n' "$d" | sudo -n tee -a /etc/pacman.conf >/dev/null
sudo -n rm -f /var/lib/coquille/essai /var/lib/coquille/maj-auto-pre
sudo -n /usr/lib/coquille/maj-auto.sh > "$d/observe" 2>"$d/journal"
code=$?
[ "$code" = 0 ] && grep -q '^pre [0-9]*$' "$d/observe" && [ "$(pacman -Q $u 2>/dev/null)" = "$u 2-1" ] \
  && vert "health: maj-auto.sh took the snapshot before and installed the sabotaged version 2" \
  || ko "health: maj-auto.sh code $code, installed $({ pacman -Q $u 2>&1; } 2>&1 | extrait '' 3) ($(extrait_fichier "$d/journal" -iE 'maj-auto:|error|erreur|fail|chec|warning|avertissement|unable|impossible' 6))"
# ⚠️ pacman writes its failure ONLY to stderr, never to pacman.log (10/12/2026: log stopped at « synchronizing package
# lists », cause unreadable): the red carries every failure-looking line of the journal, case-insensitive (10/12 10:25: red again, no line began with `error:`).
grep -qx "failed-after $u.service" "$d/observe" && ! grep -qx "failed-before $u.service" "$d/observe" \
  && vert "health: the unit that failed AFTER pacman is observed (not before)" \
  || ko "health: failed unit not observed ($(extrait_fichier "$d/observe" failed 5))"
pre=$(sed -n 's/^pre //p' "$d/observe")
grep -qx "$pre 2" /var/lib/coquille/essai 2>/dev/null && grep -qx "$pre" /var/lib/coquille/maj-auto-pre \
  && vert "health: next-boot trial armed on snapshot $pre, return target written" \
  || ko "health: trial or return target missing ($(cat /var/lib/coquille/essai /var/lib/coquille/maj-auto-pre 2>&1 | extrait '' 6))"
sortie=$(coquille maj-auto sante < "$d/observe" 2>&1)
printf '%s\n' "$sortie" | grep -q "health: failed units $u.service" \
  && vert "health: the health step names the new failed unit" || ko "health: sickness not named ($({ printf '%s' "$sortie" | tail -3 | tr '\n' ' '; } 2>&1 | extrait '' 3))"
printf '%s\n' "$sortie" | grep -q "return to the snapshot taken before (Some($pre)): code Some(3)" \
  && grep -q ' rollback-failed$' "$st" \
  && vert "health: return started as root without password, flat VM refused by revenir.sh (code 3), outcome written" \
  || ko "health: return not started or wrong end ($(printf '%s' "$sortie" 2>&1 | extrait -i return 1); $(extrait_fichier "$st" '' 3))"
# --- HYPRLAND ONLY THROUGH ITS GUARDED PATH (maj-hyprland.sh, a-faire 16/12/2026). A HELD test package: its name
# matches `hypr*` of IgnorePkg, so the automatic update never moves it and `pacman -Qu` marks it `[ignored]`; no real
# Hyprland package is touched. Version 2 ships a /usr/bin/Hyprland that REFUSES every config (the new binary checks
# OUR config first): code 6, nothing installed. Version 3 ships none: the installed Hyprland checks the config against
# the unpacked libraries, « config ok », snapshot before, install, next-boot trial armed: code 0.
h=hyprbanc-essai
sudo -n rm -f /var/cache/pacman/pkg/$h-*
paquet_h() {  # paquet_h <version> [refuse]
  _r=$d/hsrc-$1; mkdir -p "$_r/usr/share/$h"
  echo "$1" > "$_r/usr/share/$h/version"
  printf 'pkgname = %s\npkgbase = %s\npkgver = %s-1\npkgdesc = route 93 held test package\narch = any\nsize = 4\n' "$h" "$h" "$1" > "$_r/.PKGINFO"
  if [ -n "${2:-}" ]; then
    mkdir -p "$_r/usr/bin"; printf '#!/bin/sh\necho "error: route 93 refuses every config"\nexit 1\n' > "$_r/usr/bin/Hyprland"; chmod 755 "$_r/usr/bin/Hyprland"
  fi
  (cd "$_r" && bsdtar --zstd -cf "$d/$h-$1-1-any.pkg.tar.zst" .PKGINFO usr)
}
# 🛑 `-Syy`, never `-Sy` (pass 1797792573, flaky): `-Sy` re-reads a database only when it looks newer, and versions 2
#    and 3 of the test repository were written within the same second: pacman kept version 2's database, then failed
#    « Could not open file …hyprbanc-essai-2-1… ». The repository is rewritten on purpose here: always re-read it.
hypr_depot() {  # hypr_depot <version>: the test repository offers that version of the held package, bases synced
  rm -f "$d/repo/$h-"*; cp "$d/$h-$1-1-any.pkg.tar.zst" "$d/repo/" && repo-add -q -R "$d/repo/essai-maj.db.tar.gz" "$d/repo/$h-$1-1-any.pkg.tar.zst" >/dev/null 2>&1 \
    && sudo -n pacman -Syy >/dev/null 2>&1
}
paquet_h 1 && paquet_h 2 refuse && paquet_h 3 || ko "hyprland: held test packages not built with bsdtar"
sudo -n pacman -U --noconfirm "$d/$h-1-1-any.pkg.tar.zst" >/dev/null 2>&1 || ko "hyprland: version 1 of the held test package not installed"
hypr_depot 2 || ko "hyprland: test repository not offering version 2"
LC_ALL=C pacman -Qu 2>/dev/null | grep -q "^$h .*\[ignored\]$" && vert "hyprland: the held package is IGNORED by the update (IgnorePkg hypr*)" \
  || ko "hyprland: held package not marked ignored ($({ pacman -Qu 2>&1; } 2>&1 | extrait '' 4); IgnorePkg: $(grep '^IgnorePkg' /etc/pacman.conf 2>&1 | extrait '' 2))"
sudo -n rm -f /var/lib/coquille/essai /var/lib/coquille/maj-auto-pre
sudo -n env PKEXEC_UID="$(id -u)" /usr/lib/coquille/maj-hyprland.sh 2>"$d/hjournal"; code=$?
[ "$code" = 6 ] && [ "$(pacman -Q $h 2>/dev/null)" = "$h 1-1" ] && [ ! -e /var/lib/coquille/essai ] \
  && vert "hyprland: a new Hyprland that refuses our config: code 6, nothing installed, no trial armed" \
  || ko "hyprland: refusal path code $code, installed $({ pacman -Q $h 2>&1; } 2>&1 | extrait '' 2) ($(extrait_fichier "$d/hjournal" -i 'maj-hyprland\|error\|erreur' 5))"
hypr_depot 3 || ko "hyprland: test repository not offering version 3"
sudo -n env PKEXEC_UID="$(id -u)" /usr/lib/coquille/maj-hyprland.sh 2>"$d/hjournal"; code=$?
hpre=$(cat /var/lib/coquille/maj-auto-pre 2>/dev/null)
[ "$code" = 0 ] && [ "$(pacman -Q $h 2>/dev/null)" = "$h 3-1" ] && [ -n "$hpre" ] && grep -qx "$hpre 2" /var/lib/coquille/essai 2>/dev/null \
  && vert "hyprland: config accepted: snapshot $hpre before, held package installed, next-boot trial armed" \
  || ko "hyprland: accepted path code $code, installed $({ pacman -Q $h 2>&1; } 2>&1 | extrait '' 2) ($(extrait_fichier "$d/hjournal" -i 'maj-hyprland\|error\|erreur' 5))"
sudo -n pacman -Rns --noconfirm $h >/dev/null 2>&1
sudo -n rm -f /var/cache/pacman/pkg/$h-*
# Delivered state.
sudo -n sed -i '/^# essai-maj (route 93)$/,/^# fin essai-maj$/d' /etc/pacman.conf
archive_locale off
sudo -n pacman -Rns --noconfirm $u >/dev/null 2>&1
sudo -n systemctl daemon-reload; sudo -n systemctl reset-failed "$u.service" 2>/dev/null
sudo -n rm -f /var/lib/coquille/essai /var/lib/coquille/maj-auto-pre
sudo -n rm -rf "$d" /var/cache/pacman/pkg/$u-*
if [ -f "$sauve" ]; then mv -f "$sauve" "$st"; else rm -f "$st"; fi
! grep -q essai-maj /etc/pacman.conf && ! grep -q archive-locale /etc/pacman.d/mirrorlist && ! pacman -Q $u >/dev/null 2>&1 && ! pacman -Q $h >/dev/null 2>&1 && ! ls /var/cache/pacman/pkg/$u-* /var/cache/pacman/pkg/$h-* >/dev/null 2>&1 || ko "health: test repository, local archive, package or its cached copy left behind"
exit $rouge
