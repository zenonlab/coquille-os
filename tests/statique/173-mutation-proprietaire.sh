# A MUTANT IS JUDGED BY THE TESTS THAT CAN SEE IT (18/12/2026, pass 1797555784: « the mutation
# (coquille/src/preview_memory.rs:282 && => ||) selects all », REFUSED: no line of shared code could ever be proven,
# and the commit guard refused the code). assay knows the broken file (C14) and the rust step's rules
# (tests/banc/assay/regles-rust.txt, `owner-format`) select the package that OWNS it, read from the crates' own
# manifests (assay_select::rules::owner), like cargo-mutants testing the mutated file's package. Judged: `assay select
# rust --mutated` EXECUTED on every kind of file (crate root, module folder, nested crate, module declared by a root,
# the binary's module, not Rust), and the VM build line.
# couvre: tests/banc/assay/regles-rust.txt tests/banc/assay/commun.sh tests/banc/assay/rust.sh coquille/crates coquille/Cargo.toml assay.conf
# sabotage: owner-format removed from the rules ; VM build without the programme's package
. "$(dirname "$0")/commun.sh"
T=$(cat "$racine/.arbre-miroir" 2>/dev/null) || T=; [ -n "$T" ] || T=HEAD
CAS='coquille/src/preview_memory.rs -p coquille-foundation
coquille/src/home/mod.rs -p coquille-home
coquille/src/settings/audio/ui.rs -p coquille-settings-audio-ui
coquille/src/settings/keys.rs -p coquille-settings
coquille/src/sizes.rs -p coquille-sizes
coquille/src/bus/dbus.rs -p coquille-foundation
coquille/src/computer.rs -p coquille
tests/vm/lancer.sh'
proprio() {   # proprio <tree> <cases>: empty = every owner right. One call per case, all at once (~0.3 s each).
  d=$(mktemp -d); n=0
  echo "$2" | { while read -r f o; do n=$((n + 1))
      ( cd "$racine" && echo "$f" | assay select rust --tree "$1" --mutated "$f" > "$d/$n" 2>&1 ) &
    done; wait; }
  n=0; echo "$2" | while read -r f o; do n=$((n + 1)); v=$(cat "$d/$n")
    [ "$v" = "$o" ] || echo "owner of $f: « $v », expected « $o »"
  done; rm -rf "$d"
}
# The VM round builds the selection AND the programme in one cargo call: `--bin coquille` needs `-p coquille` among a
# selection (pass 1797556608: owner `-p coquille-foundation` alone, « no bin target named `coquille` »).
construction() {   # construction <commun.sh>: empty = right
  ( . "$1"
    v=$(construction_vm -p coquille-foundation); has "$v" '-p coquille-foundation -p coquille' || echo "owner build without the programme's package: « $v »"
    v=$(construction_vm -p coquille-home -p coquille); [ "$v" = "build -j 6 --tests $programme_vm -p coquille-home -p coquille" ] || echo "package added twice: « $v »"
    v=$(construction_vm); [ "$v" = "build -j 6 --tests $programme_vm" ] || echo "no selection narrowed: « $v »" )
}
d=$(proprio "$T" "$CAS"; construction "$racine/tests/banc/assay/commun.sh")
[ -z "$d" ] && ok "a mutant is judged by its owner's tests (every kind of file, build line executed)" || ko "$(echo "$d" | tr '\n' ';')"
# Sabotages: the rules without `owner-format` (throwaway index, the real one is shared with the mirror), the build
# line without the programme's package. Each replays only the case it must break.
i=$(mktemp -u); r=tests/banc/assay/regles-rust.txt
h=$(git -C "$racine" show "$T:$r" | sed '/^owner-format /d' | git -C "$racine" hash-object -w --stdin)
s=$([ "$h" != "$(git -C "$racine" rev-parse "$T:$r")" ] && GIT_INDEX_FILE=$i git -C "$racine" read-tree "$T" \
  && GIT_INDEX_FILE=$i git -C "$racine" update-index --cacheinfo "100644,$h,$r" && GIT_INDEX_FILE=$i git -C "$racine" write-tree)
rm -f "$i"
a=; [ -n "$s" ] && a=$(proprio "$s" 'coquille/src/preview_memory.rs -p coquille-foundation')
t=$(mktemp); sed 's/_a="$_a -p coquille"/:/' "$racine/tests/banc/assay/commun.sh" > "$t"; g=$(construction "$t"); rm -f "$t"
case "$a|$g" in *"owner of"*"|"*"package"*) ok "owner guard seen red on its two sabotages" ;;
  *) ko "owner guard BLIND: « $a » « $g »" ;; esac
exit $rouge
