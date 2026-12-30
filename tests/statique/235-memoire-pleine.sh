# MEMORY FULL: THE APPLICATION THAT WEIGHS IS CLOSED, THE DESKTOP STAYS (30/12/2026): the OS shipped no spare memory and no
# watcher. Judged here: the watcher looks at app.slice alone, the coquille is out of it, every application Hyprland opens is in
# it, the spare memory is in memory (never a file on the SSD), the update turns it on. Played for real: route 111.
# couvre: coquille/memoire coquille/coquille.service coquille/coquille.install coquille/PKGBUILD hyprland.lua paquets.txt
# sabotage: a PC already installed left without the spare memory ; the coquille back in app.slice ; a bare application opened by Hyprland ; the watcher not told to close ; the update that forgets it
. "$(dirname "$0")/commun.sh"
fautes() {   # fautes <root>
  c=$1/coquille
  grep -q '^Slice=session[.]slice' "$c/coquille.service" || echo "the coquille can be closed with the applications (Slice=)"
  grep -q '^ManagedOOMMemoryPressure=kill' "$c/memoire/app-slice.conf" && grep -q '^ManagedOOMSwap=kill' "$c/memoire/app-slice.conf" || echo "app.slice not watched"
  grep -q 'app[.]slice[.]d/' "$c/PKGBUILD" || echo "the watch is not laid by the package"
  sed -n "/^depends=/,/)/p" "$c/PKGBUILD" | grep -q "zram-generator" || echo "a PC already installed never receives the spare memory (depends)"
  grep -q '^zram-generator' "$1/paquets.txt" && grep -q 'zram-generator[.]conf[.]d/' "$c/PKGBUILD" || echo "no spare memory shipped"
  [ "$(grep -c '^ .*filet_memoire' "$c/coquille.install")" = 2 ] || echo "not turned on by the first install and by the update"
  sed 's/--.*aide:.*//' "$1/hyprland.lua" | grep -nE 'exec_cmd[(]"(foot|thunar|firefox)' | sed 's/^/bare application, not in app.slice: /'
}
v=$(fautes "$racine"); [ -z "$v" ] && ok "memory full: one application closed, never the desktop" || ko "memory full: $v"
t=$(mktemp -d); a=
essai() {   # essai <name> <file> <sed expression>
  rm -rf "$t/r"; mkdir -p "$t/r/coquille"; cp "$racine/hyprland.lua" "$racine/paquets.txt" "$t/r/"
  cp -r "$racine/coquille/memoire" "$racine/coquille/coquille.service" "$racine/coquille/coquille.install" "$racine/coquille/PKGBUILD" "$t/r/coquille/"
  [ -z "$(fautes "$t/r")" ] || a="$a [intact copy judged wrong]"
  sed -i "$3" "$t/r/$2"; [ -n "$(fautes "$t/r")" ] || a="$a [$1]"
}
essai "coquille back in app.slice" coquille/coquille.service '/^Slice=/d'
essai "bare application" hyprland.lua 's/exec_cmd(app("thunar"))/exec_cmd("thunar")/'
essai "watcher not told to close" coquille/memoire/app-slice.conf '/^ManagedOOMMemoryPressure=/d'
essai "update that forgets it" coquille/coquille.install '/r1086/d'
essai "PC already installed left without it" coquille/PKGBUILD "s/ 'zram-generator'//"
rm -rf "$t"
[ -z "$a" ] && ok "memory guard seen red on its sabotages" || ko "memory guard BLIND:$a"
exit $rouge
