#!/bin/sh
# THE REHEARSAL OF THE REAL START NEVER HARMS, AND NEVER LIES (30/12/2026: « ready » was said of a Linux nobody had started on its own
# disk; it had six defects, then an update left it unable to start at all). outils/repetition.ps1 starts the INSTALLED Linux:
#   1. nothing reaches the disk (-snapshot, throwaway writes in RAM) and the disk is compared before and after;
#   2. no network: two PCs renewing one login would disconnect the owner;
#   3. « rehearsed » is written after a run without a red, removed after any other, and falls when the disk changes;
#   4. a start lost at GRUB or in the kernel is named at once;
#   5. Claude's own first prompt is judged before a check speaks to the knowledge service: calling it first wakes it and hides
#      a first prompt left without an answer;
#   6. the pictures stay until the next rehearsal: asking for the proof erases nothing;
#   7. the greedy program is judged by its own unit, waited for, never by a program's name;
#   8. the desktop falls for real on the owner's own system, and the SAME work must go on (31/12/2026: a crash took it all).
# Its pictures: guard 30. Its verdicts are the run's own; here, the promises are read in the text.
# couvre: outils/repetition.ps1 outils/repetition-dedans.sh
# sabotage: writes on the disk ; a network ; the disk not compared ; proof written over a red ; proof given without asking the disk ; the inside forgets to say its end ; a lost start waited for ; the service woken by the check itself ; the pictures erased by the proof ; the greedy program judged by a name ; the crash not played ; the work after the crash not judged ; a false alarm not judged
. "$(dirname "$0")/commun.sh"
P="$racine/outils/repetition.ps1"; D="$racine/outils/repetition-dedans.sh"
juge() {   # juge <repetition.ps1> <repetition-dedans.sh>
  appelle "$1" 'virtio-blk-pci,drive=c -snapshot ' && appelle "$1" '[$]env:TMP = [$]Lieu; [$]env:TEMP = [$]Lieu' || echo "the start may write on the real disk"
  appelle "$1" '-nic none' && ! appelle "$1" '-netdev|-nic [^n]|virtio-net' || echo "the rehearsed Linux has a network"
  avant "$1" '^[$]avant = Get-EmpreinteDisque' 'Start-Process cmd' && appelle "$1" 'Get-EmpreinteDisque .*-eq [$]avant.*[$]rouges[+][+]' || echo "the disk is not compared before and after"
  appelle "$1" 'if [(][$]rouges[)] [{] Remove-Item [$]passee .*else [{] Set-Content .*[$]passee' && [ "$(grep -c 'Set-Content .*[$]passee' "$1")" = 1 ] || echo "a red rehearsal can count as passed"
  appelle "$1" 'Get-Content [$]passee.*-eq "[$]avant"' || echo "the proof does not ask the disk"
  appelle "$1" 'if [(][$]perdu[)].*[$]rouges[+][+].*break' || echo "a lost start is waited for"
  avant "$1" '^if [(][$]Preuve[)]' '^Remove-Item [$]Lieu' || echo "asking for the proof erases the pictures"
  appelle "$2" '^killed[(][)] .*USER_UNIT=[$]greedy' && appelle "$2" 'judge .*greedy program is gone.*wait_for killed [0-9]' || echo "the greedy program is not judged by its unit"
  avant "$2" 'kill -ABRT "[$]hp"' 'judge .*the same Claude goes on.*kill -0 [$]work' && avant "$2" 'judge .no program crashed' 'kill -ABRT "[$]hp"' || echo "the crash of the desktop is not played, or its work not judged"
  avant "$2" 'kill -ABRT "[$]hp"' 'judge .*no false alarm.*said healthy.*said sick' || echo "a false alarm after the crash is not judged"
  avant "$2" "^ *judge .Claude's first prompt reached" 'http://[$]heard' || echo "a check wakes the service before Claude is judged"
  [ "$(tail -n 2 "$2" | sed -n 1p)" = 'echo "REHEARSAL FIN $reds"' ] || echo "the inside does not end by its count of reds"; }
f=$(juge "$P" "$D"); sh -n "$D" || f="$f the inside does not read as a script"
[ -z "$f" ] && ok "rehearsal: nothing written, no network, a proof that falls with the disk" || ko "$(echo "$f" | tr '\n' ';')"
a=""; t=$(mktemp); s() { sed "$2" "$P" > "$t"; [ -n "$(juge "$t" "$D")" ] || a="$a [$1]"; }
s "writes on the disk" 's/ -snapshot / /'; s "a network" 's/-nic none/-nic user/'
s "the disk not compared" 's/ -eq $avant) { .REHEARSAL green/ -ne "x") { "REHEARSAL green/'
s "proof written over a red" 's/if ($rouges) { Remove-Item $passee/if ($false) { Remove-Item $passee/'
s "proof given without asking the disk" 's/ -and (Get-Content $passee.*"$avant")/)/'; s "a lost start waited for" '/^    if ($perdu)/d'
grep -v '^echo "REHEARSAL FIN' "$D" > "$t"; [ -n "$(juge "$P" "$t")" ] || a="$a [the inside forgets to say its end]"
sed "/^ *judge .Claude's first prompt reached/d" "$D" > "$t"; [ -n "$(juge "$P" "$t")" ] || a="$a [the service woken by the check itself]"
s "the pictures erased by the proof" 's/^if ($Preuve)/Remove-Item $Lieu -Recurse; if ($Preuve)/'
sed 's/"wait_for killed 20"/"! pgrep -x tail"/' "$D" > "$t"; [ -n "$(juge "$P" "$t")" ] || a="$a [the greedy program judged by a name]"
sed 's/; kill -ABRT "$hp"//' "$D" > "$t"; [ -n "$(juge "$P" "$t")" ] || a="$a [the crash not played]"
sed 's/ && kill -0 $work / /' "$D" > "$t"; [ -n "$(juge "$P" "$t")" ] || a="$a [the work after the crash not judged]"
sed '/no false alarm/d' "$D" > "$t"; [ -n "$(juge "$P" "$t")" ] || a="$a [a false alarm not judged]"
rm -f "$t"; [ -z "$a" ] && ok "sabotages seen red" || ko "sabotage not seen:$a"
exit $rouge
