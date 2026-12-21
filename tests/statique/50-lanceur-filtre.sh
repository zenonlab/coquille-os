# The launcher chooses its apps through `apps::inside_the_launcher` (socle) ONLY, never `a.visible` by hand: otherwise the
# settings tools of another desktop (« Paramètres pour Qt6 », CUPS) come back among the apps (capture of 30/11/2026).
# couvre: coquille/src/launcher coquille/src/apps.rs
# sabotage: the launcher's filter put back on `a.visible`
. "$(dirname "$0")/commun.sh"
fautes() {   # fautes <launcher folder>
  grep -rn --include=*.rs 'filter(|a| a\.visible)' "$1" | grep -v '^[^:]*:[0-9]*:[[:space:]]*//' || true
  grep -rq --include=*.rs 'inside_the_launcher' "$1" || echo "inside_the_launcher never called"
}
f=$(fautes "$racine/coquille/src/launcher")
[ -z "$f" ] && ok "launcher: apps chosen by inside_the_launcher (another desktop's settings tools hidden)" || ko "launcher outside the door: $f"
grep -q '^pub fn inside_the_launcher' "$racine/coquille/src/apps.rs" && ok "apps.rs exposes inside_the_launcher" || ko "inside_the_launcher missing from the socle"
t=$(mktemp -d); sed 's/filter(coquille_foundation::apps::inside_the_launcher)/filter(|a| a.visible)/' "$racine/coquille/src/launcher/mod.rs" > "$t/mod.rs"
[ -n "$(fautes "$t")" ] && ok "launcher filter guard seen red on « a.visible » put back" || ko "launcher filter guard BLIND"
rm -rf "$t"
exit $rouge
