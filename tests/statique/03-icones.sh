# Icons: Material Design glyphs of the bar present (floor: the writing tool has already erased icons
# silently), no icon of the private area U+E000-F8FF (erased by the writing tool), no Japanese script.
# couvre: tout
# sabotage: a file with U+E000 and one with a kana; a bar without glyphs
. "$(dirname "$0")/commun.sh"
glyphes() { grep -ohE '\\u\{F[0-9A-Fa-f]{4}\}' "$@" | wc -l; }
n=$(glyphes "$racine"/coquille/src/bar/*.rs)
[ "$n" -ge 10 ] && ok "bar: $n glyphs present" || ko "bar: only $n glyphs (icons erased?)"
prive() { grep -lP '[\x{E000}-\x{F8FF}]' "$@" 2>/dev/null | grep -q .; }
japonais() { grep -lP '[\x{3040}-\x{30FF}\x{4E00}-\x{9FFF}]' "$@" 2>/dev/null | grep -q .; }
if prive $textes; then ko "icon of the private area U+E000-F8FF (will be lost)"; else ok "no icon of the private area"; fi
if japonais "$racine"/*.lua "$racine"/*.css "$racine"/*.jsonc "$racine"/*.conf "$racine"/*.ini "$racine"/*.sh "$racine"/coquille/src/*/*.slint
then ko "Japanese script in the interface"; else ok "no Japanese script"; fi
t=$(mktemp -d); printf 'a \356\200\200 b\n' > "$t/p.txt"; printf 'a \343\201\202 b\n' > "$t/j.css"; printf 'fn x() {}\n' > "$t/b.rs"
prive "$t/p.txt" && japonais "$t/j.css" && [ "$(glyphes "$t/b.rs")" -lt 10 ] && ok "icon guards seen red on three sabotages" || ko "icons guard BLIND"
rm -rf "$t"
exit $rouge
