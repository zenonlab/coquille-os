# THE BENCH VM NEVER STARTS THE OPERATOR'S AI SESSION AT BOOT (08/12/2026). The VM carries the replicated AI environment
# (outils/repliquer.sh, proof of 01/12): its startup entry opened a real Claude Code session and mcp-switchboard ran,
# DURING the bench's placements (« bureau » 24.8 s for 5, 9.6 s of silence in the VM journal). vm_theme.sh keeps EACH
# unit the replication makes start at boot off in the bench VM (drop-in, /etc/coquille/banc-vm). The list is READ from
# repliquer.sh (startup entries `autostart/<name>.desktop`, services `<name>.js installer`), never written twice.
# couvre: vm_theme.sh outils/repliquer.sh
# sabotage: a unit removed from vm_theme.sh's list; a new startup entry added to repliquer.sh
. "$(dirname "$0")/commun.sh"
# manquants <repliquer> <vm_theme>: units started at boot by the replication that vm_theme.sh does not keep off.
manquants() {
  { sed -n 's,.*autostart/\([a-z0-9-]*\)\.desktop.*,\1,p' "$1" | sed 's/-/\\x2d/g; s/^/app-/; s/$/@autostart.service/'
    sed -n 's,.*node bin/\([a-z0-9-]*\)\.js installer.*,\1.service,p' "$1"; } | sort -u | while IFS= read -r u; do
    grep -F "for _s in " "$2" | grep -qF "$u" || echo "$u"
  done
}
r=$(manquants "$racine/outils/repliquer.sh" "$racine/vm_theme.sh")
n=$(( $(grep -c 'autostart/[a-z0-9-]*\.desktop' "$racine/outils/repliquer.sh") + $(grep -c 'node bin/[a-z0-9-]*\.js installer' "$racine/outils/repliquer.sh") ))
[ "$n" -ge 2 ] || ko "bench VM: no startup unit read from repliquer.sh ($n): the reading is blind"
[ -z "$r" ] && ok "bench VM: the $n units the replication starts at boot are kept off (no AI session during the bench)" \
  || ko "bench VM: started at each boot during the bench, add them to vm_theme.sh's list: $(echo "$r" | tr '\n' ' ')"
d=$(mktemp -d)
sed "s/for _s in 'app-claude\\\\x2dcode@autostart.service' /for _s in /" "$racine/vm_theme.sh" > "$d/theme"
sed 's,> "\$HOME/.config/autostart/claude-code.desktop",&\n  printf x > "$HOME/.config/autostart/essai-ia.desktop",' "$racine/outils/repliquer.sh" > "$d/repl"
s1=$(manquants "$racine/outils/repliquer.sh" "$d/theme"); s2=$(manquants "$d/repl" "$racine/vm_theme.sh")
[ -n "$s1" ] && [ -n "$s2" ] && ok "bench VM AI-session guard seen red on its 2 sabotages (unit dropped, new entry)" \
  || ko "bench VM AI-session guard BLIND (dropped: ${s1:-green}; new entry: ${s2:-green})"
rm -rf "$d"
exit $rouge
