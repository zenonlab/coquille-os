# PACKAGE AFTER THE QUICK PLACEMENT (01/12/2026): vm_emballage.sh places the coquille's packaging in the VM OUTSIDE pacman;
# the full package installed next by vm_theme.sh MUST overwrite exactly those ownerless files, otherwise
# « exists in filesystem » and the bench stops (seen on 01/12: 5 polkit rules). Never a global --overwrite.
# The sync reads ONLY the local [coquille] repository (2026-12-05: a plain `-Sy` also refreshed core/extra over the
# Internet, 0.24 s up to date, 2.3 s when a mirror had changed: bureau RED over its 5 s budget).
# No service is restarted at EVERY deployment: only inside the `if` of a setting whose content changed (08/12/2026:
# PipeWire + WirePlumber restarted each time, systeme stage 3.4 s cold). Only exception: getty@tty1 = the session
# restarted on purpose at the end (the desktop files just placed).
# couvre: vm_theme.sh vm_emballage.sh tests/banc/assay/bureau.sh
# sabotage: a snapshot taken at each placement of the package; an install without --overwrite of the orphans; without --needed; a global --overwrite; a sync of every repository; a mute vm_theme.sh; PipeWire restarted at each deployment; every repository loaded for one package
. "$(dirname "$0")/commun.sh"
defauts() {   # defauts <vm_theme.sh>
  c=$(grep -v '^[[:space:]]*#' "$1")
  # Every line that installs it (the [coquille] block alone, then the normal config if a dependency is missing).
  l=$(echo "$c" | grep -E 'pacman .*-Sy? .*[[:space:]]coquille( |$)')
  has "$c" 'No package owns' && [ -n "$l" ] && ! echo "$l" | grep -qvE -- '-Sy? --needed --noconfirm \$orphelins coquille' || echo "package installed without overwriting the files placed outside pacman, or reinstalled at each bureau (--needed missing: +2.6 s, 02/12)"
  [ -n "$l" ] && ! echo "$l" | grep -qv 'SNAP_PAC_SKIP=y pacman' || echo "system snapshot taken before the package is placed (+1.0 s at each new package)"
  echo "$c" | grep -qE -- "--overwrite ['\"]?[/]?\*" && echo "global --overwrite (would overwrite other packages' files)"
  { echo "$c" | grep -q 'pacman --config /tmp/pacman-coquille.conf -Sy' && echo "$c" | grep -q 'cat - \$T/depot.conf > /tmp/pacman-coquille.conf' \
    && ! echo "$c" | grep -qE 'pacman (-[A-Za-z]*y|-Sy)[[:space:]]'; } || echo "sync of every repository (core/extra over the Internet at each bureau: +2 s)"
  has "$l" 'pacman --config /tmp/pacman-coquille.conf -Sy --needed' || echo "every repository loaded to place our one package (+0.6 s, 24/12)"
  echo "$c" | grep -E 'systemctl( --user)? (restart|try-restart|reload-or-restart) ' | grep -E '^[^[:space:]]' | grep -v 'restart getty@tty1$' |
    sed 's/^/service restarted at EVERY deployment (put it in the if of its changed setting): /'
}
d=$(defauts "$racine/vm_theme.sh")
[ -z "$d" ] && ok "VM: package installed over the quick placement (orphans alone overwritten), [coquille] alone synced" || ko "VM: $(echo "$d" | tr '\n' ';')"
t=$(mktemp); sed 's/ \$orphelins//' "$racine/vm_theme.sh" > "$t"; a=$(defauts "$t")
sed 's/ --needed//' "$racine/vm_theme.sh" > "$t"; n=$(defauts "$t")
sed 's|pacman --config /tmp/pacman-coquille.conf -Sy|pacman -Sy|' "$racine/vm_theme.sh" > "$t"; y=$(defauts "$t" | grep 'every repository')
sed 's/^  systemctl --user restart pipewire.service/systemctl --user restart pipewire.service/' "$racine/vm_theme.sh" > "$t"; r=$(defauts "$t" | grep 'EVERY deployment')
printf 'echo arch | sudo -S pacman -S --needed --noconfirm --overwrite "*" $orphelins coquille\nsed s/No package owns/\n' > "$t"; b=$(defauts "$t" | grep global)
sed 's/env SNAP_PAC_SKIP=y //' "$racine/vm_theme.sh" > "$t"; i=$(defauts "$t" | grep 'system snapshot')
sed 's|pacman --config /tmp/pacman-coquille.conf -Sy --needed|pacman -S --needed|' "$racine/vm_theme.sh" > "$t"; e=$(defauts "$t" | grep 'every repository loaded'); rm -f "$t"
[ -n "$a" ] && [ -n "$n" ] && [ -n "$b" ] && [ -n "$y" ] && [ -n "$r" ] && [ -n "$i" ] && [ -n "$e" ] && ok "packaging guard seen red on its seven sabotages" || ko "packaging guard BLIND"
# 🛑 Package reinstalled ⇒ the bench MUST place the development programme again (otherwise the routes play the PACKAGE,
# silently); package up to date ⇒ nothing to place (~6 s, 02/12). The signal: the `paquet-coquille-change` line of vm_theme.sh.
signal() {   # signal <vm_theme.sh> <bureau.sh>: since 04/12, assay's bureau step resets the programme and emballage marks
  grep -v '^[[:space:]]*#' "$1" | grep -q '|| echo paquet-coquille-change$' \
    && grep -v '^[[:space:]]*#' "$2" | grep -qF 'grep -qx paquet-coquille-change /tmp/banc-theme.txt && { echo "assay-reset programme"; echo "assay-reset emballage"; }'
}
B="$racine/tests/banc/assay/bureau.sh"
signal "$racine/vm_theme.sh" "$B" && ok "bench: programme placed again ONLY if the package changed" \
  || ko "bench: development programme placed without reading paquet-coquille-change (VM playing the package, or 6 s lost)"
t=$(mktemp); grep -v 'echo paquet-coquille-change' "$racine/vm_theme.sh" > "$t"
signal "$t" "$B" && ko "signal guard BLIND (mute vm_theme.sh)" || ok "signal guard seen red on a mute vm_theme.sh"
rm -f "$t"
exit $rouge
