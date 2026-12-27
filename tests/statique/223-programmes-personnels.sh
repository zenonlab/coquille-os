# A program a person installs for themselves (~/.local/bin) is found in every terminal and by every application. Paid on
# 27/12/2026: Claude Code installed by its own installer on a new OS, and `claude` typed in a terminal was « not found »;
# only its startup entry, which names the whole path, worked.
# couvre: coquille/profile-coquille.sh coquille/PKGBUILD hyprland.lua
# sabotage: folder never added ; added twice ; placed before the system's programs ; not shipped ; the applications started by the shell left without it
. "$(dirname "$0")/commun.sh"
f=$racine/coquille/profile-coquille.sh; p=$racine/coquille/PKGBUILD; h=$racine/hyprland.lua
juge() {   # juge <profile> <PKGBUILD> <hyprland.lua>: what does not hold
  _v=$(env -i HOME=/home/someone PATH=/usr/bin sh -c '. "$1"; . "$1"; echo "$PATH"' - "$1")
  [ "$_v" = /usr/bin:/home/someone/.local/bin ] || echo "PATH after two readings: $_v"
  appelle "$2" 'profile-coquille[.]sh.*/etc/profile[.]d/' || echo "not shipped"
  appelle "$3" 'import-environment .*PATH ' || echo "applications started by the shell do not receive it"
}
v=$(juge "$f" "$p" "$h")
[ -z "$v" ] && ok "personal programs found everywhere, system's first" || ko "personal programs: $(echo "$v" | tr '\n' ';')"
t=$(mktemp); a=""
: > "$t"; [ -n "$(juge "$t" "$p" "$h")" ] || a="$a [never added]"
sed 's/^case .* \*) \(PATH=.*\) ;; esac$/\1/' "$f" > "$t"; [ -n "$(juge "$t" "$p" "$h")" ] || a="$a [added twice]"
sed 's/PATH="$PATH:$HOME\/.local\/bin"/PATH="$HOME\/.local\/bin:$PATH"/' "$f" > "$t"; [ -n "$(juge "$t" "$p" "$h")" ] || a="$a [before the system]"
sed '/profile-coquille/d' "$p" > "$t"; [ -n "$(juge "$f" "$t" "$h")" ] || a="$a [not shipped]"
sed 's/import-environment PATH /import-environment /' "$h" > "$t"; [ -n "$(juge "$f" "$p" "$t")" ] || a="$a [applications]"
rm -f "$t"
[ -z "$a" ] && ok "personal programs guard seen red on its five sabotages" || ko "personal programs guard BLIND:$a"
exit $rouge
