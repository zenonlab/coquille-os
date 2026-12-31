#!/bin/sh
# FAST placement of the coquille's PACKAGING in the preview VM (bench): each file that the PKGBUILD's package()
# installs (outside the program) is placed at ITS destination with ITS mode, read in the PKGBUILD by
# `tests/banc/emballage.sh --poses` (single source), then the install= script's `post_upgrade` is played, like pacman.
# 🛑 Why (30/11/2026, operator: « 145 s every time, unacceptable »): the bench rebuilt the WHOLE
#   package (makepkg, optimised program outside the fast workshop: 145 s) as soon as a polkit rule or a script changed,
#   then OVERWROTE that program with the development one (vm_coquille.sh). 145 s for nothing. Here: a few seconds.
# 🛑 VM ONLY. The real machine ALWAYS receives the package (pacman, file database up to date, Arch updates
#   intact); the full package is built for installation and the RAM measurement (compiler.ps1 -Paquet).
# 🛑 MANDATORY: the VM lock (like vm_coquille.sh and tests/vm/lancer.sh).
set -eu
. "$(dirname "$0")/coquille/outils/lieux.sh"   # VERROU_VM and the other bench facts
exec 9>"$VERROU_VM"; flock -w "$ATTENTE_MAX_S" 9 || abandon_verrou VM
ici=$(cd "$(dirname "$0")" && pwd)
. "$ici/coquille/outils/lieux.sh"   # VM_SSH_CONF
c=$ici/coquille
sh "$ici/vm_demarrer.sh" || { echo "ERROR: preview VM not started (vm_demarrer.sh)"; exit 3; }
poses=$(sh "$ici/tests/banc/emballage.sh" --poses "$c/PKGBUILD")
[ -n "$poses" ] || { echo "ERROR: no placement read in the PKGBUILD"; exit 2; }
inst=$(sed -n 's/^install=//p' "$c/PKGBUILD")
# 🛑 A dependency added to depends= MUST reach the VM with the files (16/12/2026: greetd-tuigreet never installed, the
#    welcome screen's text fallback died « greeter exited without creating a session »). Only what pacman -T says is
#    missing is installed: nothing to do = no download. Guard 29.
deps=$(sh "$ici/tests/banc/emballage.sh" --depends "$c/PKGBUILD" | tr '\n' ' ')
[ -n "$deps" ] || { echo "ERROR: no depends= read in the PKGBUILD"; exit 2; }
o="-F $VM_SSH_CONF"
sh "$ici/vm_ssh.sh" 'rm -rf /tmp/emballage && mkdir -p /tmp/emballage'
# shellcheck disable=SC2046
sshpass -p arch scp $o $(echo "$poses" | awk -v c="$c" '{ print c "/" $2 }') ${inst:+"$c/$inst"} arch-apercu:/tmp/emballage/
# scp places each file under its NAME alone: a source outside the folder (`../outils/revenir.sh`) is read there by its name.
cmd=$(echo "$poses" | awk '{ n = split($2, p, "/"); printf "install -Dm%s /tmp/emballage/%s %s || exit 4\n", $1, p[n], $3 }')
# What a session only takes at its start: the plugin, its launcher, the settings, the right to a priority.
session='/usr/lib/coquille/hyprland-gpu-survival.so /usr/lib/coquille/hyprland-lancer.sh /usr/lib/coquille/reprise.sh /etc/security/limits.d/20-coquille.conf'
# One sudo for every file (23/12/2026: 55 sudo, 0.7 s), one reload of systemd after the script (guard 197).
sh "$ici/vm_ssh.sh" "set -e
m=\$(pacman -T $deps || true)
if [ -n \"\$m\" ]; then sudo -n pacman -S --needed --noconfirm \$m >/tmp/emballage-deps.txt 2>&1 || { tail -3 /tmp/emballage-deps.txt; echo \"ERROR: dependencies not installed: \$m\"; exit 5; }; echo \"dependencies installed: \$m\"; fi
k=\$(cat /usr/lib/coquille/pc.lua 2>/dev/null | md5sum)
g=\$(cat $session 2>/dev/null | md5sum)
sudo -n sh -c '$cmd'
${inst:+sudo -n sh -c '. /tmp/emballage/$inst; post_upgrade'}
sudo -n systemctl daemon-reload
export XDG_RUNTIME_DIR=/run/user/1000; systemctl --user daemon-reload
# The live session reads its keyboard in pc.lua: placed or changed after Hyprland started, it is read again.
[ \"\$k\" = \"\$(md5sum < /usr/lib/coquille/pc.lua)\" ] || hyprctl -i 0 reload >/dev/null
# One of these changed ⇒ the session starts again (the plugin only serves the windows opened after it).
if [ \"\$g\" != \"\$(cat $session 2>/dev/null | md5sum)\" ]; then sudo -n systemctl restart getty@tty1; touch /tmp/session-relancee; fi
rm -rf /tmp/emballage
echo \"packaging placed: $(echo "$poses" | wc -l) files\""
if sh "$ici/vm_ssh.sh" 'rm /tmp/session-relancee 2>/dev/null'; then sh "$ici/vm_ssh.sh" "$(cat "$ici/tests/vm_bureau.sh")"; fi
# 🛑 Placed in the bench VM ⇒ its FROZEN state no longer matches it: dropped here (16/12/2026: copies cloned from a
#    state frozen before the placement played the OLD program, bench UNKNOWN « the VM's program differs »). Guard 162.
sh "$ici/vm_instantane.sh" oublier
