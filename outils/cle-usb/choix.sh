#!/bin/sh
# WHAT THE INSTALL KEY OFFERS (outils/cle-usb/assistant.sh asks, this script answers): one choice per line,
# « <what is shown><TAB><value> », the most likely one FIRST. Nothing is a list written here (operator, 09/12: never a
# list): languages come from glibc, keyboards from xkeyboard-config, time zones from tzdata, disks from the disks.
# Usage: choix.sh langues | claviers <COUNTRY> [<locale>] | fuseaux <COUNTRY> | disques [<disk of the key>]
#   langues   value = locale (fr_FR.UTF-8), shown in its own words when the console can draw them (Latin letters)
#   claviers  value = « <layout> <variant> » for clavier-xkb.sh choisi; the country's own layout, its others, the rest;
#             shown in the locale's words, from xkeyboard-config's OWN catalogue (like Settings), when the console draws them
#   fuseaux   value = Europe/Paris; the country's zones, then the rest
#   disques   value = « <state><TAB><path><TAB><exact model> », state = ok | small | linux | table | used | nomodel
# Guard: tests/statique/202-cle-usb.sh runs it.
set -eu
ici=$(cd "$(dirname "$0")" && pwd)
LOCALES=${LOCALES:-/usr/share/i18n}
CATALOGUES=${CATALOGUES:-/usr/share/locale}
ZONES=${ZONES:-/usr/share/zoneinfo/zone1970.tab}
langues() {
  # Only the form installer.sh accepts (language_COUNTRY.UTF-8). English (United States) first: it is the default.
  sed -n 's/^\([a-z]\{2,3\}_[A-Z]\{2\}\)\.UTF-8 UTF-8.*/\1/p' "$LOCALES/SUPPORTED" | sort -u | while read -r l; do
    [ -f "$LOCALES/locales/$l" ] && echo "$LOCALES/locales/$l"
  done | LC_ALL=C xargs awk '
    function val(s) { sub(/^[^"]*"/, "", s); sub(/".*/, "", s); return s }
    function sortie() {
      if (code == "") return
      n = (own != "") ? own : lang; p = (home != "") ? home : terr
      if ((n p) ~ /[^\001-\177\302-\311\200-\277]/) { n = lang; p = terr }   # bytes beyond U+024F: not on a console
      if (n != "") print n " (" p ")\t" code ".UTF-8"
    }
    FNR == 1 { sortie(); code = FILENAME; sub(/.*\//, "", code); lang = terr = own = home = "" }
    /^language[ \t]/ { lang = val($0) } /^territory[ \t]/ { terr = val($0) }
    /^lang_name[ \t]/ { own = val($0) } /^country_name[ \t]/ { home = val($0) }
    END { sortie() }' | sort -f | awk -F'\t' '$2 == "en_US.UTF-8" { print; next } { r[++n] = $0 } END { for (i = 1; i <= n; i++) print r[i] }'
}
claviers() {
  mots=/dev/null; l=${2%%.*}
  for x in "$l" "${l%%_*}"; do f=$CATALOGUES/$x/LC_MESSAGES/xkeyboard-config.mo; [ -n "$x" ] && [ -f "$f" ] && { mots=$(mktemp); msgunfmt --no-wrap "$f" > "$mots"; break; }; done
  xkbcli list | LC_ALL=C awk -v cc="$1" -v mots="$mots" '
    function cite(s) { sub(/^[a-z]+ "/, "", s); sub(/"$/, "", s); return s }
    BEGIN { while ((getline s < mots) > 0) if (s ~ /^msgid "/) id = cite(s); else if (s ~ /^msgstr "./ && s !~ /[^\001-\177\302-\311\200-\277]/) dit[id] = cite(s) }
    function val(s) { sub(/^[^:]*: */, "", s); gsub(/^\047|\047$/, "", s); return s }
    function juge() {
      if (lay == "" || lay == "custom") return
      rang = 3
      if (index(pays, "\047" cc "\047")) rang = (lay == tolower(cc) && var == "") ? 0 : (var == "" ? 1 : 2)
      print rang "\t" ((desc in dit) ? dit[desc] : desc) "\t" lay " " var
    }
    /^layouts:/ { ici = 1; next } /^[a-z_]+:/ { juge(); lay = ""; ici = 0 } !ici { next }
    /^- layout:/ { juge(); lay = val($0); var = desc = pays = ""; next }
    /^  variant:/ { var = val($0) } /^  description:/ { desc = val($0) } /^  iso3166:/ { pays = $0 }
    END { juge() }' | sort -t"$(printf '\t')" -k1,1n -k2,2f | awk -F'\t' '{ l[NR] = $2; v[NR] = $3; n[$2]++ }
    # Two keyboards under one name (« Mara », India and Burma; two old French ones once translated): each says its own code, or the second could not be chosen.
    END { for (i = 1; i <= NR; i++) { split(v[i], m, " "); print l[i] (n[l[i]] > 1 ? " (" m[1] (m[2] == "" ? "" : " " m[2]) ")" : "") "\t" v[i] } }'
  [ "$mots" = /dev/null ] || rm -f "$mots"
}
fuseaux() {
  awk -F'\t' -v cc="$1" '/^#/ { next } { r = (index("," $1 ",", "," cc ",")) ? 0 : 1; print r "\t" (r ? $3 : sprintf("%05d", NR)) "\t" $3 }
    END { print "1\tEtc/UTC\tEtc/UTC" }' "$ZONES" | sort -t"$(printf '\t')" -k1,1n -k2,2 | awk -F'\t' '{ print $3 "\t" $3 }'
}
# State of one disk, in the order the installer would refuse it: nothing here decides, installer.sh judges again.
etat() {   # etat <disk>: « <state> <free GiB> »
  t=$(blkid -p -s PTTYPE -o value "$1" 2>/dev/null || true)
  case $t in
    gpt|'')
      [ -n "$t" ] || [ -z "$(blkid -p -s TYPE -o value "$1" 2>/dev/null || true)" ] || { echo "used 0"; return; }
      if sh "$ici/../disque-gpt.sh" partitions "$1" | cut -f2 | grep -qxE 'Arch|Linux ESP'; then echo "linux 0"; return; fi
      d=$(sgdisk -F "$1" 2>/dev/null | tail -n 1); f=$(sgdisk -E "$1" 2>/dev/null | tail -n 1); s=$(blockdev --getss "$1")
      case "$d$f" in ''|*[!0-9]*) echo "small 0"; return ;; esac
      g=0; [ "$f" -le "$d" ] || g=$(( (f - d + 1) * s / 1073741824 ))
      if [ "$g" -ge 100 ]; then echo "ok $g"; else echo "small $g"; fi ;;
    *) echo "table 0" ;;
  esac
}
disques() {
  # Never the key itself, nor any other removable or USB disk: an OS there would not start on its own.
  lsblk -dnpo PATH,TYPE,RM,TRAN | awk -v cle="${1:-}" '$2 == "disk" && $3 == 0 && $4 != "usb" && $1 != cle && $1 !~ /\/(zram|ram|nbd|fd)[0-9]/ { print $1 }' | while read -r d; do
    m=$(lsblk -dno MODEL "$d" | sed 's/ *$//'); e=$(etat "$d"); go=$(( $(blockdev --getsize64 "$d") / 1073741824 ))   # counted like Windows does, whose « GB » the owner knows
    [ -n "$m" ] || e="nomodel 0"
    printf '%s|%s|%s\t%s\t%s\t%s\n' "${m:-?}" "$go" "${e#* }" "${e%% *}" "$d" "$m"
  done
}
case ${1:-} in
  langues) langues ;;
  claviers) claviers "${2:?country}" "${3:-}" ;;
  fuseaux) fuseaux "${2:?country}" ;;
  disques) disques "${2:-}" ;;
  *) echo "usage: choix.sh langues | claviers <COUNTRY> [<locale>] | fuseaux <COUNTRY> | disques [<disk>]" >&2; exit 2 ;;
esac
