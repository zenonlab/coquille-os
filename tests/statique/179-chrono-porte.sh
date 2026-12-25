# A TIMED BUILD OF THE SINGLE LAUNCH NEVER COUNTS ITS WAIT AT THE MEMORY DOOR, NOR A COMPILE IT DID NOT ASK FOR
# (19/12/2026). Paid: « forge test of a built crate » timed 202 s for 9 (about 1 min waiting for room at the door,
# and 10 crates rebuilt because the build before it was `build --tests`, whose fingerprints `cargo test` does not
# reuse). Rules on tests/banc/tout-verifier.sh: a `t0=$(ms)` never times a bare `compiler_coquille` (it goes through
# `chrono_porte`, which names ADMIT_WAIT_REPORT, then `porte_ms` takes the waits off); the build before the timed test
# is `test --no-run`; `porte_ms` is EXECUTED on a report (closed wait + open one) and cargo's « 1m 33s » reads as 93.
# couvre: tests/banc/tout-verifier.sh coquille/outils/lieux.sh vm_instantane.sh coquille/outils/compiler.sh
# sabotage: timed test back on compiler_coquille ; build --tests before the test ; porte_ms ignoring open waits ; a requirement back to a number ; rebuild beside the VM ; rebuild judged on fewer jobs ; budget cut on fewer jobs judged RED ; zone marker for the rebuild ; rebuild of nothing judged ; compiler.sh ignoring the rebuild ; rebuild in time on fewer jobs called UNKNOWN ; slow rebuild called GREEN request
. "$(dirname "$0")/commun.sh"
cd "$racine" || exit 1
f=tests/banc/tout-verifier.sh
nu() { grep -nE 't0=\$\(ms\);[[:space:]]*compiler_coquille' "$1" | cut -d: -f1; }
build_avant() { grep -nE "compiler_coquille 'build --tests -p" "$1" | cut -d: -f1; }
[ -z "$(nu "$f")" ] && ok "every timed build goes through chrono_porte (door wait taken off)" \
  || ko "a timed build counts its wait at the memory door (bare compiler_coquille after t0, line $(nu "$f" | tr '\n' ' '))"
[ -z "$(build_avant "$f")" ] && has "$(cat "$f")" "compiler_coquille 'test --no-run" && ok "the build before the timed test is test --no-run" \
  || ko "the build before the timed test is not test --no-run: the timed test compiles (line $(build_avant "$f" | tr '\n' ' '))"
t=$(mktemp -d)
sed 's/chrono_porte "$out\/porte-test"/compiler_coquille/' "$f" > "$t/a.sh"
[ -n "$(nu "$t/a.sh")" ] && ok "timed-build guard seen red on its sabotage" || ko "timed-build guard BLIND"
sed "s/compiler_coquille 'test --no-run -p/compiler_coquille 'build --tests -p/" "$f" > "$t/b.sh"
[ -n "$(build_avant "$t/b.sh")" ] && ok "build-before guard seen red on its sabotage" || ko "build-before guard BLIND"
# porte_ms EXECUTED as written in lieux.sh (its one copy): closed wait 60 s + open wait counted up to now.
grep -E '^porte_ms\(\)' coquille/outils/lieux.sh > "$t/p.sh"
[ "$(grep -c '^porte_ms()' "$f" coquille/outils/lieux.sh vm_instantane.sh | awk -F: '{s+=$2} END{print s}')" = 1 ] && ok "porte_ms has one copy (lieux.sh)" || ko "porte_ms copied outside lieux.sh"
printf 'wait a 1000\ndone a 61000\nwait b %s\n' "$(( $(date +%s%3N) - 5000 ))" > "$t/r"
v=$(sh -c ". '$t/p.sh'; porte_ms '$t/r'")
[ "$v" -ge 65000 ] 2>/dev/null && [ "$v" -lt 75000 ] && ok "porte_ms adds closed and open waits ($v ms)" || ko "porte_ms wrong on a report: « $v » (65000-75000 expected)"
sed 's/END{for(i in o)t+=now-o\[i\]; print t+0}/END{print t+0}/' "$t/p.sh" > "$t/q.sh"
v=$(sh -c ". '$t/q.sh'; porte_ms '$t/r'")
[ "$v" = 60000 ] && ok "porte_ms guard seen red on its sabotage (open wait ignored)" || ko "porte_ms guard BLIND ($v)"
# porte_relayer EXECUTED (25/12/2026): a copy's own waits reach the step's report, cut at the moment the step began to
# wait for it; a wait over before that, or still open, hands nothing; without a step report, nothing at all.
relais() { grep -E '^porte_(ms|relayer)\(\)' "$1" > "$t/y.sh"; printf 'wait a 1000\ndone a 61000\nwait b 2000\ndone b 30000\nwait c 70000\n' > "$t/own"; : > "$t/step"
  _v=$(sh -c ". '$t/y.sh'; unset ADMIT_WAIT_REPORT; porte_relayer '$t/own' 31000; ADMIT_WAIT_REPORT='$t/step'; porte_relayer '$t/own' 31000; porte_ms '$t/step'" 2>&1)
  [ "$_v" = 30000 ] || echo "a copy's wait not handed to the bench step ($_v ms for 30000)"
  avant "$2" 'until porte_passee ' 'porte_relayer "[$]c_p[.]porte"' || echo "vm_instantane.sh does not hand the copy's wait on once the door let it in"; }
g=$(relais coquille/outils/lieux.sh vm_instantane.sh); [ -z "$g" ] && ok "a copy's door wait is taken off the step that waits for it" || ko "door relay: $g"
a=""
sed 's/(\$3+0<s+0)?s:\$3/$3/' coquille/outils/lieux.sh > "$t/l1"; [ -n "$(relais "$t/l1" vm_instantane.sh)" ] || a="$a [wait before the step counted]"
sed '/^  porte_relayer /d' vm_instantane.sh > "$t/i1"; [ -n "$(relais coquille/outils/lieux.sh "$t/i1")" ] || a="$a [copy's wait kept to itself]"
[ -z "$a" ] && ok "door relay guard seen red on its two sabotages" || ko "door relay guard BLIND:$a"
# cargo's minute form read as seconds, as tout-verifier.sh reads it.
lit=$(grep -E '^s=\$\(echo "\$fin"' "$f" | sed 's/^s=\$(echo "\$fin" | //; s/)$//')
v=$(echo '    Finished `dev` profile in 1m 33s' | sh -c "$lit")
[ "$v" = 93 ] && ok "cargo's « 1m 33s » reads as 93 s" || ko "cargo's « 1m 33s » read as « $v » (93 expected)"
# A speed requirement is a NAMED setting (EXIGE_*, one block at the top): a verdict comparing to a bare number = red.
endur() { grep -nE '\[ "\$[A-Za-z_0-9]+" -(le|lt|ge|gt) [0-9]{2,} \]' "$1" | cut -d: -f1; }
[ -z "$(endur "$f")" ] && ok "every speed verdict reads an EXIGE_* setting" || ko "speed requirement written as a number in a verdict (line $(endur "$f" | tr '\n' ' '))"
sed 's/-le "\$EXIGE_TOUR_S"/-le 25/' "$f" > "$t/c.sh"
[ -n "$(endur "$t/c.sh")" ] && ok "requirement guard seen red on its sabotage" || ko "requirement guard BLIND"
# The clean rebuild judges the CRATES, never the free memory (19/12/2026: beside the bench VM the door granted 1 job,
# « 2m 27s » called red): it runs after the foreign-load probe, the idle VM stopped first, and fewer jobs than
# EXIGE_RECONSTRUCTION_JOBS is UNKNOWN. The jobs are read from forge's line, EXECUTED here.
apres() { awk '/charge-sonde.sh arreter/ { s = NR } /vm_arreter.sh/ && !/^[[:space:]]*#/ { v = NR } /> "\$out\/rebuild.log"/ { b = NR } END { print (s && v && b && s < v && v < b) ? "ok" : "ko" }' "$1"; }
[ "$(apres "$f")" = ok ] && ok "clean rebuild after the load probe, the idle VM stopped first" || ko "clean rebuild beside the VM or the load probe: it judges the free memory"
# 20/12 (pass 1797799739): 1 job cut by forge's budget (code 6) was read RED before the jobs were looked at: the jobs
# verdict comes FIRST and covers code 6 too.
peu() { awk '!/^[[:space:]]*#/ && index($0, "-lt \"$EXIGE_RECONSTRUCTION_JOBS\" ]; then ligne rebuild-speed UNKNOWN") && index($0, "[ \"$c_rb\" -eq 6 ]") { u = NR }
  !/^[[:space:]]*#/ && index($0, "then ligne rebuild-speed RED \"clean exit") { r = NR } END { print (u && r && u < r) ? "ok" : "ko" }' "$1"; }
[ "$(peu "$f")" = ok ] && ok "a rebuild on fewer jobs than assumed is UNKNOWN, cut by forge's budget or not" || ko "a rebuild on fewer jobs is judged on the crates"
sed 's/ || \[ "\$c_rb" -eq 6 \]//' "$f" > "$t/e6.sh"; [ "$(peu "$t/e6.sh")" = ko ] && ok "jobs guard seen red on the budget cut judged RED" || ko "jobs guard BLIND to a budget cut on fewer jobs"
# 23/12: the verdict lines themselves PLAYED on every case. A whole rebuild in time is GREEN on any job count.
juge() {   # juge <tout-verifier.sh>: verdicts of: 4 jobs in time ; 1 job slow ; 1 job cut ; 7 jobs slow ; nothing rebuilt ; failed
  { echo 'ligne() { printf "%s " "$2"; }; EXIGE_RECONSTRUCTION_S=30 EXIGE_RECONSTRUCTION_JOBS=7 c_cl=0 fin=x'
    echo 'cas() { jobs=$1 s=$2 c_rb=$3; echo "$4" > "$out/rebuild.log"'; sed -n '/^if .*rebuild-speed GREEN/,/rebuild-speed RED "[$]fin/p' "$1"; echo '}'
    echo "d=\"clean rebuild asked: our crates' fingerprints dropped\""
    echo 'cas 4 13 0 "$d"; cas 1 147 0 "$d"; cas 1 "" 6 "$d"; cas 7 60 0 "$d"; cas 7 1 0 none; cas 7 13 1 "$d"'; } > "$t/j.sh"
  out=$t sh "$t/j.sh" 2>&1; }
v=$(juge "$f"); w="GREEN UNKNOWN UNKNOWN RED UNKNOWN RED "
[ "$v" = "$w" ] && ok "rebuild verdict: in time = green on any jobs, over it on few jobs = unknown, otherwise red" || ko "rebuild verdict: « $v », expected « $w »"
sed 's/^if \(.*\) && \(grep .*ligne rebuild-speed GREEN\)/if \1 \&\& [ "$jobs" -ge 7 ] \&\& \2/' "$f" > "$t/j1.sh"
case "$(juge "$t/j1.sh")" in UNKNOWN*) ok "seen red: rebuild in time on fewer jobs called UNKNOWN" ;; *) ko "guard BLIND: rebuild in time on fewer jobs « $(juge "$t/j1.sh") »" ;; esac
sed '/rebuild-speed GREEN/s/ && \[ "$s" -le "$EXIGE_RECONSTRUCTION_S" \]//' "$f" > "$t/j2.sh"
case "$(juge "$t/j2.sh")" in "GREEN GREEN"*) ok "seen red: slow rebuild called GREEN" ;; *) ko "guard BLIND: slow rebuild called GREEN" ;; esac
# 20/12 (pass 1797802078): a fake `.racine` written into the zone was wiped by a give-back + restore, the « clean »
# rebuild compiled nothing in 0.92 s. The rebuild is ASKED of compiler.sh (COQUILLE_RECONSTRUIRE, done under the zone
# lock once restored) and a log without « fingerprints dropped » is UNKNOWN, never a verdict.
creux() { cs="$racine/coquille/outils/compiler.sh"; [ -n "${2:-}" ] && cs=$2
  grep -v '^[[:space:]]*#' "$1" | grep -q '\.racine"' && { echo ko; return; }
  grep -q 'COQUILLE_RECONSTRUIRE=1; valeur_vers_windows COQUILLE_RECONSTRUIRE; chrono_porte "$out/porte-rebuild"' "$1" || { echo ko; return; }
  grep -q "grep -q \"clean rebuild asked: our crates' fingerprints dropped\" \"\$out/rebuild.log\"; then ligne rebuild-speed UNKNOWN" "$1" || { echo ko; return; }
  avant "$cs" 'COQUILLE_RECONSTRUIRE.*chantier[.]sh oublier-notres' 'cargo [$]commande' || { echo ko; return; }   # its lock: assay locks (guard 185)
  echo ok; }
[ "$(creux "$f")" = ok ] && ok "the clean rebuild is asked of compiler.sh and a rebuild of nothing is UNKNOWN" || ko "the clean rebuild can measure nothing and still be judged"
{ cat "$f"; echo 'printf x > "$ZONE/.racine"'; } > "$t/h1.sh"; [ "$(creux "$t/h1.sh")" = ko ] && ok "hollow-rebuild guard seen red on a marker written into the zone" || ko "hollow-rebuild guard BLIND to a zone marker"
sed '/clean rebuild asked: our crates/d' "$f" > "$t/h2.sh"; [ "$(creux "$t/h2.sh")" = ko ] && ok "hollow-rebuild guard seen red on a rebuild of nothing judged" || ko "hollow-rebuild guard BLIND to a rebuild of nothing"
sed '/oublier-notres/d' "$racine/coquille/outils/compiler.sh" > "$t/h3.sh"; [ "$(creux "$f" "$t/h3.sh")" = ko ] && ok "hollow-rebuild guard seen red on compiler.sh ignoring the request" || ko "hollow-rebuild guard BLIND to compiler.sh"
grep -v 'vm_arreter.sh' "$f" > "$t/d.sh"; [ "$(apres "$t/d.sh")" = ko ] && ok "rebuild-order guard seen red on its sabotage" || ko "rebuild-order guard BLIND"
grep -v 'EXIGE_RECONSTRUCTION_JOBS" \]; then' "$f" > "$t/e.sh"; [ "$(peu "$t/e.sh")" = ko ] && ok "jobs guard seen red on its sabotage" || ko "jobs guard BLIND"
lj=$(grep -E '^jobs=\$\(sed' "$f" | sed 's/^jobs=\$(//; s/ "\$out\/rebuild.log" | tail -1)$//')
v=$(printf 'forge: 4 job(s), beside 0 build(s)\nforge: 1 job(s), beside 0 build(s)\n' | sh -c "$lj" | tail -1)
[ "$v" = 1 ] && ok "forge's last « N job(s) » read ($v)" || ko "forge's job count read as « $v » (1 expected)"
rm -rf "$t"
exit $rouge
