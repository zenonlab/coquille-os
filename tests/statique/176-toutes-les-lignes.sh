# ONE LAUNCH, EVERY LINE (18/12/2026, operator: « every line of the list checked in one go »): tests/banc/tout-verifier.sh
# is the ONE launcher that judges every line of tests/banc/a-faire.txt. Rules held here:
# (1) every line that is not the operator's has a `# ligne: <key> | <first words>` row in the launcher, and every row
#     still names a line (a dead row is RED): a new line can never be left unjudged;
# (2) every key of a row is judged by the launcher (`ligne <key>` or the SKIPPED list), never a row without a verdict;
# (3) the launch plays a FROZEN copy of the committed tree (copie-fond.sh), a failed copy is a named `ROUGE:`, never
#     the live folder (a CI tests a commit: code is written while it runs);
# (4) no fixed idle timer stops the bench VM (assay.conf without `idle-seconds`): only the memory door does (operator
#     18/12: « if there is memory it stays on; if there is none left, that is automatic »);
# (5) detacher.sh etat relays the verdict lines (`LINE `, `LINES: `).
# couvre: tests/banc/tout-verifier.sh tests/banc/a-faire.txt assay.conf tests/banc/detacher.sh tests/banc.sh tests/banc/charge-sonde.sh coquille/outils/lieux.sh tests/banc/faux-pc-porte.sh outils/essai-banc.sh outils/essai-faux-pc.ps1 outils/paquet-frais.sh tests/banc/assay/rust.sh tests/banc/sabotages.sh tests/banc/sabotages.txt coquille/src coquille/*.sh coquille/*.cpp tests/banc/miroir.sh
# sabotage: a row removed, a row for a line gone, idle-seconds put back, the frozen copy bypassed, --again dropped, the forced route removed, the probe at rank 0, --yields dropped, the chain not started, « not in this launch » back, the lease check dropped, the evict-idle pass dropped, the probe left alive by arreter, a door give-up turned RED, a stale package left unbuilt, the fresh package not asked before the fake PC, a pass that does not declare its VM, the fake PC disk left undeclared between the jobs, cold checks judged beside load, bureau judged beside load, the background queue waited for, a green proof replayed, a costly proof out of a_jouer
. "$(dirname "$0")/commun.sh"
tv=$racine/tests/banc/tout-verifier.sh; af=$racine/tests/banc/a-faire.txt
juge() {   # juge <launcher> <list> <assay.conf> <detacher>: one line per broken rule, nothing when all hold
  awk -v L="$1" -v A="$2" -v C="$3" -v D="$4" '
    function norm(s) { sub(/^- /, "", s); sub(/^\(banc\) /, "", s); return s }
    FILENAME == L && /^# ligne: / { s = $0; sub(/^# ligne: /, "", s); k = s; sub(/ \|.*/, "", k); p = s; sub(/^[^|]*\| /, "", p)
      n++; key[n] = k; pre[n] = p; next }
    FILENAME == L && !/^[[:space:]]*#/ { judged = judged " " $0 }
    FILENAME == L && /copie-fond\.sh/ { copy = 1 }
    FILENAME == L && /ROUGE: frozen copy/ { named = 1 }
    FILENAME == L && /exec sh "\$copie\/tests\/banc\/tout-verifier\.sh"/ { inside = 1 }
    FILENAME == A && /^- / && !/^- \(opérateur\)/ && !/\(opérateur\)[[:space:]]*$/ { m++; item[m] = norm($0) }
    FILENAME == C && /^[[:space:]]*idle-seconds[[:space:]]/ { idle = FNR }
    FILENAME == D && /LINE \|LINES: / { relay = 1 }
    END {
      for (i = 1; i <= m; i++) { f = 0; for (j = 1; j <= n; j++) if (index(item[i], pre[j]) == 1) { f = 1; used[j] = 1 }
        if (!f) print "line without a verdict row: " substr(item[i], 1, 60) }
      for (j = 1; j <= n; j++) { if (!used[j]) print "dead row (no such line): " key[j]
        if (index(judged, key[j]) == 0) print "row never judged: " key[j] }
      if (!(copy && named && inside)) print "the launch does not play a frozen copy (copie-fond.sh, named ROUGE, exec inside)"
      if (idle) print "assay.conf line " idle ": fixed idle-seconds timer (only the memory door stops the VM)"
      if (!relay) print "detacher.sh etat does not relay LINE / LINES: verdicts"
    }' "$1" "$2" "$3" "$4"
}
d=$(juge "$tv" "$af" "$racine/assay.conf" "$racine/tests/banc/detacher.sh")
[ -z "$d" ] && ok "every line of a-faire.txt judged by the one launch, on a frozen copy, no idle timer" || ko "$(echo "$d" | tr '\n' ';')"
# Sabotages, each on a temporary copy: the guard must name it.
t=$(mktemp -d)
sed '/^# ligne: cold-bureau /d' "$tv" > "$t/a"; juge "$t/a" "$af" "$racine/assay.conf" "$racine/tests/banc/detacher.sh" | grep -q 'line without a verdict row: COLD BUREAU' && ok "row removed: seen red" || ko "guard BLIND to a line without its row"
{ cat "$af"; echo "- (banc) NEW LINE NOBODY JUDGES"; } > "$t/b"; juge "$tv" "$t/b" "$racine/assay.conf" "$racine/tests/banc/detacher.sh" | grep -q 'NEW LINE NOBODY' && ok "new line: seen red" || ko "guard BLIND to a new line"
grep -v 'COLD BUREAU' "$af" > "$t/c"; juge "$tv" "$t/c" "$racine/assay.conf" "$racine/tests/banc/detacher.sh" | grep -q 'dead row (no such line): cold-bureau' && ok "dead row: seen red" || ko "guard BLIND to a dead row"
{ cat "$racine/assay.conf"; echo "idle-seconds 600"; } > "$t/d"; juge "$tv" "$af" "$t/d" "$racine/tests/banc/detacher.sh" | grep -q 'fixed idle-seconds' && ok "idle timer put back: seen red" || ko "guard BLIND to an idle timer"
sed 's|exec sh "\$copie/tests/banc/tout-verifier.sh"|true|' "$tv" > "$t/e"; juge "$t/e" "$af" "$racine/assay.conf" "$racine/tests/banc/detacher.sh" | grep -q 'frozen copy' && ok "frozen copy bypassed: seen red" || ko "guard BLIND to the live folder"
# (6) Class 5 (19/12/2026): a proof whose CONDITIONS change (a build beside it) is forced on unchanged code, never left
# UNKNOWN for want of an option: banc.sh forwards --again to assay, the launcher plays a route again beside the probe,
# and the probe has a dev build's shape at the door (rank 1, yields: PORTE_CEDE becomes --yields in lancer_par_porte).
force() {   # force <banc.sh> <launcher> <probe> <lieux.sh>
  awk -v B="$1" -v L="$2" -v S="$3" -v P="$4" '
    FILENAME == B && /--again "\$again"/ && /exec assay run/ { fwd = 1 }
    FILENAME == L && !/^[[:space:]]*#/ && /charge-sonde\.sh demarrer/ { probe = 1 }
    FILENAME == L && !/^[[:space:]]*#/ && /--again vm:/ { again = 1 }
    FILENAME == S && !/^[[:space:]]*#/ && /PORTE_RANG=1 PORTE_CEDE=1 lancer_par_porte/ { shape = 1 }
    FILENAME == P && /PORTE_CEDE:\+--yields/ { yields = 1 }
    END {
      if (!fwd) print "banc.sh does not forward --again to assay run"
      if (!(probe && again)) print "the launch plays no route again beside the foreign load probe"
      if (!shape) print "the probe is not a rank-1 yielding job of lancer_par_porte"
      if (!yields) print "lancer_par_porte drops PORTE_CEDE (no --yields)"
    }' "$1" "$2" "$3" "$4"
}
b=$racine/tests/banc.sh sd=$racine/tests/banc/charge-sonde.sh lx=$racine/coquille/outils/lieux.sh
d=$(force "$b" "$tv" "$sd" "$lx")
[ -z "$d" ] && ok "a route is forced beside a rank-1 yielding probe (--again, assay C1)" || ko "$(echo "$d" | tr '\n' ';')"
sed 's/ \${again:+--again "\$again"}//' "$b" > "$t/f"; force "$t/f" "$tv" "$sd" "$lx" | grep -q 'forward --again' && ok "--again dropped: seen red" || ko "guard BLIND to --again dropped"
sed 's/--again vm:09-volume//' "$tv" > "$t/g"; force "$b" "$t/g" "$sd" "$lx" | grep -q 'plays no route again' && ok "forced route removed: seen red" || ko "guard BLIND to the forced route removed"
sed 's/PORTE_RANG=1 PORTE_CEDE=1 lancer_par_porte/PORTE_RANG=0 lancer_par_porte/' "$sd" > "$t/h"; force "$b" "$tv" "$t/h" "$lx" | grep -q 'rank-1 yielding' && ok "probe at rank 0: seen red" || ko "guard BLIND to the probe's rank"
sed 's/ \${PORTE_CEDE:+--yields}//' "$lx" > "$t/i"; force "$b" "$tv" "$sd" "$t/i" | grep -q 'drops PORTE_CEDE' && ok "--yields dropped: seen red" || ko "guard BLIND to --yields dropped"
# (7) Class 6 (19/12/2026, operator: « fais passer par la porte, fais tout »): the fake PC chain is played BY the launch
# (started first, waited at the verdicts), through the admin door, on a clone checked to be at the launch's commit;
# the fake PC is made again when its lease gave it back (-Preparer), the smart lease is proven WHILE the chain needs
# the disk, and the fake PC's own bench proves the door on the installed Arch. Never again « not in this launch ».
chaine() {   # chaine <launcher> <faux-pc-porte.sh> <essai-banc.sh> [<essai-faux-pc.ps1>]
  p=${4:-$racine/outils/essai-faux-pc.ps1}
  awk -v L="$1" -v F="$2" -v E="$3" -v P="$p" '
    FILENAME == L && !/^[[:space:]]*#/ && index($0, "assay run --steps faux-pc --again faux-pc:essai-chaine >") && !/&[[:space:]]*$/ && !/&[[:space:]]*[;#]/ { start = 1; if (benched) waited = 1 }
    FILENAME == L && !/^[[:space:]]*#/ && index($0, "section \"bench pass --vm\"") { benched = 1 }
    FILENAME == L && /not in this launch/ { outside = 1 }
    FILENAME == F && /^job -Preparer/ { prep = 1 }
    FILENAME == F && /^job -Chaine bail_verif/ { chain = 1 }
    FILENAME == P && !/^[[:space:]]*#/ && /Test-Path \$Fichier\) -and -not \(\$mdpLa -and \$installe\)/ { unusable = 1 }
    FILENAME == P && !/^[[:space:]]*#/ && /if \(\$code -eq 0\) \{ Set-Content/ && index($0, "\"$Fichier.installe\"") { marked = 1 }
    FILENAME == P && !/^[[:space:]]*#/ && /LargestFreeExtent/ { free = 1 }
    FILENAME == P && !/^[[:space:]]*#/ && /@moi -Installer / && index($0, "-TailleGo $tailleGo") { sized = 1 }
    FILENAME == F && !/^[[:space:]]*#/ && /rev-parse HEAD/ && index($0, "= \"$commit\"") { pinned = 1 }
    FILENAME == F && !/^[[:space:]]*#/ && !prep && index($0, "sh \"$r/outils/paquet-frais.sh\"") && /\|\| \{/ { fresh = 1 }
    FILENAME == F && !/^[[:space:]]*#/ && !prep && /^declarer_besoin [^ ]+ "[^"]+" "fake PC disk"$/ { diskuse = 1 }
    FILENAME == E && !/^[[:space:]]*#/ && /systemctl start forge-evict-idle\.service/ { evict = 1 }
    FILENAME == E && !/^[[:space:]]*#/ && /lancer_par_porte banc-os-porte/ { door = 1 }
    END {
      if (!(start && waited)) print "the launch does not play the fake PC chain AFTER the bench (in the foreground, never beside it: 20/12, its install gave up at the door)"
      if (outside) print "a line still says the fake PC chain is not in this launch"
      if (!(prep && chain)) print "faux-pc-porte.sh does not prepare the fake PC then play the chain with its lease check"
      if (!pinned) print "the verification clone is not checked to be at the launch commit"
      if (!diskuse) print "faux-pc-porte.sh does not declare it uses the fake PC disk for its life (20/12: disk destroyed between -Preparer and -Chaine)"
      if (!fresh) print "a package older than the code is not made fresh (outils/paquet-frais.sh, refusal stops) before the fake PC (20/12: chain refused, nothing built it)"
      if (!unusable) print "-Preparer keeps a fake PC whose password is missing (19/12: chain refused, never played)"
      if (!(unusable && marked)) print "-Preparer keeps a fake PC whose installation never finished (20/12: install refused, empty disk kept READY)"
      if (!(free && sized)) print "-Preparer installs without the free size read on the fake disk (20/12: 200 GB asked of 110, chain unplayed)"
      if (!(evict && door)) print "the fake PC bench does not prove the door on the installed Arch (lancer_par_porte, evict-idle pass)"
    }' "$1" "$2" "$3" "$p"
}
fp=$racine/tests/banc/faux-pc-porte.sh eb=$racine/outils/essai-banc.sh
d=$(chaine "$tv" "$fp" "$eb")
[ -z "$d" ] && ok "the fake PC chain is played by the launch through the admin door, lease proven during it" || ko "$(echo "$d" | tr '\n' ';')"
sed 's|^assay run --steps faux-pc .*|true|' "$tv" > "$t/j"; chaine "$t/j" "$fp" "$eb" | grep -q 'does not play the fake PC' && ok "chain not started: seen red" || ko "guard BLIND to the chain left out"
sed 's|^\(assay run --steps faux-pc .*faux-pc.log" 2>&1\); c_fpc=.*|\1 \&|' "$tv" > "$t/j2"; chaine "$t/j2" "$fp" "$eb" | grep -q 'does not play the fake PC' && ok "chain started beside the bench again: seen red" || ko "guard BLIND to the chain started beside the bench"
{ cat "$tv"; echo 'ligne smart-memory-door UNKNOWN "fake PC chain is played from Windows, not in this launch"'; } > "$t/k"; chaine "$t/k" "$fp" "$eb" | grep -q 'still says' && ok "« not in this launch » back: seen red" || ko "guard BLIND to the old UNKNOWN"
sed 's/^job -Chaine bail_verif/job -Chaine/' "$fp" > "$t/l"; chaine "$tv" "$t/l" "$eb" | grep -q 'lease check' && ok "lease check dropped: seen red" || ko "guard BLIND to the lease check dropped"
# The lease check itself, PLAYED on a door that answers 10000 MB left, floor 3000 (23/12/2026: it asked less than the
# room, was admitted at once, and the probe lease was accused): the request must exceed the room, the lease alone must
# make up for it with the trial VM started meanwhile (2,600 MB), and a request that did not wait is said by its name.
bail_joue() {   # bail_joue <faux-pc-porte.sh> <1: the door releases the probe>
  { echo "porte_memoire() { echo $t/porte; }; bail_porte() { echo \"L \$3\"; [ $2 = 0 ] || : > $t/rendu; }"
    echo 'lancer_par_porte() { echo "A $3"; }; arreter_unites() { :; }; systemctl() { [ "$2" = -q ] || echo inactive; return 3; }'
    awk '/^bail_verif\(\) \{/ { p = 1 } p { print } p && /^}/ { exit }' "$1"; echo bail_verif; } > "$t/b.sh"
  BAIL_MARQUE=$t/rendu sh "$t/b.sh" 2>&1 | awk '$1 == "L" { l = $2 } $1 == "A" { a = $2 } /admitted without waiting/ { v = "named" } /probe released/ { v = "released" }
    END { print (a > 7000 && l - (a - 7000) > 2600) ? "waits" : "fits", v }'
}
printf '#!/bin/sh\necho "memory left 10000 MB, floor 3000 MB (x)"; echo "  fake-pc-chain"; echo "  fake PC disk"\n' > "$t/porte"; chmod +x "$t/porte"
v="$(bail_joue "$fp" 1), $(bail_joue "$fp" 0)"; sed 's/ large=1000 / large=-500 /' "$fp" > "$t/l"; b=$(bail_joue "$t/l" 0)
[ "$v" = "waits released, waits named" ] && ok "lease check: its request exceeds the room left, a request that never waited is named" || ko "lease check of faux-pc-porte.sh: « $v »"
[ "$b" = "fits named" ] && ok "request smaller than the room: seen red" || ko "guard BLIND to a request that never waits (« $b »)"
sed 's/systemctl start forge-evict-idle\.service/true/' "$eb" > "$t/m"; chaine "$tv" "$fp" "$t/m" | grep -q 'prove the door' && ok "evict-idle pass dropped: seen red" || ko "guard BLIND to the door unproven on the Arch"
sed 's/(Test-Path \$Fichier) -and -not (\$mdpLa -and \$installe)/\$false/' "$racine/outils/essai-faux-pc.ps1" > "$t/m2"; chaine "$tv" "$fp" "$eb" "$t/m2" | grep -q 'password is missing' && ok "unusable disk kept: seen red" || ko "guard BLIND to a fake PC kept without its password"
sed 's/ -and -not (\$mdpLa -and \$installe)/ -and -not ($mdpLa)/' "$racine/outils/essai-faux-pc.ps1" > "$t/m7"; chaine "$tv" "$fp" "$eb" "$t/m7" | grep -q 'never finished' && ok "empty disk kept READY: seen red" || ko "guard BLIND to a fake PC kept with its installation unfinished"
sed 's/ -TailleGo \$tailleGo//' "$racine/outils/essai-faux-pc.ps1" > "$t/m3"; chaine "$tv" "$fp" "$eb" "$t/m3" | grep -q 'free size read' && ok "install size left to the default: seen red" || ko "guard BLIND to the fake disk's size not passed"
sed 's|^p=\$(sh "\$r/outils/paquet-frais.sh".*|p=|' "$fp" > "$t/m4"; chaine "$tv" "$t/m4" "$eb" | grep -q 'older than the code' && ok "fresh package not asked before the fake PC: seen red" || ko "guard BLIND to the package left stale"
sed '/^declarer_besoin .*"fake PC disk"$/d' "$fp" > "$t/m6"; chaine "$tv" "$t/m6" "$eb" | grep -q 'uses the fake PC disk' && ok "fake PC disk left undeclared between the jobs: seen red" || ko "guard BLIND to the fake PC disk left undeclared"
# The tool of the REAL installation (never a bench script: guard 19) builds ONLY on that refusal, publishes, checks again.
# Two stale refusals (coquille, tools: zenonlab-outils, 20/12/2026), each building ITS profile and publishing ITS name.
frais() { awk '!/^[[:space:]]*#/ && index($0, "*\"tools package is older than what it ships\"*)") && index($0, "profil=outils nom=zenonlab-outils") { o = 1 }
  !/^[[:space:]]*#/ && index($0, "*\"older than the code it ships\"*)") && index($0, "profil=release nom=coquille") { s = 1 }
  !/^[[:space:]]*#/ && s && index($0, "compiler.ps1\")\" -Paquet -Profil \"$profil\"") { b = 1 }
  !/^[[:space:]]*#/ && b && index($0, "depot-paquets.sh\" publier \"$nom\"") { u = 1 }
  !/^[[:space:]]*#/ && u && index($0, "depot-paquets.sh\" verifier") { v = 1 }
  END { if (!(s && b && u && v)) print "paquet-frais.sh does not build, publish then check again a package older than the code"
        if (!o) print "paquet-frais.sh does not build a tools package older than what it ships" }' "$1"; }
pf=$racine/outils/paquet-frais.sh
[ -z "$(frais "$pf")" ] && ok "a stale package is built, published, checked again by the installation's tool" || ko "$(frais "$pf")"
sed 's/ -Paquet -Profil / -Profil /' "$pf" > "$t/m5"; [ -n "$(frais "$t/m5")" ] && ok "stale package left unbuilt: seen red" || ko "guard BLIND to a stale package nobody builds"
sed '/tools package is older than what it ships/d' "$pf" > "$t/m5b"; frais "$t/m5b" | grep -q 'tools package' && ok "stale tools package left unbuilt: seen red" || ko "guard BLIND to a stale tools package nobody builds"
# 20/12/2026, pass 1797766363: the bench VM, idle while the pass built, was stopped by the door for the fake PC.
# The pass DECLARES it uses its VM: a live door job that needs « bench VM », ending with the pass (never an exemption).
usage() { awk '/^  corps\)/ { a = 1 } a && !/^[[:space:]]*#/ && /declarer_besoin [^ ]+ "[^"]+" "bench VM"/ { f = 1 } a && /;;/ { exit } END { exit !f }' "$1"; }
usage "$racine/tests/banc/detacher.sh" && ok "a pass declares the bench VM it uses" || ko "detacher.sh corps does not declare the bench VM its pass uses (the door stops it as idle)"
sed 's/declarer_besoin .*"bench VM"/true/' "$racine/tests/banc/detacher.sh" > "$t/u"; usage "$t/u" && ko "guard BLIND to a pass that does not declare its VM" || ok "VM not declared by the pass: seen red"
# 20/12/2026, pass 1797771226: the cold checks were timed beside the fake PC install and judged RED. A time beside
# foreign load is not judged (assay C13): charge.sh read before AND after, a named load = UNKNOWN, never RED.
froid() { awk '!/^[[:space:]]*#/ && /^cv=\$\(charge_vu\)/ { b = 1 } !/^[[:space:]]*#/ && b && index($0, "MEMO=$froid sh tests/verifier.sh") { m = 1 }
  !/^[[:space:]]*#/ && m && index($0, "$(charge_vu)") { a = 1 } !/^[[:space:]]*#/ && index($0, "ligne commit-commun UNKNOWN") && index($0, "foreign load") { u = 1 }
  END { exit !(b && m && a && u) }' "$1"; }
froid "$tv" && ok "cold checks beside foreign load are not judged" || ko "the cold checks are judged beside foreign load (charge.sh before and after, UNKNOWN)"
sed '/ligne commit-commun UNKNOWN/d' "$tv" > "$t/f"; froid "$t/f" && ko "guard BLIND to cold checks judged beside load" || ok "cold checks judged beside load: seen red"
# 20/12/2026, pass 1797775559: bureau judged RED while assay said it ran beside foreign load (LOAD).
bur() { grep -q "^bl=\$(grep -o 'bureau budget (\[^)\]\*) beside" "$1" && grep -q 'ligne cold-bureau UNKNOWN "\$bl' "$1"; }
bur "$tv" && ok "bureau over budget beside foreign load is not judged" || ko "bureau is judged beside foreign load (assay's LOAD line not read)"
sed '/ligne cold-bureau UNKNOWN "\$bl/d' "$tv" > "$t/b2"; bur "$t/b2" && ko "guard BLIND to bureau judged beside load" || ok "bureau judged beside load: seen red"
# The ONE stop door of a pass stops the probe with it (19/12/2026: stopping banc-vm left the probe holding its
# room and 6 cores, every later build waited at the door).
arret() { awk '/^  arreter\)/ { a = 1 } a && /charge-sonde\.sh" arreter/ { f = 1 } a && /;;/ { exit } END { exit !f }' "$1"; }
dt="$racine/tests/banc/detacher.sh"
arret "$dt" && ok "arreter stops the probe" || ko "detacher.sh arreter leaves the foreign load probe alive"
sed 's/ && sh "\$racine\/tests\/banc\/charge-sonde\.sh" arreter//' "$dt" > "$t/n"; arret "$t/n" && ko "guard BLIND to the probe left alive" || ok "probe left alive by arreter: seen red"
# (8) A verdict is made ONLY of what THIS pass wrote, a time only on what it times (20/12/2026, pass 1797720879:
# 19-bluetooth RED on a journal line of days ago, full suite RED on an old « mixed », replay round RED on a failed
# pass, forge test RED on a timed build, rust killed with « no output »). Like a CI run, never the history.
juste() {   # juste <tout-verifier.sh> <rust.sh>: one line per rule broken
  awk -v V="$1" -v R="$2" '
    FILENAME == V && /^route\(\)/ { route = index($0, "assay result vm \"$1\" --tree \"$arbre\"") > 0 && index($0, "journal") == 0 }
    FILENAME == V && !/^[[:space:]]*#/ && /code_banc" -ne 0 \]; then ligne replay-round UNKNOWN/ { tourok = 1 }
    FILENAME == V && !/^[[:space:]]*#/ && /^tour=\$\(\( tour - \$\(porte_ms/ { tourporte = 1 }
    FILENAME == V && !/^[[:space:]]*#/ && /ligne forge-test UNKNOWN .*compiled inside the timed test/ { ftok = 1 }
    FILENAME == R && !/^[[:space:]]*#/ && /tee \/tmp\/banc-rust-construction\.txt \| grep --line-buffered/ { live = 1 }
    FILENAME == R && !/^[[:space:]]*#/ && index($0, "[ \"$c_rust\" = 3 ] && exit 3") { gaveup = 1 }
    END {
      if (!route) print "a route verdict is not asked of assay by test and tree (read from its beginning or a log: old lines judged)"
      if (!(tourok && tourporte)) print "the replay round is timed on a failed pass or with its door waits"
      if (!ftok) print "forge test judges a timed run that compiled"
      if (!live) print "the rust build output is not streamed: a kill says « no output »"
      if (!gaveup) print "a build that gave up waiting at the door (forge 3) ends RED, not UNKNOWN"
    }' "$1" "$2"
}
rs=$racine/tests/banc/assay/rust.sh
d=$(juste "$tv" "$rs")
[ -z "$d" ] && ok "every verdict is made of this pass alone, every time of what it times" || ko "$(echo "$d" | tr '\n' ';')"
sed 's/^route() { .*/route() { grep -h "assay: $1 " "$etat\/assay\/background.journal" | tail -1; }/' "$tv" > "$t/o"; juste "$t/o" "$rs" | grep -q 'from its beginning' && ok "verdict grepped in a log: seen red" || ko "guard BLIND to a verdict read in a log"
sed 's/code_banc" -ne 0 \]; then ligne replay-round UNKNOWN/code_banc" -ne 99 ]; then ligne replay-round UNKNOWN/' "$tv" > "$t/q"; juste "$t/q" "$rs" | grep -q 'failed pass' && ok "round timed on a failed pass: seen red" || ko "guard BLIND to a failed pass timed"
sed '/ligne forge-test UNKNOWN/d' "$tv" > "$t/r"; juste "$t/r" "$rs" | grep -q 'timed run that compiled' && ok "timed build judged: seen red" || ko "guard BLIND to a timed build"
sed 's/\[ "\$c_rust" = 3 \] && exit 3; //' "$rs" > "$t/u"; juste "$tv" "$t/u" | grep -q 'gave up waiting' && ok "a door give-up turned RED: seen red" || ko "guard BLIND to a door give-up judged RED"
sed 's/ | grep --line-buffered/ | grep/' "$rs" > "$t/s"; juste "$tv" "$t/s" | grep -q 'no output' && ok "build output buffered: seen red" || ko "guard BLIND to a silent kill"
# (9) Only the tests that are NEEDED (operator 20/12/2026: « all the tests means all the tests that are needed »;
# 45 min a launch went to replaying green proofs). The launch never waits for the background queue (the full suite is
# assay's own automatism, its record read as it stands), and a proof seen green (lignes-prouvees) is never replayed:
# ligne() reads it first, every costly proof sits behind a_jouer.
besoin() {
  awk '
    !/^[[:space:]]*#/ && /banc-fond/ && /is-active|tail --pid|MainPID/ { wait = 1 }
    !/^[[:space:]]*#/ && /^ligne\(\) \{/ { inl = 1 }
    inl && index($0, "deja \"$1\"") { reads = 1 }
    inl && /^\}/ { inl = 0 }
    /^if a_jouer hardware-matrix; then/ { h = 1 }
    /^if a_jouer memory-door-real-arch smart-memory-door; then/ { f = 1 }
    /^if a_jouer rebuild-speed; then/ { b = 1 }
    END {
      if (wait) print "the launch waits for the background queue (the full suite is the automatism of assay, never waited for)"
      if (!reads) print "a proof seen green is judged again (ligne() does not read lignes-prouvees)"
      if (!(h && f && b)) print "a costly proof is replayed though proven (profiles, fake PC or rebuild not behind a_jouer)"
    }' "$1"
}
d=$(besoin "$tv")
[ -z "$d" ] && ok "only the needed proofs: no queue wait, a green proof never replayed" || ko "$(echo "$d" | tr '\n' ';')"
sed 's/^touch "\$out\/profils"$/while systemctl is-active --quiet banc-fond; do :; done; &/' "$tv" > "$t/w"; besoin "$t/w" | grep -q 'waits for the background queue' && ok "queue waited for again: seen red" || ko "guard BLIND to the queue drain put back"
sed '/^ligne() {/,/^}/s/deja "\$1"/false/' "$tv" > "$t/x"; besoin "$t/x" | grep -q 'judged again' && ok "green proof replayed: seen red" || ko "guard BLIND to a green proof replayed"
sed 's/^if a_jouer hardware-matrix; then/if true; then/' "$tv" > "$t/y"; besoin "$t/y" | grep -q 'replayed though proven' && ok "profiles replayed though proven: seen red" || ko "guard BLIND to a costly proof replayed"
# (9) one REAL defect per route (24/12/2026: from 20/12 thirteen routes were written « seen red » on thirteen BLIND
# answers, no defect placed and assay's exit 1 read as a red). Every row still has its place, and sabotages.sh is PLAYED on
# a small repository with a bench that answers seen red, blind, or red for another reason: only the first is a proof.
sab=$racine/tests/banc/sabotages.sh; table=$racine/tests/banc/sabotages.txt
lignes_mortes() {   # lignes_mortes <table>: one line per row that proves nothing
  grep -v '^#' "$1" | while IFS= read -r l; do
    n=${l%% @@ *}; m=${l#* @@ }; f=${m%% @@ *}; m=${m#* @@ }
    [ -f "$racine/tests/vm/$n.sh" ] || echo "$n: no such route"
    [ "${m%% @@ *}" != "${m#* @@ }" ] || echo "$n: a defect that changes nothing"
    [ -f "$racine/$f" ] && cp "$racine/$f" "$t/defaut" && sh "$sab" poser "$t/defaut" "${m%% @@ *}" "${m#* @@ }" || echo "$n: its text is not there exactly once in $f"
  done
}
d=$(lignes_mortes "$table")
[ -z "$d" ] && ok "every defect of sabotages.txt still has its place" || ko "$(echo "$d" | tr '\n' ';')"
sed 's/ @@ userdel -r/ @@ userdel -z/' "$table" > "$t/table"
has "$(lignes_mortes "$t/table")" '48-comptes' && ok "a dead defect: seen red" || ko "guard BLIND to a defect with no place left"
essai_sabotages() {   # essai_sabotages <script> <sentence> <code>: what lignes-prouvees holds after one route
  rm -rf "$t/depot" "$t/copie"; mkdir -p "$t/depot/tests/banc" "$t/depot/coquille/outils"
  cp "$1" "$t/depot/tests/banc/sabotages.sh"; cp "$racine/tests/banc/miroir.sh" "$t/depot/tests/banc/"; cp "$racine/coquille/outils/lieux.sh" "$t/depot/coquille/outils/"
  echo sain > "$t/depot/f"; echo 'essai @@ f @@ sain @@ casse' > "$t/depot/tests/banc/sabotages.txt"
  # The fake bench reads what the compile door reads: a copy still marked as the commit's tree is compiled WITHOUT its defect.
  printf 'if [ -f "%s/copie/.arbre-miroir" ]; then echo healthy; else cat "%s/copie/f"; fi > "%s/vu"; echo "%s"; exit %s\n' "$t" "$t" "$t" "$2" "$3" > "$t/faux-banc"
  git -C "$t/depot" init -q; git -C "$t/depot" add -A; git -C "$t/depot" -c user.name=t -c user.email=t@t commit -qm t
  SABOTAGES_COPIE=$t/copie SABOTAGES_BANC=$t/faux-banc sh "$t/depot/tests/banc/sabotages.sh" > "$t/sortie" 2>&1
  echo "$? $(cat "$t/vu") $(cut -d' ' -f1 "$t/depot/.git/banc/lignes-prouvees")"
}
vu=$(essai_sabotages "$sab" 'MUTATION SEEN RED (essai): put the code back' 0)
aveugle=$(essai_sabotages "$sab" 'MUTATION BLIND (essai, code 0): not seen' 1)
autre=$(essai_sabotages "$sab" 'BENCH GREEN' 0)
coupe=$(essai_sabotages "$sab" 'ROUGE  essai cut: no end after 75 s
MUTATION SEEN RED (essai): put the code back' 0)
[ "$coupe" = "1 casse " ] && ok "a route cut at its limit is no proof" || ko "sabotages.sh: a cut route written as seen red « $coupe »"
[ "$vu" = "0 casse sabotage:essai" ] && [ "$aveugle" = "1 casse " ] && [ "$autre" = "1 casse " ] \
  && ok "a route is proven only by its defect placed AND assay's own « seen red »" || ko "sabotages.sh: seen red « $vu », blind « $aveugle », no verdict « $autre » ($(tail -n 2 "$t/sortie" | tr '\n' ' '))"
sed 's/if \[ "\$c" -eq 0 \] && grep .*; then$/if [ "$c" -eq 1 ]; then/' "$sab" > "$t/inverse"
[ "$(essai_sabotages "$t/inverse" 'MUTATION BLIND (essai, code 0): not seen' 1)" != "1 casse " ] && ok "blind read as seen red (the 20/12 defect): seen red" || ko "guard BLIND to a blind answer written as a proof"
sed 's/^  if grep -aq .* cut: .*; then$/  if false; then/' "$sab" > "$t/coupe"
[ "$(essai_sabotages "$t/coupe" 'ROUGE  essai cut: no end after 75 s
MUTATION SEEN RED (essai): put the code back' 0)" != "1 casse " ] && ok "a cut read as a proof: seen red" || ko "guard BLIND to a cut written as a proof"
sed '/^  rm -f "\$copie\/[.]arbre-miroir"$/d' "$sab" > "$t/marque"
[ "$(essai_sabotages "$t/marque" 'MUTATION SEEN RED (essai): put the code back' 0)" = "0 healthy sabotage:essai" ] && ok "defect placed in a copy still marked as the commit's tree: seen red" || ko "guard BLIND to a Rust defect that is never compiled"
rm -rf "$t"
exit $rouge
