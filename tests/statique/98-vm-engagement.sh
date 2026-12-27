# HEAVY JOBS AND THE MEMORY DOOR (07/12/2026, operator: everything heavy through the door, centralised, scalable).
# ONE function starts a heavy job: lancer_par_porte (coquille/outils/lieux.sh): admit (the PC's one memory door, the
# same ledger as every build and AI) with `--max`, WAITING for the room (never `--no-wait`, 13/12), in its own systemd unit, a missing door refused.
# Rules judged over EVERY shell script of the repository, so a new launcher is covered the day it is written:
#  - which heavy program goes through a door is judged by the gate heavy-door of assay (ONE list, crates/assay-gates/heavy.txt,
#    every repository): this check keeps only what is proper to this repository: a VM never daemonised under the door;
#  - nobody but lancer_par_porte calls the door (`run --name`: a second copy diverges in silence);
#  - lieux.sh gives the door on both systems; the bench VM says a refusal at once (unit gone). Under WSL the job names its unit (--wsl-unit): admit reads its real memory, never counts it twice (08/12).
# Replaces the 04/12 hand-made 5,120 MB commit check (a second door nobody counted) and the 07/12 vm_demarrer.sh-only form.
# Its inputs are the shell scripts it scans, not « tout » (19/12/2026: 1.6 s of CPU replayed by every commit).
# couvre: *.sh
# sabotage: frozen VM kept from a waiting job ; frozen VM dropped under its own copy ; declaration that holds a core ; declaration written by hand ; wait report of the step lost ; daemonised under the door ; door missing accepted ; --no-wait put back ; door wait read as QEMU dead ; door called outside lieux.sh ; refusal said late ; door missing natively ; WSL unit not handed ; WSL unit empty ; job outside its scope ; fixed rank ; unknown rank accepted ; foreground bench without its rank ; pass build without the pass rank ; fake PC without the pass rank
. "$(dirname "$0")/commun.sh"
VM='qemu-system'   # not a list of heavy programs: the -daemonize rule is about the VM alone
L="$racine/coquille/outils/lieux.sh"
V="$racine/vm_demarrer.sh"
juge() {   # juge <root>: empty if compliant
  _r=$1; _l="$_r/coquille/outils/lieux.sh"
  # ONE awk over every script (no loop file x grep: guard budget, coquille-banc-miroir.md).
  find "$_r" -name '*.sh' -not -path '*/tests/statique/*' -not -path '*/.git/*' -not -path '*/target/*' -print0 2>/dev/null \
    | xargs -0 awk -v vm="$VM" -v l="$_l" -v r="$_r/" '
      FNR == 1 { prev = "" }
      /^[[:space:]]*#/ { next }
      {
        f = FILENAME; if (index(f, r) == 1) f = substr(f, length(r) + 1)
        if ($0 ~ vm && $0 ~ /-daemonize/) print f ":" FNR ": daemonised under the door (admit would give the room back at once)"
        if (FILENAME != l && $0 ~ /lancer_par_porte .*tail --pid=/) print f ":" FNR ": a declaration of use written by hand (declarer_besoin of lieux.sh: it keeps no core busy)"
        if (FILENAME != l && $0 ~ /[ "]run --name /) print f ":" FNR ": memory door called outside lancer_par_porte (second copy)"
        prev = $0
      }'
  _f=$(awk '/^lancer_par_porte\(\) \{/,/^\}/' "$_l" | grep -v '^[[:space:]]*#')
  [ -n "$_f" ] || echo "lieux.sh: lancer_par_porte missing"
  has "$_f" '[ -x "$_lpp_porte" ] || {' || echo "lancer_par_porte: a missing door is not refused"
  echo "$_f" | grep -q '"\$_lpp_porte" run --name .*--max "\$_lpp_max"' || echo "lancer_par_porte: door asked without --max"
  # 15/12/2026: the same door counts cores (admit DESIGN.md section 10); an undeclared job is counted as none.
  has "$_f" '_lpp_cpu="--cores $_lpp_coeurs"' && has "$_f" '--max "$_lpp_max" $_lpp_cpu ' || echo "lancer_par_porte: door asked without --cores (the job's processors counted as none)"
  has "$_f" "case \$_lpp_coeurs in ''|*[!0-9]*) echo \"ROUGE:" || echo "lancer_par_porte: a missing core count is not refused"
  # 13/12/2026: `--no-wait` refused the bench VM while a build of the door held the room for a minute (a hunk INCONNU):
  # the door waits, and refuses on its own only what can never fit the machine.
  has "$_f" '--no-wait' && echo "lancer_par_porte: --no-wait (refused at once instead of waiting for the room)"
  echo "$_f" | grep -q 'systemd-run .*--unit=' || echo "lancer_par_porte: job not in its own unit"
  # 18/12/2026: the rank the job asks (a foreground bench copy at rank 0 waited 2.9 s behind rank-1 builds).
  has "$_f" '--priority "$_lpp_rang"' || echo "lancer_par_porte: the door is asked a fixed rank (the awaited bench waits behind builds)"
  has "$_f" 'case $_lpp_rang in 0|1|2) ;; *) echo "ROUGE:' || echo "lancer_par_porte: an unknown rank is not refused"
  grep -q '^    PORTE_RANG=2 sh "${BANC_SH:-$racine/tests/banc.sh}" "$@"' "$_r/tests/banc/detacher.sh" || echo "detacher.sh: the foreground bench does not ask rank 2 (its VM waits behind builds)"
  # 19/12/2026: the pass build keeps the pass rank (forge.conf's rank 1 never made the rank-1 probe yield: 4 h waited).
  has "$(cat "$_r/tests/banc/assay/commun.sh")" '[ -z "${PORTE_RANG-}" ] || { FORGE_PRIORITY=$PORTE_RANG; valeur_vers_windows FORGE_PRIORITY; }' || echo "compiler_coquille: the pass build does not get the pass rank (the probe never yields to it)"
  has "$(cat "$_r/tests/banc/faux-pc-porte.sh")" '-Rang %s\r\nexit \$LASTEXITCODE\r\n" "$outil" "$1" "${PORTE_RANG:-0}"' || echo "faux-pc-porte.sh: the fake PC job does not get the pass rank"
  [ "$(grep -c '^ *valeur_vers_windows() {' "$_l")" = 2 ] || echo "lieux.sh: valeur_vers_windows not given on both systems"
  [ "$(grep -c '^ *porte_memoire() {' "$_l")" = 2 ] || echo "lieux.sh: porte_memoire not given on both systems"
  [ "$(grep -c '^ *hote_linux() {' "$_l")" = 2 ] || echo "lieux.sh: hote_linux not given on both systems"
  [ "$(grep -c '^ *unite_porte() {' "$_l")" = 2 ] || echo "lieux.sh: unite_porte not given on both systems"
  grep -q '^ *hote_linux() { echo ".*wsl.exe .* -- systemd-run --quiet --scope --collect --unit=$1-hote .*--"; }' "$_l" || echo "lieux.sh: under WSL the job runs outside every unit (cgroup /non-systemd): admit cannot read it"
  # 17/12/2026: the scope is BOUND to its unit's service (stopped with it; QEMU orphan otherwise). Played by guard 122.
  grep -q '^ *hote_linux() { echo ".* -p BindsTo=$1.service -p After=$1.service --"; }' "$_l" || echo "lieux.sh: under WSL the job's scope is not bound to its unit (stopping the unit leaves the VM running)"
  grep -q '^ *unite_porte() { echo "--wsl-unit ' "$_l" || echo "lieux.sh: under WSL the job's unit is not named to the door (admit counts the VM twice)"
  has "$_f" '--no-window $(unite_porte "$_lpp_unite")' || echo "lancer_par_porte: the job's WSL unit not handed to the door (VM counted twice)"
  grep -q 'systemctl is-active --quiet arch-apercu ||' "$_r/vm_demarrer.sh" || echo "vm_demarrer.sh: a refusal is said only after 90 s"
  grep -q 'if \[ ! -s \$pid \]; then' "$_r/vm_demarrer.sh" || echo "vm_demarrer.sh: the door's wait (unit alive, no QEMU yet) not told apart from a dead QEMU"
}
# rapport <lieux.sh>: lancer_par_porte PLAYED with a fake systemd-run that prints its words: the report of the waiting
# bench step reaches the job, a caller's own report wins, no report hands none. Empty if compliant.
rapport() {
  _b=$(mktemp -d); printf '#!/bin/sh\necho "$@"\n' > "$_b/systemd-run"; printf '#!/bin/sh\n' > "$_b/systemctl"; chmod +x "$_b/systemd-run" "$_b/systemctl"
  awk '/^(lancer_par_porte|declarer_besoin)\(\) \{/,/^\}/' "$1" > "$_b/f"
  joue() ( PATH="$_b:$PATH"; ATELIER=wsl; PORTE_RANG=0; ADMIT_WAIT_REPORT=$1; PORTE_RAPPORT=$2
    porte_memoire() { echo /bin/true; }; alleger_memoire_hote() { :; }; place_hote() { :; }; vm_figee_cede() { :; }; unite_porte() { :; }; hote_linux() { :; }
    . "$_b/f"; if [ -n "${3-}" ]; then declarer_besoin u n "$3"; else lancer_par_porte u n 9 1 x; fi 2>&1 )
  has "$(joue /r/step '')" '--setenv=ADMIT_WAIT_REPORT=/r/step ' || echo "lancer_par_porte: the wait report of the bench step is lost (a door wait judged as the step's own time)"
  has "$(joue /r/step /r/own)" '--setenv=ADMIT_WAIT_REPORT=/r/own ' || echo "lancer_par_porte: the caller's own wait report does not win"
  has "$(joue '' '')" 'ADMIT_WAIT_REPORT' && echo "lancer_par_porte: a report handed that nobody named"
  # 23/12/2026: a declaration held 1 core of 12 while the VM it exists for asked all 12: blocked by construction.
  has "$(joue '' '')" ' --cores 1 ' || echo "lancer_par_porte: the job's processors not handed to the door"
  _o=$(joue '' '' 'some job')
  has "$_o" '--cores' && echo "declarer_besoin: a declaration of use holds a core (a job that asks them all never starts beside it)"
  has "$_o" "--unit=u-$$ " || echo "declarer_besoin: two callers share one unit (the second is refused while the first ends: its job undeclared)"
  has "$_o" '--needs some job ' && has "$_o" "tail --pid=$$ " || echo "declarer_besoin: the job used is not named to the door for the caller's life"
  rm -rf "$_b"
}
# figee <lieux.sh>: vm_figee_cede PLAYED: the frozen VM gives way to a job that does not fit, and to nothing else.
figee() {
  _g=$(mktemp -d); mkdir -p "$_g/tests/banc"; echo 'echo gave-way-4c1' > "$_g/tests/banc/vm-idle-stop.sh"
  awk '/^vm_figee_cede\(\) \{/,/^\}/' "$1" > "$_g/f"
  cede() ( ARBRE_COMPILE=$_g; VM_ETAT=$_g/etat; p=$1; shift; place_porte() { [ -n "$p" ] && echo "$p 4"; }; . "$_g/f"; vm_figee_cede "$@" 2>&1 )
  has "$(cede 7000 9200 qemu)" 'gave-way-4c1' && echo "vm_figee_cede: asked with nothing frozen"
  : > "$_g/etat"
  has "$(cede 7000 9200 qemu)" 'gave-way-4c1' || echo "vm_figee_cede: a job waits beside a frozen VM nobody asks to give way"
  has "$(cede 9900 9200 qemu)" 'gave-way-4c1' && echo "vm_figee_cede: the frozen VM dropped though the job fits"
  has "$(cede 7000 9200 qemu -incoming "file:$_g/etat")" 'gave-way-4c1' && echo "vm_figee_cede: the state dropped under the copy that reads it"
  has "$(cede '' 9200 qemu)" 'gave-way-4c1' && echo "vm_figee_cede: the frozen VM dropped on an unreadable door"
  avant "$1" '^  vm_figee_cede "[$]_lpp_max" "[$]@"' '^  systemd-run --quiet --collect --unit="[$]_lpp_unite"' || echo "lancer_par_porte: a job goes to the door without the frozen VM asked first"
  rm -rf "$_g"
}
r=$(juge "$racine"; rapport "$L"; figee "$L")
[ -z "$r" ] && ok "heavy jobs: the door through lancer_par_porte only (admit, waits for the room, own unit), never daemonised" || ko "heavy jobs: $(echo "$r" | tr '\n' ';')"
# Sabotages on a copy of the scripts the rules read (lieux.sh, the two launchers, one new launcher).
d=$(mktemp -d); a=""
copie() { rm -rf "$d/c"; mkdir -p "$d/c/coquille/outils" "$d/c/outils" "$d/c/tests/banc/assay"; cp "$L" "$d/c/coquille/outils/"; cp "$V" "$d/c/"; cp "$racine/outils/essai-disque.sh" "$d/c/outils/"; cp "$racine/tests/banc/detacher.sh" "$d/c/tests/banc/"; cp "$racine/tests/banc/assay/commun.sh" "$d/c/tests/banc/assay/"; cp "$racine/tests/banc/faux-pc-porte.sh" "$d/c/tests/banc/"; }
copie; sed -i 's/-smp "\$(nproc)" -display none/-smp 2 -daemonize -display none/' "$d/c/outils/essai-disque.sh"; [ -n "$(juge "$d/c")" ] || a="$a [daemonised]"
copie; sed -i 's/ \$_lpp_cpu / /' "$d/c/coquille/outils/lieux.sh"; [ -n "$(juge "$d/c")" ] || a="$a [cores not declared]"
copie; sed -i "s/case \$_lpp_coeurs in ''|/case \$_lpp_coeurs in x|/" "$d/c/coquille/outils/lieux.sh"; [ -n "$(juge "$d/c")" ] || a="$a [missing core count accepted]"
copie; sed -i 's/\[ -x "\$_lpp_porte" \] || {/true || {/' "$d/c/coquille/outils/lieux.sh"; [ -n "$(juge "$d/c")" ] || a="$a [missing door accepted]"
copie; sed -i 's/--priority "\$_lpp_rang" /--priority "$_lpp_rang" --no-wait /' "$d/c/coquille/outils/lieux.sh"; [ -n "$(juge "$d/c")" ] || a="$a [--no-wait put back]"
copie; sed -i 's/if \[ ! -s \$pid \]; then/if false; then/' "$d/c/vm_demarrer.sh"; [ -n "$(juge "$d/c")" ] || a="$a [door wait read as QEMU dead]"
copie; printf 'x() { "$p" run --name y --max 9 -- z; }\n' >> "$d/c/vm_demarrer.sh"; [ -n "$(juge "$d/c")" ] || a="$a [door called outside]"
copie; sed -i '/systemctl is-active --quiet arch-apercu/d' "$d/c/vm_demarrer.sh"; [ -n "$(juge "$d/c")" ] || a="$a [refusal said late]"
copie; sed -i '/porte_memoire() { command -v admit/d' "$d/c/coquille/outils/lieux.sh"; [ -n "$(juge "$d/c")" ] || a="$a [door missing natively]"
copie; sed -i 's/--priority "\$_lpp_rang" /--priority 0 /' "$d/c/coquille/outils/lieux.sh"; [ -n "$(juge "$d/c")" ] || a="$a [fixed rank]"
copie; sed -i 's/case \$_lpp_rang in 0|1|2) ;; \*)/case $_lpp_rang in *) ;; x)/' "$d/c/coquille/outils/lieux.sh"; [ -n "$(juge "$d/c")" ] || a="$a [unknown rank accepted]"
copie; sed -i 's/^    PORTE_RANG=2 sh /    sh /' "$d/c/tests/banc/detacher.sh"; [ -n "$(juge "$d/c")" ] || a="$a [foreground bench without its rank]"
copie; sed -i 's/FORGE_PRIORITY=\$PORTE_RANG; //' "$d/c/tests/banc/assay/commun.sh"; [ -n "$(juge "$d/c")" ] || a="$a [pass build without the pass rank]"
copie; sed -i 's/ "${PORTE_RANG:-0}" > / 0 > /' "$d/c/tests/banc/faux-pc-porte.sh"; [ -n "$(juge "$d/c")" ] || a="$a [fake PC without the pass rank]"
copie; sed -i 's/{PORTE_RAPPORT:-\${ADMIT_WAIT_REPORT:-}}/{PORTE_RAPPORT:-}/' "$d/c/coquille/outils/lieux.sh"; [ -n "$(rapport "$d/c/coquille/outils/lieux.sh")" ] || a="$a [wait report of the step lost]"
copie; sed -i 's/ 512 0 tail / 512 1 tail /' "$d/c/coquille/outils/lieux.sh"; [ -n "$(rapport "$d/c/coquille/outils/lieux.sh")" ] || a="$a [declaration that holds a core]"
copie; sed -i 's/lancer_par_porte "\$1-\$\$" /lancer_par_porte "$1" /' "$d/c/coquille/outils/lieux.sh"; [ -n "$(rapport "$d/c/coquille/outils/lieux.sh")" ] || a="$a [one unit for every declaration]"
copie; printf 'PORTE_BESOIN=x lancer_par_porte u "n" 512 1 tail --pid=$$ -f /dev/null\n' >> "$d/c/vm_demarrer.sh"; [ -n "$(juge "$d/c")" ] || a="$a [declaration written by hand]"
copie; sed -i '/^  vm_figee_cede "/d' "$d/c/coquille/outils/lieux.sh"; [ -n "$(figee "$d/c/coquille/outils/lieux.sh")" ] || a="$a [frozen VM kept from a waiting job]"
copie; sed -i '/^  case " \$\* " in \*"\$VM_ETAT"/d' "$d/c/coquille/outils/lieux.sh"; [ -n "$(figee "$d/c/coquille/outils/lieux.sh")" ] || a="$a [frozen VM dropped under its own copy]"
rm -rf "$d"
[ -z "$a" ] && ok "heavy-job guard seen red on its nineteen sabotages" || ko "heavy-job guard BLIND:$a"
exit $rouge
