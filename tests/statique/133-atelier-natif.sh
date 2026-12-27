# THE OS MODIFIES ITSELF (operator, 01/12/2026: « I start an agent on the real OS and it improves it live »; « everything
# must work the same »): ONE workshop, the same scripts from Windows (WSL's Arch) and from the OS (native Linux).
# Which system it runs on is decided ONCE, by coquille/outils/lieux.sh (ATELIER=wsl|natif); every other workshop script
# asks lieux.sh, never probes Windows by itself (two detections diverge: one says WSL, the other the OS, and the branch
# nobody tried breaks on the machine where the agent works). Rules:
#  1. No WSL-only token (/mnt/<drive>, wslpath, <name>.exe, /proc/version, microsoft, WSLENV, WSL_DISTRO_NAME,
#     WSL_INTEROP, SYSTEM32) outside lieux.sh in the workshop scripts; typed exceptions only, a dead one is red.
#  2. lieux.sh's two branches, RUN (not read): native = ATELIER natif, EMPTY ZONE_IMAGE (plain tmpfs zone), no
#     PowerShell, Linux forge door, the NATIVE admit (no .exe), no wsl.exe host prefix, chemin_windows refused by name;
#     WSL = ATELIER wsl, PowerShell relay, Windows forge door, empty ZONE_IMAGE too (never R:, guard 12).
#  3. The bench's build call (compiler_coquille) decides by lieux.sh's ATELIER.
# Complements guard 64 (one build door, compiler.ps1 without logic, forge.conf without wsl). Proof on a real native
# kernel: route tests/vm/96-atelier-natif.sh (lieux.sh loaded inside the preview VM).
# couvre: coquille/outils tests/banc.sh tests/banc tests/verifier.sh tests/vm vm_arreter.sh vm_capture.sh vm_copier_theme.sh vm_coquille.sh vm_demarrer.sh vm_emballage.sh vm_run.sh vm_session.sh vm_ssh.sh vm_theme.sh outils/poser-forge.sh forge.conf assay.conf vm_instantane.sh vm_lire_config.sh
# sabotage: a powershell.exe path probed again in the bench ; a /proc/version detection in compiler.sh ; native branch with a ZONE_IMAGE ; native branch saying wsl ; native door through admit.exe ; chemin_windows answering on the OS ; compiler_coquille not asking ATELIER ; a dead exception
. "$(dirname "$0")/commun.sh"
# Typed exceptions: <file> <type> <reason>. Types (closed list): windows-shell = a branch that runs under Git Bash ON
# WINDOWS (the Windows side calling into WSL), never on the OS.
exceptions='tests/banc/avant-commit.sh windows-shell the MINGW branch of the pre-commit starts verifier.sh in WSL'
types='windows-shell'
fichiers() {   # fichiers <root>: the workshop scripts judged by rule 1 (lieux.sh excluded: it IS the OS module)
  for f in "$1"/coquille/outils/*.sh "$1"/tests/banc.sh "$1"/tests/verifier.sh "$1"/tests/banc/*.sh "$1"/tests/banc/assay/*.sh \
    "$1"/tests/vm/*.sh "$1"/vm_*.sh "$1"/outils/poser-forge.sh "$1"/forge.conf "$1"/assay.conf; do
    case $f in */coquille/outils/lieux.sh) ;; *) [ -f "$f" ] && echo "$f" ;; esac
  done
}
liste=$(fichiers "$racine")
# shellcheck disable=SC2086 # file list split on purpose
km=$(memo_cle $liste "$racine/coquille/outils/lieux.sh")
if memo_lire 133-atelier "$km" > /dev/null; then ok "native workshop: kept verdict (same scripts)"; exit 0; fi
jetons() {   # jetons <file>...: « file:line » of a WSL-only token outside comment lines. ONE awk over every file.
  awk '/^[[:space:]]*#/ { next }
    /\/mnt\/[a-z]([\/"[:space:]]|$)|wslpath|[A-Za-z0-9_-]\.exe([^A-Za-z0-9_]|$)|\/proc\/version|WSLENV|WSL_DISTRO_NAME|WSL_INTEROP|SYSTEM32/ \
      || tolower($0) ~ /microsoft/ { print FILENAME ":" FNR }' "$@"
}
hors_exception() {   # stdin « file:line » relative to the root; prints those no typed exception covers
  while IFS=: read -r f l; do
    echo "$exceptions" | awk -v f="$f" '$1 == f { found = 1 } END { exit !found }' || echo "$f:$l"
  done
}
# shellcheck disable=SC2086
d=$(jetons $liste | sed "s|$racine/||" | hors_exception)
[ -z "$d" ] && ok "native workshop: no WSL-only path outside lieux.sh (typed exceptions only)" \
  || ko "WSL-only path outside lieux.sh (the OS would take it; ask lieux.sh: ATELIER, POWERSHELL, chemin_windows, programme_windows): $(echo "$d" | tr '\n' ' ')"
for e in $(echo "$exceptions" | awk '{ print $1 }'); do
  [ -n "$(jetons "$racine/$e")" ] || ko "dead exception: $e"
done
echo "$exceptions" | awk -v t=" $types " 'index(t, " " $2 " ") == 0 { print $1 " " $2 }' | while read -r f ty; do
  echo "ROUGE  exception of an unknown type: $f $ty (types: $types)"; done | grep . && rouge=1
# branche <lieux.sh> <natif|wsl>: lieux.sh RUN with the system forced, under set -u, without HOME, a fake native admit on
# the PATH. Prints ATELIER|ZONE_IMAGE|POWERSHELL set?|PORTE_FORGE|door|host prefix|unit|chemin_windows code.
branche() {
  _b=$(mktemp -d); mkdir -p "$_b/bin"; printf '#!/bin/sh\n' > "$_b/bin/admit"; chmod +x "$_b/bin/admit"
  case $2 in natif) v=false ;; *) v=true ;; esac
  sed -e "s|grep -qi microsoft /proc/version 2>/dev/null|$v|g" -e 's|\[ -d /mnt/r \]|true|g' "$1" > "$_b/lieux.sh"
  env -i PATH="$_b/bin:/usr/bin:/bin" sh -uc ". '$_b/lieux.sh' 2>/dev/null
    p=\$(porte_memoire); case \$p in '$_b/bin/admit') p=native ;; *.exe) p=windows ;; esac
    chemin_windows /x >/dev/null 2>&1; c=\$?
    echo \"\$ATELIER|\$ZONE_IMAGE|\${POWERSHELL:+set}|\$PORTE_FORGE|\$p|\$(hote_linux u)|\$(unite_porte u)|\$c\"" 2>&1
  rm -rf "$_b"
}
juge_lieux() {   # juge_lieux <lieux.sh>: defects, empty = right
  n=$(branche "$1" natif)
  [ "$n" = "natif|||linux|native|||1" ] \
    || echo "native branch is not the plain OS one (expected natif|<no image>|<no PowerShell>|linux|native admit|<no host prefix>|<no unit>|chemin_windows refused, got $n)"
  # The verdict is the LAST line (the echo): on a real Linux the forced WSL branch's wslpath is absent and its
  # « command not found » comes first on the merged output (fake PC bench, 12/12: red on Linux only).
  w=$(branche "$1" wsl | tail -n 1 | cut -d'|' -f1-4)
  [ "$w" = "wsl||set|windows" ] || echo "WSL branch is not the relay one (expected wsl|<no image>|set|windows, got $w)"
}
l="$racine/coquille/outils/lieux.sh"
d=$(juge_lieux "$l")
[ -z "$d" ] && ok "lieux.sh decides the system once: native = tmpfs zone, native admit and forge, no Windows; WSL = relay" || ko "$d"
banc_demande() {   # banc_demande <tests/banc/assay/commun.sh>: the bench's build call asks lieux.sh's ATELIER
  grep -v '^[[:space:]]*#' "$1" | grep -qF 'if [ "$ATELIER" = wsl ]; then "$_ps"' \
    && grep -v '^[[:space:]]*#' "$1" | grep -qF '. "$PWD/coquille/outils/lieux.sh"'
}
banc_demande "$racine/tests/banc/assay/commun.sh" && ok "bench build call decides by lieux.sh's ATELIER" \
  || ko "compiler_coquille (tests/banc/assay/commun.sh) no longer asks lieux.sh's ATELIER: a second detection of the system"
# Sabotages, each on a copy.
t=$(mktemp -d); x=exe   # $x: the sabotage lines below are no finding of guard 126
printf 'compiler_coquille() {\n  _ps="/mnt/c/WINDOWS/System32/WindowsPowerShell/v1.0/powershell.%s"\n}\n' "$x" > "$t/a.sh"
printf 'grep -qi microsoft /proc/version && echo wsl\n' > "$t/b.sh"
s1=$(jetons "$t/a.sh"); s2=$(jetons "$t/b.sh")
sed '/^  ATELIER=natif/,$ s|^  ZONE_IMAGE=$|  ZONE_IMAGE=/var/lib/coquille/zone.img|' "$l" > "$t/l1"; s3=$(juge_lieux "$t/l1")
sed 's/^  ATELIER=natif/  ATELIER=wsl/' "$l" > "$t/l2"; s4=$(juge_lieux "$t/l2")
sed "s|^  porte_memoire() { command -v admit; }|  porte_memoire() { echo /x/admit.$x; }|" "$l" > "$t/l3"; s5=$(juge_lieux "$t/l3")
sed 's|^  chemin_windows() { echo "lieux.sh: no Windows.*|  chemin_windows() { echo "$1"; }|' "$l" > "$t/l4"; s6=$(juge_lieux "$t/l4")
sed 's|if \[ "\$ATELIER" = wsl \]; then|if [ -x "$_ps" ]; then|' "$racine/tests/banc/assay/commun.sh" > "$t/c.sh"
banc_demande "$t/c.sh" && s7= || s7=red
printf 'echo ok\n' > "$t/d.sh"; s8=$(jetons "$t/d.sh")
rm -rf "$t"
[ -n "$s1" ] && [ -n "$s2" ] && [ -n "$s3" ] && [ -n "$s4" ] && [ -n "$s5" ] && [ -n "$s6" ] && [ -n "$s7" ] && [ -z "$s8" ] \
  && ok "guard 133 seen red on its sabotages (powershell probe, /proc/version, ZONE_IMAGE, wsl on the OS, admit.exe, chemin_windows, bench detection, dead exception)" \
  || ko "guard 133 BLIND (powershell ${s1:+red}, /proc/version ${s2:+red}, image ${s3:+red}, atelier ${s4:+red}, admit ${s5:+red}, chemin ${s6:+red}, bench ${s7:+red}, clean file seen as a finding: ${s8:-no})"
[ "$rouge" = 0 ] && memo_garder 133-atelier "$km" vert
exit $rouge
