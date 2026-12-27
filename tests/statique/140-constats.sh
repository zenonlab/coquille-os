# FINDINGS of the bench (contract C28 of assay, 10/12/2026): what a route did beyond its verdict is judged on EVERY
# bench. This check keeps it so, fail-closed:
# - assay.conf judges every kind (state, contagion, mute, stale): a kind turned `off` or `warn` to get a green
#   bench hides the class it guards (10/12: 54 left a cold Hyprland, 9 routes ×2, seen only by the budget);
# - the stale-check (frais.sh) says « stale » when the assay sources moved since the installed binary was built,
#   and nothing once the binary carries their fingerprint (played on a fake repository, never the real one);
# - the launcher's epilogue (state probe, CPU, coverage) is an EXIT trap set BEFORE the route: a route that ends
#   with its own `exit` still prints its probe and keeps its code (10/12: 76 printed none, a false « Hyprland gone »
#   and a repair run for nothing). The epilogue line is PLAYED, with a route that exits by itself.
# couvre: assay.conf tests/banc/assay/frais.sh tests/vm/lancer.sh *.sh
# sabotage: a kind turned off; a kind only warned; a stale-check that never compares; the epilogue after the route; no trap; the launcher's own time unsaid
. "$(dirname "$0")/commun.sh"
constats() {   # constats <assay.conf>
  a=$(grep -v '^[[:space:]]*#' "$1")
  l=$(echo "$a" | sed -n 's/^findings //p')
  for k in state=repair contagion=refuse mute=refuse stale=repair; do
    echo "$l" | tr ' ' '\n' | grep -qx "$k" || echo "assay.conf: findings must hold $k (never off nor warn: fix the route, or a typed findings-allow)"
  done
  echo "$a" | grep -q '^stale-check sh tests/banc/assay/frais.sh$' && echo "$a" | grep -q '^stale-repair sh tests/banc/assay/frais.sh reparer$' \
    || echo "assay.conf: the stale-check is not frais.sh (the assay binary would run stale)"
}
d=$(constats "$racine/assay.conf")
[ -z "$d" ] && ok "bench: every finding judged (state, contagion, mute, stale)" || ko "$(echo "$d" | tr '\n' ';')"
t=$(mktemp -d)
sed 's/mute=refuse/mute=off/' "$racine/assay.conf" > "$t/a"; [ -n "$(constats "$t/a")" ] && ok "seen red: a kind turned off" || ko "guard BLIND (off)"
sed 's/contagion=refuse/contagion=warn/' "$racine/assay.conf" > "$t/b"; [ -n "$(constats "$t/b")" ] && ok "seen red: a kind only warned" || ko "guard BLIND (warn)"
# frais.sh played for real on a FAKE assay repository and binary.
frais() { ASSAY_SRC="$t/src" ASSAY_BIN="$t/bin" sh "${F:-$racine/tests/banc/assay/frais.sh}" "$@" 2>&1; }
mkdir -p "$t/src/crates" && git -C "$t/src" init -q && echo 1 > "$t/src/crates/a.rs" && : > "$t/src/Cargo.lock" \
  && git -C "$t/src" add -A && git -C "$t/src" -c user.name=t -c user.email=t@example.com commit -qm x && : > "$t/bin" || ko "fake assay repository not made"
v1=$(frais); frais empreinte > "$t/bin.empreinte"; v2=$(frais); echo 2 > "$t/src/crates/a.rs"; v3=$(frais)
case "$v1|$v2|$v3" in
  "assay: "*"not built from the current sources"*"||assay: "*"not built from the current sources"*) ok "frais.sh: stale without a fingerprint, fresh with it, stale again once a source moves" ;;
  *) ko "frais.sh: wrong verdicts (no fingerprint « $v1 », fresh « $v2 », source moved « $v3 »)" ;;
esac
# The fingerprint is the CONTENT: built from an uncommitted change, then that change committed = still fresh
# (15/12: HEAD's tree + diff called a mere commit stale, assay rebuilt, 37 checks replayed).
commit_seul() { frais empreinte > "$t/bin.empreinte"; git -C "$t/src" add -A && git -C "$t/src" -c user.name=t -c user.email=t@example.com commit -qm y; frais; }
[ -z "$(commit_seul)" ] && ok "frais.sh: a commit alone of the same sources stays fresh" || ko "frais.sh: a mere commit called stale (assay rebuilt for nothing)"
echo 3 > "$t/src/crates/a.rs"
sed '/^empreinte() {/a\  { git -C "$src" rev-parse HEAD:crates; git -C "$src" diff HEAD -- crates; } | sha256sum | cut -c1-64; return' "$racine/tests/banc/assay/frais.sh" > "$t/f.sh"
commit_seul_f() { F="$t/f.sh" frais empreinte > "$t/bin.empreinte"; git -C "$t/src" add -A && git -C "$t/src" -c user.name=t -c user.email=t@example.com commit -qm z; F="$t/f.sh" frais; }
[ -n "$(commit_seul_f)" ] && ok "seen red: a fingerprint of HEAD + diff" || ko "guard BLIND: a fingerprint of HEAD + diff"
# A FROZEN copy (/dev/shm, `.git` linked to the real repository) finds assay beside the REAL repository (19/12/2026:
# beside the copy it found nothing, « not judged », stale assay kept).
copie() {   # copie <frais.sh>: its verdict played from a frozen copy, no ASSAY_SRC
  mkdir -p "$t/vrai/arch" "$t/shm/c/tests/banc/assay" "$t/shm/c/coquille/outils" && git -C "$t/vrai/arch" init -q 2>/dev/null; ln -sfn "$t/src" "$t/vrai/assay"
  ln -sfn "$t/vrai/arch/.git" "$t/shm/c/.git"; cp "$1" "$t/shm/c/tests/banc/assay/frais.sh"; rm -f "$t/bin.empreinte"
  cp "$racine/coquille/outils/lieux.sh" "$t/shm/c/coquille/outils/lieux.sh"
  ASSAY_BIN="$t/bin" sh "$t/shm/c/tests/banc/assay/frais.sh" 2>&1
}
case "$(copie "$racine/tests/banc/assay/frais.sh")" in *"not built from the current sources"*) ok "frais.sh: a frozen copy judges the assay beside the real repository" ;;
  *) ko "frais.sh: a frozen copy does not judge assay ($(copie "$racine/tests/banc/assay/frais.sh" | head -1))" ;; esac
sed 's|depot_voisin "\$(cd "\$(dirname "\$0")/../../.." \&\& pwd)" assay|cd "$(dirname "$0")/../../.." \&\& echo "$PWD/../assay"|' "$racine/tests/banc/assay/frais.sh" > "$t/g.sh"
grep -q 'echo "$PWD/../assay"' "$t/g.sh" || ko "frozen-copy sabotage not applied"
case "$(copie "$t/g.sh")" in *"not built from the current sources"*) ko "guard BLIND (frozen copy beside itself)" ;; *) ok "seen red: a frozen copy looking beside itself" ;; esac
# depot_voisin is the ONE way to a neighbour repository: a `/../<repo>` built anywhere else in a script = red.
voisins() { grep -nE '/\.\./(assay|forge|admit|safe-growth|poste-windows)' "$@" 2>/dev/null | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' | cut -d: -f1,2; }
# shellcheck disable=SC2046 # tracked paths carry no space
d=$(cd "$racine" && voisins $(git ls-files '*.sh' | grep -v '^tests/statique/'))
[ -z "$d" ] && ok "every neighbour repository is found by depot_voisin" || ko "neighbour repository found beside the script, not by depot_voisin: $d"
[ -n "$(voisins "$t/g.sh")" ] && ok "seen red: a neighbour built by hand" || ko "guard BLIND (neighbour by hand)"
sed 's/^\[ "\$(cat "\$ASSAY_EMPREINTE".*$/:/' "$racine/tests/banc/assay/frais.sh" > "$t/f.sh"
[ -z "$(F="$t/f.sh" frais)" ] && ok "seen red: a stale-check that never compares says nothing" || ko "frais.sh sabotage not applied"
epilogue() {   # epilogue <launcher>: its epilogue line played with a route that exits by itself (code 3)
  e=$(grep -m1 '^ *_ecrire="' "$1" | sed 's/^ *//')
  case "$(grep -m1 'timeout -k 5 .*sh "\$ssh"' "$1")" in
    *'echo "$_ecrire"; cat "$ici/$1.sh"'*) ;;
    *) echo "launcher: the epilogue is not set BEFORE the route (a route's own exit would skip the probe)"; return ;;
  esac
  r=$(_sonde='echo "assay-probe k=v"'; _cq=x; set -- 99-x; eval "$e"; printf '%s\n' 'cpu_bilan() { :; }; _cpid=1' "$_ecrire" 'rouge=3; exit $rouge' 'echo never' | sh 2>&1; echo "code $?")
  case "$r" in
    *"assay-probe k=v"*"code 3") ;;
    *) echo "launcher: a route that exits by itself prints no probe or loses its code ($(echo "$r" | tr '\n' ' '))" ;;
  esac
  # 24/12/2026: 1.9 s of the launcher's own work charged to 01-coquille, said nowhere: the epilogue times its parts, the
  # line the launcher prints is EXECUTED on what the epilogue really wrote (a wording changed on one side only = red).
  echo "$r" > "$t/ep"; dite=$(sh -c "$(grep '^epilogue_dit() {' "$1")"'; epilogue_dit "$1" 5000' x "$t/ep" 2>&1)
  case "$dite" in
    "way in "[0-9]*" ms, epilogue "[0-9]*" ms (probe "[0-9]*", cpu "[0-9]*", coverage "[0-9]*")") ;;
    *) echo "launcher: its own part of a route's time is not said ($dite)" ;;
  esac
}
l="$racine/tests/vm/lancer.sh"
d=$(epilogue "$l"); [ -z "$d" ] && ok "launcher: probe printed from an exit trap, even after a route's own exit" || ko "$d"
sed 's/echo "\$_ecrire"; cat "\$ici\/\$1.sh"/cat "$ici\/$1.sh"; echo "$_ecrire"/' "$l" > "$t/l1"; [ -n "$(epilogue "$t/l1")" ] && ok "seen red: the epilogue after the route" || ko "guard BLIND (epilogue after the route)"
sed "s/; trap '_s=.*EXIT//" "$l" > "$t/l2"; [ -n "$(epilogue "$t/l2")" ] && ok "seen red: an epilogue without its trap" || ko "guard BLIND (no trap)"
sed 's/ (probe / (state /' "$l" > "$t/l3"; case "$(epilogue "$t/l3")" in *"not said"*) ok "seen red: the launcher's own time unsaid" ;; *) ko "guard BLIND (launcher's own time)" ;; esac
rm -rf "$t"
exit $rouge
