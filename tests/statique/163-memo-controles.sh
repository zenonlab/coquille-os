# A STATIC CHECK GREEN ON THE SAME INPUTS IS NEVER REPLAYED (verifier.sh + tests/banc/couvre-cle.awk, 15/12/2026).
# Measured: 163 checks = 43.6 s of computing on 6 physical cores, a whole run 5.2 s for the 4.5 s budget, longer with
# every guard. Each check now has its own key (its script, commun.sh, the runner, tools, HEAD if it reads history, and
# every file its `# couvre:` names). Judged here: (1) the awk reads `# couvre:` EXACTLY like the shell `case` assay's `select covers` keeps (one
# path per folder and per extension of the repository × every pattern); (2) a key moves with a covered file and with
# nothing else, `tout` moves with any file; (3) verifier.sh keeps a key only after a GREEN run.
# couvre: tests/verifier.sh tests/banc/couvre-cle.awk tests/statique
# sabotage: a folder pattern that no longer names the files below it ; `tout` forgotten ; a red run kept ; a runner that replays every check ; /etc in the tool stamp ; /usr/local/bin whole in the tool stamp ; whole runner file keyed ; empty sample ; keyless run evicting ; binaries guessed from the words of a check
. "$(dirname "$0")/commun.sh"
d=$(mktemp -d)
awk_cle="$racine/tests/banc/couvre-cle.awk"
# (1) Parity with the shell case. Sample = the first path of each folder and of each extension (bounded, and every
# shape of pattern meets a path it names).
( cd "$racine" && git ls-files ) | awk '{ n = $0; sub(/\/[^\/]*$/, "", n); e = $0; sub(/.*\./, "", e) } !(n in v) || !(e in w) { v[n]; w[e]; print }' > "$d/chemins"
grep -H '^# couvre: ' "$racine"/tests/statique/[0-9]*.sh | sed 's|^.*/\([^/]*\)\.sh:# couvre: |\1 |' > "$d/couvre"
# The ORACLE, computed ONCE for every awk under test: the shell's own `case`, path by path (15/12: computed again for
# each awk and read back by one grep per path, 2.5 s, the slowest check of the step).
# 🛑 The `# couvre:` lines are read ONCE into memory (19/12/2026: a `while read` of the file per path re-read 176 lines
# for each of the ~400 sampled paths, the step's heaviest check at 1.7 s). The `case` stays the oracle, untouched.
set -f
couv=$(cat "$d/couvre"); nl='
'
while IFS= read -r f; do
  printf '%s\t' "$f"
  IFS=$nl
  for l in $couv; do
    IFS=' '; set -- $l; nom=$1; shift
    for c; do
      # shellcheck disable=SC2254 # pattern on purpose
      case "$f" in $c|$c/*) printf '%s ' "$nom"; break ;; esac; [ "$c" = tout ] && { printf '%s ' "$nom"; break; }
    done
  done
  unset IFS
  echo
done < "$d/chemins" > "$d/attendu"
set +f
parite() {   # parite <awk file>: empty = same choice as the shell case for every sampled path
  mkdir -p "$d/k"; rm -f "$d/k"/*; : > "$d/extra"
  sed 's/^/x  /' "$d/chemins" | awk -v C="$d/couvre" -v F="$d/extra" -v O="$d/k" -f "$1" || { echo "awk failed"; return; }
  # One pass over every key file: path -> sorted names of the checks whose key holds it, compared to the oracle.
  awk -F '\t' -v K="$d/k" 'BEGIN { while ((("ls " K) | getline n) > 0) { f = K "/" n; while ((getline l < f) > 0) if (l ~ /^x /) { sub(/^x +/, "", l); vu[l] = vu[l] " " n } close(f) } }
    { m = split($2, a, " "); asort_(a, m); e = ""; for (i = 1; i <= m; i++) e = e " " a[i]
      m = split(vu[$1], b, " "); asort_(b, m); g = ""; for (i = 1; i <= m; i++) g = g " " b[i]
      if (e != g) print $1 ": awk «" g " » case «" e " »" }
    function asort_(t, n,   i, j, x) { for (i = 2; i <= n; i++) { x = t[i]; for (j = i - 1; j >= 1 && t[j] > x; j--) t[j + 1] = t[j]; t[j + 1] = x } }' "$d/attendu"
}
# Anti-vacuity (17/12/2026, fake PC: git refused a repository owned by another user, 0 sampled paths, parity « exact »
# and its sabotage BLIND): fewer than 100 sampled paths = this check measured nothing.
plancher() { [ "$(wc -l < "$1")" -ge 100 ]; }
plancher "$d/chemins" || ko "memo keys: only $(wc -l < "$d/chemins") sampled paths (git ls-files: $(cd "$racine" && git ls-files 2>&1 >/dev/null | head -1)): nothing measured"
: > "$d/vide"; plancher "$d/vide" && ko "memo keys guard BLIND on an empty sample (the floor lets a vacuous parity pass)"
p=$(parite "$awk_cle" | head -3)
[ -z "$p" ] && ok "memo keys: couvre-cle.awk names the files of $(wc -l < "$d/chemins") sampled paths exactly like the shell case" \
  || ko "memo keys read \`# couvre:\` unlike the shell case: $(echo "$p" | tr '\n' ';')"
sed 's|if (pre in lit)|if (i == k \&\& pre in lit)|' "$awk_cle" > "$d/sab1.awk"
sed 's|tout\[a\[1\]\] = 1; continue|continue|' "$awk_cle" > "$d/sab2.awk"
s1=$(parite "$d/sab1.awk" | head -1)
# (2) Keys: a covered file moves its key, an uncovered one does not; `tout` moves with anything.
cles() {   # cles <awk file> <content of b.css>: « a=<hash> t=<hash> »
  mkdir -p "$d/c"; rm -f "$d/c"/*
  printf 'a dir1 *.css\nt tout\n' > "$d/c.couvre"; printf 'a self 1\nt self 2\n' > "$d/c.extra"
  printf '111  dir1/x.sh\n%s  z/b.css\n333  autre/y.txt\n' "$2" | awk -v C="$d/c.couvre" -v F="$d/c.extra" -v O="$d/c" -f "$1"
  echo "a=$(sha256sum < "$d/c/a" | cut -c1-12) t=$(sha256sum < "$d/c/t" | cut -c1-12)"
}
juge_cles() {   # empty = keys right
  k1=$(cles "$1" 222); k2=$(cles "$1" 999)
  [ "${k1%% *}" != "${k2%% *}" ] || echo "key blind to a covered file (*.css)"
  [ "${k1##* }" != "${k2##* }" ] || echo "\`tout\` key blind to a file"
  printf '111  dir1/x.sh\n222  z/b.css\n444  autre/y.txt\n' | awk -v C="$d/c.couvre" -v F="$d/c.extra" -v O="$d/c" -f "$1"
  [ "a=$(sha256sum < "$d/c/a" | cut -c1-12)" = "${k1%% *}" ] || echo "key moved with a file it does not cover"
}
j=$(juge_cles "$awk_cle"); s2=$(juge_cles "$d/sab2.awk")
[ -z "$j" ] && ok "memo keys: a covered file moves its key, an uncovered one does not, \`tout\` moves with any" || ko "memo keys: $j"
# (3) Only a GREEN run is kept: the line that writes a key into the store sits under the green test.
garde_vert() { awk '/> \(g "\/" c\)/ { if ($0 !~ /ran && e == "0" && ms \+ 0 <= P \+ 0/) bad = 1; n++ } END { exit !(n == 1 && !bad) }' "$1"; }
sed 's/ran \&\& e == "0" \&\& /ran \&\& /' "$racine/tests/verifier.sh" > "$d/verifier-sab.sh"
garde_vert "$racine/tests/verifier.sh" && ok "memo keys: verifier.sh keeps a key only after a green run" || ko "verifier.sh may keep a RED run's key (or this guard lost its line)"
case "$s1|$s2" in ?*"|"*"tout"*) garde_vert "$d/verifier-sab.sh" || ok "memo keys guard seen red on its three sabotages" ;;
  *) ko "memo keys guard BLIND ($s1|$s2)" ;; esac
garde_vert "$d/verifier-sab.sh" && ko "memo keys guard BLIND on a red run kept"
# (4) The runner still USES the memo: keys computed by couvre-cle.awk, a kept check never handed to xargs.
memo_branche() { grep -q 'couvre-cle\.awk' "$1" && grep -q 'ordre \$a_jouer | xargs' "$1" && grep -q '(kept)' "$1"; }
sed 's/ordre \$a_jouer | xargs/ordre "$@" | xargs/' "$racine/tests/verifier.sh" > "$d/verifier-sab2.sh"
memo_branche "$racine/tests/verifier.sh" && ! memo_branche "$d/verifier-sab2.sh" \
  && ok "memo keys: verifier.sh runs only the checks whose key changed (a runner that replays all seen red)" \
  || ko "verifier.sh no longer skips kept checks, or this guard is blind"
# (5) The tool stamp reads ONLY folders that move when a tool changes (closed list): a folder the system rewrites by
# itself moves every key (15/12: WSL remakes /etc/resolv.conf every few minutes, all 138 checks replayed). Local
# binaries go PER TOOL into the checks naming them (15/12: assay rebuilt, /usr/local/bin's date replayed all 164).
estampe() { awk '/^[^#]*e=\$\( *\{ *stat / { n++; for (i = 1; i <= NF; i++) if ($i ~ /^\//) { p = $i; sub(/;$/, "", p); if (p != "/var/lib/pacman/local") bad = 1 } } END { exit !(n == 1 && !bad) }' "$1" \
  && appelle "$1" 'for o in /usr/local/bin/[*]'; }
sed 's|stat -c .%n %Y. /var|stat -c '"'"'%n %Y'"'"' /etc /var|' "$racine/tests/verifier.sh" > "$d/verifier-sab3.sh"
sed "s|stat -c '%n %Y' /var/lib/pacman/local;|stat -c '%n %Y' /var/lib/pacman/local /usr/local/bin;|" "$racine/tests/verifier.sh" > "$d/verifier-sab4.sh"
estampe "$racine/tests/verifier.sh" && ! estampe "$d/verifier-sab3.sh" && ! estampe "$d/verifier-sab4.sh" \
  && ok "memo keys: the tool stamp reads only packages, local binaries per check (/etc and the whole /usr/local/bin seen red)" \
  || ko "verifier.sh's tool stamp reads a folder that moves by itself (or this guard is blind)"
# (6) The runner key = the lines that RUN a check, never the whole verifier.sh (15/12: a memo-code edit replayed all).
# (19/12: the checks' service PATH line `^PATH=` joined the runner lines.)
coureur() { grep -q "^  v=\$(grep -E 'env -i PATH=|^PLAFOND_MS=|^PATH=' \"\$0\" | sha256sum" "$1" && ! grep -q 'v=$(sha256sum < "$0"' "$1"; }
sed "s|^  v=.*|  v=\$(sha256sum < \"\$0\" \| cut -c1-64)|" "$racine/tests/verifier.sh" > "$d/verifier-sab5.sh"
coureur "$racine/tests/verifier.sh" && ! coureur "$d/verifier-sab5.sh" \
  && ok "memo keys: the runner key reads only the lines that run a check (whole file seen red)" \
  || ko "verifier.sh keys the whole runner file: any edit replays every check (or this guard is blind)"
# (7) A run that could not compute its keys (a copy in a fake root, no repository) EVICTS NOTHING from the store.
# MEASURED 17/12/2026: guard 00 ran such a copy with the shared store, 284 entries to 0, every next pass cold and commits
# cut at 9 s. Executed: a fake root with one check, a store holding another check's key; the key must survive.
evince() {   # evince <verifier.sh>: true when a keyless run removed a foreign key
  f=$(mktemp -d); mkdir -p "$f/statique" "$f/memo/verifier"; cp "$1" "$f/verifier.sh"; printf 'exit 0\n' > "$f/statique/01-a.sh"
  echo k > "$f/memo/verifier/99-autre"; MEMO="$f/memo" sh "$f/verifier.sh" >/dev/null 2>&1
  [ ! -f "$f/memo/verifier/99-autre" ]; c=$?; rm -rf "$f"; [ $c -eq 0 ]; }
sed 's|^\[ -s "\$t/cles" \] && for f in "\$garde"/\*; do|for f in "$garde"/*; do|' "$racine/tests/verifier.sh" > "$d/verifier-sab6.sh"
! evince "$racine/tests/verifier.sh" && evince "$d/verifier-sab6.sh" \
  && ok "memo store: a keyless run evicts nothing (an evicting copy seen red)" \
  || ko "memo store: a run without keys empties the shared store (or this guard is blind)"
# (8) A new local binary replays the checks that RAN it, through any script, and no check that only quotes its name
# (23/12/2026, pass 1798013963: 44 checks replayed at a new assay, 7247 ms for 4500). EXECUTED on a small repository: its
# /usr/local/bin is a folder of ours; 01 quotes « outil », 02 runs it through another script, 03 hashes what the PATH gives.
rejoues() {   # rejoues <verifier.sh>: the checks replayed after the binary changed, then with nothing changed
  f=$(mktemp -d); mkdir -p "$f/r/tests/statique" "$f/r/tests/banc" "$f/b" "$f/memo"
  sed "s|/usr/local/bin|$f/b|g" "$1" > "$f/r/tests/verifier.sh"; cp "$awk_cle" "$f/r/tests/banc/"; : > "$f/r/tests/statique/commun.sh"
  printf '#!/bin/sh\necho 1\n' > "$f/b/outil"; chmod +x "$f/b/outil"; echo 'outil > /dev/null' > "$f/r/tests/passe.sh"
  printf '# couvre: tests/passe.sh\necho "outil is quoted"\n' > "$f/r/tests/statique/01-cite.sh"
  printf '# couvre: tests/passe.sh\nsh "$(dirname "$0")/../passe.sh"\n' > "$f/r/tests/statique/02-lance.sh"
  printf '# couvre: tests/passe.sh\noutil > /dev/null; sha256sum "$(command -v outil)" > %s/sha\n' "$f" > "$f/r/tests/statique/03-hache.sh"
  ( cd "$f/r" && git init -q && git add -A && git -c user.name=t -c user.email=t@t commit -qm a ) 2>/dev/null
  _v() { MEMO="$f/memo" sh "$f/r/tests/verifier.sh" | grep -c '(kept)'; }
  _v > /dev/null; _a=$(_v); _h=$(cat "$f/sha" 2>/dev/null)
  printf '#!/bin/sh\necho two\n' > "$f/b/outil"; MEMO="$f/memo" sh "$f/r/tests/verifier.sh" | sed -n 's/^vert   \([^:]*\): same inputs.*/\1/p' | tr '\n' ' '
  echo "| unchanged: $_a kept, hash $([ "$_h" = "$(cat "$f/sha" 2>/dev/null)" ] && echo blind || echo moved)"; rm -rf "$f"; }
x=$(rejoues "$racine/tests/verifier.sh")
[ "$x" = "01-cite | unchanged: 3 kept, hash moved" ] && ok "memo keys: a new binary replays the checks that ran it, by any script, never one that quotes it" || ko "memo keys, new binary: kept « $x » instead of « 01-cite | unchanged: 3 kept, hash moved »"
sed 's|echo %s >> |: %s >> |' "$racine/tests/verifier.sh" > "$d/verifier-sab7.sh"
[ "$(rejoues "$d/verifier-sab7.sh")" = "$x" ] && ko "new binary guard BLIND to runs nobody wrote down" || ok "new binary guard seen red on runs nobody wrote down"
# (9) A check that only QUOTES the word of the memo is taken for one with its own: replayed at EVERY pass (27/12/2026,
# guard 225: 3.5 s of computing each time, step 5668 ms for 4500; then this very guard, whose sample held a whole call).
# It both computes a key and READS it back, or says « no universal memo », or never writes the word whole (as here).
cite() { awk -v M="memo_" 'BEGIN { m = M "cle"; l = M "lire" } FNR == 1 { if (f != "" && w && !(c && r) && !x) print f; f = FILENAME; w = c = r = x = 0 }
  index($0, m) { w = 1 } $0 ~ ("^[^#]*[({; ]" m " [^ ]") { c = 1 } $0 ~ ("^[^#]*" l " [^ ]") { r = 1 } /no universal memo/ { x = 1 }
  END { if (w && !(c && r) && !x) print f }' "$@" | sed 's|.*/||' | tr '\n' ' '; }
mot=memo_; mot=${mot}cle; printf 'echo "# %s"\n' "$mot" > "$d/90-quotes.sh"; printf 'printf "k=$(%s x)"\n' "$mot" > "$d/91-sample.sh"
printf 'k=$(%s "$0")\n%slire a "$k"\n' "$mot" "${mot%cle}" > "$d/92-calls.sh"
x=$(cite "$racine"/tests/statique/[0-9]*.sh); [ -z "$x" ] && ok "memo keys: no check quotes the memo word without a memo of its own" || ko "quotes the memo word without a memo of its own, replayed at every pass (split the word): $x"
[ "$(cite "$d/90-quotes.sh" "$d/91-sample.sh" "$d/92-calls.sh")" = "90-quotes.sh 91-sample.sh " ] && ok "quoted memo guard seen red" || ko "quoted memo guard BLIND"
# (10) A tree left, then found again, replays nothing (27/12/2026: one green kept per check, 86 replayed at each return,
# 7567 ms for 4500), and the store stays bounded at four. EXECUTED on a small repository: a, b, a, then three more contents.
retour() {
  f=$(mktemp -d -p "$d"); mkdir -p "$f/r/tests/statique" "$f/r/tests/banc" "$f/memo"; cp "$1" "$f/r/tests/verifier.sh"; cp "$awk_cle" "$f/r/tests/banc/"
  : > "$f/r/tests/statique/commun.sh"; printf '# couvre: x.txt\ncat "$(dirname "$0")/../../x.txt"\n' > "$f/r/tests/statique/01-x.sh"
  echo a > "$f/r/x.txt"; ( cd "$f/r" && git init -q && git add -A && git -c user.name=t -c user.email=t@t commit -qm a ) 2>/dev/null
  for _c in $2; do echo $_c > "$f/r/x.txt"; MEMO="$f/memo" sh "$f/r/tests/verifier.sh" | grep -c '(kept)'; done | tr '\n' ' '
  wc -l < "$f/memo/verifier/01-x"; }
veut="0 0 1 0 0 0 4"; sed 's/++q < 4/++q < 1/' "$racine/tests/verifier.sh" > "$d/verifier-sab10.sh"
retour "$racine/tests/verifier.sh" "a b a c d e" > "$d/ret" & retour "$d/verifier-sab10.sh" "a b a" > "$d/ret-sab" & wait
[ "$(cat "$d/ret")" = "$veut" ] && ok "memo store: a tree found again replays nothing, four greens kept at most (played)" || ko "memo store, tree found again: « $(cat "$d/ret") » instead of « $veut »"
[ "$(cat "$d/ret-sab")" = "0 0 0 1" ] && ok "tree found again guard seen red on a store of one green" || ko "tree found again guard BLIND: $(cat "$d/ret-sab")"
# (11) HEAD moves the key of a check that READS the history, through any script, never of one that quotes the word
# (27/12/2026: 14 of 19 only quoted it, every commit replayed them; 4 that read it through a script were missed). EXECUTED.
histoire() {
  f=$(mktemp -d -p "$d"); mkdir -p "$f/r/tests/statique" "$f/r/tests/banc" "$f/memo"; cp "$1" "$f/r/tests/verifier.sh"; cp "$awk_cle" "$f/r/tests/banc/"
  : > "$f/r/tests/statique/commun.sh"; echo a > "$f/r/x.txt"; echo a > "$f/r/y.txt"; echo 'git -C "$1" show HEAD:y.txt' > "$f/r/p.sh"
  printf '# couvre: x.txt\necho "HEAD is quoted"\n' > "$f/r/tests/statique/01-cite.sh"
  printf '# couvre: x.txt p.sh\nr=$(cd "$(dirname "$0")/../.." && pwd); sh "$r/p.sh" "$r"\n' > "$f/r/tests/statique/02-lit.sh"
  _g() { git -C "$f/r" -c user.name=t -c user.email=t@t "$@"; }
  _g init -q; _g add -A; _g commit -qm a; for _n in 1 2; do MEMO="$f/memo" sh "$f/r/tests/verifier.sh" > /dev/null; done
  echo b > "$f/r/y.txt"; _g add -A; _g commit -qm b
  MEMO="$f/memo" sh "$f/r/tests/verifier.sh" | sed -n 's/^vert   \([^:]*\): same inputs.*/\1/p' | tr '\n' ' '; }
sed 's/if (hist) print "@history" > r/if (0) print "@history" > r/; s/if (hist) w = "head "/if (0) w = "head "/' "$racine/tests/verifier.sh" > "$d/verifier-sab11.sh"
histoire "$racine/tests/verifier.sh" > "$d/his" & histoire "$d/verifier-sab11.sh" > "$d/his-sab" & wait
[ "$(cat "$d/his")" = "01-cite " ] && ok "memo keys: a commit replays the checks that read the history, by any script, never one that quotes HEAD" || ko "memo keys, new commit: kept « $(cat "$d/his") » instead of « 01-cite »"
[ "$(cat "$d/his-sab")" = "01-cite 02-lit " ] && ok "history guard seen red on reads nobody wrote down" || ko "history guard BLIND: $(cat "$d/his-sab")"
rm -rf "$d"
exit $rouge
