#!/bin/sh
# STATIC CHECKS of the desktop (without VM), run in WSL's Arch (or under Arch):
#   sh tests/verifier.sh                     all the checks of tests/statique/
#   sh tests/verifier.sh 05-raccourcis ...   only those (the bench passes assay's selection there)
# Code 0 = all green, 1 = at least one red. Last line: « TOUT VERT » or « ROUGE: ... ».
# 🛑 One check = ONE file tests/statique/NN-*.sh (common library: tests/statique/commun.sh; form rules
#   guarded by 00-controles.sh). They are INDEPENDENT: run IN PARALLEL (the bench grows without slowing down), output
#   given in the order of the numbers. A check beyond PLAFOND_MS is RED: a slow check is a debt.
# ⚠️ To add a verification: a NEW numbered file (couvre + sabotage), never a line here.
set -u
ici=$(cd "$(dirname "$0")/statique" && pwd)
# 🛑 Run by hand on the Windows disk (/mnt/*, drvfs), every check reads its files across 9p: 05/12/2026, guard 100
#    15 s instead of 1.5 s, RED for slowness, and those durations written over the bench's. The checks therefore run
#    from the in-memory MIRROR of the working tree (what `git add -A` sees, the bench's own rule), never from /mnt.
#    Guard: tests/statique/104-verifier-miroir.sh.
case "$ici" in
  /mnt/*)
    # The step's fixed cost is TOLD (16/12/2026: « statique 6138 ms for 4500 » while the replayed checks summed 8.9 s
    # of computing on 6 cores: the time was outside them, and nothing said where). Start of the mirror, carried on.
    VERIFIER_T0=$(date +%s%N); export VERIFIER_T0
    r=${ici%/tests/statique}; . "$r/coquille/outils/lieux.sh"
    a=$(arbre_travail "$r")
    [ -n "$a" ] || { echo "ROUGE  verifier.sh: working tree unreadable by git ($r)"; exit 1; }
    # 🛑 ONE mirror PER copy of the repository (18/12/2026): a linked worktree (`.git` is a file) wrote over the main
    # folder's mirror, which a running bench was reading. Its mirror is named after its folder, and a worktree mirror
    # whose folder is gone is removed here (bounded: one per existing worktree). Guard 104.
    m=/dev/shm/arch-config-miroir; [ -f "$r/.git" ] && m=$m-${r##*/}
    for x in /dev/shm/arch-config-miroir-*; do [ -d "$x" ] && [ ! -d "${r%/*}/${x##*/arch-config-miroir-}" ] && rm -rf "$x"; done
    sh "$r/tests/banc/miroir.sh" "$r" "$a" "$m" > /dev/null || { echo "ROUGE  verifier.sh: mirror refused"; exit 1; }
    exec sh "$m"/tests/verifier.sh "$@" ;;
esac
PLAFOND_MS=10000
t_miroir=$(date +%s%N); t_debut=${VERIFIER_T0:-$t_miroir}
[ $# -gt 0 ] || set -- $(cd "$ici" && ls [0-9]*.sh | sed 's/\.sh$//')
# A check is named as its file is (17/12/2026: « 164-x.sh » and « tests/statique/164-x.sh » read « unknown »):
# directory and « .sh » are taken off, the name stays the file's own.
# shellcheck disable=SC2046 # one name per argument, names have no space (00-controles.sh)
set -- $(printf '%s\n' "$@" | sed 's,.*/,,; s/\.sh$//')
t=$(mktemp -d)
# 🛑 LONGEST FIRST (MEASURED on 03/12/2026: 90 checks = 24.3 s of computing, 9.9 s wall for a budget of
# 5 s; 90-copies (4.3 s) started LAST in number order). START order = last measured durations,
# decreasing, unknown = first (« longest first » scheduling); the DISPLAY stays in the order of the
# numbers. Durations: <git repository>/banc/statique-ms, one line per EXISTING check (bounded). Guard: 00-controles.sh.
duree=$(git -C "$ici" rev-parse --absolute-git-dir 2>/dev/null)/banc/statique-ms
ordre() { printf '%s\n' "$@" | awk -v f="$duree" 'BEGIN { while ((getline l < f) > 0) { split(l, a, " "); d[a[1]] = a[2] } }
  { print (($0 in d) ? d[$0] : 999999), $0 }' | sort -rn | cut -d' ' -f2; }
# 🛑 Every check runs in a SYSTEMD SERVICE's environment (`env -i`: PATH and the locale only, no HOME, no XDG),
# the one the detached bench gives it, never the caller's shell: a check green in a shell and red in the bench is a
# regression nobody sees (07/12/2026: a bare $HOME killed every check in the bench for 5 h). Guard 115.
# As many checks at once as processors (`nproc`, never a written number): on the in-memory mirror,
# computing dominates (04/12: 95 checks, 8 threads 6.6 s, 12 threads 5.2 s).
# 🛑 A CHECK GREEN ON THE SAME INPUTS IS NEVER REPLAYED (15/12/2026, operator: « make this class of slowness
# impossible »). Measured: 163 checks = 43.6 s of computing on 6 physical cores (nproc says 12: hyperthreads), so a
# whole run took 5.2 s for the 4.5 s budget, and every new guard made it longer. The step's ONE mark (.git/banc/statique)
# was set only when the WHOLE step was green and in time: one red or slow pass, and all 163 ran again at the next.
# Now each check has its own key: its script, commun.sh, this runner, the installed tools (`env`), HEAD's tree if it
# reads git history, and the sha256 of every file its `# couvre:` names (tests/banc/couvre-cle.awk, the semantics of
# assay's `select covers`). Same key as its last GREEN ⇒ « kept », not run. Only a green is kept; no key (git unreadable, a check
# with its own memo_cle: 14 of them, whose keys hold more) ⇒ it runs. The last FOUR greens are kept: with one, going from
# a tree to another and back (a separate copy, a change put aside) replayed 86 checks, 7567 ms for 4500 (27/12/2026). Guard: tests/statique/163-memo-controles.sh.
# 🛑 A CHECK THAT READS A FILE ITS `# couvre:` DOES NOT NAME IS RED (27/12/2026: guard 142 judged a file it did not name,
# stayed « kept » while that file changed, and hid a real red; 46 of 224 checks did the same, no reading could see them).
# What a check reads is SEEN by the kernel, never guessed from its text: `assay reads` (assay C40) runs each check and
# lists the files it opened. It needs root: a user's run says « not observed », and keeps its own store of greens.
# Guard: tests/statique/225-lectures-declarees.sh.
r=$(cd "$ici/../.." && pwd)
garde=${MEMO:-${XDG_CACHE_HOME:-${HOME:-$(getent passwd "$(id -u)" | cut -d: -f6)}/.cache}/arch-config/memo}/verifier
# The observer is TRIED once: an assay that is there, asked by root, and cannot observe is a red, never a silence.
voir=$(command -v assay 2>/dev/null) || voir=""; aveugle="no assay on the PATH"
[ -z "$voir" ] || { "$voir" reads "$ici" "$t/vue" -- true > /dev/null 2>&1; aveugle=$(sed -n 1p "$t/vue" 2>&1); }
[ -z "$aveugle" ] || { echo "statique: what the checks read is not observed ($aveugle)"
  [ -z "$voir" ] || [ "$(id -u)" != 0 ] || { echo "ROUGE  verifier.sh: assay cannot observe what the checks read ($aveugle): install the assay of this tree (tests/banc/assay/frais.sh reparer)"; rm -rf "$t"; exit 1; }
  voir=""; }
cles() {
  mkdir -p "$t/k" "$garde" 2>/dev/null || return 1
  ( cd "$r" && git ls-files -co --exclude-standard 2>/dev/null | grep -vx '.arbre-miroir' | tr '\n' '\0' | xargs -0 sha256sum 2>&1 ) > "$t/fichiers"
  [ -s "$t/fichiers" ] || return 1
  grep -l 'memo_cle' "$ici"/[0-9]*.sh | sed 's|.*/||; s|\.sh$||' > "$t/propres"
  # Checks with their own memo are listed too (what they read is judged like the others'), never given a key below.
  grep -H '^# couvre: ' "$ici"/[0-9]*.sh | sed 's|^.*/\([^/]*\)\.sh:# couvre: |\1 |' > "$t/couvre"
  # Tools = installed packages, local binaries, kernel. 🛑 NEVER /etc: WSL rewrites /etc/resolv.conf by itself every few
  # minutes (measured 15/12: /etc at 18:01:00, link remade), which moved EVERY key and replayed all 138 checks. Guard 163.
  e=$( { stat -c '%n %Y' /var/lib/pacman/local; uname -r; } 2>&1 | tr '\n' ' ')
  h=$(git -C "$r" rev-parse 'HEAD^{tree}' 2>&1); h_tree=$h
  l=$(sha256sum < "$ici/commun.sh" | cut -c1-64)
  # Runner = the lines that RUN a check (its environment, its ceiling), never the whole file: editing the memo code
  # replayed every check once (15/12: 164 checks cold, statique over budget). A runner change still moves every key.
  v=$(grep -E 'env -i PATH=|^PLAFOND_MS=|^PATH=' "$0" | sha256sum | cut -c1-64)
  # HEAD's tree is an input of the checks that READ this repository's history, as git itself said at their last run
  # (`@history` in `<check>.tools`, written below), never as their text suggests: 19 quoted HEAD, 5 read it, every commit
  # replayed the other 14 (27/12/2026: 6088 ms for 4500). A check never recorded yet: its text, comments left out.
  lit_git=$(for f in "$ici"/[0-9]*.sh; do echo "$f"; done | awk -v g="$garde" '{ c = $0; sub(/.*\//, "", c); sub(/\.sh$/, "", c); q = g "/" c ".tools"; vu = h = 0
    while ((e = (getline l < q)) > 0) if (l == "@history") h = 1; vu = (e == 0); close(q)
    if (!vu) { while ((getline l < $0) > 0) if (l !~ /^[[:space:]]*#/ && l ~ /git (-C [^ ]+ )?(show|archive|grep|log)|HEAD/) h = 1; close($0) }
    if (h) print c }')
  sha256sum "$ici"/[0-9]*.sh | awk -v o="$voir" -v l="$l" -v v="$v" -v e="$e" -v h="$h" -v g="$lit_git" '
    BEGIN { n = split(g, a, "\n"); for (i = 1; i <= n; i++) git[a[i]] = 1 }
    { c = $2; sub(/.*\//, "", c); sub(/\.sh$/, "", c)
      print c, "self", $1; print c, "lib", l; print c, "runner", v; print c, "env", e; print c, "reads", (o == "" ? "unseen" : "seen")
      if (c in git) print c, "head", h }' > "$t/extra"
  # Local binaries (assay, forge, stack): stamped PER TOOL, into the checks that RAN it at their last green (`<check>.tools`,
  # written below by the shims) or name its full path; a check never recorded yet: those that name it; all of them if
  # commun.sh runs it. 23/12/2026, pass 1798013963: « names it » alone replayed 44 checks at each new assay (39 s of
  # computing, 7247 ms for 4500) though most only quote the word, and missed those running it through another script. 🛑 NEVER the folder /usr/local/bin in `e`: the bench rebuilds assay at each change of its sources, the
  # folder's date moved every key (15/12, pass 1797370949: 164 checks replayed, 64 s of computing, statique 6864 ms
  # for 4500). Guard 163.
  for o in /usr/local/bin/*; do
    [ -f "$o" ] || continue; n=${o##*/}; s=$(stat -c '%Y-%s' "$o"); echo "$n $s" >> "$t/estampes"
    if grep -v '^[[:space:]]*#' "$ici/commun.sh" | grep -qwF -- "$n"; then ls "$ici"/[0-9]*.sh; else grep -lE -- "^[^#]*$o( |\"|\$)" "$ici"/[0-9]*.sh; fi \
      | sed "s|.*/||; s|\.sh\$||" > "$t/fixes-$n"
    { cat "$t/fixes-$n"; grep -lwF -- "$n" "$ici"/[0-9]*.sh | sed 's|.*/||; s|\.sh$||' | awk -v g="$garde" '{ f = g "/" $0 ".tools"; if ((getline l < f) < 0) print; close(f) }'
      grep -lxF -- "$n" "$garde"/*.tools 2>/dev/null | sed 's|.*/||; s|\.tools$||'; } | sort -u | sed "s|\$| tool:$n $s|"
  done >> "$t/extra"
  awk -v C="$t/couvre" -v F="$t/extra" -v O="$t/k" -f "$r/tests/banc/couvre-cle.awk" "$t/fichiers" || return 1
  ( cd "$t/k" && sha256sum -- * ) | awk -v P="$t/propres" 'BEGIN { while ((getline l < P) > 0) own[l] = 1 } !($2 in own) { print $2, $1 }' > "$t/cles"
}
cles || : > "$t/cles"
t_cles=$(date +%s%N)
# Checks whose key matches their last green: « kept »; the others run.
# 🛑 ONE awk for every check, never a shell loop forking awk/cat per check: 164 checks × 6-8 forks cost ~1.2 s under
#    WSL (measured 15/12, pass 1797371456: 25 checks replayed in ~1.3 s of wall time, step 4908 ms for 4500).
printf '%s\n' "$@" > "$t/noms"
awk -v g="$garde" -v t="$t" -v K="$t/cles" '
  BEGIN { while ((getline l < K) > 0) { split(l, a, " "); k[a[1]] = a[2] } }
  { c = $0; v = ""; f = g "/" c; got = 0; while ((getline v < f) > 0) if (v == k[c]) got = 1; close(f)
    if (got && k[c] != "") {
      print "vert   " c ": same inputs as its last green run (kept)" > (t "/" c ".out"); close(t "/" c ".out")
      print 0 > (t "/" c ".code"); close(t "/" c ".code"); n++
    } else print c > (t "/a-jouer") }
  END { print n + 0 > (t "/gardes") }' "$t/noms"
a_jouer=$(cat "$t/a-jouer" 2>/dev/null); gardes=$(cat "$t/gardes")
# WHY a check is replayed, named (17/12/2026, pass 1797463030: 158 of 164 checks replayed after a restart of WSL, inputs
# unchanged as far as anyone could tell, 41.6 s of computing): each kept green leaves the lines its key was made of
# (`<check>.parts`); a replayed check compares them with today's, and ONE line counts the inputs that moved across all
# replayed checks (a file path, or self, lib, runner, env, head, tool:x). ONE awk, never a loop per check.
[ -z "$a_jouer" ] || awk -v g="$garde" -v t="$t" '
  BEGIN { while ((getline l < (t "/propres")) > 0) own[l] = 1 }
  { c = $0; if (c in own) { propre++; next }
    o = g "/" c ".parts"; delete old; has = 0
    while ((getline l < o) > 0) { old[l] = 1; has = 1 }; close(o)
    if (!has) { nouveau++; next }
    delete seen; f = t "/k/" c
    while ((getline l < f) > 0) if (!(l in old)) { n = split(l, a, " "); lab = (a[1] ~ /^[0-9a-f]+$/ && length(a[1]) == 64) ? a[2] : a[1]; if (!(lab in seen)) { seen[lab] = 1; m[lab]++ } } else delete old[l]
    close(f)
    for (l in old) { n = split(l, a, " "); lab = (a[1] ~ /^[0-9a-f]+$/ && length(a[1]) == 64) ? a[2] : a[1]; if (!(lab in seen)) { seen[lab] = 1; m[lab]++ } } }
  END { r = ""; for (k = 0; k < 6; k++) { b = ""; bn = 0; for (x in m) if (m[x] > bn) { bn = m[x]; b = x }; if (bn == 0) break; r = r " " b " " bn; delete m[b] }
        printf "statique: replayed %d checks (%d keep their own verdict), %d never kept before, inputs moved:%s\n", NR, propre, nouveau, (r == "" ? " none" : r) }' "$t/a-jouer"
# 🛑 The checks get a SERVICE's PATH, Linux folders only (19/12/2026: run from Windows, WSL appends ~70 Windows
# folders; `sh <absent script>` and every absent command searched them through drvfs, 109 ms each: guard 64 spent
# 3.2 s of its 4.4 there. The detached bench, a systemd unit, never had them). In the runner key (^PATH=). Guard 115.
PATH=$(printf '%s\n' "$PATH" | tr ':' '\n' | grep -v '^/mnt/' | paste -sd: -)
# WHICH local binaries a check runs is ASKED, never guessed from its text (23/12/2026): first on its PATH, one shim per
# binary writes its name down beside itself, then becomes the real one. The stamp in the shim makes a check that hashes
# `$(command -v assay)` see a new binary; no folder name is written in it (it would move at every run). Guard 163.
[ -z "$a_jouer" ] || awk -v t="$t" 'NR == FNR { if (system("[ -x /usr/local/bin/" $1 " ]") == 0) { o[++m] = $1; s[m] = $2 } next }
  { d = d " " $0; c[++n] = $0 }
  END { system("cd " t " && mkdir -p bin vus tools && cd bin && mkdir -p" d)
    for (i = 1; i <= n; i++) for (j = 1; j <= m; j++) { f = t "/bin/" c[i] "/" o[j]
      printf "#!/bin/sh\n# %s\necho %s >> \"${0%%/*}.vus\"\nexec /usr/local/bin/%s \"$@\"\n", s[j], o[j], o[j] > f; close(f) }
    system("chmod -R 755 " t "/bin") }' "$t/estampes" "$t/a-jouer"
# shellcheck disable=SC2086 # list of names on purpose
[ -z "$a_jouer" ] || ordre $a_jouer | xargs -P "$(nproc 2>/dev/null || echo 4)" -I@ sh -c '
  [ -f "$1/@.sh" ] || { echo "ROUGE  unknown check: @" > "$2/@.out"; echo 1 > "$2/@.code"; echo 0 > "$2/@.ms"; exit 0; }
  PATH="$2/bin/@:$PATH"; s=$(date +%s%N); ${3:+"$3" reads "$4" "$2/@.lus" --} env -i PATH="$PATH" LANG=C.UTF-8 GIT_TRACE2_EVENT="$2/@.git" GIT_TRACE2_EVENT_BRIEF=1 sh "$1/@.sh" > "$2/@.out" 2>&1; echo $? > "$2/@.code"; echo $(( ($(date +%s%N) - s) / 1000000 )) > "$2/@.ms"' _ "$ici" "$t" "$voir" "$r"
t_controles=$(date +%s%N)
# The key a green leaves holds the binaries it RAN: where they differ from those its key assumed, its lines are remade.
# Same for HEAD: git names the repository each of its commands opened (trace2, `def_repo`). Ours, by any command but one that
# lists or hashes files, or named in its arguments = the history is an input. A folder that is not a trial one = ours.
[ -z "$a_jouer" ] || { awk -v t="$t" -v R="$r" -v H="$h_tree" 'BEGIN { while ((getline l < (t "/propres")) > 0) own[l] = 1; while ((getline l < (t "/estampes")) > 0) { split(l, a, " "); n[++m] = a[1]; s[m] = a[2]; f = t "/fixes-" a[1]; while ((getline c < f) > 0) x[a[1], c] = 1; close(f) } }
  { c = $0; delete v; f = t "/bin/" c ".vus"; while ((getline l < f) > 0) v[l] = 1; close(f); w = ""; r = t "/tools/" c; printf "" > r
    hist = 0; delete cmd; f = t "/" c ".git"; while ((getline l < f) > 0) { i = l; sub(/.*"sid":"/, "", i); sub(/".*/, "", i)
      if (l ~ /"event":"start"/ && index(l, R "/") + index(l, R "\"") && l !~ /"(ls-files|hash-object|config)"/) cmd[i] = 1
      if (l ~ /"event":"start"/ && l ~ /"(ls-files|hash-object|config|check-ignore|init|--local-env-vars)"/) cmd[i] = 2
      if (l ~ /"event":"def_repo"/ && (l !~ /"worktree":"\/tmp\// || index(l, "\"worktree\":\"" R "\""))) { if (cmd[i] != 2) hist = 1 }
      if (cmd[i] == 1) hist = 1 }; close(f); if (hist) print "@history" > r
    for (j = 1; j <= m; j++) { if (n[j] in v) print n[j] > r; if ((n[j] in v) || ((n[j], c) in x)) w = w "tool:" n[j] " " s[j] "\n" }; close(r)
    k = t "/k/" c; b = ""; o = ""; got = 0; while ((getline l < k) > 0) { got = 1; if (l ~ /^tool:/ || l ~ /^head /) o = o l "\n"; else b = b l "\n" }; close(k); if (hist) w = "head " H "\n" w
    if (got && o != w) { printf "%s%s", b, w > k; close(k); if (!(c in own)) print c } }' "$t/a-jouer" > "$t/refaits"
  [ ! -s "$t/refaits" ] || { ( cd "$t/k" && xargs sha256sum -- < "$t/refaits" ) | awk '{ print $2, $1 }' >> "$t/cles"; }; }
# Verdicts in the order asked, ONE awk (same reason as above). 🛑 Non-zero code WITHOUT a ROUGE line = MUTE failure,
# named here (30/11/2026: suite red without any check cited). A check that ran GREEN within its ceiling keeps its key
# (one file per check: bounded by the number of checks); a red, a slow one or a kept one writes nothing.
# What it read is held against what its key was made of (t/k/<check>), its own file and commun.sh being in every key.
awk -v g="$garde" -v t="$t" -v P="$PLAFOND_MS" -v K="$t/cles" '
  BEGIN { while ((getline l < K) > 0) { split(l, a, " "); k[a[1]] = a[2] }; while ((getline l < (t "/fichiers")) > 0) depot[substr(l, 67)] = 1 }
  { c = $0; o = t "/" c ".out"; has = 0; last = ""
    while ((getline l < o) > 0) { print l; if (l ~ /^ROUGE/) has = 1; last = l }; close(o)
    ms = 0; ran = (getline ms < (t "/" c ".ms")) > 0; close(t "/" c ".ms")
    e = ""; getline e < (t "/" c ".code"); close(t "/" c ".code")
    if (e != "0") { r = 1; if (!has) print "ROUGE  " c ": exit code " e " without a message (last line: " last ")" }
    if (ms + 0 > P + 0) { print "ROUGE  " c ": " ms " ms (ceiling " P "): to shorten"; r = 1 }
    nh = 0; hors = ""; f = t "/" c ".lus"
    if ((getline l < f) > 0) {
      delete cov; p = t "/k/" c; while ((getline x < p) > 0) if (index(x, " ") == 65) cov[substr(x, 66)] = 1; close(p)
      do { if (l ~ /^UNOBSERVED / || ((l in depot) && !(l in cov) && l != "tests/statique/commun.sh" && l != "tests/statique/" c ".sh")) { nh++; if (nh <= 8) hors = hors " " l } } while ((getline l < f) > 0)
      close(f) }
    if (nh) { r = 1; print "ROUGE  " c ": reads " nh " file(s) its « # couvre: » does not name, an old green would outlive their change (name them, or read less):" hors }
    if (ran && e == "0" && ms + 0 <= P + 0 && !nh && k[c] != "") { m = k[c]; q = 0; while ((getline l < (g "/" c)) > 0) if (l != k[c] && ++q < 4) m = m "\n" l; close(g "/" c); print m > (g "/" c); close(g "/" c)
      p = t "/k/" c; while ((getline l < p) > 0) print l > (g "/" c ".parts"); close(p); close(g "/" c ".parts")
      p = t "/tools/" c; printf "" > (g "/" c ".tools"); while ((getline l < p) > 0) print l > (g "/" c ".tools"); close(p); close(g "/" c ".tools") } }
  END { exit r }' "$t/noms"; rouge=$?
# Keys of checks that no longer exist are removed (the store never outgrows the checks).
# 🛑 ONLY by a run that computed its keys (a real repository): MEASURED 17/12/2026, guard 00 ran a copy of this file
# in a fake root holding one check, without its own MEMO: the shared store went from 284 entries to 0, every next pass
# cold (60 s of CPU), commits cut at 9 s. A run that cannot key cannot evict. Guard 163.
[ -s "$t/cles" ] && for f in "$garde"/*; do b=${f##*/}; b=${b%.parts}; b=${b%.tools}; [ -f "$f" ] && [ ! -f "$ici/$b.sh" ] && rm -f "$f"; done 2>/dev/null
if [ "$duree" != /banc/statique-ms ] && mkdir -p "${duree%/*}"; then
  { cd "$ici" && ls [0-9]*.sh | sed 's/\.sh$//'; } | awk -v f="$duree" -v t="$t" '
    { c = $0; if ((getline v < (t "/" c ".ms")) > 0) d = v; else { d = ""; while ((getline l < f) > 0) { split(l, a, " "); if (a[1] == c) d = a[2] }; close(f) }
      close(t "/" c ".ms"); if (d != "") print c, d }' > "$duree.n" && mv "$duree.n" "$duree"
fi
# The step's own time explained on ONE line, read by `detacher.sh etat` (15/12/2026: « statique 5911 ms for 4500 »
# said nothing; .git/banc/statique-ms then showed 64 alone at 5.2 s and 57 s of computing on 12 cores).
awk -v t="$t" '{ m = 0; f = t "/" $0 ".ms"; if ((getline m < f) <= 0) m = 0; close(f); print m + 0, $0 }' "$t/noms" | sort -rn | awk -v p="$(nproc 2>/dev/null || echo 4)" -v g="$gardes" \
  -v m="$(( (t_miroir - t_debut) / 1000000 ))" -v c="$(( (t_cles - t_miroir) / 1000000 ))" -v w="$(( (t_controles - t_cles) / 1000000 ))" \
  '{ s += $1; if (NR <= 3) l = l " " $2 " " $1 } END { printf "statique: %d ms of computing on %d processors, %d kept (same inputs), longest:%s; wall: mirror %d ms, keys %d ms, checks %d ms\n", s, p, g, l, m, c, w }'
rm -rf "$t"
[ $rouge -eq 0 ] && echo "TOUT VERT ($# checks)" || echo "ROUGE: fix before installing"
exit $rouge
