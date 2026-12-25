# Scripts: correct sh syntax, LF line endings (a CR breaks everything under Linux), no polling (« sleep » loop)
# in the desktop scripts, each script started by hyprland.lua present in the repository.
# couvre: tout
# sabotage: a script with broken syntax, one in a folder nobody named, a CRLF file, a desktop script that sleeps (even excepted without its declaration), a started script missing, awww img without -o, a script seen valid then broken (judged again)
. "$(dirname "$0")/commun.sh"
# Kept verdict (guard 108): EVERY file read is in the key (the scripts judged by `sh -n`, the coquille's sources and
# the root texts judged for CRLF, hyprland.lua), by name and content; the shell's version by content.
# 🛑 EVERY script of the tree, FOUND, never a list of folders: the one written here forgot outils/, tests/ci and three more
# (67 scripts); a quote broken in the key's trial showed after 17 minutes of image and installation (25/12/2026).
tous_scripts() { find "$1" \( -name .git -o -name target \) -prune -o -name '*.sh' -type f -print | sort; }
scripts=$(tous_scripts "$racine")
k=$(memo_cle $scripts \
  $(find "$racine"/coquille/src "$racine"/coquille/crates -name '*.rs' -o -name '*.slint' -o -name '*.toml' 2>/dev/null | sort) \
  $textes)-$(sh --version 2>&1 | head -n 1 | sha256sum | cut -c1-16)
if memo_lire 04-scripts "$k" > /dev/null; then ok "scripts: kept verdict (same files and shell)"; exit $rouge; fi
# 🛑 `sh -n` only on a script whose CONTENT this shell has not yet seen valid, never on every script: one fork per
# script (~500) cost ~2 s at every .sh edit (15/12/2026: 04 alone 2485 ms of a 4500 ms step). Store = sha256 of the
# scripts seen valid by THIS shell version, rewritten from the current set only (bounded by the number of scripts);
# a red script is never stored, so it is judged again. `garder_sh=1` writes it (the sabotages below never do).
syntaxe() {
  v=$(sh --version 2>&1 | head -n 1 | sha256sum | cut -c1-16); st="$MEMO/04-sh-n-$v"; w=$(mktemp -d)
  for f in "$@"; do [ -f "$f" ] && printf '%s\0' "$f"; done | xargs -0 -r sha256sum > "$w/sums"
  awk -v S="$st" 'BEGIN { while ((getline l < S) > 0) vu[l] = 1 } { h = $1; sub(/^[^ ]+  /, ""); if (!(h in vu)) print }' "$w/sums" \
    | while IFS= read -r f; do sh -n "$f" 2>/dev/null || echo "$f"; done > "$w/bad"
  if [ "${garder_sh:-}" = 1 ] && mkdir -p "$MEMO" 2>/dev/null; then
    awk -v B="$w/bad" 'BEGIN { while ((getline l < B) > 0) bad[l] = 1 } { h = $1; sub(/^[^ ]+  /, ""); if (!($0 in bad)) print h }' "$w/sums" | sort -u > "$w/vu"
    rm -f "$MEMO"/04-sh-n-*; mv "$w/vu" "$st"
  fi
  xargs -r -n1 basename < "$w/bad"; rm -rf "$w"
}
crlf() { grep -l "$(printf '\r')" "$@" 2>/dev/null | xargs -r -n1 basename | tr '\n' ' '; }
# DECLARED wait (TYPED exception, closed list): only admitted reason = « undecidable », no authority says when
# the other is ready (measured). fond.sh: awww-daemon creates its socket BEFORE accepting (immediate `awww img` = « Broken
# pipe », VM 29/11), neither wait nor « init » in awww 0.12. The script MUST carry the line `# 🛑 DECLARED time`.
attentes="fond.sh"
dort() { grep -l 'sleep' "$@" 2>/dev/null | grep -v '/vm_' | while read -r f; do
  printf '%s\n' $attentes | grep -qx "$(basename "$f")" && grep -q '# 🛑 DECLARED time' "$f" || echo "$f"; done; }
attente_morte() { for a in $attentes; do grep -q 'sleep' "$1/$a" 2>/dev/null || echo "$a"; done; }
# `awww img` WITHOUT -o = 1.6 to 2.1 s per call with two screens, named outputs = 27 ms (measured 10/12/2026, awww
# 0.12.1, undocumented): every call names its outputs (fond.sh reads them from `awww query`).
awww_tous() { grep -v '^[[:space:]]*#' "$@" 2>/dev/null | grep -E 'awww img( |$)' | grep -vE 'awww img .*-o '; }
absents() { for s in $(grep -oE 'h \.\. "[a-z-]+\.sh"' "$1" | grep -oE '[a-z-]+\.sh' | sort -u); do [ -f "$2/$s" ] || echo "$s"; done; }
e=$(garder_sh=1 syntaxe $scripts)
[ -z "$e" ] || ko "syntax: $e"
# Sources of the coquille too (29/11: ui.slint and ui.rs rewritten in CRLF by a Windows tool, no check had
# seen it; only hyprland.lua was covered).
sources=$(find "$racine"/coquille/src "$racine"/coquille/crates -name '*.rs' -o -name '*.slint' -o -name '*.toml' 2>/dev/null)
echo "$sources" | grep -q "settings/common.slint" || ko "sources of the coquille not found: CRLF guard blind"
c=$(crlf $textes $sources); [ -n "$c" ] && ko "CRLF line ending in: $c"
[ -z "$e$c" ] && ok "scripts: syntax and LF line endings"
[ -z "$(dort "$racine"/*.sh)" ] && ok "no polling in the desktop scripts" || ko "polling (sleep) in a desktop script: $(dort "$racine"/*.sh | xargs -n1 basename)"
m=$(attente_morte "$racine"); [ -z "$m" ] || ko "declared wait dead (the script no longer sleeps, remove the exception): $m"
w=$(awww_tous "$racine"/*.sh "$racine"/tests/vm/*.sh); [ -z "$w" ] && ok "awww img names its outputs (-o)" || ko "awww img on every screen (2 s per call, name the outputs with -o): $w"
a=$(absents "$racine/hyprland.lua" "$racine"); [ -z "$a" ] && ok "scripts started by the config: all present" || ko "script started but missing: $a"
t=$(mktemp -d); printf 'if then\n' > "$t/x.sh"; printf 'a\r\n' > "$t/c.sh"; printf 'sleep 1\n' > "$t/d.sh"; printf 'sleep 1\n' > "$t/fond.sh"; printf 'h .. "fantome.sh"\n' > "$t/h.lua"; printf '  until awww img "$c"; do :; done\n' > "$t/w.sh"
mkdir -p "$t/new/deep"; cp "$t/x.sh" "$t/new/deep/z.sh"
[ -n "$(syntaxe "$t/x.sh")" ] && [ "$(syntaxe $(tous_scripts "$t/new"))" = z.sh ] && { printf 'true\n' > "$t/y.sh"; MEMO=$t/m garder_sh=1 syntaxe "$t/y.sh"; printf 'if then\n' > "$t/y.sh"; [ -n "$(MEMO=$t/m syntaxe "$t/y.sh")" ]; } && [ -n "$(crlf "$t/c.sh")" ] && [ -n "$(dort "$t/d.sh")" ] && [ -n "$(dort "$t/fond.sh")" ] && [ "$(absents "$t/h.lua" "$t")" = fantome.sh ] \
  && [ -n "$(awww_tous "$t/w.sh")" ] && ok "script guards seen red on eight sabotages (a valid script broken later is judged again)" || ko "scripts guard BLIND"
rm -rf "$t"
[ "$rouge" = 0 ] && memo_garder 04-scripts "$k" vert
exit $rouge
