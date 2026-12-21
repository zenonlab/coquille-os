# Coquille package compiled for SIZE (`opt-level = "s"` in [profile.release] of coquille/Cargo.toml).
# Measured in the VM on 29/11 (3 alternate runs, medians): PSS at rest 15,448 KiB in "s" against 17,151 at
# opt-level 3 (-1.7 MB, the loaded code is smaller); 1st image 897 against 889 ms, wake-ups at rest identical
# (gap within the noise, 874 to 943 ms). Pareto law of the desktop: memory first. Going back to 3 requires a measure.
# couvre: coquille/Cargo.toml
# sabotage: opt-level put back to 3
. "$(dirname "$0")/commun.sh"
niveau() {   # niveau <Cargo.toml>: opt-level of [profile.release], as written
  awk '/^\[/ {s = ($0 == "[profile.release]")} s && /^opt-level *=/ {sub(/^opt-level *= */, ""); print; exit}' "$1"; }
n=$(niveau "$racine/coquille/Cargo.toml")
[ "$n" = '"s"' ] && ok "package: coquille compiled for size (opt-level \"s\")" || ko "package: opt-level of [profile.release] = ${n:-missing}, expected \"s\" (measure of 29/11)"
t=$(mktemp); sed 's/^opt-level = "s"$/opt-level = 3/' "$racine/coquille/Cargo.toml" > "$t"
[ "$(niveau "$t")" = 3 ] && ok "profile guard seen red on a sabotage" || ko "profile guard BLIND"
rm -f "$t"
exit $rouge
