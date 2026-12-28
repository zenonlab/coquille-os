#!/bin/sh
# GRUB'S SIGNER IS NEVER CUT OFF BY A BURST OF WRITES (28/12/2026, seen on a real update): an ordinary update wrote six
# times in /boot in 10 s, systemd's default start limit (5 starts in 10 s) refused grub-signer.service, grub-signer.path
# FAILED and watched nothing any more: the list of snapshots kept an old signature, the next kernel would have had none.
#   1. the package ships the drop-ins: no start limit for the service, one pass at each start of the PC for the path;
#   2. the update that brings them puts the signer back to work BEFORE the hooks that write in /boot: PLAYED on a fake
#      systemctl (old version yes; up-to-date version, chroot, PC without this signer: nothing).
# The real burst is played by outils/essai-banc.sh on the installed system.
# couvre: coquille/PKGBUILD coquille/coquille.install coquille/grub-signer-service.conf coquille/grub-signer-path.conf
# sabotage: limit back ; no pass at the start ; drop-in not shipped ; signer not put back ; put back at every update
. "$(dirname "$0")/commun.sh"
C="$racine/coquille"; t=$(mktemp -d); mkdir "$t/bin"; : > "$t/unite"
printf '%s\n' '#!/bin/sh' 'echo "$*" >> "$TRACE"' > "$t/bin/systemctl"
printf '%s\n' '#!/bin/sh' 'exit "$CHROOT"' > "$t/bin/systemd-detect-virt"
chmod +x "$t/bin/"*
# joue <coquille.install> <0 = in a chroot> <signer's unit> <old version>: what systemctl was asked for the signer.
joue() { : > "$t/trace"; sed 's#sh /usr/lib/coquille/#: #' "$1" > "$t/i.sh"
  TRACE="$t/trace" CHROOT="$2" SIGNATAIRE="$3" PATH="$t/bin:$PATH" sh -c '. "$0"; post_upgrade 0.1.0.r9999-1 "$1"' "$t/i.sh" "$4" > /dev/null 2>&1
  grep -e grub-signer -e daemon-reload "$t/trace" | tr '\n' ';'; }
fautes() {   # fautes <PKGBUILD> <service drop-in> <path drop-in> <coquille.install>
  grep -qx 'StartLimitIntervalSec=0' "$2" || echo "the signer keeps a start limit"
  grep -qx 'Wants=grub-signer.service' "$3" || echo "nothing signs what was written while the signer was off"
  for u in service path; do
    appelle "$1" "install -Dm644 grub-signer-$u[.]conf .*/usr/lib/systemd/system/grub-signer[.]$u[.]d/" || echo "drop-in of grub-signer.$u not shipped by the package"
  done
  r=$(joue "$4" 1 "$t/unite" 0.1.0.r1067-1)
  [ "$r" = 'daemon-reload;reset-failed grub-signer.service grub-signer.path;restart grub-signer.path;' ] \
    || echo "update from a version without the fix: signer not put back to work ($r)"
  [ -z "$(joue "$4" 1 "$t/unite" 0.1.0.r1068-1)" ] || echo "signer restarted at every update"
  [ -z "$(joue "$4" 0 "$t/unite" 0.1.0.r1067-1)" ] || echo "chroot: the HOST's systemd was asked"
  [ -z "$(joue "$4" 1 "$t/absente" 0.1.0.r1067-1)" ] || echo "PC without this signer: systemd was asked"
}
juge() { fautes "${1:-$C/PKGBUILD}" "${2:-$C/grub-signer-service.conf}" "${3:-$C/grub-signer-path.conf}" "${4:-$C/coquille.install}"; }
f=$(juge)
[ -z "$f" ] && ok "GRUB's signer never cut off by a burst, put back by the update that fixes it" || ko "$(echo "$f" | tr '\n' ';')"
a=""; s() { [ -n "$1" ] || a="$a [$2]"; }
sed '/^StartLimit/d' "$C/grub-signer-service.conf" > "$t/x"; s "$(juge "" "$t/x")" "limit back"
sed '/^Wants/d' "$C/grub-signer-path.conf" > "$t/x"; s "$(juge "" "" "$t/x")" "no pass at the start"
sed '/grub-signer[.]path[.]d/d' "$C/PKGBUILD" > "$t/x"; s "$(juge "$t/x")" "drop-in not shipped"
sed 's/then signataire_repris; fi/then :; fi/' "$C/coquille.install" > "$t/x"; s "$(juge "" "" "" "$t/x")" "signer not put back"
sed 's/r1068)" -lt 0/r1068)" -lt 9/' "$C/coquille.install" > "$t/x"; s "$(juge "" "" "" "$t/x")" "put back at every update"
rm -rf "$t"
[ -z "$a" ] && ok "sabotages seen red" || ko "sabotage not seen:$a"
exit $rouge
