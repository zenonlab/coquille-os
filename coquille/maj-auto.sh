#!/bin/sh
# Automatic update (OS gap 17/21): run as ROOT by `pkexec /usr/lib/coquille/maj-auto.sh` (polkit action
# fr.coquille.maj-auto), started by `coquille maj-auto` (coquille/src/settings/updates_auto.rs) ONLY after its checks:
# switch on, no pause, a pass due, nothing heavy nor full screen running, Arch news read with no manual intervention
# announced since the last full upgrade, updates available. 🛑 NO argument, nothing read from the caller: the script
# does one fixed thing.
# Order (Settings > Updates promise, "safe and certain" promise of 07/12/2026):
#   1. Hyprland and its libraries HELD (IgnorePkg covers hyprland, hyprutils, aquamarine): otherwise code 7, nothing.
#      They move ONLY through maj-hyprland.sh (guarded: our config checked by the new binary first).
#   2. `pacman -Dk` clean BEFORE (an already broken database is not the update's to judge): otherwise code 8.
#   3. snapper snapshot BEFORE (refused without snapper: never an upgrade without a way back), its number written in
#      /var/lib/coquille/maj-auto-pre (read by maj-auto-retour.sh, the ONLY return target of the automatic path).
#   4. full pacman upgrade (its output to stderr = the journal), snapshot after.
#   5. observations on STANDARD OUTPUT, one `key value` per line (updates::read_observed): `pre N`, `pacman CODE`,
#      `dk CODE`, `failed-before UNIT`, `failed-after UNIT`. The health verdict is decided by `updates::health` (pure,
#      tested), never here: one judge.
#   6. next-boot trial ARMED (/var/lib/coquille/essai = `<pre> 2`): the initramfs hook coquille-essai swaps @ back to
#      that snapshot if two boots in a row do not reach the session (maj-demarrage-ok.sh disarms it).
# 🛑 NEVER a reboot, a kexec or a service restart here (guard tests/statique/132-maj-gardee.sh): kernel, mesa, Hyprland
#    act at the user's next startup.
# Codes read by updates::end_auto: 0 done · 3 no snapper config « root » · 4 snapshot before failed (nothing changed)
# · 5 pacman failed (observations printed, the health check sets the return) · 7 Hyprland not held · 8 -Dk unclean.
set -u
state=/var/lib/coquille
# 1. Held: each name MUST match one IgnorePkg entry (globs allowed by pacman.conf(5); `set -f`: never expanded here).
set -f
held=$(pacman-conf IgnorePkg 2>/dev/null)
for p in hyprland hyprutils aquamarine; do
  hit=no
  for pat in $held; do
    case $p in $pat) hit=yes ;; esac
  done
  if [ "$hit" = no ]; then echo "maj-auto: $p is not held by IgnorePkg (pacman.conf): nothing changed" >&2; exit 7; fi
done
set +f
# 2. Database consistent before.
pacman -Dk >&2 || { echo "maj-auto: pacman -Dk unclean BEFORE the update: nothing changed" >&2; exit 8; }
# 3. Snapshot before.
snapper -c root list >/dev/null 2>&1 || { echo "maj-auto: no snapper config root: nothing changed" >&2; exit 3; }
pre=$(snapper -c root create --type pre --print-number --cleanup-algorithm number --description "coquille: automatic update") \
  || { echo "maj-auto: snapshot before failed: nothing changed" >&2; exit 4; }
case "$pre" in ''|*[!0-9]*) echo "maj-auto: snapshot number unreadable: $pre" >&2; exit 4 ;; esac
mkdir -p "$state"
printf '%s\n' "$pre" > "$state/maj-auto-pre.new" && mv -f "$state/maj-auto-pre.new" "$state/maj-auto-pre"
echo "pre $pre"
systemctl --failed --plain --no-legend 2>/dev/null | awk '{print "failed-before " $1}'
# 4. Upgrade (pacman's output goes to the journal, never into the observations).
pacman -Syu --noconfirm >&2
r=$?
snapper -c root create --type post --pre-number "$pre" --cleanup-algorithm number --description "coquille: automatic update" \
  || echo "maj-auto: snapshot after failed (the one before, $pre, stays)" >&2
# 5. Observations after.
echo "pacman $r"
pacman -Dk >&2
echo "dk $?"
systemctl --failed --plain --no-legend 2>/dev/null | awk '{print "failed-after " $1}'
# 6. Next-boot trial armed: two boots without the session ⇒ back to $pre (initramfs hook coquille-essai).
printf '%s 2\n' "$pre" > "$state/essai.new" && mv -f "$state/essai.new" "$state/essai"
[ "$r" -eq 0 ] || { echo "maj-auto: pacman failed (code $r): snapshot $pre stays" >&2; exit 5; }
exit 0
