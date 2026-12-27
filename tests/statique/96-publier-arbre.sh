# The official branch `main` only moves forward on a TREE whose every test is green: assay is asked (`assay proven`,
# C38), the static and Rust marks name that very tree, the folder is clean. publier.sh is PLAYED on a small repository
# with a real remote and an assay that answers what each case says; 04/12/2026: checks changed DURING the suite of a
# commit could have gone to `main`; 24/12/2026: a record nothing could fill any more kept `main` from ever existing.
# couvre: publier.sh assay.conf coquille/outils/lieux.sh
# sabotage: proof not asked ; step marks not compared with the tree ; uncommitted work sent ; on-exit line gone
. "$(dirname "$0")/commun.sh"
t=$(mktemp -d); trap 's=$?; set +e; rm -rf "$t"; exit $s' EXIT
g() { git -c user.name=t -c user.email=t -c init.defaultBranch=t -C "$t/r" "$@"; }
mkdir -p "$t/r/coquille/outils" "$t/bin"
# The real places, with this machine's own git: the remote is a folder of this check, never GitHub.
printf '. "%s/coquille/outils/lieux.sh"\nprogramme_windows() { command -v git; }\n' "$racine" > "$t/r/coquille/outils/lieux.sh"
printf '#!/bin/sh\n[ "$1" = proven ] || exit 2\n[ "$ESSAI_PREUVE" = 0 ] && echo "PROVEN: x" || echo "NOT PROVEN vm: 07-essai"\nexit "$ESSAI_PREUVE"\n' > "$t/bin/assay"
chmod +x "$t/bin/assay"
git -c init.defaultBranch=t init -q --bare "$t/loin"
git -c init.defaultBranch=t init -q "$t/r"; g remote add origin "$t/loin"
essai() {   # essai <publier.sh>: the letters of the cases judged wrong (empty = compliant)
  cp "$1" "$t/r/publier.sh"; g add -A; g commit -q --allow-empty -m essai
  a=$(g rev-parse 'HEAD^{tree}'); h=$(g rev-parse HEAD); mkdir -p "$t/r/.git/assay"
  joue() {   # joue <letter> <proof code> <static mark> <rust mark> <expected: oui|non> [<words said>]
    git -C "$t/loin" update-ref -d refs/heads/main 2>/dev/null
    echo "$3" > "$t/r/.git/assay/statique"; echo "$4" > "$t/r/.git/assay/rust"
    dit=$(ESSAI_PREUVE=$2 PATH="$t/bin:$PATH" sh "$t/r/publier.sh" 2>&1)
    [ "$(git -C "$t/loin" rev-parse -q --verify refs/heads/main)" = "$h" ] && parti=oui || parti=non
    [ "$parti" = "$5" ] && has "$dit" "${6:-official}" || printf '%s ' "$1"
  }
  joue proven 0 "$a" "$a" oui 'every test green'
  joue unproven 1 "$a" "$a" non '07-essai'
  joue unreadable 2 "$a" "$a" non
  joue static 0 "$h" "$a" non 'statique'
  joue rust 0 "$a" "" non 'rust'
  : > "$t/r/neuf"; joue dirty 0 "$a" "$a" non 'uncommitted'; rm -f "$t/r/neuf"
}
P="$racine/publier.sh"; d=$(essai "$P")
[ -z "$d" ] && ok "publier.sh played on 6 cases: main only moves on a tree whose every test is green" || ko "publier.sh: wrong on: $d"
has "$(cat "$racine/assay.conf")" 'on-exit sh publier.sh' && ok "publier.sh starts alone at each exit of the bench" || ko "assay.conf: on-exit no longer starts publier.sh"
s=""
sed 's/^preuve=.*/preuve=""/' "$P" > "$t/a"; [ -n "$(essai "$t/a")" ] || s="$s [proof not asked]"
sed 's/\[ "$vert" = "$arbre" \]/[ -n "$vert" ]/' "$P" > "$t/b"; [ -n "$(essai "$t/b")" ] || s="$s [marks not compared]"
sed 's/^\[ -z "$("$G" status.*/:/' "$P" > "$t/c"; [ -n "$(essai "$t/c")" ] || s="$s [uncommitted work sent]"
[ -z "$s" ] && ok "publier.sh guard seen red on its 3 sabotages" || ko "publier.sh guard BLIND:$s"
exit $rouge
