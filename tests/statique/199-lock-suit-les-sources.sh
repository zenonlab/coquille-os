# CARGO.LOCK FOLLOWS THE MANIFESTS (23/12/2026, GitHub run 51206663918: the core cut into five crates on 22/12, the lock
# never committed; the package builds with `--locked`, so 89 routes were lost on the runner). Unseen here: the build runs
# on a copy of the sources ($ARBRE_COMPILE), cargo completes the lock THERE and the repository keeps the old one.
# The judge is cargo itself, on this tree, with the flag the package uses; it writes nothing. `update --workspace` moves
# only what the manifests changed and reads cargo's index alone: `metadata` also wants every crate downloaded, so a new
# PC accused the lock (fake PC, 23/12/2026). The index comes from tests/outils/installer.sh; absent = said by its name.
# couvre: coquille/Cargo.toml coquille/Cargo.lock coquille/crates/*/Cargo.toml coquille/.cargo/config.toml
# sabotage: a crate of the workspace missing from the lock
. "$(dirname "$0")/commun.sh"
t=$(mktemp -d)
juge() { (cd "$1" && cargo update --workspace --offline --locked) 2>&1 | grep '^error' | head -n 2; }
r=$(juge "$racine/coquille")
if [ -z "$r" ]; then ok "Cargo.lock matches the manifests (--locked, as the package builds)"
elif has "$r" 'no matching package named' || has "$r" 'failed to select a version'; then ko "Cargo.lock not judged, cargo's index lacks a crate or its locked version: sh tests/outils/installer.sh; still red = a new library, run \`cargo metadata\` in coquille/ ($r)"
else ko "Cargo.lock does not match the manifests: run \`cargo metadata --offline\` in coquille/, commit Cargo.lock ($r)"; fi
mkdir -p "$t/src"; : > "$t/src/lib.rs"; printf 'version = 4\n' > "$t/Cargo.lock"
printf '[workspace]\n[package]\nname = "a"\nversion = "0.1.0"\nedition = "2024"\n' > "$t/Cargo.toml"
has "$(juge "$t")" 'lock file' && ok "a crate missing from the lock is seen red" || ko "guard 199 BLIND: crate missing from the lock"
rm -rf "$t"
exit $rouge
