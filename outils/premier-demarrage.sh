#!/bin/sh
# FIRST STARTUP of the OS installed by outils/installer.sh: started ONCE by the session startup entry
# (~/.config/autostart/premier-demarrage.desktop), as the user, session open (bus, network, user systemd).
# 1. desktop: poser-bureau.sh (single door, the same as the VM);
# 2. Claude's environment: outils/repliquer.sh --avec-secrets from the Windows home, DISCOVERED (never hard-coded):
#    each NTFS partition is mounted READ-ONLY by udisks until a home that HOLDS this environment is found: `.claude`
#    beside `Desktop/ctxroute-release` (what repliquer.sh rebuilds). 🛑 None (another person's PC, no Windows) = said,
#    and the first startup ENDS: refused there, its entry stayed and an error window opened at every session
#    (23/12/2026, read before the OS goes to other people). Guard 200;
# 3. the startup entry erases itself: this script never runs by itself again;
# 4. a hand-over from Windows waiting (~/.local/state/claude-passage) ⇒ Claude starts on it at once.
# 🛑 NO WINDOW on another person's PC: started bare, the script opens ITS terminal (`--fenetre`) only when there is
#    something to show there (environment found, hand-over waiting); otherwise it works unseen, its lines in the
#    journal. Seen 23/12/2026 on a PC whose firmware holds no key: a full-screen terminal asked a stranger for a
#    password, to write our keys in their PC. Guard 200.
# 🛑 Nothing is written on Windows: read-only mounts (-o ro), unmounted at the end.
set -eu
ici=$(cd "$(dirname "$0")" && pwd); depot=$(cd "$ici/.." && pwd)
passage="${XDG_STATE_HOME:-$HOME/.local/state}/claude-passage"
echo "1/3 bureau"
sh "$depot/poser-bureau.sh" "$depot"

echo "2/3 Claude's environment from Windows (read only)"
trouve=""; montes=""
for dev in $(sh "$ici/disque-gpt.sh" partitions | awk -F'\t' '$3=="ntfs"{print $1}'); do
  point=$(udisksctl mount -b "$dev" -o ro --no-user-interaction 2>/dev/null | sed -n 's/.* at \(.*\)$/\1/p' | sed 's/\.$//')
  [ -n "$point" ] || continue
  montes="$montes $dev"
  for c in "$point"/Users/*/.claude; do
    [ -d "$c" ] && [ -d "$(dirname "$c")/Desktop/ctxroute-release" ] && { trouve=$(dirname "$c"); break 2; }
  done
done
if [ "${1:-}" != --fenetre ] && { [ -n "$trouve" ] || [ -f "$passage" ]; }; then
  for dev in $montes; do udisksctl unmount -b "$dev" --no-user-interaction >/dev/null 2>&1 || true; done
  exec foot sh "$ici/premier-demarrage.sh" --fenetre
fi
if [ -n "$trouve" ]; then
  nom=$(basename "$trouve")
  echo "  Windows home found: $trouve"
  sh "$ici/repliquer.sh" --avec-secrets "$trouve" "C:/Users/$nom" "D:/Screenshots=$HOME/Captures"
else echo "  none on this PC: nothing to bring over"; fi
for dev in $montes; do udisksctl unmount -b "$dev" --no-user-interaction >/dev/null 2>&1 || true; done

echo "Secure Boot: our keys + Microsoft's (Windows and graphics cards stay valid)"
# Only the operator's PC (environment found) in « Setup Mode » (set once by them in the BIOS): another person's
# firmware is never written, a PC without keys checks nothing and starts as it is. 🛑 NEVER --yolo: sbctl refuses if it sees a
# risk (Option ROM) and says « could brick devices ». Outside Setup Mode: nothing is forced, the steps to follow are shown.
# Default way since 02/12 (operator: never the BIOS): shim signed by Microsoft, our key enrolled by MokManager at the
# 1st startup (outils/poser-shim.sh) ⇒ outside Setup Mode there is NOTHING to do, and nothing sends back to the BIOS.
# Secure Boot OFF (a PC installed from the USB key starts that way): nothing is checked, so nothing to enrol. The
# firmware's own variable says it: 4 bytes of attributes, then 1 = on, 0 = off (UEFI specification, section 3.3).
efivars=${EFIVARS:-/sys/firmware/efi/efivars}
if [ -n "$trouve" ] && sbctl status 2>/dev/null | grep -i 'setup mode' | grep -qi enabled; then sudo sbctl enroll-keys -m
elif [ "$(od -An -tu1 -j4 -N1 "$efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c" 2>/dev/null | tr -d ' ')" = 0 ]; then echo "  Secure Boot is off on this PC: nothing to do"
elif ls "$efivars/" 2>/dev/null | grep -q '^MokListRT-'; then echo "  Secure Boot on through shim: key enrolled, nothing to do"
else echo "  Secure Boot: Linux's key not enrolled yet. At the next Linux startup, the blue MokManager screen offers it (guide on the Windows Desktop)"; fi

echo "3/3 done: this step will not run again"
rm -f "$HOME/.config/autostart/premier-demarrage.desktop"
# Hand-over from Windows waiting (outils/passage-linux.sh)? Claude starts on the goal NOW, in this window: the
# startup entry placed by repliquer.sh only fires from the next session on.
[ -f "$passage" ] && exec sh "$ici/claude-demarrage.sh"
if [ -n "$trouve" ]; then echo "READY. Close this window: Claude will open by itself at each startup."
else echo "READY."; fi
