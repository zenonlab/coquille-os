#!/bin/sh
# GAMES (29/12/2026, doc coquille-jeux.md): coquille/jeux.sh runs as ROOT on the user's machine. This check EXECUTES it on
# fake pacman, pacman-conf and modprobe, and refuses:
# - a graphics driver left for pacman to choose (it takes the first in the alphabet, another maker's: no game finds the card);
# - refreshed package lists over a system not updated (partial upgrade), or anything but ONE whole transaction;
# - pacman.conf changed when multilib cannot be opened, changed twice, or losing a line;
# - a PC without a driver announced as a good one; a failure of pacman ending in 0.
# couvre: coquille/jeux.sh
# sabotage: the 32-bit driver not named to pacman ; the lists refreshed in the system's own folder ; steam installed without the system update ; pacman.conf replaced without being judged ; the failure of pacman ignored
. "$(dirname "$0")/commun.sh"
km=$(memo_cle "$racine/coquille/jeux.sh")
if memo_lire 232-jeux "$km" >/dev/null; then ok "games installer (kept verdict)"; exit 0; fi
d=$(mktemp -d); mkdir "$d/bin" "$d/base"
cat > "$d/bin/pacman-conf" <<EOF
#!/bin/sh
[ "\$1" = DBPath ] && { echo "$d/base/"; exit 0; }
[ -e "$d/no-mirror" ] && exit 0
awk '/^\[/ { m = (\$0 == "[multilib]") } m && /^Include/ { print "https://mirror" }' "\$2"
EOF
cat > "$d/bin/pacman" <<EOF
#!/bin/sh
echo "\$*" >> "$d/calls"
case "\$1" in
  -Qi) cat "$d/installed" ;;
  -Si) for n; do :; done; grep -qx -- "\$n" "$d/served" ;;
  -Syu) [ ! -e "$d/broken" ] ;;
esac
EOF
printf '#!/bin/sh\nexit 1\n' > "$d/bin/modprobe"
chmod +x "$d/bin/"*
package() { printf 'Name            : %s\nVersion         : 1-1\nProvides        : %s\nDepends On      : glibc\n\n' "$1" "$2"; }
delivered='[options]\nIgnorePkg = hypr*\n[core]\nInclude = /etc/pacman.d/mirrorlist\n#[multilib-testing]\n#Include = /etc/pacman.d/mirrorlist\n#[multilib]\n#Include = /etc/pacman.d/mirrorlist\n[mine]\nServer = file:///x\n'
opened='[options]\nIgnorePkg = hypr*\n[core]\nInclude = /etc/pacman.d/mirrorlist\n#[multilib-testing]\n#Include = /etc/pacman.d/mirrorlist\n[multilib]\nInclude = /etc/pacman.d/mirrorlist\n[mine]\nServer = file:///x\n'
play() {   # play: the judged script once; its code in $code, its standard output in $said
  : > "$d/calls"; said=$(PATH="$d/bin:$PATH" sh "$d/j.sh" 2>"$d/err"); code=$?
}
transaction() { grep '^-Syu ' "$d/calls"; }
judge() {   # judge <script>: the faults, one per line
  sed "s|^conf=.*|conf=$d/pacman.conf|" "$1" > "$d/j.sh"
  rm -f "$d/no-mirror" "$d/broken"; printf "$delivered" > "$d/pacman.conf"
  { package mesa 'mesa-libgl  opengl-driver'; package vulkan-one 'vulkan-driver'; package lib32-mesa 'lib32-opengl-driver  opengl-driver'; package linux 'NTSYNC-MODULE  WIREGUARD-MODULE'; } > "$d/installed"
  printf 'steam\nlib32-vulkan-one\nlib32-aaa-other\nlib32-mesa\nntsync-autoload\n' > "$d/served"
  play
  [ "$code" = 0 ] && [ -z "$said" ] || echo "usual PC: code $code, said « $said »"
  t=$(transaction)
  [ "$(grep -c '^-S[^i]' "$d/calls")" = 2 ] && [ "$(echo "$t" | wc -l)" = 1 ] || echo "usual PC: not one whole transaction"
  for w in steam lutris umu-launcher lib32-gnutls lib32-vulkan-one lib32-mesa ntsync-autoload; do case " $t " in *" $w "*) ;; *) echo "usual PC: $w not named to pacman" ;; esac; done
  has "$t" other && echo "usual PC: another maker's driver"
  grep '^-Sy ' "$d/calls" | grep -v -- "--dbpath " | grep -q . && echo "the system's own lists refreshed before the update"
  [ "$(printf "$opened")" = "$(cat "$d/pacman.conf")" ] || echo "pacman.conf: not the delivered one with multilib opened"
  play; [ "$(printf "$opened")" = "$(cat "$d/pacman.conf")" ] || echo "pacman.conf changed by the second run"
  printf '[core]\nServer = x\n' > "$d/pacman.conf"; play
  [ "$(grep -c '^\[multilib\]$' "$d/pacman.conf")" = 1 ] && grep -qx 'Server = x' "$d/pacman.conf" || echo "pacman.conf without the block: not added at its end"
  package mesa opengl-driver > "$d/installed"; printf 'steam\nlib32-vulkan-swrast\nlib32-mesa\nntsync-autoload\n' > "$d/served"; play
  t=" $(transaction) "
  [ "$code" = 0 ] && [ "$said" = "driver none" ] || echo "PC without a driver: code $code, said « $said »"
  has "$t" ' vulkan-swrast ' && has "$t" ' lib32-vulkan-swrast ' || echo "PC without a driver: processor drawing not installed"
  has "$t" ntsync && echo "ntsync loaded on a kernel that has not got it"
  touch "$d/broken"; play; [ "$code" = 5 ] || echo "pacman failed: code $code"; rm "$d/broken"
  echo steam > "$d/served"; play
  [ "$code" = 4 ] && [ -z "$(transaction)" ] || echo "no 32-bit driver: code $code, or something installed"
  touch "$d/no-mirror"; printf "$delivered" > "$d/pacman.conf"; play
  [ "$code" = 3 ] && [ "$(printf "$delivered")" = "$(cat "$d/pacman.conf")" ] || echo "multilib not opened: code $code, or pacman.conf changed"
  ls "$d"/pacman.conf.* >/dev/null 2>&1 && echo "temporary pacman.conf left behind"
}
f=$(judge "$racine/coquille/jeux.sh")
[ -z "$f" ] && ok "games installer: driver named, one whole transaction, pacman.conf judged first, failures told" \
  || ko "jeux.sh: $(echo "$f" | tr '\n' ';') $(tail -2 "$d/err" | tr '\n' ' ')"
blind() {   # blind <name> <sed script>: the sabotage must change the script and be seen
  sed "$2" "$racine/coquille/jeux.sh" > "$d/s.sh"
  if [ "$(cat "$d/s.sh")" = "$(cat "$racine/coquille/jeux.sh")" ]; then ko "guard 232: sabotage « $1 » changes nothing"; return; fi
  [ -n "$(judge "$d/s.sh")" ] || ko "guard 232 blind: $1"
}
blind "driver not named" 's/want="$want lib32-$p"; found=yes/found=yes/'
blind "system lists refreshed" 's/pacman -Sy --dbpath "$lists"/pacman -Sy/'
blind "no system update" 's/^pacman -Syu/pacman -S/'
blind "pacman.conf not judged" 's/if ! opened "$new"; then/if false; then/'
blind "failure ignored" 's/echo "jeux: pacman failed" >&2; exit 5/true/'
rm -rf "$d"
[ "$rouge" -eq 0 ] && { ok "guard 232 seen red on its five sabotages"; memo_garder 232-jeux "$km" vert; }
exit $rouge
