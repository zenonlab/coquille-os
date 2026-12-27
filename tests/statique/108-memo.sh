# KEPT RESULTS (memo_cle, memo_lire, memo_garder of commun.sh): a kept verdict replaces a measure ONLY if every byte it
# read is the same. The key MUST move with any byte of any input and with a missing input; a hit gives the kept value,
# a miss gives nothing (code 1); a name keeps its last FOUR entries (bounded). Measured 2026-12-05: the former parity check 95 and 90-copies =
# 20.6 s of the suite's 52.9 s of CPU, kept by this door. 90-copies left the door on 2026-12-06 (assay scans everything
# in 0.1 s: a key would cost as much as the scan).
# couvre: tests/statique tests/statique/104-verifier-miroir.sh tests/statique/64-atelier-natif.sh tests/statique/66-repliquer-chemins.sh tests/statique/122-scope-porte-wsl.sh tests/statique/110-noms-anglais.sh tests/statique/04-scripts.sh tests/statique/12-chantier.sh tests/statique/26-file-banc.sh tests/statique/29-emballage.sh tests/statique/31-serrures-banc.sh tests/statique/47-attendre.sh tests/statique/61-sabotage-auto.sh tests/statique/125-piege-sortie.sh
# sabotage: a key that ignores its inputs ; a key that hashes a temporary file's name ; a key blind to a missing input ; a store that keeps every entry ; a check that keeps its result outside the door ; the store put back in /dev/shm ; 104 without its memo ; the whole commun.sh in the key ; a function called by a used one dropped
. "$(dirname "$0")/commun.sh"
d=$(mktemp -d); MEMO="$d/memo"
juger() {   # juger: empty = the door is right, else one defect per line (uses the memo_* functions in force)
  printf 'a\n' > "$d/x"; printf 'b\n' > "$d/y"; k1=$(memo_cle "$d/x" "$d/y")
  printf 'a\n' > "$d/x"; printf 'c\n' > "$d/y"; k2=$(memo_cle "$d/x" "$d/y")
  rm -f "$d/y"; k3=$(memo_cle "$d/x" "$d/y"); : > "$d/y"; k4=$(memo_cle "$d/x" "$d/y"); printf 'b\n' > "$d/y"
  [ -n "$k1" ] && [ "$k1" != "$k2" ] || echo "key blind to a changed byte"
  [ "$k3" != "$k4" ] || echo "key blind to a missing input (same key as an empty one)"
  [ "$k1" = "$(memo_cle "$d/x" "$d/y")" ] || echo "key unstable on the same bytes"
  t1=$(mktemp); t2=$(mktemp); printf 'v
' > "$t1"; printf 'v
' > "$t2"
  [ "$(memo_cle "$t1")" = "$(memo_cle "$t2")" ] || echo "key moves with a temporary file's random NAME (never kept)"; rm -f "$t1" "$t2"
  rm -rf "$MEMO"; memo_garder essai "$k1" vert-1
  [ "$(memo_lire essai "$k1")" = vert-1 ] || echo "kept value not given back"
  memo_lire essai "$k2" >/dev/null && echo "a different key gives a kept value"
  memo_garder essai "$k2" vert-2; [ "$(memo_lire essai "$k1")" = vert-1 ] || echo "a green is forgotten as soon as another tree is judged"
  for _n in 1 2 3; do memo_garder essai "autre$_n" vert; done; [ "$(ls "$MEMO" | grep -c '^essai-')" = 4 ] || echo "a name does not keep four entries (unbounded, or too few)"
}
r=$(juger)
[ -z "$r" ] && ok "kept results: key moves with every input byte and a missing input, hit, miss, four entries per name" || ko "kept results: $(echo "$r" | tr '\n' ';')"
# Its user goes through the door: no memory folder of its own.
# 104-verifier-miroir keeps its git.exe trial too (07/12/2026: 3 to 5 s, the long pole of the warm run; without its
# memo the static step went back over 5 s): a user that drops the door is red. 66 and 122 too (08/12/2026: 1.5 and 1.2 s
# each, ~20 node starts and a real systemd job; kept, 0.4 and 0.5 s). 110 and 04 too (08/12/2026: 1.3 and 1.6 s, kept 0.05 s).
u="$racine/tests/statique/104-verifier-miroir.sh $racine/tests/statique/64-atelier-natif.sh $racine/tests/statique/66-repliquer-chemins.sh $racine/tests/statique/122-scope-porte-wsl.sh $racine/tests/statique/110-noms-anglais.sh $racine/tests/statique/04-scripts.sh $racine/tests/statique/12-chantier.sh $racine/tests/statique/26-file-banc.sh $racine/tests/statique/29-emballage.sh $racine/tests/statique/31-serrures-banc.sh $racine/tests/statique/47-attendre.sh $racine/tests/statique/61-sabotage-auto.sh $racine/tests/statique/125-piege-sortie.sh"
p=$(grep -lE '=["]?/dev/shm/' $u; grep -L 'memo_lire' $u)
[ -z "$p" ] && ok "kept results: 104, 64, 66, 122, 110, 04, 12, 26, 29, 31, 47, 61 and 125 keep through commun.sh only" || ko "kept results outside the door or dropped: $(echo "$p" | tr '\n' ' ')"
sed '/memo_lire/d' "$racine/tests/statique/104-verifier-miroir.sh" > "$d/104.sh"
[ -n "$(grep -L 'memo_lire' "$d/104.sh")" ] && ok "kept results guard seen red on 104 without its memo" || ko "kept results guard BLIND on 104"
# Sabotages, each on the functions in force: the judge MUST see them.
s1=$(memo_cle() { sha256sum "$0" | cut -c1-16; }; juger)
s2=$(memo_cle() { cat "$@" 2>/dev/null | sha256sum | cut -c1-16; }; juger)
s3=$(memo_garder() { mkdir -p "$MEMO" && echo "$3" > "$MEMO/$1-$2"; }; juger)
s5=$(memo_cle() { { sha256sum < "$0"; sha256sum "$@" 2>&1 | sed "s|$racine/||g"; } | sha256sum | cut -c1-16; }; juger)
case $s5 in *"random NAME"*) ok "kept results guard seen red on a key that hashes temporary names" ;; *) ko "kept results guard BLIND on temporary names ($s5)" ;; esac
printf 'memo=/dev/shm/garde-copies\n' > "$d/90.sh"
s4=$(grep -lE '=["]?/dev/shm/' "$d/90.sh")
case "$s1|$s2|$s3|$s4" in *"changed byte"*"|"*"missing input"*"|"*"unbounded"*"|"?*) ok "kept results guard seen red on its four sabotages" ;;
  *) ko "kept results guard BLIND ($s1|$s2|$s3|$s4)" ;; esac
# The key holds the part of commun.sh this check can reach, nothing else (18/12/2026: memo_commun). Comment and
# unused function: same key; used function, a function it calls, a top line: the key moves.
partie() {   # partie <memo_commun body>: empty = right
  printf 'X=1\n# note\nu() { v; }\nv() { echo 1; }\nw() { echo 1; }\n' > "$d/c0"; printf 'u\n' > "$d/g"
  a=$(eval "$1"; memo_commun "$d/c0" "$d/g" | sha256sum)
  sed 's/# note/# other note/' "$d/c0" > "$d/c1"; [ "$(eval "$1"; memo_commun "$d/c1" "$d/g" | sha256sum)" = "$a" ] || echo "a comment of commun.sh moves the key"
  sed 's/^w() { echo 1; }/w() { echo 2; }/' "$d/c0" > "$d/c1"; [ "$(eval "$1"; memo_commun "$d/c1" "$d/g" | sha256sum)" = "$a" ] || echo "a function the check never reaches moves the key"
  sed 's/^u() { v; }/u() { v; v; }/' "$d/c0" > "$d/c1"; [ "$(eval "$1"; memo_commun "$d/c1" "$d/g" | sha256sum)" != "$a" ] || echo "key blind to a function the check names"
  sed 's/^v() { echo 1; }/v() { echo 2; }/' "$d/c0" > "$d/c1"; [ "$(eval "$1"; memo_commun "$d/c1" "$d/g" | sha256sum)" != "$a" ] || echo "key blind to a function called by a used one"
  sed 's/^X=1/X=2/' "$d/c0" > "$d/c1"; [ "$(eval "$1"; memo_commun "$d/c1" "$d/g" | sha256sum)" != "$a" ] || echo "key blind to a top line of commun.sh"; }
p0=$(partie :)
[ -z "$p0" ] && ok "kept results: the key holds only the commun.sh this check reaches (comments and unused functions left out)" || ko "memo_commun: $(echo "$p0" | tr '\n' ';')"
p1=$(partie "memo_commun() { cat \"\$1\"; }"); p2=$(partie "memo_commun() { grep -v '^[A-Za-z_]*()' \"\$1\" | grep -v '^#'; }")
case "$p1|$p2" in *"comment"*"|"*"called by a used one"*) ok "memo_commun guard seen red on the whole file and on functions dropped" ;; *) ko "memo_commun guard BLIND: « $p1 » « $p2 »" ;; esac
# The kept results MUST outlive a WSL restart (07/12: in /dev/shm, 95 and 90 recomputed after every pause).
memo_vit() { awk '/^MEMO=/ { v = $0 } END { exit !(v != "" && v !~ /\/dev\/shm|\/run\/|\/tmp/) }' "$1"; }
sed 's|^MEMO=.*|MEMO=${MEMO:-/dev/shm/arch-config-memo}|' "$racine/tests/statique/commun.sh" > "$d/commun-sab.sh"
memo_vit "$racine/tests/statique/commun.sh" && ! memo_vit "$d/commun-sab.sh" \
  && ok "kept results outlive a restart (a /dev/shm store seen red)" || ko "kept results lost at every WSL restart, or this guard blind"
# The key given to memo_garder is assigned ONCE (08/12: 12-chantier reused `k` below its memo_cle, every verdict
# was stored under the last value, an empty key: never kept, 1.4 s per run).
cle_unique() {   # cle_unique <check>...: « file: var » when memo_garder's key variable is not assigned exactly once
  awk 'function juge() { if (v != "" && a[v] != 1) print f ": " v }
    FNR == 1 { juge(); v = ""; f = FILENAME; split("", a) }
    /^[[:space:]]*#/ { next }
    { l = $0; while (match(l, /(^|[^A-Za-z0-9_])[A-Za-z_][A-Za-z0-9_]*=/)) { w = substr(l, RSTART, RLENGTH - 1); sub(/^[^A-Za-z_]/, "", w); a[w]++; l = substr(l, RSTART + RLENGTH) } }
    /memo_garder [^ ]+ "\$[A-Za-z_]+"/ { s = $0; sub(/.*memo_garder [^ ]+ "\$/, "", s); sub(/".*/, "", s); v = s }
    END { juge() }' "$@"
}
u2=$(grep -l 'memo_garder [^ ]* "\$' "$racine"/tests/statique/[0-9]*.sh)
c=$(cle_unique $u2)
[ -z "$c" ] && ok "kept results: every memo key assigned once ($(echo "$u2" | wc -l) checks)" || ko "memo key assigned more than once (verdict stored under another key): $(echo "$c" | sed "s|$racine/||g" | tr '\n' ' ')"
sed 's/\bkm\b/k/g' "$racine/tests/statique/12-chantier.sh" > "$d/12.sh"
[ -n "$(cle_unique "$d/12.sh")" ] && ok "memo key guard seen red on 12-chantier's old reused k" || ko "memo key guard BLIND on a reused key"
rm -rf "$d"
exit $rouge
