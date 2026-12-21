#!/bin/sh
# The SESSION was reached: the next-boot trial of the automatic update is DISARMED (our replacement of systemd's
# systemd-bless-boot, systemd.io AUTOMATIC_BOOT_ASSESSMENT read 08/12/2026: GRUB on btrfs keeps no counter, the
# initramfs hook coquille-essai counts). Run as ROOT by `pkexec /usr/lib/coquille/maj-demarrage-ok.sh` from
# coquille.service's ExecStartPost (Type=dbus: the coquille's name is on the bus, Hyprland runs it: the session is
# there). Polkit action fr.coquille.maj-demarrage-ok: wheel YES, everybody else NO without a prompt (never a password
# window at login). 🛑 NO argument; it only removes the trial file, nothing else (no reboot, guard 132).
set -u
f=/var/lib/coquille/essai
[ -e "$f" ] || exit 0
rm -f "$f" && echo "maj-demarrage-ok: session reached after the update, next-boot trial disarmed"
