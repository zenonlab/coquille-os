# THEME = SINGLE SOURCE: coquille/theme/tokens.txt GENERATES theme.slint (coquille), gtk4.css (itself the source of
# gtk3.css through gtk3.sh) and the two qt6ct palettes (dark, light). A generated file that diverges, a hard-coded colour
# in the coquille, or a colour of a historical file missing from the tokens = RED.
# Its inputs, not « tout » (19/12/2026: 1.9 s of CPU replayed by every commit): the coquille and the historical
# files' extensions. A first .jsonc or .config file at the root DOES add its pattern here (guard 116 refuses a dead one).
# couvre: coquille *.lua *.conf *.ini *.css *.sh
# sabotage: a hard-coded colour in a copy of an interface ; a colour outside the tokens in a historical file
. "$(dirname "$0")/commun.sh"
gen="$racine/coquille/theme/generer.sh"
if [ "$(sh "$gen" gtk4)" = "$(cat "$racine/gtk4.css")" ] && [ "$(sh "$gen" slint)" = "$(cat "$racine/coquille/theme/theme.slint")" ] \
  && [ "$(sh "$gen" qt6ct dark)" = "$(cat "$racine/qt6ct-tokyo-night.conf")" ] && [ "$(sh "$gen" qt6ct light)" = "$(cat "$racine/qt6ct-tokyo-night-day.conf")" ] \
  && [ "$(sh "$gen" hyprlock)" = "$(cat "$racine/hyprlock.conf")" ]
then ok "theme: gtk4.css, theme.slint, hyprlock.conf and qt6ct palettes identical to their generation from tokens.txt"
else ko "theme: gtk4.css, theme.slint, hyprlock.conf or a qt6ct palette diverges from tokens.txt (run again: sh coquille/theme/generer.sh ecrire)"; fi
# Colour written by hand in the coquille (Rust, Slint) outside the generated theme.slint. The bench's prototypes
# (coquille/proto-*) are frozen measuring pieces: out of scope, declared.
couleurs_en_dur() { grep -rnoE '#[0-9a-fA-F]{3,8}\b|\brgba?\(' "$1" --include='*.rs' --include='*.slint' 2>/dev/null; }
dur=$(couleurs_en_dur "$racine/coquille/src")
[ -z "$dur" ] && ok "coquille: no hard-coded colour (everything comes from Theme)" || ko "hard-coded colour in the coquille: $(echo $dur | head -c 200)"
# Copy of ONE file, not of the whole src/ (434 ms through 9P, measured on 29/11): the guard reads the tree recursively.
t=$(mktemp -d); mkdir -p "$t/src/dock"; cp "$racine/coquille/src/dock/ui.slint" "$t/src/dock/"; echo 'export component Sabotage { background: #123456; }' >> "$t/src/dock/ui.slint"
[ -n "$(couleurs_en_dur "$t/src")" ] && ok "colours guard seen red on a sabotage" || ko "colours guard BLIND: #123456 passes"
rm -rf "$t"
# HISTORICAL files that still write colours: TYPED exceptions (closed list), each colour MUST be a
# value of tokens.txt. Types: remplace-par-coquille (the programme goes when its piece exists) · a-generer (the programme
# stays; its generation from the tokens is a declared debt). 🛑 Ceiling that only goes DOWN: 4 (hyprlock.conf generated on 27/12/2026; 13 before
# 28/11: waybar.css, dock.css, wofi.css, mako.ini, swayosd.css, aide.sh, emojis.sh removed, replaced by the coquille).
exceptions="hyprland.lua:a-generer foot.ini:a-generer mpv.conf:a-generer mpv-osc.conf:a-generer"
plafond_exceptions=4
jetons=$(awk '$1 == "color" { print tolower(substr($3, 2)) }' "$racine/coquille/theme/tokens.txt")
couleurs_de() { grep -oiE '(#(ff)?|rgb\(|=)[0-9a-f]{6}\b' "$1" | grep -oiE '[0-9a-f]{6}$' | tr 'A-F' 'a-f' | sort -u; }
historiques() { d=$1; n_exc=0; mauvais=""
  for e in $exceptions; do
    f=${e%%:*}; type=${e#*:}; n_exc=$((n_exc + 1))
    case "$type" in remplace-par-coquille|a-generer) ;; *) mauvais="$mauvais $f(unknown type:$type)" ;; esac
    [ -n "$(couleurs_de "$d/$f")" ] || mauvais="$mauvais $f(dead exception)"
  done
  for f in "$d"/*.lua "$d"/*.conf "$d"/*.ini "$d"/*.css "$d"/*.jsonc "$d"/*.config "$d"/*.sh; do
    [ -f "$f" ] || continue; b=$(basename "$f"); case "$b" in gtk4.css|hyprlock.conf|qt6ct-tokyo-night.conf|qt6ct-tokyo-night-day.conf) continue ;; esac   # generated, compared above
    c=$(couleurs_de "$f"); [ -n "$c" ] || continue
    printf '%s\n' $exceptions | grep -q "^$b:" || { mauvais="$mauvais $b(colour outside the exceptions)"; continue; }
    for x in $c; do printf '%s\n' $jetons | grep -qx "$x" || mauvais="$mauvais $b(#$x missing from the tokens)"; done
  done
  [ "$n_exc" -le "$plafond_exceptions" ] || mauvais="$mauvais (exceptions ceiling $plafond_exceptions exceeded: $n_exc)"
  echo "$mauvais"; }
m=$(historiques "$racine")
[ -z "$(echo $m)" ] && ok "historical colours: in typed exception, all in tokens.txt" || ko "colours:$m"
t=$(mktemp -d); cp "$racine"/*.lua "$racine"/*.conf "$racine"/*.ini "$racine"/*.css "$t"/; echo '-- #123456' >> "$t/hyprland.lua"
case "$(historiques "$t")" in *"#123456 missing"*) ok "historical colours guard seen red on a sabotage" ;; *) ko "historical colours guard BLIND" ;; esac
rm -rf "$t"
exit $rouge
