# DETACHED BENCH (02/12/2026): the exit code written to the journal is THE BENCH'S, taken in the same shell (paid twice:
# `$?` evaluated by WSL's shell at launch, « FIN 1 » under a BENCH GREEN). The guard PLAYS `detacher.sh corps` on
# a fake bench that exits with 0 then 3, and reads the FIN line; then `etat` on the journal obtained.
# couvre: tests/banc/detacher.sh
# sabotage: exit code hard-coded ; round time missing ; etat that hides the reds ; running bench answered with code 0 ; dead bench answered RUNNING ; dead bench answered code 3 ; deployed stages hidden ; vm phases hidden ; background not started hidden ; launch without its own read command ; stale id answered ; background red hidden ; attendre without waiting ; attendre of a stale id ; queue stop hidden ; long cause cut ; Rust failing test hidden ; bench launched with Windows unreachable ; channel repaired while something runs ; channel repaired without saving the zone
. "$(dirname "$0")/commun.sh"
# 🛑 Kept result (memo_* of commun.sh, guard 108): every verdict below is a PURE function of detacher.sh (fake bench,
# fake journals, fake assay and unit state, nothing of the machine read): same bytes = same verdict, never replayed
# (15/12/2026: 12 fake benches, 2.7 s of computing at each static run). If this check reads a new file, key it.
km=$(memo_cle "$racine/tests/banc/detacher.sh")
if o=$(memo_lire detache "$km"); then echo "$o" | sed 's/$/ [kept: same inputs]/'; exit 0; fi
mesurer() {
juge() {   # juge <detacher.sh>: empty if compliant, otherwise what is wrong
  d=$(mktemp -d); printf 'echo "ROUGE  essai rouge"; echo "ROUGE: preview VM not started: essai qemu"; echo "deployed (6999 ms: copy 1, vm_theme.sh 2: essai 5, outside-stages 3)"; echo "vm phases: lock 7 ms, frozen state reused"; echo "BACKGROUND NOT STARTED: essai"; echo "BENCH RED: VM"; echo "ORDER: fix"; exit "$1"\n' > "$d/faux.sh"
  for c in 0 3; do
    BANC_SH="$d/faux.sh" sh "$1" corps "$d/j" "$c"
    tail -1 "$d/j" | grep -qx "FIN $c in [0-9][0-9]* s" || echo "fake bench exited with $c, journal (code and round time expected): $(tail -1 "$d/j")"
  done
  BANC_JOURNAL="$d/j" sh "$1" etat > "$d/e"; grep -q '^ROUGE  essai rouge' "$d/e" && grep -q '^BENCH RED' "$d/e" && grep -q '^ORDER' "$d/e" || echo "etat hides the bench's red, verdict or order"
  # 08/12/2026: a VM start failure (vm_demarrer.sh « ROUGE: ») was hidden, etat said only « code 3 ».
  grep -q '^ROUGE: preview VM not started: essai qemu' "$d/e" || echo "etat hides a script's « ROUGE: » line (VM start failure)"
  # 08/12/2026: a SLOW bureau is read stage by stage on its « deployed » line; etat hid it (the journal is never read).
  grep -q "^deployed (6999 ms" "$d/e" || echo "etat hides the bureau's « deployed » stages"
  # 17/12/2026: vm foreground 284 s for ~15 s of routes, nothing said where the rest went.
  grep -q "^vm phases: lock 7 ms" "$d/e" || echo "etat hides the VM foreground's « vm phases » line"
  # 23/12/2026: the background queue never left (89 routes), its refusal written in the journal and shown by nobody.
  grep -q "^BACKGROUND NOT STARTED: essai" "$d/e" || echo "etat hides a background queue that did not start"
  # 13/12/2026: every launch read through the same `etat` = the harness refused the new bench's first read as a replay.
  # Each launch prints its OWN read command (`etat <id>`); an id that is not the last launch's is refused by name.
  grep -q 'read it with sh $0 etat $id"' "$1" || echo "lancer does not print its own read command (etat <id>)"
  echo 42 > "$d/j.id"
  BANC_JOURNAL="$d/j" sh "$1" etat 42 | grep -q '^BENCH RED' || echo "etat <id of the last launch> hides the verdict"
  BANC_JOURNAL="$d/j" sh "$1" etat 41 > "$d/e"; c=$?
  [ $c -eq 2 ] && grep -q '^STALE: bench 41 is not the last one launched (42)' "$d/e" || echo "etat of an old id: code $c, not refused by name"
  # 14/12/2026: ORDER named background-queue reds (71, 72) whose cause lives only in the background journal: etat gives
  # their block (start line to red line), the background journal being never read by hand.
  printf 'ORDER: 1. MEASURE the cause of 72-langue in the system (never guess).\nFIN 1 in 3 s\n' > "$d/k"
  printf -- '-- 72-langue\nROUGE  essai cause de fond\nROUGE  72-langue   1.0 s / 30 s\n' > "$d/fond"
  BANC_JOURNAL="$d/k" FOND_JOURNAL="$d/fond" sh "$1" etat > "$d/e"
  grep -q '^ROUGE  essai cause de fond' "$d/e" || echo "etat hides the cause of a background-queue red named by ORDER"
  # A Rust red names its failing test and the panic message (16/12: « BENCH RED: rust (exit code 101) » alone).
  printf "test essai::cas ... FAILED\nthread 'essai::cas' panicked at src/x.rs:1:1:\nmessage-essai\nBENCH RED: rust (exit code 101)\nFIN 1 in 3 s\n" > "$d/k"
  BANC_JOURNAL="$d/k" sh "$1" etat > "$d/e"
  grep -q '^test essai::cas ... FAILED' "$d/e" && grep -q '^message-essai' "$d/e" || echo "etat hides the failing Rust test or its panic message"
  # A long route cause is shown to its END (16/12: 54's breakdown cut at 400 chars, the guilty part hidden).
  printf 'ROUGE  essai %01500d fin-de-cause\nFIN 1 in 3 s\n' 0 > "$d/k"
  BANC_JOURNAL="$d/k" sh "$1" etat > "$d/e"
  grep -q 'fin-de-cause$' "$d/e" || echo "etat cuts a long route cause before its end"
  # Running bench (no FIN): never its progress, the next task (fake `assay next`) and code 3.
  printf -- '-- 18-wifi\nprogress line\n' > "$d/j"; printf 'echo tache-suivante-essai\n' > "$d/assay"
  BANC_JOURNAL="$d/j" ASSAY="sh $d/assay" BANC_VIVANT=true sh "$1" etat > "$d/e"; c=$?
  [ $c -eq 3 ] && grep -q 'Next task now: tache-suivante-essai' "$d/e" && ! grep -q 'progress line' "$d/e" || echo "etat on a running bench: code $c, gives its progress or no next task"
  # 10/12/2026: no FIN AND no unit = dead bench, answered RUNNING for hours. It names the death, how the unit ended, code 4.
  BANC_JOURNAL="$d/j" ASSAY="sh $d/assay" BANC_VIVANT=false BANC_FIN_UNITE="echo essai-killed-by-signal" sh "$1" etat > "$d/e"; c=$?
  [ $c -eq 4 ] && grep -q '^DEAD: bench ended without a verdict' "$d/e" && grep -q 'essai-killed-by-signal' "$d/e" && grep -q 'Last step reached: -- 18-wifi' "$d/e" || echo "etat on a dead bench: code $c, no DEAD line, no unit record or no last step"
  # 15/12/2026: the background queue's last stop and its reason (assay C11 journals each) are given by etat.
  printf -- '== 15/12 10:00 end of 11-dock\nx\n== 15/12 10:01 stale front removed: no live bench holds its lock\n\n' > "$d/fond"
  BANC_JOURNAL="$d/k" FOND_JOURNAL="$d/fond" sh "$1" etat | grep -q '^background queue: 15/12 10:01 stale front removed' || echo "etat hides the background queue's last stop"
  # 15/12/2026: `attendre <id>` blocks on the unit's process EXIT (kernel event, never a delay), then gives `etat`.
  grep -q 'tail --pid="\$p" -f /dev/null' "$1" || echo "attendre does not wait for the bench process's exit"
  printf 'BENCH RED: VM\nFIN 1 in 3 s\n' > "$d/j"; echo 42 > "$d/j.id"
  BANC_JOURNAL="$d/j" BANC_PID_UNITE="echo 0" sh "$1" attendre 42 | grep -q '^BENCH RED' || echo "attendre on an ended bench hides its verdict"
  BANC_JOURNAL="$d/j" BANC_PID_UNITE="echo 0" sh "$1" attendre 41 > "$d/e"; c=$?
  [ $c -eq 2 ] && grep -q '^STALE: bench 41 .*attendre 42' "$d/e" || echo "attendre of an old id (refused BEFORE waiting on another bench): code $c, not refused by name"
  # 23/12/2026: init's channel to Windows dead ⇒ bench red with no cause. Never launched, repaired by one command that
  # saves the build zone FIRST and refuses while anything runs. systemd-run and systemctl are fakes: nothing real starts.
  mkdir "$d/bin"; printf '#!/bin/sh\necho started >> "%s/started"\n' "$d" > "$d/bin/systemd-run"; printf '#!/bin/sh\nexit 1\n' > "$d/bin/systemctl"
  printf 'echo zone >> "%s/acts"; exit ${ZONE_CODE:-0}\n' "$d" > "$d/zone"; printf 'echo restart >> "%s/acts"\n' "$d" > "$d/restart"
  chmod +x "$d/bin/systemd-run" "$d/bin/systemctl"
  PATH="$d/bin:$PATH" BANC_JOURNAL="$d/n" BANC_CANAL=false sh "$1" lancer --vm > "$d/e"; c=$?
  [ $c -eq 3 ] && [ ! -e "$d/started" ] && grep -q '^UNKNOWN: .*reparer-canal' "$d/e" || echo "lancer with Windows unreachable: code $c, launched or not named"
  reparer() { : > "$d/acts"; env "$@" BANC_RENDRE="sh $d/zone" BANC_RELANCE="sh $d/restart" sh "$scr" reparer-canal > "$d/e"; }
  scr=$1
  reparer BANC_CANAL=true BANC_UNITES=true; [ -s "$d/acts" ] && echo "reparer-canal restarts with the channel alive"
  reparer BANC_CANAL=false BANC_UNITES="echo banc-vm.service"; [ $? -eq 3 ] && [ ! -s "$d/acts" ] && grep -q 'still running here: banc-vm.service' "$d/e" || echo "reparer-canal acts while something runs"
  reparer BANC_CANAL=false BANC_UNITES=true ZONE_CODE=3; [ $? -eq 3 ] && [ "$(cat "$d/acts")" = zone ] || echo "reparer-canal restarts though the zone was kept"
  reparer BANC_CANAL=false BANC_UNITES=true; [ "$(tr '\n' ' ' < "$d/acts")" = "zone restart " ] || echo "reparer-canal does not save the zone then restart"
  rm -rf "$d"
}
r=$(juge "$racine/tests/banc/detacher.sh")
[ -z "$r" ] && ok "detached bench: exit code of the bench itself (0 and 3) and its round time, reds given back by etat" || ko "detached bench: $(echo "$r" | tr '\n' ';')"
t=$(mktemp); a=""
sed 's/echo "FIN \$c in/echo "FIN 1 in/' "$racine/tests/banc/detacher.sh" > "$t"; [ -n "$(juge "$t")" ] || a="$a [FIN en dur]"
sed 's/echo "FIN \$c in .*" >>/echo "FIN $c" >>/' "$racine/tests/banc/detacher.sh" > "$t"; [ -n "$(juge "$t")" ] || a="$a [round time missing]"
sed 's/(ROUGE  |/(/' "$racine/tests/banc/detacher.sh" > "$t"; [ -n "$(juge "$t")" ] || a="$a [etat muet]"
sed 's/^      exit 3$/      :/' "$racine/tests/banc/detacher.sh" > "$t"; [ -n "$(juge "$t")" ] || a="$a [running answered 0]"
sed 's/^    elif ! \${BANC_VIVANT.*/    elif false; then/' "$racine/tests/banc/detacher.sh" > "$t"; [ -n "$(juge "$t")" ] || a="$a [dead bench answered RUNNING]"
sed 's/^      exit 4$/      exit 3/' "$racine/tests/banc/detacher.sh" > "$t"; [ -n "$(juge "$t")" ] || a="$a [dead bench answered code 3]"
sed 's/ROUGE: |//' "$racine/tests/banc/detacher.sh" > "$t"; [ -n "$(juge "$t")" ] || a="$a [VM start failure hidden]"
sed 's/|deployed \[(\]//' "$racine/tests/banc/detacher.sh" > "$t"; [ -n "$(juge "$t")" ] || a="$a [deployed stages hidden]"
sed 's/|vm phases: //' "$racine/tests/banc/detacher.sh" > "$t"; [ -n "$(juge "$t")" ] || a="$a [vm phases hidden]"
sed 's/|BACKGROUND |/|/' "$racine/tests/banc/detacher.sh" > "$t"; [ -n "$(juge "$t")" ] || a="$a [background not started hidden]"
sed 's/read it with sh \$0 etat \$id"/read it with sh $0 etat"/' "$racine/tests/banc/detacher.sh" > "$t"; [ -n "$(juge "$t")" ] || a="$a [launch without its own read command]"
sed 's/|| \[ "\$2" = "\$dernier" \] ||/|| true ||/' "$racine/tests/banc/detacher.sh" > "$t"; [ -n "$(juge "$t")" ] || a="$a [stale id answered]"
sed 's/grep -aq "^ROUGE  \$r " "\$JOURNAL" \&\& continue/continue/' "$racine/tests/banc/detacher.sh" > "$t"; [ -n "$(juge "$t")" ] || a="$a [background red hidden]"
sed 's/tail --pid="\$p" -f \/dev\/null/:/' "$racine/tests/banc/detacher.sh" > "$t"; [ -n "$(juge "$t")" ] || a="$a [attendre without waiting]"
sed 's/\[ -n "\${2:-}" \] && \[ "\$2" = "\$dernier" \] ||/true ||/' "$racine/tests/banc/detacher.sh" > "$t"; [ -n "$(juge "$t")" ] || a="$a [attendre of a stale id]"
sed 's#(queue (stopped|yielded)|stale front removed)#(never-written)#' "$racine/tests/banc/detacher.sh" > "$t"; grep -q 'never-written' "$t" && [ -n "$(juge "$t")" ] || a="$a [queue stop hidden]"
sed 's/"\$JOURNAL" | cut -c1-2000$/"$JOURNAL" | cut -c1-400/' "$racine/tests/banc/detacher.sh" > "$t"; grep -q 'cut -c1-400$' "$t" && [ -n "$(juge "$t")" ] || a="$a [long cause cut]"
sed '/FAILED\$|thread/d' "$racine/tests/banc/detacher.sh" > "$t"; [ -n "$(juge "$t")" ] || a="$a [Rust failing test hidden]"
sed '/BANC_CANAL:-canal_windows} ||/d' "$racine/tests/banc/detacher.sh" > "$t"; [ -n "$(juge "$t")" ] || a="$a [launched with Windows unreachable]"
sed 's/\[ -z "\$v" \] ||/true ||/' "$racine/tests/banc/detacher.sh" > "$t"; [ -n "$(juge "$t")" ] || a="$a [repaired while something runs]"
sed '/BANC_RENDRE:-/d' "$racine/tests/banc/detacher.sh" > "$t"; [ -n "$(juge "$t")" ] || a="$a [zone not saved]"
rm -f "$t"
[ -z "$a" ] && ok "detached bench guard seen red on its sabotages" || ko "detached bench guard BLIND:$a"
}
o=$(mesurer); echo "$o"; case "$o" in *ROUGE*) rouge=1 ;; *) memo_garder detache "$km" "$o" ;; esac
exit $rouge
