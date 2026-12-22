#!/bin/sh
# THE BENCH VM'S DISK FROM NOTHING (21/12/2026). Until today the bench VM ran on a disk made by hand (13.7 GiB,
# /var/lib/arch-apercu) that no script could rebuild, and that carries the operator's replicated AI environment: it
# can never leave this PC. A machine that starts empty (GitHub's Linux runner, where KVM is measured usable) builds its
# own disk here: the bare Arch every bench script expects, NOTHING else. Desktop, packages, locale, session and coquille
# are placed afterwards by the SAME scripts as on this PC (vm_session.sh, vm_copier_theme.sh, vm_theme.sh): one source.
# What the base holds: Arch from the archive FROZEN at vm_theme.sh's date (ARCHIVE, read there, never written here),
# account « arch » (password « arch », sudo without password: the bench's `sudo -n`), sshd, DHCP on eth0
# (`net.ifnames=0`: routes 18, 46, 67 name eth0), BIOS GRUB (vm_qemu starts QEMU without firmware = SeaBIOS).
# 🛑 BTRFS root, compress=zstd:1, like the PC's bench disk and the real installation: coquille/instantanes.sh places the
# snapshots only on btrfs, and routes 41, 42, 44, 63, 93 judge them (until 22/12/2026 this disk was ext4). Guard 193.
# Usage (root, an Arch with arch-install-scripts, btrfs-progs, util-linux, qemu-img): sh outils/image-banc.sh <disk.qcow2>
# 🛑 Never overwrites an existing disk (the hand-made one stays untouched): REFUSED, code 2.
# 🛑 Partitions are found by `losetup -P` + udev (container: /dev bound from the host), never by a guessed offset.
set -eu
cd "$(dirname "$0")/.."
refus() { echo "REFUSED: $*" >&2; exit 2; }
sortie=${1:?"qcow2 disk to write"}
# Order: the two refusals that need nothing (existing disk, unreadable archive) come FIRST, so guard 190 runs them
# anywhere; then root and the tools.
[ -e "$sortie" ] && refus "$sortie exists: a bench disk is never overwritten"
archive=$(sed -n 's/^ARCHIVE=//p' vm_theme.sh)
printf '%s' "$archive" | grep -qE '^[0-9]{4}/[0-9]{2}/[0-9]{2}$' || refus "ARCHIVE unreadable in vm_theme.sh (« $archive »)"
[ "$(id -u)" = 0 ] || refus "root only (loop device, pacstrap)"
for p in pacstrap arch-chroot genfstab sfdisk mkfs.btrfs losetup qemu-img udevadm; do
  command -v "$p" > /dev/null || refus "$p missing"
done
serveur="Server = https://archive.archlinux.org/repos/$archive/\$repo/os/\$arch"
t=$(mktemp -d); brut="$t/disque.raw"; m="$t/racine"; boucle=""
trap 's=$?; set +e; gpgconf --homedir "$m/etc/pacman.d/gnupg" --kill all 2> /dev/null; umount -R "$m" 2> /dev/null; [ -n "$boucle" ] && losetup -d "$boucle"; rm -rf "$t"; exit $s' EXIT
truncate -s 40G "$brut"
printf 'label: dos\n,,L,*\n' | sfdisk -q "$brut"
boucle=$(losetup -fP --show "$brut")
udevadm settle
[ -b "${boucle}p1" ] || refus "partition ${boucle}p1 not created (udev of the host not reachable?)"
mkfs.btrfs -q -L arch-banc "${boucle}p1"
mkdir "$m"; mount -o compress=zstd:1 "${boucle}p1" "$m"
# 🛑 The disk's packages come from a configuration of its OWN, never the host's: Arch's container image carries
# `NoExtract = etc/pacman.conf etc/pacman.d/mirrorlist usr/share/i18n/*…` (run 51029701874: a VM without pacman.conf,
# and without the French locale), and the CI adds its throw-away repositories there.
conf_base() { printf '[options]\nArchitecture = auto\nParallelDownloads = 5\nSigLevel = Required DatabaseOptional\n[core]\n%s\n[extra]\n%s\n' "$1" "$1"; }
conf_base "$serveur" > "$t/pacman.conf"
pacstrap -C "$t/pacman.conf" -K "$m" base linux btrfs-progs grub openssh sudo > /dev/null
# A file the packages own and the disk lacks is said HERE, not six minutes later by the first script that reads it.
manquants=$(LC_ALL=C pacman --root "$m" --config "$t/pacman.conf" -Qkq 2>&1 | head -5)
[ -z "$manquants" ] || refus "the disk lacks files its packages own: $manquants"
echo "$serveur" > "$m/etc/pacman.d/mirrorlist"
genfstab -L "$m" >> "$m/etc/fstab"
printf '[Match]\nName=eth0\n[Network]\nDHCP=yes\n' > "$m/etc/systemd/network/20-eth0.network"
echo arch-apercu > "$m/etc/hostname"
echo KEYMAP=us > "$m/etc/vconsole.conf"
echo 'arch ALL=(ALL:ALL) NOPASSWD: ALL' > "$m/etc/sudoers.d/10-banc"; chmod 440 "$m/etc/sudoers.d/10-banc"
sed -i 's/^GRUB_CMDLINE_LINUX_DEFAULT=.*/GRUB_CMDLINE_LINUX_DEFAULT="quiet net.ifnames=0 console=tty0 console=ttyS0"/; s/^GRUB_TIMEOUT=.*/GRUB_TIMEOUT=0/' "$m/etc/default/grub"
arch-chroot "$m" sh -e -c "
  useradd -m -G wheel arch
  printf 'arch:arch\n' | chpasswd
  systemctl enable sshd systemd-networkd systemd-resolved > /dev/null 2>&1
  grub-install --target=i386-pc $boucle > /dev/null 2>&1
  grub-mkconfig -o /boot/grub/grub.cfg > /dev/null 2>&1"
ln -sf /run/systemd/resolve/stub-resolv.conf "$m/etc/resolv.conf"
# ⚠️ OBLIGATOIRE before umount: `pacstrap -K` inits the pacman keyring, whose gpg-agent keeps living in the mounted
# root; umount then fails « target is busy » (code 32, GitHub run 50952712491). gpgconf ends every daemon of that home.
gpgconf --homedir "$m/etc/pacman.d/gnupg" --kill all
umount -R "$m"
qemu-img convert -O qcow2 "$brut" "$sortie"
echo "bench disk: $sortie (Arch $archive, btrfs, account arch, sshd, eth0 DHCP, BIOS GRUB)"
