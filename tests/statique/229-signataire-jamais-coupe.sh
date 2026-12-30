#!/bin/sh
# GRUB'S SIGNER IS NEVER CUT OFF, AND NO SERVICE IS OUT OF REACH OF AN UPDATE (28/12/2026, seen on a real update): an ordinary
# update wrote six times in /boot in 10 s, systemd's default start limit (5 starts in 10 s) refused grub-signer.service,
# grub-signer.path FAILED and watched nothing any more: the next kernel would have had no signature. And the installer had
# WRITTEN the two units in /etc: no update could have fixed them.
#   1. the package ships both units: no start limit, one pass at each start of the PC;
#   2. no script of outils/ writes a unit of the real system itself (exceptions: the units of the trials, named here);
#   3. the update that brings the units removes the old ones and puts the signer back to work BEFORE the hooks that write in
#      /boot: PLAYED on a fake systemctl (old version; chroot = files only; up-to-date version, PC without signer: nothing).
# The real burst is played by outils/essai-banc.sh on the installed system.
# couvre: coquille/PKGBUILD coquille/coquille.install coquille/grub-signer.service coquille/grub-signer.path outils/*.sh
# sabotage: limit back ; no pass at the start ; unit not shipped ; unit written by the installer ; old units kept ; handed over at every update
. "$(dirname "$0")/commun.sh"
C="$racine/coquille"; t=$(mktemp -d); mkdir "$t/bin"
printf '%s\n' '#!/bin/sh' 'echo "$*" >> "$TRACE"' > "$t/bin/systemctl"
printf '%s\n' '#!/bin/sh' 'exit "$CHROOT"' > "$t/bin/systemd-detect-virt"
chmod +x "$t/bin/"*
# joue <coquille.install> <0 = in a chroot> <units laid in /etc> <old version>: what systemctl was asked, and what is left in /etc.
joue() { : > "$t/trace"; rm -rf "$t/etc"; mkdir "$t/etc"; for _u in $3; do : > "$t/etc/$_u"; done
  sed 's#sh /usr/lib/coquille/#: #' "$1" > "$t/i.sh"
  TRACE="$t/trace" CHROOT="$2" UNITES="$t/etc" PATH="$t/bin:$PATH" sh -c '. "$0"; filet_memoire() { :; }; post_upgrade 0.1.0.r9999-1 "$1"' "$t/i.sh" "$4" > /dev/null 2>&1
  grep -e grub-signer -e daemon-reload "$t/trace" | tr '\n' ';'; for _f in "$t/etc/"*; do [ -e "$_f" ] && echo "left:${_f##*/}"; done; true; }
# ecrites <scripts...>: a unit written by a script (redirection or tee), the trials' own units left out.
ecrites() { grep -HnE '(>|tee) *"?[^ ]*/systemd/system/[A-Za-z@._-]+[.](service|path|timer|socket|mount)"?( |$)' "$@" \
  | grep -vE ':[0-9]+:[[:space:]]*#|/(essai-fenetre)[.](sh|service)' | sed 's|^.*/||'; }
fautes() {   # fautes <PKGBUILD> <service> <path> <coquille.install>
  grep -qx 'StartLimitIntervalSec=0' "$2" || echo "the signer keeps a start limit"
  grep -qx 'Wants=grub-signer.service' "$3" || echo "nothing signs what was written while the signer was off"
  for u in service path; do
    appelle "$1" "install -Dm644 grub-signer[.]$u .*/usr/lib/systemd/system/grub-signer[.]$u" || echo "grub-signer.$u not shipped by the package"
  done
  e='grub-signer.path grub-signer.service'; b='-q --no-reload reenable grub-signer.path;'
  r=$(joue "$4" 1 "$e" 0.1.0.r1068-1)
  [ "$r" = "${b}daemon-reload;reset-failed grub-signer.service grub-signer.path;restart grub-signer.path;" ] \
    || echo "update from the old units: signer not handed over ($r)"
  r=$(joue "$4" 0 "$e" 0.1.0.r1068-1); [ "$r" = "$b" ] || echo "chroot: more or less than the files ($r)"
  r=$(joue "$4" 1 "$e" 0.1.0.r1069-1); has "$r" 'restart' && echo "signer handed over at every update"
  r=$(joue "$4" 1 '' 0.1.0.r1068-1); [ -z "$r" ] || echo "PC without this signer: systemd was asked ($r)"
}
juge() { fautes "${1:-$C/PKGBUILD}" "${2:-$C/grub-signer.service}" "${3:-$C/grub-signer.path}" "${4:-$C/coquille.install}"; }
f=$(juge; ecrites "$racine"/outils/*.sh | sed 's/^/unit written by a script, out of reach of an update: /')
[ -z "$f" ] && ok "GRUB's signer never cut off, every service comes from a package" || ko "$(echo "$f" | tr '\n' ';')"
a=""; s() { [ -n "$1" ] || a="$a [$2]"; }
sed '/^StartLimit/d' "$C/grub-signer.service" > "$t/x"; s "$(juge "" "$t/x")" "limit back"
sed '/^Wants/d' "$C/grub-signer.path" > "$t/x"; s "$(juge "" "" "$t/x")" "no pass at the start"
sed '/-Dm644 grub-signer[.]path/d' "$C/PKGBUILD" > "$t/x"; s "$(juge "$t/x")" "unit not shipped"
sed '/^  rm -f "$u/d' "$C/coquille.install" > "$t/x"; s "$(juge "" "" "" "$t/x")" "old units kept"
sed 's/r1069)" -lt 0/r1069)" -lt 9/' "$C/coquille.install" > "$t/x"; s "$(juge "" "" "" "$t/x")" "handed over at every update"
sed 's#^  || install -m 644 "$depot/coquille/grub-signer.service.*#  || echo x > "$m/etc/systemd/system/grub-signer.service"#' "$racine/outils/installer.sh" > "$t/x"; s "$(ecrites "$t/x")" "unit written by the installer"
rm -rf "$t"
[ -z "$a" ] && ok "sabotages seen red" || ko "sabotage not seen:$a"
exit $rouge
