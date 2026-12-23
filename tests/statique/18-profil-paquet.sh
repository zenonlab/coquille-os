# Coquille package compiled for SIZE (`opt-level = "s"` in [profile.release] of coquille/Cargo.toml).
# Measured in the VM on 29/11 (3 alternate runs, medians): PSS at rest 15,448 KiB in "s" against 17,151 at
# opt-level 3 (-1.7 MB, the loaded code is smaller); 1st image 897 against 889 ms, wake-ups at rest identical
# (gap within the noise, 874 to 943 ms). Pareto law of the desktop: memory first. Going back to 3 requires a measure.
# couvre: coquille/Cargo.toml coquille/outils/paquet.sh
# sabotage: opt-level put back to 3 ; tokens of the cores left to root
. "$(dirname "$0")/commun.sh"
niveau() {   # niveau <Cargo.toml>: opt-level of [profile.release], as written
  awk '/^\[/ {s = ($0 == "[profile.release]")} s && /^opt-level *=/ {sub(/^opt-level *= */, ""); print; exit}' "$1"; }
n=$(niveau "$racine/coquille/Cargo.toml")
[ "$n" = '"s"' ] && ok "package: coquille compiled for size (opt-level \"s\")" || ko "package: opt-level of [profile.release] = ${n:-missing}, expected \"s\" (measure of 29/11)"
t=$(mktemp); sed 's/^opt-level = "s"$/opt-level = 3/' "$racine/coquille/Cargo.toml" > "$t"
[ "$(niveau "$t")" = 3 ] && ok "profile guard seen red on a sabotage" || ko "profile guard BLIND"
rm -f "$t"
# The build's cores are tokens in forge's fifo: makepkg's account must be able to open it, else cargo takes every core
# (23/12/2026). The lines of paquet.sh are PLAYED with a stand-in `chown`, `id` answering root.
jetons_de() {   # jetons_de <paquet.sh>: what it would give to the build's account
  d=$(mktemp -d); mkfifo "$d/forge-jobs-1"
  ( id() { echo 0; }; chown() { [ "$1 $2" = "1000 $d/forge-jobs-1" ] && echo given; }
    u=1000 CARGO_MAKEFLAGS="-j --jobserver-auth=fifo:$d/forge-jobs-1 -Zx"; eval "$(grep -E '^jetons=|"[$]jetons"' "$1")" )
  rm -rf "$d"
}
p="$racine/coquille/outils/paquet.sh"; t=$(mktemp); sed 's/chown "$u" "$jetons"/:/' "$p" > "$t"
[ "$(jetons_de "$p")" = given ] && avant "$p" '"[$]jetons"; fi' '^sous_plafond_porte' && ok "package: its build shares the cores forge counts" || ko "package: makepkg cannot open forge's core tokens, cargo takes every core"
[ -z "$(jetons_de "$t")" ] && ok "core tokens guard seen red on a sabotage" || ko "core tokens guard BLIND"
rm -f "$t"
exit $rouge
