# THE BENCH VM REBUILDS ITS INITRAMFS ONLY WHEN AN INPUT CHANGED (17/12/2026, pass 1797509774: bureau 8,974 ms for
# 5,000; measured on a copy of the frozen VM: the coquille package 5,531 ms, mkinitcpio 4,057 ms of it, triggered by
# the same initcpio bytes in every package). tests/vm/initcpio-si-change.sh is EXECUTED here in a fake root with a fake
# stock script that records its calls: never built = rebuilt and recorded; same bytes = skipped; a changed byte, a
# missing file or a package target = rebuilt; a failed rebuild records nothing. vm_theme.sh generates its hook FROM the
# stock one and refuses a stock hook without the Exec line it replaces; vm_copier_theme.sh carries the script.
# couvre: tests/vm/initcpio-si-change.sh vm_theme.sh vm_copier_theme.sh
# sabotage: always skipped ; recorded before success ; stock Exec not checked ; script not copied to the VM
. "$(dirname "$0")/commun.sh"
juge() {   # juge <initcpio-si-change.sh> <vm_theme.sh> <vm_copier_theme.sh>: one line per defect
  t=$(mktemp -d); mkdir -p "$t/r/usr/lib/initcpio/hooks" "$t/r/usr/lib/modules/7"
  printf 'h1' > "$t/r/usr/lib/initcpio/hooks/coquille-essai"; printf 'k1' > "$t/r/usr/lib/modules/7/vmlinuz"
  printf '#!/bin/sh\ncat > "%s/appel"; exit "${FAUX_CODE:-0}"\n' "$t" > "$t/reel"; chmod +x "$t/reel"
  cp "$1" "$t/s_"; set -- "$t/s" "$2" "$3"
  o=$(printf '%s\n' usr/lib/initcpio/hooks/ usr/lib/initcpio/hooks/coquille-essai | INITCPIO_REEL="$t/reel" INITCPIO_ETAT="$t/etat" INITCPIO_RACINE="$t/r" sh "$t/s_" 2>&1)
  [ -s "$t/appel" ] && grep -qx 'usr/lib/initcpio/hooks/coquille-essai' "$t/appel" || echo "never built: not rebuilt, or targets not passed on ($o)"
  grep -q ' /usr/lib/initcpio/hooks/coquille-essai$' "$t/etat" 2>/dev/null || echo "a successful rebuild records nothing"
  rm -f "$t/appel"
  o=$(printf '%s\n' usr/lib/initcpio/hooks/ usr/lib/initcpio/hooks/coquille-essai | INITCPIO_REEL="$t/reel" INITCPIO_ETAT="$t/etat" INITCPIO_RACINE="$t/r" sh "$t/s_" 2>&1)
  [ ! -e "$t/appel" ] && has "$o" 'not rebuilt' || echo "same bytes: rebuilt anyway ($o)"
  printf 'h2' > "$t/r/usr/lib/initcpio/hooks/coquille-essai"; rm -f "$t/appel"
  o=$(echo usr/lib/initcpio/hooks/coquille-essai | INITCPIO_REEL="$t/reel" INITCPIO_ETAT="$t/etat" INITCPIO_RACINE="$t/r" sh "$t/s_" 2>&1)
  [ -s "$t/appel" ] || echo "a changed byte: not rebuilt ($o)"
  rm -f "$t/appel"
  echo mkinitcpio | INITCPIO_REEL="$t/reel" INITCPIO_ETAT="$t/etat" INITCPIO_RACINE="$t/r" sh "$t/s_" >/dev/null 2>&1
  [ -s "$t/appel" ] || echo "a package target (mkinitcpio itself): not rebuilt"
  rm -f "$t/appel"
  echo usr/lib/initcpio/install/absent | INITCPIO_REEL="$t/reel" INITCPIO_ETAT="$t/etat" INITCPIO_RACINE="$t/r" sh "$t/s_" >/dev/null 2>&1
  [ -s "$t/appel" ] || echo "a missing file: not rebuilt"
  printf 'k2' > "$t/r/usr/lib/modules/7/vmlinuz"; cp "$t/etat" "$t/avant"
  echo usr/lib/modules/7/vmlinuz | FAUX_CODE=1 INITCPIO_REEL="$t/reel" INITCPIO_ETAT="$t/etat" INITCPIO_RACINE="$t/r" sh "$t/s_" >/dev/null 2>&1; c=$?
  [ $c -ne 0 ] && [ "$(sha256sum < "$t/avant")" = "$(sha256sum < "$t/etat")" ] || echo "a failed rebuild: code $c, or recorded anyway"
  grep -v '^[[:space:]]*#' "$2" | grep -qF "'s#^Exec = /usr/share/libalpm/scripts/mkinitcpio install\$#Exec = /usr/local/lib/banc-vm/initcpio-si-change#'" \
    && grep -v '^[[:space:]]*#' "$2" | grep -q 'no longer has the stock Exec line' || echo "vm_theme.sh does not generate the hook from the stock one, or accepts a reshaped stock hook"
  grep -q "^COPIES_AUTRES=.*tests/vm/initcpio-si-change.sh" "$3" || echo "vm_copier_theme.sh does not carry initcpio-si-change.sh to the VM"
  rm -rf "$t"
}
S="$racine/tests/vm/initcpio-si-change.sh"; T="$racine/vm_theme.sh"; C="$racine/vm_copier_theme.sh"
km=$(memo_cle "$S" "$T" "$C" "$0")
if memo_lire initcpio-banc "$km"; then exit 0; fi
d=$(juge "$S" "$T" "$C")
[ -z "$d" ] && ok "bench VM initramfs: rebuilt only on a changed input (6 cases executed), hook generated from the stock one" || ko "bench VM initramfs: $(echo "$d" | tr '\n' ';')"
x=$(mktemp -d); n=0
sed 's/grep -qxF "\$s \/\$c" "\$etat" 2>\/dev\/null ||/true ||/' "$S" > "$x/a"; [ -n "$(juge "$x/a" "$T" "$C")" ] && n=$((n+1))
awk '/^printf .%s\\n. "\$cibles" \| "\$reel" install/ { print "mkdir -p \"$(dirname \"$etat\")\"; for c in $cibles; do case \"$c\" in */*) [ -f \"$r/$c\" ] && echo \"$(sha256sum \"$r/$c\" | cut -d\" \" -f1) /$c\" >> \"$etat\" ;; esac; done" } { print }' "$S" > "$x/b"; [ -n "$(juge "$x/b" "$T" "$C")" ] && n=$((n+1))
sed 's/no longer has the stock Exec line/x/' "$T" > "$x/c"; [ -n "$(juge "$S" "$x/c" "$C")" ] && n=$((n+1))
sed 's# tests/vm/initcpio-si-change.sh##' "$C" > "$x/d"; [ -n "$(juge "$S" "$T" "$x/d")" ] && n=$((n+1))
rm -rf "$x"
[ "$n" -eq 4 ] && ok "initramfs guard seen red on its four sabotages" || ko "initramfs guard BLIND ($n sabotages seen out of 4)"
[ "$rouge" -eq 0 ] && memo_garder initcpio-banc "$km" vert
exit $rouge
