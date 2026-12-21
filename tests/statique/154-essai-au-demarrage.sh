#!/bin/sh
# NEXT-BOOT TRIAL of the automatic update EXECUTED (14/12/2026, doc coquille-maj-auto.md): coquille/essai-demarrage.sh
# runs in the initramfs, where no test reaches it; here it is replayed on a fake btrfs top level (fake mount/umount in
# PATH, fake revenir.sh that writes its arguments), by the two variables the boot never sets. Five cases:
# no trial ⇒ nothing; `7 2` ⇒ `7 1`, no return; `7 0` ⇒ file removed, revenir --device <dev> 7; garbage ⇒ removed, no
# return; top level not mounted ⇒ nothing, exit 0 (never fail the boot).
# couvre: coquille/essai-demarrage.sh
# sabotage: never counted down ; return one boot late ; garbage kept ; a silent hook
. "$(dirname "$0")/commun.sh"
km=$(memo_cle "$racine/coquille/essai-demarrage.sh" "$0")
if memo_lire essai-au-demarrage "$km" > /dev/null; then ok "next-boot trial: count down, return, garbage, no mount (kept verdict)"; exit 0; fi
d=$(mktemp -d); mkdir -p "$d/bin"
printf '#!/bin/sh\n[ -e "%s/sans-montage" ] && exit 32\nexit 0\n' "$d" > "$d/bin/mount"
printf '#!/bin/sh\nexit 0\n' > "$d/bin/umount"
printf '#!/bin/sh\necho "$*" > "%s/revenu"\necho "swap refused: snapshot missing"\nexit 4\n' "$d" > "$d/bin/revenir"
chmod +x "$d/bin/mount" "$d/bin/umount" "$d/bin/revenir"
joue() {   # joue <script> <trial content or -> [sans-montage]: « <file after or -> | <revenir args or -> | <code> »
  rm -rf "$d/top" "$d/revenu" "$d/sans-montage" "$d/kmsg"; mkdir -p "$d/top/@/var/lib/coquille"
  [ "$2" = - ] || printf '%s\n' "$2" > "$d/top/@/var/lib/coquille/essai"
  [ -z "${3:-}" ] || : > "$d/sans-montage"
  PATH="$d/bin:$PATH" COQUILLE_ESSAI_MONTAGE="$d/top" COQUILLE_REVENIR="$d/bin/revenir" COQUILLE_ESSAI_KMSG="$d/kmsg" sh "$1" /dev/faux >/dev/null 2>&1
  c=$?
  printf '%s|%s|%s' "$(cat "$d/top/@/var/lib/coquille/essai" 2>/dev/null || echo -)" "$(cat "$d/revenu" 2>/dev/null || echo -)" "$c"
}
attendu() {   # attendu <script>: names every case that differs
  [ "$(joue "$1" -)" = "-|-|0" ] || echo "no trial: $(joue "$1" -)"
  [ "$(joue "$1" '7 2')" = "7 1|-|0" ] || echo "7 2: $(joue "$1" '7 2')"
  [ "$(joue "$1" '7 0')" = "-|--device /dev/faux 7|0" ] || echo "7 0: $(joue "$1" '7 0')"
  [ "$(joue "$1" 'x y')" = "-|-|0" ] || echo "garbage: $(joue "$1" 'x y')"
  [ "$(joue "$1" '7 0' sans)" = "7 0|-|0" ] || echo "not mounted: $(joue "$1" '7 0' sans)"
  # 17/12/2026: every decision AND revenir's own words reach the kernel log (the initrd unit's stdout was lost).
  joue "$1" '7 0' > /dev/null
  { grep -q '^<5>coquille-essai: the session was not reached after the update: back to snapshot 7$' "$d/kmsg" \
    && grep -q '^<5>coquille-essai: revenir: swap refused: snapshot missing$' "$d/kmsg" \
    && grep -q '^<5>coquille-essai: return to 7 failed (code 4)' "$d/kmsg"; } 2>/dev/null || echo "kernel log: the return and revenir's words not said"
  joue "$1" - > /dev/null; grep -q '^<5>coquille-essai: no trial armed' "$d/kmsg" 2>/dev/null || echo "kernel log: « no trial armed » not said"
}
f=$(attendu "$racine/coquille/essai-demarrage.sh")
[ -z "$f" ] && ok "next-boot trial: no trial, count down, return at 0, garbage removed, unmounted = nothing" || ko "essai-demarrage.sh: $f"
s=$racine/coquille/essai-demarrage.sh
sed 's/\$((left - 1)) > "\$f"/"$left" > "$f"/' "$s" > "$d/a.sh"
[ -n "$(attendu "$d/a.sh")" ] && ok "seen red: never counted down" || ko "guard BLIND: never counted down"
sed 's/"\$left" -gt 0/"$left" -ge 0/' "$s" > "$d/b.sh"
[ -n "$(attendu "$d/b.sh")" ] && ok "seen red: return one boot late" || ko "guard BLIND: return one boot late"
sed 's/removed, nothing done"; rm -f "\$f";/removed, nothing done";/' "$s" > "$d/c.sh"
[ -n "$(attendu "$d/c.sh")" ] && ok "seen red: garbage kept" || ko "guard BLIND: garbage kept"
sed 's/ && echo "<5>\$\*" >> "\$kmsg" 2>\/dev\/null//' "$s" > "$d/e.sh"
[ -n "$(attendu "$d/e.sh")" ] && ok "seen red: a silent hook (kernel log never written)" || ko "guard BLIND: a silent hook"
rm -rf "$d"
[ "$rouge" = 0 ] && memo_garder essai-au-demarrage "$km" vert
exit $rouge
