# READING OF THE TARGETS = LAYOUT OF THE CLICK (04/12/2026): Slint instantiates the rows of lists before searching
# the element under a click (process_mouse_input ⇒ ensure_tree_instantiated, i-slint-core 1.19.1), not before our reading.
# Paid on 04/12 (61-nettoyage): « Nettoyage automatique » asked by name, « Nettoyer : Corbeille » executed.
# collect_targets MUST call `self.bridge.instantiate()` BEFORE emptying then reading; Bridge::instantiate MUST call
# ensure_tree_instantiated.
# couvre: coquille/src/core.rs coquille/src/core_app.rs coquille/src/core_engine.rs coquille/src/bridge/mod.rs coquille/src/bridge/drawing.rs
# sabotage: instantiation removed from the reading ; instantiation after the reading ; empty Bridge::instantiate
. "$(dirname "$0")/commun.sh"
juge() {   # juge <core_app.rs> <bridge/drawing.rs>
  awk '/fn collect_targets\(/ {f=1} f && /^[[:space:]]*\/\// {next} f && /self\.bridge\.instantiate\(\)/ {i=NR} f && /targets::empty\(\)/ {v=NR}
       f && /^    }$/ {exit} END {if (!i || !v || i > v) print "core_app.rs: collect_targets does not have the tree instantiated BEFORE the reading"}' "$1"
  awk '/pub fn instantiate\(/ {f=1} f && /ensure_tree_instantiated\(\)/ {ok=1} f && /^    }$/ {exit} END {if (!ok) print "pont: instancier instantiates nothing"}' "$2"
}
N="$racine/coquille/src/core_app.rs"; P="$racine/coquille/src/bridge/drawing.rs"
r=$(juge "$N" "$P")
[ -z "$r" ] && ok "AT-SPI: the targets reading sees the click's layout (tree instantiated first)" || ko "AT-SPI: $r"
t=$(mktemp); a=""
grep -v 'self\.bridge\.instantiate();' "$N" > "$t"; [ -n "$(juge "$t" "$P")" ] || a="$a [removed]"
awk '/self\.bridge\.instantiate\(\);/ {held=$0; next} {print} /targets::empty\(\);/ && held {print held; held=""}' "$N" > "$t"; [ -n "$(juge "$t" "$P")" ] || a="$a [after]"
sed 's/\.ensure_tree_instantiated();/;/' "$P" > "$t"; [ -n "$(juge "$N" "$t")" ] || a="$a [empty]"
rm -f "$t"
[ -z "$a" ] && ok "AT-SPI reading guard seen red on its sabotages" || ko "AT-SPI reading guard BLIND:$a"
exit $rouge
