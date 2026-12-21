# The installed system's language comes from the PC, never written by hand (goal of 05/12/2026, step 3: English by
# default, French on the operator's machine). installer-linux.ps1 reads Windows' display language (Get-UICulture) or
# -Langue, refuses a malformed one before any write and hands it to installer-trouver.sh, which passes LANGUE to
# installer.sh; installer.sh defaults to en_US.UTF-8, refuses a malformed value BEFORE its first disk write, refuses a
# locale glibc does not list, and writes locale.conf from it. The checks run on the real lines of the scripts.
# couvre: outils/installer.sh outils/installer-trouver.sh outils/installer-linux.ps1 hyprland.lua vm_theme.sh hyprlock.conf
# sabotage: French written back as the default ; malformed language accepted ; check moved after the first disk write ; unknown locale accepted ; locale.conf written by hand ; launcher no longer reads Windows' language ; language not handed over ; language forced again in hyprland.lua ; LC_TIME forced again in hyprlock.conf
. "$(dirname "$0")/commun.sh"
I="$racine/outils/installer.sh"; T="$racine/outils/installer-trouver.sh"; L="$racine/outils/installer-linux.ps1"
d=$(mktemp -d)
juger() {   # juger <installer.sh> <trouver.sh> <lanceur.ps1> : one line per defect, empty if conforming
  # Default and format check: the two real lines, run with each value.
  v=$(grep -E '^langue=\$\{LANGUE:-' "$1"); f=$(grep -E '^printf .%s. "\$langue" \| grep -qE' "$1")
  for cas in ":en_US.UTF-8:0" "fr_FR.UTF-8:fr_FR.UTF-8:0" "ast_ES.UTF-8:ast_ES.UTF-8:0" "fr_FR:-:2" "fr_FR.UTF-8;reboot:-:2" "C.UTF-8:-:2" "zh_Hans_CN.UTF-8:-:2"; do
    in=${cas%%:*}; r=${cas#*:}; out=${r%%:*}; code=${r#*:}
    o=$(LANGUE=$in sh -c "refus() { echo REFUS; exit 2; }; $v; $f; echo \"\$langue\"" 2>/dev/null); c=$?
    [ "$c" = "$code" ] || echo "LANGUE « $in » : code $c instead of $code"
    [ "$code" = 2 ] || [ "$o" = "$out" ] || echo "LANGUE « $in » : « $o » instead of « $out »"
  done
  # Format refused before the first write to the disk (sgdisk -n / mkfs).
  awk '/grep -qE .\^\[a-z\]\{2,3\}_\[A-Z\]\{2\}/ { if (!w) ok = 1 } /^[^#]*(sgdisk (-n|--new) |mkfs.[a-z]+ +-)/ { w = 1 } END { if (!ok) print "language checked after the first disk write (or not at all)" }' "$1"
  # Known to glibc: the locale.gen line must exist in the TARGET once uncommented; locale.conf comes from $langue.
  grep -q '^grep -qx "\$langue UTF-8 \*" "\$m/etc/locale.gen" || refus' "$1" || echo "unknown locale not refused (locale.gen of the target)"
  grep -q '^[^#]*echo "LANG=\$langue" > "\$m/etc/locale.conf"' "$1" || echo "locale.conf not written from \$langue"
  grep -n '^[^#]*LANG=[a-z][a-z]_' "$1" | grep -q . && echo "a language written by hand in installer.sh"
  grep -q '^[^#]*LANGUE="\${4:-}" .*installer\.sh' "$2" || echo "installer-trouver.sh does not hand its 4th argument to installer.sh"
  grep -q '(Get-UICulture).Name' "$3" || echo "launcher does not read Windows' display language"
  grep -q 'installer-trouver\.sh.* "\$Langue"' "$3" || echo "launcher does not hand the language to installer-trouver.sh"
  grep -q -- "-cnotmatch '\^\[a-z\]{2,3}_\[A-Z\]{2}\\\\.UTF-8\$'" "$3" || echo "launcher accepts a malformed language"
}
# The session never forces a language: hyprland.lua sets no LANG/LC_*, and no command of hyprlock.conf is prefixed by
# one (07/12/2026: the lock screen date was LC_TIME=fr_FR.UTF-8 on every PC); the system's locale.conf decides.
session() { grep -nE '^[^-]*hl[.]env[(]"(LANG|LANGUAGE|LC_[A-Z]+)"' "$1" | sed 's/^/language forced in hyprland.lua: /'; }
lock() { grep -nE '^[^#]*(LANG|LANGUAGE|LC_[A-Z]+)=[a-z]{2,3}_' "$1" | sed 's/^/language forced in hyprlock.conf: /'; }
r=$(juger "$I" "$T" "$L")
r="$r$(session "$racine/hyprland.lua")$(lock "$racine/hyprlock.conf")"
[ -z "$r" ] && ok "system language: read from the PC, English by default, malformed or unknown refused before use" || ko "system language: $(echo "$r" | tr '\n' ';')"
a=""
sab() { [ -n "$(juger "$@")" ] || a="$a [$s]"; }
s="French default"; sed 's/^langue=\${LANGUE:-en_US.UTF-8}/langue=${LANGUE:-fr_FR.UTF-8}/' "$I" > "$d/i"; sab "$d/i" "$T" "$L"
s="malformed accepted"; sed 's/^printf .%s. "\$langue" | grep -qE .*/:/' "$I" > "$d/i"; sab "$d/i" "$T" "$L"
s="check after write"; awk '/grep -qE .\^\[a-z\]\{2,3\}_\[A-Z\]\{2\}/ { k = $0; next } { print } /^[^#]*sgdisk -n / && k { print k; k = "" }' "$I" > "$d/i"; sab "$d/i" "$T" "$L"
s="unknown accepted"; grep -v '^grep -qx "\$langue UTF-8' "$I" > "$d/i"; sab "$d/i" "$T" "$L"
s="locale.conf by hand"; sed 's/echo "LANG=\$langue"/echo "LANG=fr_FR.UTF-8"/' "$I" > "$d/i"; sab "$d/i" "$T" "$L"
s="Windows not read"; sed 's/(Get-UICulture).Name/"fr-FR"/' "$L" > "$d/l"; sab "$I" "$T" "$d/l"
s="not handed over"; sed 's/LANGUE="\${4:-}" //' "$T" > "$d/t"; sab "$I" "$d/t" "$L"
s="forced in hyprland.lua"; { cat "$racine/hyprland.lua"; echo 'hl.env("LANG", "fr_FR.UTF-8")'; } > "$d/h"; [ -n "$(session "$d/h")" ] || a="$a [$s]"
s="forced in hyprlock.conf"; { cat "$racine/hyprlock.conf"; echo '  text = cmd[update:60000] LC_TIME=fr_FR.UTF-8 date +"%A"'; } > "$d/k"; [ -n "$(lock "$d/k")" ] || a="$a [$s]"
rm -rf "$d"
[ -z "$a" ] && ok "system language guard seen red on its sabotages" || ko "system language guard BLIND:$a"
exit $rouge
