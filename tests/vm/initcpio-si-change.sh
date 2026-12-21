#!/bin/sh
# BENCH VM ONLY: pacman's « Updating linux initcpios » rebuilds the initramfs only when an input it was triggered by
# really CHANGED. Placed by vm_theme.sh as /usr/local/lib/banc-vm/initcpio-si-change, called by a hook of the SAME NAME
# as the stock one (/etc/pacman.d/hooks/90-mkinitcpio-install.hook wins over /usr/share/libalpm/hooks, alpm-hooks(5)),
# generated FROM the stock hook (its triggers kept as upstream writes them, only Exec replaced).
# MEASURED 17/12/2026 on a copy of the frozen bench VM (pass 1797509774, bureau 8,974 ms for 5,000): reinstalling the
# coquille package = 5,531 ms, of which mkinitcpio 4,057 ms; its targets were usr/lib/initcpio/{hooks,install}/
# coquille-essai, the SAME bytes in every package. Every new package paid 4 s in the « bureau » budget for nothing.
# 🛑 Exact, never a guess: skip ONLY when every path target is a regular file whose sha256 equals the one recorded after
# the last SUCCESSFUL build; a package target (mkinitcpio itself), a missing file, an unknown or changed sha = rebuild
# by the stock script with the SAME targets. A directory target carries no bytes of its own (its files are targets).
# 🛑 NEVER on the real OS: there every rebuild stays the stock one (the fake PC proves the next-boot trial with it).
# Guard tests/statique/170-initcpio-banc.sh executes this file in a fake root.
set -u
reel=${INITCPIO_REEL:-/usr/share/libalpm/scripts/mkinitcpio}
etat=${INITCPIO_ETAT:-/var/lib/banc-vm/initcpio-cibles}
r=${INITCPIO_RACINE:-}
cibles=$(cat)
neuf=
for c in $cibles; do
  case "$c" in */*) ;; *) neuf="package $c"; break ;; esac
  [ -d "$r/$c" ] && continue
  [ -f "$r/$c" ] || { neuf="missing /$c"; break; }
  s=$(sha256sum "$r/$c" | cut -d' ' -f1)
  grep -qxF "$s /$c" "$etat" 2>/dev/null || { neuf="changed /$c"; break; }
done
if [ -z "$neuf" ]; then echo "VM: initramfs inputs unchanged since its last build (same bytes): not rebuilt"; exit 0; fi
echo "VM: initramfs rebuilt ($neuf)"
printf '%s\n' "$cibles" | "$reel" install || exit $?
# Record after success only: earlier paths kept, this transaction's files replaced (one line per path: bounded).
mkdir -p "$(dirname "$etat")"
{ for c in $cibles; do case "$c" in */*) [ -f "$r/$c" ] && echo "$(sha256sum "$r/$c" | cut -d' ' -f1) /$c" ;; esac; done
  cat "$etat" 2>/dev/null; } | awk '!vu[$2]++' > "$etat.n" && mv "$etat.n" "$etat"
