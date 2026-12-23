# The fake PC is installed THROUGH the memory door. Paid on 07/12/2026: its installation was launched by hand,
# outside admit; its virtual disk lives on R: (RAM) and pacstrap filled WSL, nobody counted it, the PC froze
# (Windows event 2004 at 12:12: vmmemWSL 10.7 GB, RamDyn 6.6 GB). Three locks, all required:
#  1. installer-linux.ps1 REFUSES a virtual disk (BusType « File Backed Virtual ») without ADMIT_CEILING_MB, before writing;
#  2. essai-faux-pc.ps1 -Installer launches it by `admit run … --beside` (memory held outside its processes);
#  2b. that door is told the WSL scope the install runs in (--wsl-unit + FORGE_WSL_SCOPE through WSLENV): otherwise
#      admit counts the whole ceiling while vmmemWSL holds the same pages (counted twice, 09/12/2026);
#  3. installer-trouver.sh runs installer.sh ONLY under sous_plafond_porte (systemd scope MemoryMax = ADMIT_CEILING_MB
#     inside WSL, where Windows' job never reaches; no ceiling = refused).
# couvre: outils/installer-linux.ps1 outils/essai-faux-pc.ps1 outils/installer-trouver.sh coquille/outils/lieux.sh
# sabotage: the scope not named to the door, the refusal removed, the door launched without --beside, the door asked before rendre-cache.sh, installer.sh started outside the ceiling, the ceiling cleanup without || true (live), a kill at the ceiling read from systemd's Result alone (live), a starved build never stopped, a busy or idle one stopped (live), a starved build said stopped but left running (live), the install watched
. "$(dirname "$0")/commun.sh"
juge() {
  i=$(awk '/File Backed Virtual/ && /ADMIT_CEILING_MB/ && /Refus/ && !/^[[:space:]]*#/' "$1/outils/installer-linux.ps1")
  e=$(awk '/\$admit run/ && /--beside/ && /installer-linux\.ps1/ && !/^[[:space:]]*#/' "$1/outils/essai-faux-pc.ps1")
  [ -n "$i" ] || echo "installer-linux.ps1 no longer refuses a fake PC outside the door"
  [ -n "$e" ] || echo "essai-faux-pc.ps1 -Installer no longer goes through admit --beside"
  u=$(awk '/\$admit run/ && /--wsl-unit "\$distro\/faux-pc-\$PID\.scope"/ && !/^[[:space:]]*#/' "$1/outils/essai-faux-pc.ps1")
  n=$(awk '/^[[:space:]]*\$env:FORGE_WSL_SCOPE = "faux-pc-\$PID"/' "$1/outils/essai-faux-pc.ps1")
  [ -n "$u" ] && [ -n "$n" ] && grep -q '^[^#]*\$env:WSLENV = .*FORGE_WSL_SCOPE' "$1/outils/essai-faux-pc.ps1" || echo "essai-faux-pc.ps1 no longer names the install's WSL scope to the door: counted twice"
  # WSL's freed memory handed back BEFORE the door counts (08/12/2026: refused at 8 942 MB, 14 128 once compacted).
  # The -Installer door is the `$admit run` that launches installer-linux.ps1 (17/12/2026: -Chaine has its own door).
  awk '!/^[[:space:]]*#/ && /rendre-cache\.sh/ { r = 1 } !/^[[:space:]]*#/ && /\$admit run/ && /installer-linux\.ps1/ { if (!r) print "x"; exit }' "$1/outils/essai-faux-pc.ps1" | grep -q x && echo "essai-faux-pc.ps1 -Installer asks the door before WSL's memory is handed back (rendre-cache.sh)"
  w=$(awk '/installer\.sh"/ && !/^[[:space:]]*#/' "$1/outils/installer-trouver.sh")
  case "$w" in 'sous_plafond_porte '*) ;; *) echo "installer-trouver.sh starts installer.sh outside the memory ceiling" ;; esac
}
r=$(juge "$racine")
[ -z "$r" ] && ok "fake PC installed through the memory door only" || ko "$r"
t=$(mktemp -d)
for x in a b c d f; do mkdir -p "$t/$x/outils"; cp "$racine/outils/installer-linux.ps1" "$racine/outils/essai-faux-pc.ps1" "$racine/outils/installer-trouver.sh" "$t/$x/outils/"; done
sed -i '/File Backed Virtual.*ADMIT_CEILING_MB/d' "$t/a/outils/installer-linux.ps1"
sed -i 's/ --beside \$BesoinDisqueMo//' "$t/b/outils/essai-faux-pc.ps1"
sed -i 's/^sous_plafond_porte env /env /' "$t/c/outils/installer-trouver.sh"
sed -i "/rendre-cache.sh/d" "$t/d/outils/essai-faux-pc.ps1"
sed -i 's/ --wsl-unit "\$distro\/faux-pc-\$PID\.scope"//' "$t/f/outils/essai-faux-pc.ps1"
a=$(juge "$t/a"); b=$(juge "$t/b"); c=$(juge "$t/c"); e=$(juge "$t/d"); f=$(juge "$t/f")
case "$f" in *"counted twice"*) ok "fake PC door guard seen red on the scope not named to the door" ;; *) ko "fake PC door guard BLIND to an unnamed WSL scope" ;; esac
case "$e" in *"handed back"*) ;; *) ko "fake PC door guard BLIND to the door asked before WSL hands its memory back" ;; esac
case "$a" in *refuses*) ;; *) ko "fake PC door guard BLIND to the refusal removed" ;; esac
case "$b" in *admit*) ;; *) ko "fake PC door guard BLIND to a door without --beside" ;; esac
case "$c" in *ceiling*) ok "fake PC door guard seen red on its four static sabotages" ;; *) ko "fake PC door guard BLIND to installer.sh outside the ceiling" ;; esac
# 4. LIVE: a success under the ceiling must reach a `set -e` caller as 0, even when reset-failed finds no unit (the scope
#    is often gone already: race measured on 08/12/2026). The absent unit is forced by a systemctl that fails reset-failed.
vivant() { sh -ec '. "$1"; ADMIT_CEILING_MB=64; systemctl() { [ "$1" = reset-failed ] && return 1; command systemctl "$@"; }; sous_plafond_porte true; echo after' _ "$1" 2>/dev/null; }
if grep -qi microsoft /proc/version 2>/dev/null && [ -d /mnt/r ] && [ "$(id -u)" = 0 ] && [ -d /run/systemd/system ]; then
  [ "$(vivant "$racine/coquille/outils/lieux.sh")" = after ] && ok "sous_plafond_porte: a success returns 0 to a set -e caller (played live)" || ko "sous_plafond_porte kills a set -e caller after a success"
  sed '/reset-failed "\$_spp_unite\.scope"/s/ || true$//' "$racine/coquille/outils/lieux.sh" > "$t/lieux-sab.sh"
  # Applied = the copy differs (no cmp: diffutils is not in the checks' environment, the test was always « applied »).
  [ "$(cat "$racine/coquille/outils/lieux.sh")" != "$(cat "$t/lieux-sab.sh")" ] && [ "$(vivant "$t/lieux-sab.sh")" != after ] && ok "live ceiling guard seen red on the cleanup without || true" || ko "live ceiling guard BLIND (or sabotage not applied)"
  # 5. LIVE (23/12/2026): a job killed at the ceiling is said so (CODE_PLAFOND) even when systemd's Result says success
  #    (its race, forced here): the kernel's own count decides. A job that fails by itself keeps its code.
  tue() { sh -c '. "$1"; ADMIT_CEILING_MB=40; systemctl() { [ "$1" = show ] && { echo success; return; }; command systemctl "$@"; }
    sous_plafond_porte awk "BEGIN { s = 1111111111; while (length(s) < 300000000) s = s s }" > /dev/null 2>&1; a=$?; sous_plafond_porte sh -c "exit 7"; echo "$((a == CODE_PLAFOND)) $?"' _ "$1" 2>/dev/null; }
  [ "$(tue "$racine/coquille/outils/lieux.sh")" = "1 7" ] && ok "a job killed at the ceiling is named so by the kernel's count (played live)" || ko "a job killed at the ceiling reads as an ordinary failure: $(tue "$racine/coquille/outils/lieux.sh")"
  # 6. LIVE: the RAM disk pages a job wrote are given to its caller, a REWRITTEN file counted (its growth reads 0).
  ecrit() { sh -c '. "$1"; f=/dev/shm/essai-shmem-$$; head -c 30M /dev/zero > "$f"; ADMIT_CEILING_MB=200; sous_plafond_porte sh -c "head -c 30M /dev/zero > $f"; rm -f "$f"; echo "$PLAFOND_SHMEM_MB"' _ "$1" 2>/dev/null; }
  [ "$(ecrit "$racine/coquille/outils/lieux.sh")" = 30 ] && ok "sous_plafond_porte says the RAM disk its job wrote (played live)" || ko "RAM disk written by a job unsaid: « $(ecrit "$racine/coquille/outils/lieux.sh") » MB for 30"
  sed 's/\[ "\${_spp_tues:-0}" -gt 0 \] || //' "$racine/coquille/outils/lieux.sh" > "$t/lieux-sab.sh"
  [ "$(tue "$t/lieux-sab.sh")" = "0 7" ] && ok "live kill guard seen red on systemd's Result alone" || ko "live kill guard BLIND (or sabotage not applied)"
fi
# 7. A build STARVED under its ceiling (23/12/2026: 4 minutes, no message) ends as one killed there. The judge on that day's
#    own figures, then the whole path LIVE: cat reads a file bigger than its ceiling, a stand-in judge calls it starved.
jugement() { sh -c '. "$1"; for x in "11000000 257 297028" "60000000 30 40000" "100000 30 0" "2900000 30 3001" "3000000 30 3001" "0 30 3000"; do etouffe $x && printf 1 || printf 0; done' _ "$1" 2>/dev/null; }
[ "$(jugement "$racine/coquille/outils/lieux.sh")" = 100100 ] && ok "starved = almost no CPU AND stopped at the ceiling (23/12's figures; busy, idle and both limits)" || ko "starved build judged wrong: $(jugement "$racine/coquille/outils/lieux.sh")"
sed 's/ && \[ "\$3" -gt \$((\$2 \* 100)) \]; }/; }/' "$racine/coquille/outils/lieux.sh" > "$t/lieux-sab.sh"
[ "$(jugement "$t/lieux-sab.sh")" != 100100 ] && ok "starved judge seen red without the ceiling's count" || ko "starved judge BLIND (or sabotage not applied)"
surveilles=$(cd "$racine" && grep -l '^PLAFOND_SURVEILLE=1' coquille/outils/*.sh outils/*.sh | tr '\n' ' ')
[ "$surveilles" = "coquille/outils/compiler.sh coquille/outils/paquet.sh " ] && ok "only builds are watched for starvation, never the install" || ko "watched for starvation: « $surveilles », only the two builds may be (a stopped install = a half installed PC)"
if grep -qi microsoft /proc/version 2>/dev/null && [ "$(id -u)" = 0 ] && [ -d /run/systemd/system ]; then
  # etouffee <lieux.sh> <judge>: the exit code, « S » when it was said, « L » when the job lived on; then a plain failure's code.
  etouffee() { sh -c '. "$1"; eval "etouffe() { $2; }"; ADMIT_CEILING_MB=64 PLAFOND_SURVEILLE=1 PLAFOND_PAS_S=1 PLAFOND_TOURS=1
    s=$(sous_plafond_porte sh -c "timeout 2 tail -f /dev/null; echo LIVED; exit 5"); a=$?; case $s in *STARVED*) a="$a S" ;; esac; case $s in *LIVED*) a="$a L" ;; esac
    sous_plafond_porte sh -c "exit 7"; echo "$a $?"' _ "$1" "$2" 2>/dev/null; }
  l="$racine/coquille/outils/lieux.sh"; e=$(etouffee "$l" true); [ "$e" = "12 S 7" ] && ok "a starved build is stopped, said, and answers the ceiling's code (played live)" || ko "a starved build is not stopped as one: « $e »"
  e=$(etouffee "$l" false); [ "$e" = "5 L 7" ] && ok "a build that is not starved is left alone (played live)" || ko "a healthy build is touched: « $e »"
  sed '/for _sp_p in /d' "$l" > "$t/lieux-sab.sh"
  e=$(etouffee "$t/lieux-sab.sh" true); [ "$e" = "12 S L 7" ] && ok "live starvation guard seen red on a job said stopped but left running" || ko "live starvation guard BLIND (or sabotage not applied): « $e »"
fi
rm -rf "$t"
exit $rouge
