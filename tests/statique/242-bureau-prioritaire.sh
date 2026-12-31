#!/bin/sh
# THE DESKTOP PASSES BEFORE THE APPLICATIONS (31/12/2026, real PC: a compilation held 10.5 cores of 12, the pointer lagged).
# Measured in the VM, every core busy: Hyprland waited 85 ms for a processor over 40 moves of the pointer, 0.02 ms in real time.
# The launcher is RUN with a fake chrt: rank 1 asked with « reset on fork » (no application inherits it), a refusal of the
# kernel never keeps the desktop from starting, and one setting turns it off. Played for real: route 116.
# couvre: coquille/hyprland-lancer.sh coquille/reprise.sh coquille/priorite coquille/PKGBUILD
# sabotage: priority never asked ; inherited by the applications ; desktop lost when the kernel refuses ; setting ignored ; right to ask not shipped
. "$(dirname "$0")/commun.sh"
t=$(mktemp -d); mkdir -p "$t/bin" "$t/conf/coquille"; cp "$racine/coquille/reprise.sh" "$t/"
printf '#!/bin/sh\necho started\n' > "$t/bin/Hyprland"
printf '#!/bin/sh\n[ -z "${REFUSED:-}" ] || exit 1\necho "$*" >> "%s/asked"\nwhile [ "$1" != 1 ]; do shift; done; shift; exec "$@"\n' "$t" > "$t/bin/chrt"
chmod +x "$t/bin/Hyprland" "$t/bin/chrt"
joue() { PATH="$t/bin:$PATH" XDG_CONFIG_HOME="$t/conf" XDG_RUNTIME_DIR="$t" sh "$@" 2>/dev/null; }
fautes() {   # fautes <launcher> <PKGBUILD>
  rm -f "$t/asked" "$t/conf/coquille/reprise.conf"
  [ "$(joue "$1")" = started ] || echo "a normal start is lost"
  has "$(cat "$t/asked" 2>/dev/null)" 'Hyprland' || echo "priority never asked"
  grep 'Hyprland' "$t/asked" 2>/dev/null | grep -q -- '-R' || echo "the applications inherit the priority"
  [ "$(REFUSED=1 joue "$1")" = started ] || echo "no desktop when the kernel refuses"
  rm -f "$t/asked"; echo BUREAU_PRIORITE=0 > "$t/conf/coquille/reprise.conf"
  [ "$(joue "$1")" = started ] && [ ! -e "$t/asked" ] || echo "the setting is ignored"
  for f in security/limits.d systemd/system/session-.scope.d systemd/user/session.slice.d; do has "$(cat "$2")" "$f/" || echo "not shipped: $f"; done
}
l=$racine/coquille/hyprland-lancer.sh; p=$racine/coquille/PKGBUILD
d=$(fautes "$l" "$p"); [ -z "$d" ] && ok "the desktop passes before the applications" || ko "desktop priority: $(printf '%s' "$d" | tr '\n' ';')"
a=
essai() { [ -n "$(fautes "$2" "$3")" ] || a="$a [$1]"; }
sed 's/exec chrt .* Hyprland/exec Hyprland/' "$l" > "$t/s1.sh"; essai "priority never asked" "$t/s1.sh" "$p"
sed 's/chrt -R -r/chrt -r/g' "$l" > "$t/s2.sh"; essai "inherited by the applications" "$t/s2.sh" "$p"
sed 's/ && chrt -R -r 1 true[^;]*;/;/' "$l" > "$t/s3.sh"; essai "desktop lost when the kernel refuses" "$t/s3.sh" "$p"
sed 's/"$BUREAU_PRIORITE" != 0/1 = 1/' "$l" > "$t/s4.sh"; essai "setting ignored" "$t/s4.sh" "$p"
sed '/limits[.]d/d' "$p" > "$t/P"; essai "right to ask not shipped" "$l" "$t/P"
rm -rf "$t"
[ -z "$a" ] && ok "priority guard seen red on its sabotages" || ko "priority guard BLIND:$a"
exit $rouge
