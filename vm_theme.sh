#!/bin/sh
# In the VM: installs the full desktop from /tmp/theme. The package list comes from paquets.txt (SINGLE SOURCE),
# the files are placed where they belong, the config is checked, then the session is restarted.
set -e
T=/tmp/theme
# Time per stage, read by tests/banc/assay/bureau.sh: a SLOW bureau names the stage that grew (05/12: 17.8 s cold
# right after the VM boot, 2.8 s warm; the cold cause was not measurable without a reboot). Guard 68.
_t=$(date +%s%N)
poste() { _n=$(date +%s%N); echo "poste $1 $(( (_n - _t) / 1000000 ))"; _t=$_n; }
# 🛑 VM ONLY: repositories FROZEN on Arch's official archive at a fixed date. Route 41 (updates) there
# makes ONE known update; with the mirror of the day, the list would change every day (never reproducible).
# New package missing from the archive ⇒ move ARCHIVE forward (and check the version expected by route 41).
ARCHIVE=2026/11/29
# 🛑 ORPHAN pacman lock removed: only if NO pacman is running (exact observation, pacman's doc: « if
# you're sure a package manager is not already running, you can remove db.lck »). Paid on 30/11: route cut in the
# middle of an installation, db.lck left, this script exited with a MUTE code 1 (pacman refused, output thrown away). Same line in
# tests/vm/commun.sh; guard tests/statique/57-pacman-verrou.sh.
pgrep -x pacman >/dev/null || sudo -n rm -f /var/lib/pacman/db.lck
grep -q "archive.archlinux.org/repos/$ARCHIVE/" /etc/pacman.d/mirrorlist || {
  echo arch | sudo -S sh -c "echo 'Server = https://archive.archlinux.org/repos/$ARCHIVE/\$repo/os/\$arch' > /etc/pacman.d/mirrorlist"
  echo arch | sudo -S pacman -Syyuu --noconfirm >/dev/null 2>&1
}
# 🛑 INCONSISTENT ARCHIVE (measured on 04/12): the database of 29/11 describes aml-1.0.0-1 rebuilt in May 2026 (15,630 bytes),
# but the archive serves under the SAME name the file from August 2025 (15,295) ⇒ « signature invalid », wayvnc never installed.
# A refused file (pacman erases it, --noconfirm) is fetched again from the official mirrors of the day, then pacman checks
# its signature again against the frozen DATABASE: nothing gets in without a matching signature. Never a lowered `SigLevel`.
# 🛑 The fetch is RETRIED, on two mirrors, written aside then moved (never half a file), and three rounds are allowed: a new
# disk always meets this package, and one silent failed fetch lost a whole GitHub run (51087187302, 22/12/2026: « invalid or
# corrupted package », no package named). A refusal NAMES its files. Guard 57 EXECUTES this block.
_pkg=/var/cache/pacman/pkg
# Asked first (one `pacman -Qq`, 28 ms cold): `pacman -S --needed` reads every repository to say « nothing to do » (1.9 s right
# after a VM boot, 23/12/2026, pass 1798005618 RED). A name not listed as is (a group, a package not there) = the real call.
# Same result: the archive is frozen, and moving ARCHIVE upgrades everything above (`-Syyuu`). Guard 57.
manquants() { { grep -vE '^\s*(#|$|-)' $T/paquets.txt; echo ---; pacman -Qq; } | awk '$0 == "---" { i = 1; next } !i { for (k = 1; k <= NF; k++) w[$k]; next } { delete w[$0] } END { for (p in w) print p }'; }
pacman_s() { [ -n "$(manquants)" ] || return 0; echo arch | sudo -S pacman -S --noconfirm --needed $(grep -vE '^\s*(#|$|-)' $T/paquets.txt) >/tmp/vm-theme-pacman.txt 2>&1; }
refuses() { sed -n "s|^:: File $_pkg/\([^ /]*\) is corrupted.*|\1|p" /tmp/vm-theme-pacman.txt | sort -u; }
reprendre() {   # reprendre <package file>: placed in pacman's cache from an official mirror, or its failure said
  for _m in https://geo.mirror.pkgbuild.com https://fastly.mirror.pkgbuild.com; do for _r in extra core; do
    curl -sf --retry 3 --retry-all-errors --retry-delay 1 -o "/tmp/reprise-$1" "$_m/$_r/os/x86_64/$1" \
      && echo arch | sudo -S mv "/tmp/reprise-$1" "$_pkg/$1" && return 0
  done; done
  echo "$1: not served by the official mirrors (replaced by a newer version? then move ARCHIVE forward)"
}
_essais=0
until pacman_s; do
  _essais=$((_essais + 1)); _f=$(refuses)
  if [ -z "$_f" ] || [ "$_essais" -gt 3 ]; then
    echo "ERROR: pacman -S refused (try $_essais): $(grep -iE 'error|erreur' /tmp/vm-theme-pacman.txt | tail -2 | tr '\n' ' ')$(sed -n 's/^:: File .*\/\([^ ]* is corrupted.*\)/\1/p' /tmp/vm-theme-pacman.txt | tr '\n' ' ')"; exit 1
  fi
  for f in $_f; do reprendre "$f"; done
done
poste paquets
# The packages the VM routes install (tests/donnees/paquets-essai.txt, the only list), placed HERE with retries, never
# fetched by a route: on 23/12/2026 (GitHub run 51283704887) one failed fetch of the archive made route 41 red for the
# OS. `.liste` holds what is placed: same archive and same list = nothing asked, nothing read. Guard 149 EXECUTES this.
_res=/var/lib/banc-paquets
_voulu="$ARCHIVE $(grep -v '^#' $T/paquets-essai.txt | tr '\n' ' ')"
essai_pris() {   # essai_pris <name|URL>: in the reserve, or its failure in /tmp/vm-theme-essai.txt
  case $1 in
    http*) [ -f "$_res/${1##*/}" ] || { curl -sSf --connect-timeout 10 -o /tmp/essai-paquet "$1" 2>/tmp/vm-theme-essai.txt && echo arch | sudo -S mv /tmp/essai-paquet "$_res/${1##*/}"; } ;;
    *) echo arch | sudo -S pacman -Sw --noconfirm --cachedir "$_res" "$1" >/tmp/vm-theme-essai.txt 2>&1 ;;
  esac
}
[ "$(cat "$_res/.liste" 2>/dev/null)" = "$_voulu" ] || {
  echo arch | sudo -S mkdir -p "$_res"
  for p in $(grep -v '^#' $T/paquets-essai.txt); do
    _n=1; until essai_pris "$p"; do
      _n=$((_n + 1)); [ "$_n" -le 5 ] || { echo "ERROR: test package $p not fetched in 5 tries: $(tail -n 1 /tmp/vm-theme-essai.txt)"; exit 1; }
    done
  done
  echo "$_voulu" > /tmp/essai-liste; echo arch | sudo -S mv /tmp/essai-liste "$_res/.liste"
}
poste reserve
# Packages REPLACED by the coquille (« -package » lines of paquets.txt): uninstalled if present (mako installed = the
# coquille leaves the notification server to mako; a 2nd bar, a 2nd dock).
# ⚠️ `; true` MANDATORY: pacman -Qq of a missing package returns 1, and under `set -e` the assignment stopped the script
# SILENTLY (seen on 28/11: nothing installed any more once the packages were removed).
# ONE pacman for the whole list (08/12/2026, measured cold: one `pacman -Qq <p>` per « -package » line = 16
# processes, 1,168 ms; a single `pacman -Qq` 28 ms): installed names filtered by the removed ones.
retires=$({ grep -E '^-[a-z0-9-]+$' $T/paquets.txt | cut -c2-; echo ---; pacman -Qq; } | awk '$0 == "---" { i = 1; next } !i { w[$0]; next } $0 in w'; true)
[ -z "$retires" ] || echo arch | sudo -S pacman -Rns --noconfirm $retires >/dev/null 2>&1 || echo arch | sudo -S pacman -R --noconfirm $retires >/dev/null
# Coquille (bar, dock, launcher, notifications, gauge, settings: user service): installed from the SIGNED
# REPOSITORY, through the SAME path as the installed system (outils/installer.sh): copy of D: ($T/depot, placed by
# vm_copier_theme.sh) mounted READ-ONLY at the installed system's mount point, local copy refreshed by
# depot-local.sh (the package's script), pacman on the copy with SigLevel = Required (block from `depot-paquets.sh conf`,
# $T/depot.conf). Never `pacman -U` of a file (no signature checked). Guard 74.
. $T/lieux.sh
fpr=$(gpg --show-keys --with-colons $T/coquille-depot.asc 2>/dev/null | awk -F: '$1=="fpr"{print $10; exit}')
pacman-key --list-keys "$fpr" >/dev/null 2>&1 || { echo arch | sudo -S pacman-key --add $T/coquille-depot.asc >/dev/null 2>&1
  echo arch | sudo -S pacman-key --lsign-key "$fpr" >/dev/null 2>&1; }
grep -qxF "$(grep '^Server' $T/depot.conf)" /etc/pacman.conf || echo arch | sudo -S sh -c "cat $T/depot.conf >> /etc/pacman.conf"
# Hyprland and its family HELD exactly like the installed system (outils/installer.sh, SAME line, guard 132):
# coquille/maj-auto.sh refuses to run otherwise (code 7). An explicit `pacman -S` of a held package still installs it.
grep -qxF 'IgnorePkg = hyprland hypr* aquamarine xdg-desktop-portal-hyprland' /etc/pacman.conf \
  || echo arch | sudo -S sed -i 's/^#\?IgnorePkg *=.*/IgnorePkg = hyprland hypr* aquamarine xdg-desktop-portal-hyprland/' /etc/pacman.conf
d="$MONTAGE_PAQUETS/$DEPOT_NOM"
! mountpoint -q "$d" || echo arch | sudo -S umount "$d"
echo arch | sudo -S sh -c "mkdir -p '$d' && mount --bind -o ro $T/depot '$d' && sh $T/depot-local.sh '$d' '$DEPOT_LOCAL'" >/dev/null
# 🛑 Package files ALREADY placed without an owner by vm_emballage.sh (fast bench placement, outside pacman): pacman
# refused (« exists in filesystem », 01/12, 5 polkit rules). We overwrite EXACTLY those (present AND without an
# owner), never a file of another package. Guard: tests/statique/63-emballage-pacman.sh.
pkg=$(ls $T/depot/coquille-*.pkg.tar.zst | sort -V | tail -1)
# ONE single pacman call (« bureau » budget: one loop per file cost 5.0 s, measured on 01/12).
presents=$(pacman -Qlpq "$pkg" | while read -r f; do [ -f "$f" ] && echo "$f"; done; true)
orphelins=$([ -n "$presents" ] && LC_ALL=C pacman -Qoq $presents 2>&1 >/dev/null | sed -n 's/^error: No package owns /--overwrite /p' | tr '\n' ' '; true)
# 🛑 `--needed` MANDATORY: without it, pacman REINSTALLS the already up-to-date package at each desktop step (2.6 s out of 4.6, measured
# on 02/12: SLOW desktop 7.2 s / 5). The bench places program and packaging again after this script anyway. Guard 63.
avant=$(pacman -Q coquille 2>/dev/null; true)
# 🛑 Sync ONLY the local [coquille] repository (measured 2026-12-05: a plain `-Sy` also refreshed core/extra over the
# Internet, 0.24 s up to date, 2.3 s when a mirror had changed: bureau RED over its 5 s budget). Its own config holds
# that single block ($T/depot.conf). The install reads it too, in the SAME call (measured 24/12/2026: 665 ms against 1,258
# with the normal config, which loads the 15,295 packages of core/extra to place one of ours: bureau 5,061 ms for 5,000);
# a dependency not installed yet is not in that block: only then the normal config, which says its own error. Guard 63.
printf '[options]\nArchitecture = auto\n' | cat - $T/depot.conf > /tmp/pacman-coquille.conf
# SNAP_PAC_SKIP=y (snap-pac's own switch): no system snapshot before THIS placement, 1,028 ms of a 3,462 ms install (measured
# 23/12/2026, pacman --debug). Bench VM only; the snapshots themselves are proven by routes 41 and 42. Guard 63.
echo arch | sudo -S env SNAP_PAC_SKIP=y pacman --config /tmp/pacman-coquille.conf -Sy --needed --noconfirm $orphelins coquille >/dev/null 2>&1 \
  || echo arch | sudo -S env SNAP_PAC_SKIP=y pacman -S --needed --noconfirm $orphelins coquille >/dev/null
# Line READ by tests/banc.sh: only a package really (re)installed overwrites the development program and packaging.
[ "$(pacman -Q coquille 2>/dev/null)" = "$avant" ] || echo paquet-coquille-change
poste coquille
systemctl --user daemon-reload
# Administrator as on a real Arch installation (user in wheel): otherwise polkit only offers root,
# locked, and NO password goes through (29/11/2026, route 40 red).
id -nG | grep -qw wheel || echo arch | sudo -S usermod -aG wheel arch
grep -q '^fr_FR.UTF-8' /etc/locale.gen || { echo arch | sudo -S sh -c "echo 'fr_FR.UTF-8 UTF-8' >> /etc/locale.gen && locale-gen >/dev/null"; }
# System language: the VM stands for the operator's machine, French (on a real install outils/installer.sh writes it
# from the PC's language; hyprland.lua never sets it). Changed here ⇒ the running session's services get it at once;
# Hyprland itself reads it at its next start (the bench reboots the VM every 2 h 30).
[ "$(cat /etc/locale.conf 2>/dev/null)" = "LANG=fr_FR.UTF-8" ] || {
  echo arch | sudo -S sh -c 'echo LANG=fr_FR.UTF-8 > /etc/locale.conf'; systemctl --user set-environment LANG=fr_FR.UTF-8; }
# Its keyboard too (what installer.sh writes from the PC's: the routes type on a French keyboard); read by coquille/pc.lua.
grep -qx 'XKBLAYOUT=fr' /etc/vconsole.conf 2>/dev/null || {
  echo arch | sudo -S sh -c "printf 'KEYMAP=fr\\nXKBLAYOUT=fr\\n' > /etc/vconsole.conf"; hyprctl -i 0 reload >/dev/null 2>&1 || true; }
# Sound: PipeWire sockets enabled by the package but not started in the ALREADY open session (measured 28/11); a real login starts them by itself.
systemctl --user start pipewire.socket pipewire-pulse.socket
# 🛑 VM ONLY (no sound card in arch-apercu): a PipeWire « null » output (documented module
# support.null-audio-sink) so that the gauge, the bar and Settings have a volume to show and change, and a
# virtual microphone (Audio/Source/Virtual) for dictation.
# Never on the real machine: vm_theme.sh is not run there.
# Placed and PipeWire restarted ONLY when the CONTENT differs (as the stages below): restarting PipeWire and
# WirePlumber at each deployment cost the bureau step for nothing (systeme 3.4 s cold, 08/12).
mkdir -p ~/.config/pipewire/pipewire.conf.d
cat > /tmp/sortie-vm.conf <<'FIN'
context.objects = [
  { factory = adapter args = { factory.name = support.null-audio-sink node.name = "sortie-vm" node.description = "Speakers (VM)" media.class = Audio/Sink audio.position = [ FL FR ] } }
  # VIRTUAL microphone (dictation, Super+H): the VM routes (tests/vm) play a real sentence into it (pw-play not linked, then pw-link).
  { factory = adapter args = { factory.name = support.null-audio-sink node.name = "micro-vm" node.description = "Micro (VM)" media.class = Audio/Source/Virtual audio.position = [ MONO ] } }
]
FIN
if ! cmp -s /tmp/sortie-vm.conf ~/.config/pipewire/pipewire.conf.d/sortie-vm.conf; then
  mv /tmp/sortie-vm.conf ~/.config/pipewire/pipewire.conf.d/sortie-vm.conf
  systemctl --user restart pipewire.service wireplumber.service 2>/dev/null || true
else
  rm -f /tmp/sortie-vm.conf
fi
poste systeme
# 🛑 VM ONLY: system journal IN MEMORY, 64 MB at most. Measured on 03/12: journald 154 MB written in 9 min of
# bench (audit noise from sudo and SSH: the bench itself), 970 MB kept, on the VM's disk = a file on D:.
# 🛑 NEVER `Storage=volatile`: journald.conf(5), SplitMode= « only available for persistent storage » ⇒ no more
#    per-user journal, `journalctl --user` blind, ALL the routes that read the coquille RED (paid on
#    03/12: 16 routes). Way: PERSISTENT storage like the real machine, /var/log/journal mounted as tmpfs.
# Real machine: journal on disk kept (vm_theme.sh is never run there). Guard tests/statique/91-vm-sans-ssd.sh.
# Setting placed again if its CONTENT differs (never on its mere presence: a setting changed here must reach the VM).
_j=$(printf '[Journal]\nStorage=persistent\nSystemMaxUse=64M')
_m=$(printf '[Unit]\nDescription=VM journal in memory (bench)\nDefaultDependencies=no\nConflicts=umount.target\nBefore=local-fs.target umount.target systemd-journal-flush.service\n[Mount]\nWhat=tmpfs\nWhere=/var/log/journal\nType=tmpfs\nOptions=mode=2755,size=96M\n[Install]\nWantedBy=local-fs.target')
if [ "$(cat /etc/systemd/journald.conf.d/vm-memoire.conf 2>/dev/null)" != "$_j" ] || [ "$(cat /etc/systemd/system/var-log-journal.mount 2>/dev/null)" != "$_m" ]; then
  printf '%s\n' "$_j" > /tmp/vm-memoire.conf; printf '%s\n' "$_m" > /tmp/var-log-journal.mount
  echo arch | sudo -S sh -c 'mkdir -p /etc/systemd/journald.conf.d && install -m 644 /tmp/vm-memoire.conf /etc/systemd/journald.conf.d/vm-memoire.conf && install -m 644 /tmp/var-log-journal.mount /etc/systemd/system/var-log-journal.mount && systemctl daemon-reload && systemctl enable --now var-log-journal.mount && systemd-tmpfiles --create --prefix /var/log/journal && systemctl restart systemd-journald && journalctl --flush' 2>/dev/null
  rm -f /tmp/vm-memoire.conf /tmp/var-log-journal.mount
fi
# 🛑 VM ONLY: systemd-time-wait-sync (enabled in the image) held sysinit back until NTP synchronisation through
# QEMU's network: 39.2 s out of 42.2 s of startup (04/12, systemd-analyze blame; `demarrer` step 47 s for 20).
# The VM's clock comes from the host (kvmclock): nothing there waits for a network time. Real machine: never touched here.
if systemctl is-enabled -q systemd-time-wait-sync.service 2>/dev/null; then
  echo arch | sudo -S systemctl disable systemd-time-wait-sync.service 2>/dev/null \
    || { echo "ROUGE: systemd-time-wait-sync not disabled in the VM (slow startup)"; exit 1; }
fi
# 🛑 VM ONLY: GRUB's menu waited 1 s at each cold start for a key nobody presses (23/12/2026; the runner's own disk,
# outils/image-banc.sh, already starts at once). Real machine: never touched here, its menu holds the snapshots.
# 🛑 VM ONLY: GRUB no longer loads the processor's microcode (17 MB of the 52 it read through the BIOS at each cold start):
# a virtual processor takes none, the host's own is already applied. `none` = a file that does not exist. The real OS
# keeps its microcode (paquets.txt, guard 150). Guard 127.
_g="GRUB_EARLY_INITRD_LINUX_STOCK='none'"
if [ -f /etc/default/grub ] && { grep -q '^GRUB_TIMEOUT=[1-9]' /etc/default/grub || ! grep -qxF "$_g" /etc/default/grub; }; then
  printf '%s\n' "$_g" > /tmp/grub-banc
  echo arch | sudo -S sh -c "sed -i 's/^GRUB_TIMEOUT=.*/GRUB_TIMEOUT=0/; s/^GRUB_TIMEOUT_STYLE=.*/GRUB_TIMEOUT_STYLE=hidden/; /^GRUB_EARLY_INITRD_LINUX_STOCK=/d' /etc/default/grub && cat /tmp/grub-banc >> /etc/default/grub && grub-mkconfig -o /boot/grub/grub.cfg" >/dev/null 2>&1 \
    || { echo "ROUGE: GRUB still waits or loads the microcode in the VM (slow start)"; exit 1; }
  rm -f /tmp/grub-banc
fi
# 🛑 VM ONLY: the bench VM carries the REPLICATED AI environment (proof of 01/12, outils/repliquer.sh). At each boot
# it started a real Claude Code session (foot + node + its hooks) and mcp-switchboard, DURING the bench's placements
# (08/12/2026: « bureau » 24.8 s for 5, a 9.6 s silence in the VM journal and ~660 processes while claude ran from
# 11.6 to 41 s after boot). The bench VM boots like the product WITHOUT the operator's session: each unit the
# replication makes start at boot gets a drop-in keeping it off while /etc/coquille/banc-vm exists (VM only).
# Replaying the replication proof in this VM = remove /etc/coquille/banc-vm first. Guard 128 (list = repliquer.sh's).
_c=$(printf '%s\n' '[Unit]' 'ConditionPathExists=!/etc/coquille/banc-vm')
for _s in 'app-claude\x2dcode@autostart.service' mcp-switchboard.service; do
  if [ "$(cat "/etc/systemd/user/$_s.d/banc-vm.conf" 2>/dev/null)" != "$_c" ]; then
    printf '%s\n' "$_c" > /tmp/banc-vm.conf
    echo arch | sudo -S sh -c "mkdir -p /etc/coquille '/etc/systemd/user/$_s.d' && touch /etc/coquille/banc-vm && install -m 644 /tmp/banc-vm.conf '/etc/systemd/user/$_s.d/banc-vm.conf'" >/dev/null 2>&1 \
      || { echo "ROUGE: $_s not kept off in the bench VM (AI session at each boot)"; exit 1; }
    rm -f /tmp/banc-vm.conf
    XDG_RUNTIME_DIR=/run/user/1000 systemctl --user daemon-reload 2>/dev/null || true
    XDG_RUNTIME_DIR=/run/user/1000 systemctl --user stop "$_s" 2>/dev/null || true
  fi
done
# 🛑 VM ONLY: the VM SAYS when it answers SSH (08/12/2026): one line on the virtio port fr.coquille.pret once sshd
# is ready (Type=notify-reload: active = listening), read by vm_demarrer.sh from QEMU's FIFO instead of blind SSH
# tries (20 s for a 7.6 s boot). Port name = the one vm_demarrer.sh gives QEMU (guard 127).
# 🛑 After systemd-user-sessions.service TOO: until it removes /run/nologin, pam_nologin refuses every user but root
#    (pam_nologin(8)); a COLD boot (every hardware profile) said « ready » earlier and the program copy by sshpass scp died
#    without a word (20/12/2026: profiles un-ecran then hyprland-casse, « the bench program was not placed »).
_u=$(printf '%s\n' '[Unit]' 'Description=Tell the host the VM answers SSH (bench)' 'After=sshd.service network-online.target systemd-user-sessions.service' \
  'Wants=network-online.target' 'Requires=sshd.service' '[Service]' 'Type=oneshot' \
  "ExecStart=/bin/sh -c 'echo ready > /dev/virtio-ports/fr.coquille.pret'" '[Install]' 'WantedBy=multi-user.target')
if [ "$(cat /etc/systemd/system/vm-pret.service 2>/dev/null)" != "$_u" ]; then
  printf '%s\n' "$_u" > /tmp/vm-pret.service
  echo arch | sudo -S sh -c 'install -m 644 /tmp/vm-pret.service /etc/systemd/system/ && systemctl daemon-reload && systemctl enable vm-pret.service' >/dev/null 2>&1 \
    || { echo "ROUGE: vm-pret.service not enabled in the VM (startup by blind SSH tries)"; exit 1; }
  rm -f /tmp/vm-pret.service
fi
# 🛑 VM ONLY: a PC of the hardware matrix STARTS with the bench program (23/12/2026: sent and the shell restarted after the
# start cost 2.7 to 6 s per profile, and its 198 MB were counted as the desktop's memory). vm_demarrer.sh gives the
# folder (VM_PROGRAMME, 9p tag « programme »); this unit mounts it over /usr/bin/coquille before the login screen,
# read on demand, never copied. No such folder (every other start) = nothing done. Guard 153.
_u=$(printf '%s\n' '[Unit]' 'Description=Bench program given by the host, before the session (bench)' 'After=local-fs.target' \
  'Before=greetd.service getty@tty1.service systemd-user-sessions.service' '[Service]' 'Type=oneshot' 'RemainAfterExit=yes' \
  'ExecStart=/usr/local/lib/banc-vm/programme-donne' '[Install]' 'WantedBy=multi-user.target')
_p=$(cat <<'FIN'
#!/bin/sh
modprobe -q 9pnet_virtio
grep -qa programme /sys/bus/virtio/drivers/9pnet_virtio/*/mount_tag 2>/dev/null || exit 0
mkdir -p /run/coquille-dev
mount -t 9p -o trans=virtio,version=9p2000.L,ro,cache=loose,msize=1048576 programme /run/coquille-dev
mount --bind /run/coquille-dev/coquille /usr/bin/coquille
FIN
)
if [ "$(cat /etc/systemd/system/banc-programme.service 2>/dev/null)" != "$_u" ] || [ "$(cat /usr/local/lib/banc-vm/programme-donne 2>/dev/null)" != "$_p" ]; then
  printf '%s\n' "$_u" > /tmp/banc-programme.service; printf '%s\n' "$_p" > /tmp/programme-donne
  echo arch | sudo -S sh -c 'install -Dm 755 /tmp/programme-donne /usr/local/lib/banc-vm/programme-donne && install -m 644 /tmp/banc-programme.service /etc/systemd/system/ && systemctl daemon-reload && systemctl enable banc-programme.service' >/dev/null 2>&1 \
    || { echo "ROUGE: banc-programme.service not enabled in the VM (a profile would start on the package)"; exit 1; }
  rm -f /tmp/banc-programme.service /tmp/programme-donne
fi
# 🛑 VM ONLY: the VM is ready as soon as it has its IPv4 address (23/12/2026: 1.0 to 1.6 s of each cold boot, a hardware
# profile 1.1 s over its budget, waited for the kernel to check that no other machine holds eth0's IPv6 address, on
# QEMU's private network where there is none). The address is still given; only the check is skipped. Guard 127.
if [ "$(cat /etc/sysctl.d/90-banc-vm.conf 2>/dev/null)" != 'net.ipv6.conf.eth0.accept_dad = 0' ]; then
  echo 'net.ipv6.conf.eth0.accept_dad = 0' > /tmp/90-banc-vm.conf
  echo arch | sudo -S install -Dm 644 /tmp/90-banc-vm.conf /etc/sysctl.d/90-banc-vm.conf 2>/dev/null || { echo "ROUGE: /etc/sysctl.d/90-banc-vm.conf not placed"; exit 1; }
  rm -f /tmp/90-banc-vm.conf
fi
# 🛑 VM ONLY: the development program is mounted in memory OVER /usr/bin/coquille (vm_coquille.sh);
# pacman cannot replace a mounted file (rename refused) ⇒ this hook unmounts it BEFORE any installation or
# removal of the coquille package: the installed package takes over again, as the old `install` on the disk did.
_h=$(printf '%s\n' '[Trigger]' 'Operation = Install' 'Operation = Upgrade' 'Operation = Remove' 'Type = Package' 'Target = coquille' '' \
  '[Action]' 'Description = VM: development program unmounted before the package' 'When = PreTransaction' \
  'Exec = /bin/sh -c "! findmnt -rn /usr/bin/coquille >/dev/null || umount -l /usr/bin/coquille"')
if [ "$(cat /etc/pacman.d/hooks/coquille-dev-retirer.hook 2>/dev/null)" != "$_h" ]; then
  printf '%s\n' "$_h" > /tmp/coquille-dev-retirer.hook
  echo arch | sudo -S sh -c 'mkdir -p /etc/pacman.d/hooks && install -m 644 /tmp/coquille-dev-retirer.hook /etc/pacman.d/hooks/' 2>/dev/null
  rm -f /tmp/coquille-dev-retirer.hook
fi
# 🛑 VM ONLY: the initramfs is rebuilt only when a triggering input CHANGED (tests/vm/initcpio-si-change.sh, measured
# 17/12/2026: mkinitcpio = 4,057 of the 5,531 ms a new coquille package cost the « bureau » step, same initcpio bytes).
# The hook is GENERATED from the stock one (triggers as upstream writes them; only Description and Exec change) and
# takes its place by NAME (alpm-hooks(5)). Stock hook reshaped = ROUGE, never a silent stock rebuild. Guard 170.
_i=/usr/share/libalpm/hooks/90-mkinitcpio-install.hook
_h=$(sed -e 's#^Exec = /usr/share/libalpm/scripts/mkinitcpio install$#Exec = /usr/local/lib/banc-vm/initcpio-si-change#' \
  -e 's#^Description = #Description = VM: #' "$_i" 2>/dev/null)
case "$_h" in *'Exec = /usr/local/lib/banc-vm/initcpio-si-change'*) ;;
  *) echo "ROUGE: $_i no longer has the stock Exec line: the bench VM initramfs hook was not placed"; exit 1 ;; esac
if [ "$(cat /etc/pacman.d/hooks/90-mkinitcpio-install.hook 2>/dev/null)" != "$_h" ] \
  || [ "$(sha256sum < $T/initcpio-si-change.sh)" != "$(sha256sum < /usr/local/lib/banc-vm/initcpio-si-change 2>/dev/null)" ]; then
  printf '%s\n' "$_h" > /tmp/90-mkinitcpio-install.hook
  echo arch | sudo -S sh -c "install -Dm 755 $T/initcpio-si-change.sh /usr/local/lib/banc-vm/initcpio-si-change && install -Dm 644 /tmp/90-mkinitcpio-install.hook /etc/pacman.d/hooks/90-mkinitcpio-install.hook" 2>/dev/null \
    || { echo "ROUGE: bench VM initramfs hook not placed"; exit 1; }
  rm -f /tmp/90-mkinitcpio-install.hook
fi
# Desktop files: SINGLE DOOR shared with the real installation (never a copy of its lines here).
poste reglages-vm
sh $T/poser-bureau.sh $T
poste fichiers
# 🛑 VM ONLY: pacman touches /usr, the NEXT boot then rebuilds the library cache pacman's own hook has just rebuilt
# (systemd-update-done.service(8)). A profile boots this disk on a -snapshot: it paid those 0.4 s at EVERY boot, never
# written back. Said done here, after the last package. Guard 127.
echo arch | sudo -S /usr/lib/systemd/systemd-update-done 2>/dev/null || { echo "ROUGE: the update was not marked done in the bench VM"; exit 1; }
echo arch | sudo -S systemctl restart getty@tty1
poste session
echo theme-ok
