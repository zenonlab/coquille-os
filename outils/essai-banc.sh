#!/bin/sh
# OS PARITY in the started fake PC (placed by `essai-disque.sh banc`, started by essai-banc.service at startup):
# user's graphical session OPEN, arch-config repository CLONED (git bundle placed next to it), the repository's node tools
# installed (QEMU's network), then the bench's static checks (tests/verifier.sh) as under WSL (root). Each verdict goes out on the serial console:
# « BANC-OS vert|ROUGE <fact> », then « BANC-OS FIN <code> », read by the host. Never on the real machine.
# remade-when: by outils/essai-disque.sh
u=${1:?utilisateur}; d=/home/$u/arch-config
# 🛑 First line BEFORE any wait (03/12: 7 min without a line on the console, service started or not: undecidable).
echo "BANC-OS start ($(date '+%H:%M:%S %Z'), $(uptime -p))"
# 🛑 A red says its cause: the last 3 lines its command wrote follow the label (20/12/2026: « a job admitted by this
#    system's memory door » red with no word, unmeasurable once the fake PC was gone). Output of a green kept as before.
v() { _vo=$(eval "$2" 2>&1); _vc=$?; [ -z "$_vo" ] || printf '%s\n' "$_vo"
  if [ "$_vc" -eq 0 ]; then echo "BANC-OS vert  $1"; else echo "BANC-OS ROUGE $1 (code $_vc: $(printf '%s' "$_vo" | tail -n 3 | tr '\n' ' ' | cut -c1-400))"; fi; }
# The REAL welcome screen (greeter account running `coquille accueil`), 180 s at most; the host types the password
# (`essai-disque.sh connecter`) only after this line. 🛑 Never a session opened by the bench itself (12/12: the fake
# PC wrote `start-hyprland`, the real PC died on the session the welcome screen chose; guard 92).
# 🛑 READY = the welcome window HOLDS THE KEYBOARD (Hyprland's activewindow, the authority on where keys go), never the
#    process alone: 17/12/2026 the password was typed while the window was not yet focused, keys lost, AUTH_ERR, no
#    session for an hour (same password accepted on tty2, then by the welcome screen once focused). Guard 92.
accueil_actif() {
  _g=$(id -u greeter 2>/dev/null) || return 1
  _s=$(ls "/run/user/$_g/hypr" 2>/dev/null | head -1); [ -n "$_s" ] || return 1
  env XDG_RUNTIME_DIR="/run/user/$_g" HYPRLAND_INSTANCE_SIGNATURE="$_s" hyprctl activewindow 2>/dev/null | grep -q 'class: coquille-accueil$'
}
i=0; until pgrep -u greeter -x coquille >/dev/null && accueil_actif; do i=$((i+1)); [ $i -ge 180 ] && break; sleep 1; done
if pgrep -u greeter -x coquille >/dev/null && accueil_actif; then echo "BANC-OS greeter ready (${i} s)"; else echo "BANC-OS ROUGE welcome screen never shown ($(systemctl is-active greetd) greetd)"; fi
# Session opened by the welcome screen once the password is typed, WAITED FOR until logind says `active`, 120 s at most
# (12/12: listed while still « opening », judged at once: false red; the state is logind's, never a delay).
actif() { s=$(loginctl list-sessions --no-legend | awk -v u="$u" '$3==u{print $1; exit}'); [ -n "$s" ] && [ "$(loginctl show-session "$s" -p State --value)" = active ]; }
# Polled every 0.05 s (not 1 s): the desktop time below starts from Hyprland's start, a late look only lengthens it.
i=0; until actif; do i=$((i+1)); [ $i -ge 2400 ] && break; sleep 0.05; done
echo "BANC-OS welcome screen said: $(journalctl -b --no-pager -o cat -g 'greeter: (authentication|session|no session)' | tail -3 | tr '\n' ' ')"
s=$(loginctl list-sessions --no-legend | awk -v u="$u" '$3==u{print $1; exit}')
v "session of $u open ($(loginctl show-session "$s" -p Type -p State --value 2>/dev/null | tr '\n' ' '))" \
  "[ -n \"$s\" ] && [ \"\$(loginctl show-session $s -p State --value)\" = active ]"
# Hyprland WAITED FOR (03/12: judged 0.3 s after the session opened, before it started: false red), 60 s at most.
i=0; until pgrep -u "$u" -x Hyprland >/dev/null; do i=$((i+1)); [ $i -ge 1200 ] && break; sleep 0.05; done
v "Hyprland started in the session ($((i / 20)) s)" "pgrep -u $u -x Hyprland >/dev/null"
# FULL desktop (bar AND dock placed, Hyprland's own list) timed from the new Hyprland's start, read by the KERNEL
# (/proc/<pid>/stat), on the RELEASE program: the VM's route 54 runs the development program with coverage counters,
# whose start is not the user's (a-faire « Start WITHOUT a visible jump »). Polled every 0.05 s, 30 s at most; a late
# look only makes the time LONGER (never a false green).
uid=$(id -u "$u")
hc() { runuser -u "$u" -- env XDG_RUNTIME_DIR="/run/user/$uid" HYPRLAND_INSTANCE_SIGNATURE="$(ls "/run/user/$uid/hypr" 2>/dev/null | head -1)" hyprctl layers 2>/dev/null; }
# 🛑 The COMPOSITOR's pid is ASKED to Hyprland (`hyprctl instances`, its own record of each running instance), never
#    guessed from the process list: Hyprland forks children (exec-once, exec) that carry its name until their exec,
#    and a double fork hands them to systemd --user. 17/12/2026, fake PC: « restarted (pid 973 then 971) » with
#    `pgrep -n`, then « (918 then 939) » with « the newest whose parent is not a Hyprland ». Same as
#    hyprland_compositeur of tests/vm/commun.sh; guard 167.
compositeur() {
  runuser -u "$1" -- env XDG_RUNTIME_DIR="/run/user/$(id -u "$1")" hyprctl instances 2>/dev/null | sed -n 's/^[[:space:]]*pid: *//p' | tail -1
}
hp0=$(compositeur "$u")
i=0; until hc | grep -q "namespace: coquille-barre," && hc | grep -q "namespace: coquille-dock,"; do i=$((i+1)); [ $i -ge 600 ] && break; sleep 0.05; done
# 🛑 The Hyprland timed is the one that SHOWS the layers, read AFTER they appeared (17/12/2026, fake PC: the pid read
# before the wait was gone, its start read empty, and the « 11,610 ms » were the time since the KERNEL started). A start
# that cannot be read is a NAMED red, never a number computed from nothing; a Hyprland restarted meanwhile is named.
hp=$(compositeur "$u")
[ -n "$hp" ] || echo "BANC-OS ROUGE full desktop not timed: no Hyprland of $u (no session)"
[ -n "$hp0" ] && [ -n "$hp" ] && [ "$hp0" != "$hp" ] && echo "BANC-OS ROUGE Hyprland of $u restarted while the desktop was awaited (pid $hp0 then $hp)"
hs=; [ -n "$hp" ] && hs=$(cut -d' ' -f22 "/proc/$hp/stat" 2>/dev/null)
[ -n "$hp" ] && [ -z "$hs" ] && echo "BANC-OS ROUGE full desktop not timed: start of Hyprland $hp unreadable (/proc/$hp/stat)"
[ -n "$hs" ] && b=$(awk -v t="$hs" -v hz="$(getconf CLK_TCK)" '{printf "%d", ($1 - t / hz) * 1000}' /proc/uptime)
[ -n "$hs" ] && v "full desktop (bar + dock) $b ms after Hyprland started, 1,000 at most (release program)" "[ $i -lt 600 ] && [ $b -le 1000 ]"
# The desktop itself: the coquille (bar, dock) of the user, its service ACTIVE, AWAITED at its authority (systemd) 60 s
# at most: 17/12/2026, read once right after pgrep while the unit was still « activating » (it turns active when it
# takes its D-Bus name) = a false red at 0 s. A desktop that starts then dies is no desktop: never active = red.
ca() { runuser -u "$u" -- env XDG_RUNTIME_DIR="/run/user/$uid" systemctl --user is-active -q coquille.service; }
i=0; until pgrep -u "$u" -x coquille >/dev/null && ca; do i=$((i+1)); [ $i -ge 60 ] && break; sleep 1; done
v "coquille (bar, dock) running for $u, its service active (${i} s)" "pgrep -u $u -x coquille >/dev/null && runuser -u $u -- env XDG_RUNTIME_DIR=/run/user/\$(id -u $u) systemctl --user is-active -q coquille.service"
rm -rf "$d"
v "repository cloned" "runuser -u $u -- git clone -q /home/$u/arch-config.bundle $d"
cd "$d" || { echo "BANC-OS FIN 1"; exit 1; }
# Updates of the coquille reach the installed system (11/12, real disk: both missing, added by hand): the [coquille]
# block read by pacman AND the project's key trusted in ITS keyring (fingerprint read from the cloned repository).
fpr=$(gpg --show-keys --with-colons "$d/outils/coquille-depot.asc" 2>/dev/null | awk -F: '$1=="fpr"{print $10; exit}')
v "coquille repository known to pacman ([coquille] in pacman.conf)" "pacman-conf --repo-list | grep -qx coquille"
v "project key ${fpr:-unreadable} in the installed keyring" "[ -n \"$fpr\" ] && pacman-key --list-keys \"$fpr\" >/dev/null 2>&1"
v "GRUB's signer updated by the package (/usr/local/bin/grub-signer -> /usr/lib/coquille/grub-signer.sh)" \
  "[ \"\$(readlink /usr/local/bin/grub-signer)\" = /usr/lib/coquille/grub-signer.sh ]"
# A burst of writes in /boot, as an update makes (28/12/2026: refused at the 6th start in 10 s, /boot watched no more).
i=0
while [ $i -lt 12 ]; do
  i=$((i+1)); echo $i > /boot/grub/essai-rafale; n=0
  until [ /boot/grub/essai-rafale.sig -nt /boot/grub/essai-rafale ] || [ $n -ge 50 ]; do n=$((n+1)); sleep 0.1; done
done
v "GRUB's signer still watching after 12 writes in a row in /boot, the last one signed" \
  "[ /boot/grub/essai-rafale.sig -nt /boot/grub/essai-rafale ] && systemctl is-active -q grub-signer.path"
rm -f /boot/grub/essai-rafale /boot/grub/essai-rafale.sig
v "Windows' Wi-Fi networks carried (keyfiles root 600, when the PC had some)" \
  "[ -z \"\$(find /etc/NetworkManager/system-connections -name '*.nmconnection' ! -perm 600 2>/dev/null)\" ]"
# NEXT-BOOT TRIAL (armed by `essai-disque.sh retour`, mark present only in snapshot 999): the initramfs hook swapped @
# for that snapshot BEFORE mounting, so the witness written after it is gone and the hook said so in this boot.
if [ -e /var/lib/coquille/essai-attendu ]; then
  # A red here names its state (17/12/2026, pass 4: red with no detail, cause found only by reading `retour`).
  v "next-boot trial: two boots without the session ⇒ back to the snapshot taken before (initramfs hook; returned: witness $([ -e /var/lib/coquille/temoin-apres-maj ] && echo present || echo gone), essai=$(cat /var/lib/coquille/essai 2>/dev/null || echo absent), hook said: $(journalctl -b --no-pager -o cat 2>/dev/null | grep 'coquille-essai' | tr '\n' ' ' | cut -c1-1200))" \
    "[ ! -e /var/lib/coquille/temoin-apres-maj ] && [ ! -e /var/lib/coquille/essai ] && journalctl -b --no-pager -o cat | grep -q 'coquille-essai: the session was not reached after the update: back to snapshot 999'"
elif [ -e /var/lib/coquille/temoin-apres-maj ]; then
  # 🛑 ARMED (the witness is written by `retour` only, after the snapshot) yet still on @: the hook did NOT return.
  # A false green before 17/12/2026 (« declared: not armed »). Its state and ALL this boot's hook lines are shown
  # (17/12/2026: the last two only, « no trial armed », hid whatever an earlier run of the hook said).
  v "next-boot trial: two boots without the session ⇒ back to the snapshot taken before (initramfs hook; armed: essai=$(cat /var/lib/coquille/essai 2>/dev/null || echo absent), hook said: $(journalctl -b --no-pager -o cat 2>/dev/null | grep 'coquille-essai' | tr '\n' ' ' | cut -c1-1200), $(grep '^HOOKS' /etc/mkinitcpio.conf | cut -c1-160), hook files in the image: $(lsinitcpio /boot/initramfs-linux.img 2>/dev/null | grep -c essai))" "false"
else echo "BANC-OS declared next-boot trial: not armed (essai-disque.sh retour)"; fi
# MEMORY DOOR ON THE REAL ARCH (a-faire.txt, judged by tout-verifier.sh): the door poser-forge.sh placed answers, a
# job really goes through it by the bench's ONE door (lancer_par_porte, its unit's end read in the journal: --collect
# leaves no Result to ask), and the idle evicter is armed and one pass of it (oneshot: start waits for its end) is 0.
v "memory door of this system answers (admit status)" "admit status >/dev/null"
v "a job admitted by this system's memory door (lancer_par_porte, 64 MB, 1 core)" "(. coquille/outils/lieux.sh && lancer_par_porte banc-os-porte 'BANC-OS door' 64 1 true) && i=0 && until ! systemctl is-active -q banc-os-porte.service || [ \$i -ge 100 ]; do sleep 0.1; i=\$((i + 1)); done && journalctl --sync && journalctl -u banc-os-porte.service -o cat | grep -q 'Deactivated successfully' || { journalctl -u banc-os-porte.service -o cat | tail -n 3; false; }"
v "forge-evict-idle.timer active (zenonlab-outils, outils/poser-forge.sh)" "systemctl is-active -q forge-evict-idle.timer"
v "one pass of forge-evict-idle.service exits 0" "systemctl start forge-evict-idle.service"
# TOOLS AS PACKAGES (20/12/2026, judged by tout-verifier.sh): the installed Arch runs forge, stack, assay and admit from
# the signed zenonlab-outils package (updated by pacman like the coquille), none from an old copy in /usr/local/bin.
v "tools shipped by the signed package (zenonlab-outils: forge, stack, assay, admit from /usr/lib/zenonlab)" "pacman -Q zenonlab-outils && _r=0 && for _t in forge stack assay admit; do [ \"\$(readlink -f \"\$(command -v \$_t)\")\" = /usr/lib/zenonlab/bin/\$_t ] || { echo \"\$_t: \$(command -v \$_t)\"; _r=1; }; done && [ \$_r = 0 ]"
v "guard tools installed (tests/outils/installer.sh)" "sh tests/outils/installer.sh >/tmp/outils.log 2>&1 || { tail -5 /tmp/outils.log; false; }"
# The bench's static checks (ALL the checks, sabotages replayed). The Rust part of banc.sh, on a new clone, recompiles
# the whole coquille: MEASURED on 02/12, it does not fit here (targets 3.85 GB + tmpfs zone > the VM's 2 GB, WSL
# capped at 12 GB since 13/12) ⇒ DECLARED, proven at the first real startup on E:. Never a mark
# .git/banc/rust set by hand to skip it (false green).
sh tests/verifier.sh >/tmp/banc-os.log 2>&1; code=$?
grep -aE 'ROUGE|TOUT VERT|checks' /tmp/banc-os.log | tail -40
echo "BANC-OS declared Rust: not played here (memory), proven at the first real startup on E:"
echo "BANC-OS FIN $code"
