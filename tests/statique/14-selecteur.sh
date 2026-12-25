# BENCH SELECTOR (assay, `select rules`/`select covers`, C3 and C34): fixed cases. A piece replays only itself; the
# socle replays everything; a desktop file replays only its routes and its checks; a .md replays neither Rust nor VM.
# The rules live in tests/banc/assay/regles-rust.txt and regles-vm.txt; assay applies them, never a shell copy.
# couvre: tests/banc tests/statique tests/vm assay.conf coquille/src/pieces.rs coquille/src/main.rs coquille/outils/lieux.sh coquille/src coquille/crates
# sabotage: a Rust source that reads lieux.sh ; a compiler flag set in lieux.sh ; the rule that gives a piece its own -p removed ; the infrastructure rule turned from smoke to all ; the marks of the files that never ship removed
. "$(dirname "$0")/commun.sh"
# Asked of the tree this check judges: the mirror names it (`.arbre-miroir`, the tree being committed, rules files
# included); a check read outside the mirror asks HEAD. ONE call per step, one case per line (`--each`, paths split by
# tabs): the rules and the tree are read once (a call is ~0.3 s in the mirror, 21/12).
T=$(cat "$racine/.arbre-miroir" 2>/dev/null) || T=; [ -n "$T" ] || T=HEAD
sel() { (cd "$racine" && assay select "$1" --tree "$2" --each); }
tab=$(printf '\t')
# <want>@<case>: exact lines, in the order of the cases. Two pieces: each its own `-p` (02/12: `-p` merged, the 2nd
# became a test name filter, 0 test, false green). The accueil is a piece although main.rs starts it (30/11: 18 s).
RUST="-p coquille-launcher -p coquille@coquille/src/launcher/mod.rs
-p coquille-dashboard -p coquille@coquille/src/dashboard/ui.slint
-p coquille-home -p coquille@coquille/src/home/mod.rs
-p coquille-password -p coquille-settings -p coquille@coquille/src/settings/view.rs${tab}coquille/src/password/mod.rs${tab}coquille/src/settings/wifi/ui.slint
tout@coquille/src/bus/dbus.rs
tout@coquille/src/json.rs
tout@coquille/outils/compiler.sh
@coquille/outils/lieux.sh
@hyprland.lua
@README.md
@vm_demarrer.sh"
cas_rust() {
  echo "$RUST" | cut -d@ -f2 | sel rust "$1" | W="$RUST" awk '
    BEGIN { n = split(ENVIRON["W"], L, "\n") }
    { split(L[NR], p, "@"); if ($0 != p[1]) printf "rust %s: got [%s], want [%s]\n", p[2], $0, p[1] }
    END { if (NR != n) print "rust: " NR " lines for " n " cases" }'
}
# Words a selection must hold or must not hold; `tout` is the all-word.
cas_vm() {
  printf '%s\n' README.md coquille/src/bridge/mod.rs vm_demarrer.sh vm_capture.sh coquille/theme/tokens.txt \
    coquille/outils/chantier.sh coquille/src/dashboard/mod.rs hyprland.lua \
    coquille/src/settings/tests.rs coquille/src/preview_memory.rs | sel vm "$1" | awk '
    NR == 1 && $0 != "" { print "vm .md: " $0 }
    NR == 2 && $0 != "tout" { print "vm socle: " $0 }
    NR == 3 && (" " $0 " ") !~ / 01-coquille / { print "vm_demarrer.sh without smoke: " $0 }
    NR >= 4 && NR <= 6 && (" " $0 " ") ~ / tout | 02-lanceur / { print "infrastructure (case " NR ") not smoke only: " $0 }
    NR == 7 && ((" " $0 " ") !~ / 16-tableau / || (" " $0 " ") !~ / 20-relance /) { print "vm task manager: " $0 }
    NR == 7 && (" " $0 " ") ~ / 02-lanceur / { print "vm dashboard replays the launcher" }
    NR == 8 && (" " $0 " ") !~ / 13-mode-jeu / { print "vm hyprland.lua without game mode: " $0 }
    NR >= 9 && $0 != "" { print "vm: a file that never ships (case " NR ") replays: " $0 }
    END { if (NR != 10) print "vm: " NR " lines for 10 cases" }'
}
# Static: a touched check replays alone (+ those that cover everything); the library or the runner = everything;
# a file replays the checks one of whose `# couvre:` names it (patterns included: *.css).
cas_statique() {
  printf '%s\n' tests/statique/commun.sh tests/verifier.sh tests/statique/12-chantier.sh gtk4.css README.md \
    | sel statique "$1" | awk '
    NR <= 2 && $0 != "tout" { print "static: library or runner (case " NR ") not tout: " $0 }
    NR == 3 && (" " $0 " ") !~ / 12-chantier / { print "static: a changed check does not play itself" }
    NR == 3 && (" " $0 " ") !~ / 00-controles / { print "static: a changed check does not play the check of the checks" }
    NR == 3 && $0 == "tout" { print "static: a changed check replays every check" }
    NR == 4 && ((" " $0 " ") !~ / 01-pareto / || (" " $0 " ") !~ / 07-gtk3 /) { print "static gtk4.css: " $0 }
    NR == 4 && (" " $0 " ") ~ / 02-hyprland-config / { print "static gtk4.css replays the Hyprland config" }
    NR == 5 && (" " $0 " ") !~ / 03-icones / { print ".md without the icons check: " $0 }
    END { if (NR != 5) print "static: " NR " lines for 5 cases" }'
}
# 🛑 The six questions (three selections, three sabotages) are independent: asked SIDE BY SIDE, judged once all are back
# (23/12/2026, pass 1797986914: one after the other, 5.5 s of the static step's 4.5 s budget). A question that never
# answered leaves no `.fini` file: named, never read as « no fault found ».
d=$(mktemp -d); trap 'rm -rf "$d"' EXIT
poser() { _n=$1; shift; { "$@" > "$d/$_n" 2>&1; : > "$d/$_n.fini"; } & }
lire() { if [ -e "$d/$1.fini" ]; then cat "$d/$1"; else echo "$1: no answer"; fi; }
cas() {
  lire rust; lire vm; lire statique
  # Zero test counted = RED: assay does it (`count-word`, SETTINGS.md), provided the rust step declares it.
  awk '/^step rust/ {r = 1; next} /^step / {r = 0} r && /^count-word passed;/ {t = 1} END {exit !t}' "$racine/assay.conf" \
    || echo "assay.conf: the rust step without « count-word passed; » (a selection that runs no test would be green)"
}
saboter() {  # <case function> <file> <sed>: what the cases say of the sabotaged tree, or « not placed »
  s=$(arbre_avec "$2" "$3"); if [ -n "$s" ]; then "$1" "$s"; else echo "not placed"; fi
}
# Sabotages: the SAME cases asked of a tree whose rules file is rewritten (throwaway index: the real one is shared
# with the mirror, never touched). A rule that moves no case leaves the guard blind.
arbre_avec() {  # <file> <sed>: the judged tree with <file> rewritten by <sed>; nothing if <sed> changed nothing
  i=$(mktemp -u); a=$(git -C "$racine" rev-parse "$T:$1")
  h=$(git -C "$racine" show "$T:$1" | sed "$2" | git -C "$racine" hash-object -w --stdin)
  [ "$h" != "$a" ] && GIT_INDEX_FILE=$i git -C "$racine" read-tree "$T" \
    && GIT_INDEX_FILE=$i git -C "$racine" update-index --cacheinfo "100644,$h,$1" && GIT_INDEX_FILE=$i git -C "$racine" write-tree
  rm -f "$i"
}
poser rust cas_rust "$T"; poser vm cas_vm "$T"; poser statique cas_statique "$T"
poser sab-piece saboter cas_rust tests/banc/assay/regles-rust.txt '/^path coquille\/src\/{unit}\/\* unit$/d'
poser sab-infra saboter cas_vm tests/banc/assay/regles-vm.txt 's/^path vm_\*\.sh smoke$/path vm_*.sh all/'
poser sab-jamais saboter cas_vm tests/banc/assay/regles-vm.txt '/^tests-only /d'
wait
c=$(cas 2>&1); [ -z "$c" ] && ok "bench selector: 26 fixed cases right" || ko "bench selector: $(echo "$c" | tr '\n' ';')"
vu() {  # <answer> <sabotage> <what the guard would miss>
  case $(lire "$1") in
    'not placed'*) ko "sabotage « $2 » not placed (its rules file changed shape)" ;;
    *': no answer') ko "sabotage « $2 »: no answer" ;;
    '') ko "selector guard BLIND to $3" ;;
    *) ok "selector guard seen red on a sabotage ($2)" ;;
  esac
}
vu sab-piece "piece rule removed" "a piece taken for the socle"
vu sab-infra "infrastructure replays all" "infrastructure replaying all"
vu sab-jamais "marks of the files that never ship removed" "a test tool replaying the routes"
# 🛑 lieux.sh replays no Rust test ONLY while it cannot change one: no Rust source names it, it sets no compiler flag.
muet() {  # <lieux.sh> <folder of Rust sources>...
  _l=$1; shift
  grep -v '^[[:space:]]*#' "$_l" | grep -nE 'RUSTFLAGS|RUSTC|CARGO_|--cfg' && echo "lieux.sh sets a compiler flag: its rule in regles-rust.txt must become « all »"
  grep -rlF 'lieux.sh' --include='*.rs' "$@" && echo "a Rust source reads lieux.sh: its rule in regles-rust.txt must become « all »"
}
L=$racine/coquille/outils/lieux.sh
m=$(muet "$L" "$racine/coquille/src" "$racine/coquille/crates"); [ -z "$m" ] && ok "lieux.sh cannot change a Rust test: none replayed for it" || ko "$(echo "$m" | tr '\n' ';')"
mkdir "$d/rs"; echo 'const P: &str = include_str!("../outils/lieux.sh");' > "$d/rs/x.rs"
{ cat "$L"; echo 'export CARGO_BUILD_RUSTFLAGS=-g'; } > "$d/l"
[ -n "$(muet "$L" "$d/rs")" ] && [ -n "$(muet "$d/l" "$racine/coquille/crates")" ] \
  && ok "lieux.sh rule seen red on its two sabotages" || ko "lieux.sh rule BLIND"
exit $rouge
