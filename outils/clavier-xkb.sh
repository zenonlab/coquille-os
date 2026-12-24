#!/bin/sh
# THE PC'S KEYBOARD, from Windows' name of it to Linux's (23/12/2026): the installed system typed French on every PC, so
# an American owner could not type their own password at the login screen.
# Usage: clavier-xkb.sh <ISO 639-3 language> <ISO 3166 region> <Windows layout id> <Windows layout name>
#        e.g. clavier-xkb.sh fra CH 0000100c 'Swiss French'   =>  ch/fr//fr_CH
#        clavier-xkb.sh choisi <layout> [<variant>]   a keyboard already picked in xkeyboard-config's own list (install key)
#        clavier-xkb.sh vconsole <that word>         /etc/vconsole.conf, the ONE file the console and the desktop read (pc.lua)
# Output: XKB layout/variant/options/console keymap (one word no shell reads: it travels through wsl.exe). Code 2 = named refusal (the caller has written nothing yet).
# 🛑 NO TABLE of keyboards here (operator, 09/12: never a list): the layouts, their countries and their languages are
#    ASKED to xkeyboard-config (`xkbcli list`), the console keymap to systemd (kbd-model-map, what localectl itself uses).
# Read on the machine that installs: the refusal must come BEFORE any write, when the target does not exist yet.
set -eu
if [ "${1:-}" = vconsole ]; then printf '%s\n' "${2:?"keyboard"}" | awk -F/ '{ printf "KEYMAP=%s\nXKBLAYOUT=%s\nXKBVARIANT=%s\nXKBOPTIONS=%s\n", $4, $1, $2, $3 }'; exit 0; fi
if [ "${1:-}" = choisi ]; then choix="${2:?"layout"}|${3:-}"
else
langue=${1:?"language (fra)"}; region=${2:?"region (FR)"}; id=${3:?"Windows layout id"}; nom=${4:-}
liste=$(xkbcli list) || { echo "REFUSED: xkbcli list failed (libxkbcommon)"; exit 2; }
# An id whose high half is not zero is an ALTERNATIVE layout of its country (Dvorak, BEPO...): its name says which one.
case "$id" in 0000????) autre="" ;; *) autre=1 ;; esac
choix=$(printf '%s\n' "$liste" | awk -v lang="$langue" -v reg="$region" -v nom="$nom" -v autre="$autre" '
  function juge(  b, p, r, g) {
    if (lay == "") return
    r = index(pays, "\047" reg "\047"); g = index(langs, "\047" lang "\047"); b = 0
    p = tolower(desc); sub(/ .*/, "", p)
    if (var == "") {
      if (r) b = g ? 100 : 60; else if (g) b = 40
      if (b && lay == tolower(reg)) b += 10
      if (b == 40 && lay == brief) b += 5
    } else if (r && g) b = (lay == tolower(reg)) ? 90 : 80   # Canada: its own layout before a British one it also uses
    # « Canadian French » belongs to the layout that calls itself French, « Swiss German » to the German one.
    if (r && b && index(tolower(nom), p)) b += 30
    if (b > best) { best = b; L = lay; V = var }
    n++; ls[n] = lay; vs[n] = var; ds[n] = tolower(desc)
  }
  function val(s) { sub(/^[^:]*: */, "", s); gsub(/^\047|\047$/, "", s); return s }
  /^layouts:/ { ici = 1; next } /^[a-z_]+:/ { juge(); lay = ""; ici = 0 } !ici { next }
  /^- layout:/ { juge(); lay = val($0); var = desc = langs = pays = brief = ""; next }
  /^  variant:/ { var = val($0) } /^  brief:/ { brief = val($0) } /^  description:/ { desc = val($0) }
  /^  iso639:/ { langs = $0 } /^  iso3166:/ { pays = $0 }
  END { juge(); if (!best) exit 1
    if (autre && V == "") {
      for (i = 1; i <= n; i++) if (ls[i] == L && vs[i] == "") base = ds[i]
      m = split(tolower(nom), mots, /[^a-z0-9]+/); top = 0
      for (i = 1; i <= n; i++) if (ls[i] == L && vs[i] != "") {
        s = 0; for (j = 1; j <= m; j++) if (length(mots[j]) > 3 && !index(base, mots[j]) && index(ds[i], mots[j])) s++
        if (s > top || (s && s == top && length(ds[i]) < court)) { top = s; court = length(ds[i]); V = vs[i] }
      } }
    print L "|" V }') || { echo "REFUSED: no Linux keyboard for « $nom » ($langue, $region, $id): give it with -Clavier"; exit 2; }
fi
disposition=${choix%%|*}; variante=${choix#*|}; options=""; console=""
# A keyboard without Latin letters (Russian, Greek, Arabic...) types neither a login nor a command: US first, both
# reachable by Alt+Shift, Windows' own gesture. ASKED to xkbcli: is there a key for « a »?
# 🛑 --disable-compose: without X11's locale files (a bare Linux: the install key) the question itself fails. 23/12/2026:
#    that failure read as « no Latin letters », and the key gave every owner a US keyboard first. A failure is REFUSED.
touches=$(xkbcli how-to-type --disable-compose --layout "$disposition" --variant "$variante" a 2>&1) \
  || { echo "REFUSED: xkbcli cannot read the keyboard « $disposition $variante »: $(echo "$touches" | tail -n 1)"; exit 2; }
latin=$(echo "$touches" | awk '/^=== Direct/ { d = 1; next } /^===/ { d = 0 } d && /^[0-9]/ { print "yes"; exit }')
if [ -z "$latin" ]; then
  disposition="us,$disposition"; variante=${variante:+",$variante"}; options="grp:alt_shift_toggle"; console=us
else
  # Exact variant, else the layout alone, else its first variant (Swiss German); unknown to the console = us.
  console=$(awk -v l="$disposition" -v v="${variante:--}" '!/^#/ && $2 == l { if ($4 == v) { print $1; f = 1; exit } if ($4 == "-" && !s) s = $1; if (!q) q = $1 } END { if (!f) print (s ? s : q ? q : "us") }' "${KBD_MODELES:-/usr/share/systemd/kbd-model-map}")
fi
echo "$disposition/$variante/$options/$console"
