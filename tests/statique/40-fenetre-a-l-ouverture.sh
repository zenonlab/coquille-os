# Coquille: a WINDOW (ctx.create_window) is created at OPENING and destroyed at closing, never in
# `demarrer` (kept for life = memory written at rest; measured on 30/11: launcher + centre created at start =
# 3,736 KiB at rest against 3,376 after, doc coquille-fenetres-detruites.md). Since 10/12/2026 the SAME for a
# « layer » surface (ctx.create_surface) kept HIDDEN: dictation pill and captions, volume gauge, notification cards
# were created hidden at start (heaptrack: memory held at rest for life, route 20 red at 3,408 KiB for 3,400).
# Only a surface SHOWN all session long is created at start: typed exception `always-shown`.
# couvre: coquille/src
# sabotage: a piece that creates its window in start ; a piece that creates a hidden layer surface in start
. "$(dirname "$0")/commun.sh"
fautes() {   # fautes <folder>: create_window or create_surface in the body of `fn start`, comments excluded
  find "$1" -name '*.rs' | while read -r f; do
    awk -v f="${f#$1/}" '/^    fn start\(/ {d = 1; next} d && /^    }/ {d = 0} d && /create_(window|surface)/ && !/^[[:space:]]*\/\// {print f ":" NR}' "$f"
  done
}
# TYPED exceptions (closed list, a dead exception is RED):
#   programme-fenetre: separate programme that exists ONLY for its window and quits with it (no rest possible).
#   always-shown: layer surface visible the whole session (one bar, one dock per screen): hiding it is not its rest.
EXCEPTIONS="programme-fenetre:home/mod.rs always-shown:bar/mod.rs always-shown:dock/mod.rs"
tout=$(fautes "$racine/coquille/src")
f=$(echo "$tout" | while read -r l; do [ -z "$l" ] && continue; garde=0
  for e in $EXCEPTIONS; do [ "${l%%:*}" = "${e#*:}" ] && garde=1; done; [ $garde = 1 ] || echo "$l"; done)
for e in $EXCEPTIONS; do echo "$tout" | grep -q "^${e#*:}:" || ko "dead exception « $e »: remove it"; done && ok "coquille: no window created at start (created at opening, destroyed at closing)" || ko "window created in demarrer (kept for life, memory at rest): $f"
t=$(mktemp -d); mkdir -p "$t/p"
printf 'impl Piece for P {\n    fn start(&mut self, ctx: &mut Contexte) -> Result<(), String> {\n        let (id, ui) = ctx.create_window(spec(), X::new)?;\n        Ok(())\n    }\n}\n' > "$t/p/mod.rs"
[ -n "$(fautes "$t")" ] && ok "windows-at-start guard seen red on sabotage" || ko "windows-at-start guard BLIND"
printf 'impl Piece for P {\n    fn start(&mut self, ctx: &mut Contexte) -> Result<(), String> {\n        let (id, g) = ctx.create_surface(spec(), Gauge::new)?;\n        Ok(())\n    }\n}\n' > "$t/p/mod.rs"
[ -n "$(fautes "$t")" ] && ok "hidden-surface-at-start guard seen red on sabotage" || ko "hidden-surface-at-start guard BLIND"
printf 'impl P {\n    fn create(&mut self, ctx: &mut Contexte) -> Result<(), String> {\n        let (id, ui) = ctx.create_window(spec(), X::new)?;\n        Ok(())\n    }\n}\n' > "$t/p/mod.rs"
[ -z "$(fautes "$t")" ] && ok "windows-at-start guard: a creation at opening passes" || ko "windows-at-start guard refuses a creation at opening"
rm -rf "$t"
exit $rouge
