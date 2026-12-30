#!/bin/sh
# REAL INSTALLATION of Arch in the FREE SPACE AT THE END of a disk (goal of 01/12/2026). Started as root from WSL's
# Arch, disk exposed by `wsl --mount --bare` (real machine) or by an image file on a loop (VM trial).
# Usage: [LANGUE=<locale, default en_US.UTF-8>] [FUSEAU=<Europe/Paris, default Etc/UTC>] [CLAVIER=<word of clavier-xkb.sh, default us///us>]
#        CONFIRMER=<disk model> MOTDEPASSE=<password> sh outils/installer.sh <disk> <user> [--essai]
#        sh outils/installer.sh --paquets   the packages it installs, one line (read by outils/cle-usb.sh: ONE list)
#   CLE_USB=1: started from the install USB key (outils/cle-usb/assistant.sh), WITHOUT Windows nor network: every package
#              comes from the key (the live's pacman.conf), the free space may lie BETWEEN two partitions (a laptop's
#              recovery partition closes its only disk), a brand-new disk is accepted, Linux becomes the default start.
#              CHIFFRER=<phrase>: the whole system in an ENCRYPTED disk, /boot too (outils/disque-chiffre.sh); the key only: Windows
#              hands the disk over with WSL (outils/passage-linux.sh), which cannot open it. Empty = not encrypted.
#   REMPLACER=<GPT GUID>[,<GUID>...]: the partitions of a Linux already there, erased and written again in the same place
#              (linux-a-remplacer.sh judges them on the disk: Linux's alone, the last ones, all named). Without it = refusal.
#   --essai: packages reduced to the system and the nets (proof of the nets in the VM, without writing 10 GB); no Windows.
# What the installation places (and nothing else):
#   - 2 NEW partitions in the final free space: Linux ESP (1 GiB, FAT32) + btrfs root (the rest);
#   - btrfs in subvolumes @ @home @snapshots @var_log @pkg: a rollback of the system (@) NEVER touches /home;
#   - snapper + snap-pac (snapshot BEFORE and AFTER each pacman) + grub-btrfs (snapshots in the boot menu);
#   - linux AND linux-lts kernels in the menu; Hyprland in IgnorePkg; fallback Plasma installed, never started by default;
#   - GRUB in ITS own ESP, removable path (EFI/BOOT/BOOTX64.EFI), --no-nvram: the PC's boot order is
#     NOT modified, Windows stays first, Linux is chosen in the PC's menu;
#   - greetd: Hyprland opened alone at login; if it stops, choice of sessions (Hyprland / Plasma);
#   - first startup: poser-bureau.sh then outils/repliquer.sh --avec-secrets, as the user (outils/premier-demarrage.sh).
# 🛑 GUARDS (fail-closed, BEFORE any write): root; GPT block disk; CONFIRMER = EXACT model of the disk (the operator's
#    yes, typed); final free space ≥ 100 GiB; no Linux partition already there (never two installations),
#    except the ones REMPLACER names, erased after the LAST refusal and nothing else with them (guard 231);
#    existing partitions listed and NEVER modified (checked before/after: same starts, same ends).
set -eu
ici=$(cd "$(dirname "$0")" && pwd); depot=$(cd "$ici/.." && pwd)
systeme="base linux linux-lts linux-firmware btrfs-progs grub grub-btrfs efibootmgr inotify-tools snapper snap-pac sbctl greetd greetd-tuigreet networkmanager sudo git pacman-contrib gnupg"
bureau_complet() { echo "plasma-desktop $(grep -vE '^\s*(#|$|-)' "$depot/paquets.txt" | tr '\n' ' ')"; }
[ "${1:-}" = --paquets ] && { echo "$systeme $(bureau_complet)"; exit 0; }
disque=${1:?"disque (ex. /dev/sdd)"}; utilisateur=${2:?"utilisateur (ex. alice)"}; essai=""; [ "${3:-}" = "--essai" ] && essai=1
cle=${CLE_USB:-}
refus() { echo "REFUSED: $*"; exit 2; }
. "$depot/coquille/outils/lieux.sh"   # MONTAGE_PAQUETS, DEPOT_LOCAL (coquille repository seen from the installed system)
[ "$(id -u)" -eq 0 ] || refus "to be run as root"
# 🛑 Each command taken from WSL's Arch (outside arch-chroot) MUST be here AND its package in the launcher's list
#    (installer-linux.ps1, guard 71): measured on 02/12, a new WSL Arch had neither GRUB nor git.
for p in sgdisk mkfs.fat mkfs.btrfs pacstrap arch-chroot genfstab partprobe git gpg pacman-key modprobe bsdtar; do
  command -v "$p" >/dev/null || refus "$p missing: pacman -S gptfdisk dosfstools btrfs-progs arch-install-scripts parted git gnupg pacman"
done
[ -b "$disque" ] || refus "$disque is not a disk"
modele=$(lsblk -dno MODEL "$disque" | sed 's/ *$//')
# ⚠️ A disk WITHOUT a model (loop image) would make the confirmation empty = always true: refused outside a trial.
if [ -z "$modele" ]; then [ -n "$essai" ] || refus "$disque has no readable model: confirmation impossible"; modele=essai; fi
[ "${CONFIRMER:-}" = "$modele" ] || refus "CONFIRMER must be the exact model of the disk: « $modele » (the operator's yes)"
# Partition (GPT GUID) of the Windows disk that holds the coquille's signed repository (D:): read by installer-linux.ps1.
[ -n "$essai$cle" ] || printf '%s' "${DEPOT_PARTUUID:-}" | grep -qiE '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' \
  || refus "DEPOT_PARTUUID missing or unreadable (« ${DEPOT_PARTUUID:-} »): GPT GUID of the partition of the coquille repository"
[ -n "${MOTDEPASSE:-}" ] || refus "MOTDEPASSE missing (password of $utilisateur, for sudo and locking)"
# System language (LANG of /etc/locale.conf, read by the session and the shell's i18n). English unless the launcher
# passes the language of the PC (installer-linux.ps1 reads Windows' display language: nothing written by hand).
# 🛑 Malformed = refused HERE, before any write; unknown to glibc = refused in the target (locale.gen), never guessed.
langue=${LANGUE:-en_US.UTF-8}
printf '%s' "$langue" | grep -qE '^[a-z]{2,3}_[A-Z]{2}\.UTF-8$' || refus "LANGUE « $langue »: expected a UTF-8 locale (e.g. en_US.UTF-8, fr_FR.UTF-8)"
# Time zone, keyboard and account of the PC's owner (installer-linux.ps1 reads them on Windows): refused here too, before
# any write. A name Arch gives to one of its own accounts (daemon, http...) would make useradd fail once the disk is written.
fuseau=${FUSEAU:-Etc/UTC}; clavier=${CLAVIER:-us///us}; ecrans=${ECRANS:-}
[ -z "$ecrans" ] || printf '%s\n' "$ecrans" | grep -qE '^[0-9a-f]{16}_[0-9]+x[0-9]+@[0-9]+_-?[0-9]+x-?[0-9]+(,[0-9a-f]{16}_[0-9]+x[0-9]+@[0-9]+_-?[0-9]+x-?[0-9]+)*$' || refus "ECRANS « $ecrans »: expected EDID_mode_place,... (Get-EcransPc)"
printf '%s' "$fuseau" | grep -qE '^[A-Za-z][A-Za-z0-9_+-]*(/[A-Za-z0-9_+-]+)*$' || refus "FUSEAU « $fuseau »: expected a zone such as Europe/Paris"
printf '%s' "$clavier" | grep -qE '^[a-z,]+/[A-Za-z0-9_,-]*/[a-z_:,]*/[A-Za-z0-9_.-]+$' || refus "CLAVIER « $clavier »: expected layout/variant/options/console (outils/clavier-xkb.sh)"
printf '%s' "$utilisateur" | grep -qE '^[a-z_][a-z0-9_-]{0,31}$' || refus "user « $utilisateur »: small letters, digits, _ and - only, a letter first"
[ "$(id -u "$utilisateur" 2>/dev/null || echo 1000)" -ge 1000 ] || refus "user « $utilisateur » is a system account: choose another name (-Utilisateur)"
# 🛑 The phrase is judged HERE, before any write: one that GRUB's keyboard cannot type would lock its owner out of their PC.
if [ -n "${CHIFFRER:-}" ]; then
  [ -n "$essai$cle" ] || refus "CHIFFRER: only from the install key"
  printf '%s\n' "$CHIFFRER" | sh "$ici/disque-chiffre.sh" juger "$clavier" || refus "CHIFFRER: phrase refused"
fi
# 🛑 Asked of the disk BEFORE sgdisk: in front of an old MBR table `sgdisk -p` answers 0 (converted in memory) and only its
#    write refuses, without a word the owner can read; a file system without any table would be written over.
table=$(blkid -p -s PTTYPE -o value "$disque" 2>/dev/null || true)
case $table in
  gpt) ;;
  '') [ -n "$cle" ] && [ -z "$(blkid -p -s TYPE -o value "$disque" 2>/dev/null || true)" ] || refus "$disque has no GPT table" ;;
  *) refus "$disque has a « $table » partition table, not GPT: nothing touched" ;;
esac
sgdisk -p "$disque" >/dev/null 2>&1 || refus "$disque has no readable GPT table"
efface=""; guid_esp=""
if [ -n "${REMPLACER:-}" ]; then
  efface=$(sh "$ici/linux-a-remplacer.sh" "$disque" "$REMPLACER") || { echo "$efface"; exit 2; }
  guid_esp=${efface##* }; efface=${efface% *}
elif sh "$ici/disque-gpt.sh" partitions "$disque" | cut -f2 | grep -qxE 'Arch|Linux ESP'; then
  refus "a Linux installation already exists on $disque"
fi
# The disk as it will be once the old Linux is gone: -P = in memory, nothing written (sgdisk(8), « pretend »).
vu() { sgdisk ${efface:+-P $efface} "$1" "$disque"; }
avant=$(vu -p | awk '/^ +[0-9]+ /{print $1, $2, $3}')
# The number alone: in front of a brand-new disk sgdisk first says that it creates a table (in memory).
debut=$(vu -F | awk '/^[0-9]+$/ { n = $1 } END { print n }'); fin=$(vu -E | awk '/^[0-9]+$/ { n = $1 } END { print n }')
taille_s=$(blockdev --getss "$disque")
libre_gio=$(( (fin - debut + 1) * taille_s / 1073741824 ))
[ "$libre_gio" -ge 100 ] || refus "espace libre final $libre_gio Gio < 100 Gio"
# The largest free block MUST be after all the existing partitions (never a hole in the middle), except from the key: a
# laptop's only disk ends with its recovery partition, the space freed in Windows lies before it.
[ -n "$cle" ] || echo "$avant" | awk -v d="$debut" '$3 >= d {exit 1}' || refus "the free block is not at the end of the disk"
echo "Disk $disque « $modele »: partitions kept intact:"; echo "$avant" | sed 's/^/  no./'
echo "Installation in the free space: $libre_gio GiB (sectors $debut to $fin)."

echo "1/8 partitions neuves (ESP Linux 1 Gio + racine btrfs)"
# Both ends WRITTEN: a start left to sgdisk (0) is that of the largest block LEFT, another one than ours between partitions.
gio_s=$((1073741824 / taille_s))
# The old Linux goes HERE, every refusal behind us. Its startup partition comes back at the same place with the same GPT GUID:
# the PC's startup entry, which names it by that GUID, stays good.
# shellcheck disable=SC2086 # « -d 3 -d 4 », made by linux-a-remplacer.sh alone
[ -z "$efface" ] || { echo "The old Linux is erased ($efface)"; sgdisk $efface "$disque" >/dev/null; }
sgdisk -n "0:$debut:$((debut + gio_s - 1))" -t 0:ef00 -c "0:Linux ESP" ${guid_esp:+-u "0:$guid_esp"} "$disque" >/dev/null
sgdisk -n "0:$((debut + gio_s)):$fin" -t 0:8304 -c 0:Arch "$disque" >/dev/null
partprobe "$disque" 2>/dev/null || true; udevadm settle 2>/dev/null || true
apres=$(sgdisk -p "$disque" | awk '/^ +[0-9]+ /{print $1, $2, $3}')
[ -z "$avant" ] || echo "$avant" | while read -r l; do echo "$apres" | grep -qxF "$l" || { echo "REFUSED: existing partition modified ($l)"; exit 3; }; done
parts=$(sh "$ici/disque-gpt.sh" partitions "$disque")
esp=$(printf '%s\n' "$parts" | awk -F'\t' '$2=="Linux ESP"{print $1}')
racine=$(printf '%s\n' "$parts" | awk -F'\t' '$2=="Arch"{print $1}')
[ -b "$esp" ] && [ -b "$racine" ] || refus "partitions neuves introuvables ($esp / $racine)"

echo "2/8 file systems and btrfs subvolumes"
mkfs.fat -F 32 -n LINUXESP "$esp" >/dev/null
# Encrypted: everything below works on the OPENED disk, none of it knows (one path, encrypted or not).
if [ -n "${CHIFFRER:-}" ]; then
  sh "$ici/disque-chiffre.sh" fermer
  racine=$(printf '%s\n' "$CHIFFRER" | sh "$ici/disque-chiffre.sh" poser "$racine" "$clavier") || refus "the disk could not be encrypted"
fi
# ⚠️ --compat = kernel that MOUNTS HERE (derived, never written): btrfs-progs 7 turns block-group-tree on by default, which the
#    5.15 kernel of WSL refuses to write (seen on 01/12: « unsupported optional features (0x8) », installation stopped).
#    List DERIVED from `mkfs.btrfs -O list-all` (compat=X.Y = first kernel that reads it): every feature beyond the running
#    kernel is turned off (^name). No --compat option in btrfs-progs 7.3 (measured).
#    Installed from the USB key, the running kernel is new, but the hand-over from Windows (passage-linux.sh) mounts this
#    disk from WSL's kernel, 5.15 there: never beyond it, whoever installs (23/12/2026).
k=$(uname -r | awk -F. '{print $1 * 1000 + $2}')
[ "$k" -le 5015 ] || k=5015
trop=$(mkfs.btrfs -O list-all 2>&1 | awk -v k="$k" 'match($0, /compat=[0-9]+\.[0-9]+/) { split(substr($0, RSTART + 7, RLENGTH - 7), v, "."); if (v[1] * 1000 + v[2] > k) printf ",^%s", $1 }')
mkfs.btrfs -f -L arch ${trop:+-O "${trop#,}"} "$racine" >/dev/null
m=/mnt/arch-installation; mkdir -p "$m"
# ⚠️ NEVER REMOVE: pacstrap -K leaves a gpg-agent alive on "$m/etc/pacman.d/gnupg". An interrupted trial
# left it serving a vanished folder: at the next trial (same path, same socket), « agent_genkey failed: No such
# file or directory », pacman keyring without a master key (measured on 02/12, agent 7 min 30 old). Killed BEFORE
# pacstrap (case of a trial killed outright, no trap ran) and at ANY exit, with the unmounting.
fin_propre() { finir_agents "$m" || true; mountpoint -q "$m" && demonter "$m" 2>/dev/null || true; sh "$ici/disque-chiffre.sh" fermer || true; }
trap fin_propre EXIT
finir_agents "$m"
# ⚠️ NEVER REMOVE: a trial killed outright leaves its mounts under "$m" (no trap runs); the next one mounts
# over them and genfstab copies the GHOST disks (/dev/sdc4, /dev/sde4 ro, without UUID): Linux waits 1 min 30
# then fails at startup (measured on 02/12 on the launcher's fake PC). Refusal BEFORE placing anything.
if findmnt -rn -o TARGET | grep -q "^$m\(/\|$\)"; then
  refus "mount left under $m (interrupted trial): umount -R $m then run again"
fi
mount "$racine" "$m"
for v in @ @home @snapshots @var_log @pkg; do btrfs subvolume create "$m/$v" >/dev/null; done
umount "$m"
o=compress=zstd:1,noatime
mount -o "$o,subvol=@" "$racine" "$m"
mkdir -p "$m/home" "$m/.snapshots" "$m/var/log" "$m/var/cache/pacman/pkg" "$m/efi"
mount -o "$o,subvol=@home" "$racine" "$m/home"
mount -o "$o,subvol=@snapshots" "$racine" "$m/.snapshots"
mount -o "$o,subvol=@var_log" "$racine" "$m/var/log"
mount -o "$o,subvol=@pkg" "$racine" "$m/var/cache/pacman/pkg"
mount "$esp" "$m/efi"

[ -z "${CHIFFRER:-}" ] || sh "$ici/disque-chiffre.sh" systeme "$m"   # before the packages: their first initramfs opens the disk

echo "3/8 packages (system + nets$([ -n "$essai" ] || echo ' + desktop from paquets.txt'))"
# Trial: the two sessions only (Hyprland + fallback Plasma), to prove the session choice without writing 10 GB.
bureau="plasma-desktop hyprland"; [ -n "$essai" ] || bureau=$(bureau_complet)
# shellcheck disable=SC2086
# 🛑 pacman hooks = those of the TARGET, never those of the host: pacman reads HookDir (/etc/pacman.d/hooks) on the HOST
#    and runs in the target. Measured on 02/12 (the target's pacman journal): verrou-cargo.hook of WSL's Arch started
#    in the installed system, « call to execv failed » ⇒ « error: command failed to execute correctly ». Guard 69.
conf_pacman=$(mktemp)
sed '/^#\?HookDir/d' /etc/pacman.conf | awk -v h="$m/etc/pacman.d/hooks/" '{print} /^\[options\]/{print "HookDir = " h}' > "$conf_pacman"
# -c: package cache of the HOST (nothing downloaded twice; the target's @pkg starts empty).
pacstrap -C "$conf_pacman" -K -c "$m" $systeme $bureau >/dev/null
# Graphics drivers the TARGET's kernel calls for, card by card (CARTES_MODALIAS = modaliases read on Windows by
# installer-linux.ps1; empty = none known: in-kernel drivers only). Doc coquille-pilotes-graphiques.md, guard 151.
# From the key: no network, the drivers come from the same packages as the system (CONF_PACMAN).
[ -z "$cle" ] || export CONF_PACMAN="$conf_pacman"
# shellcheck disable=SC2086
sh "$ici/pilotes-graphiques.sh" "$m" ${CARTES_MODALIAS:-}
genfstab -U "$m" >> "$m/etc/fstab"
# fstab CHECKED: only UUIDs (never a /dev/sdX, which changes from one machine to the other) and each point once.
sans_uuid=$(grep -vE '^[[:space:]]*(#|$|UUID=)' "$m/etc/fstab" || true)
[ -z "$sans_uuid" ] || refus "fstab with a device without UUID: $sans_uuid"
doublons=$(awk '!/^[[:space:]]*#/ && NF {print $2}' "$m/etc/fstab" | sort | uniq -d)
[ -z "$doublons" ] || refus "fstab with a duplicate mount point: $doublons"

echo "4/8 system settings ($langue, $fuseau, keyboard ${clavier%%/*})"
[ -f "$m/usr/share/zoneinfo/$fuseau" ] || refus "FUSEAU « $fuseau » unknown to the installed system (tzdata)"
ln -sf "/usr/share/zoneinfo/$fuseau" "$m/etc/localtime"
# ⚠️ Dual boot: Windows keeps the hardware clock in LOCAL time; without LOCAL here, the time jumps at each switch. From the
# key, a PC without any Windows partition keeps UTC (local time there = one wrong hour twice a year, hwclock(8)).
horloge=LOCAL
[ -z "$cle" ] || sh "$ici/disque-gpt.sh" partitions | cut -f3 | grep -qxE 'ntfs|BitLocker' || horloge=UTC
printf '0.0 0 0.0\n0\n%s\n' "$horloge" > "$m/etc/adjtime"
sed -i "s/^#$langue UTF-8/$langue UTF-8/" "$m/etc/locale.gen"
grep -qx "$langue UTF-8 *" "$m/etc/locale.gen" || refus "LANGUE « $langue » missing from locale.gen (glibc does not know it)"
echo "LANG=$langue" > "$m/etc/locale.conf"
# Console AND desktop keyboard in ONE file (vconsole.conf(5)), read by the session and the login screen (coquille/pc.lua).
sh "$ici/clavier-xkb.sh" vconsole "$clavier" > "$m/etc/vconsole.conf"
# Where Windows had each screen, one per line (coquille/pc.lua reads it for the desktop and the login screen).
[ -z "$ecrans" ] || { mkdir -p "$m/etc/coquille"; printf '%s\n' "$ecrans" | tr ',_' '\n ' > "$m/etc/coquille/ecrans"; }
echo arch > "$m/etc/hostname"
# Hyprland AND its family held (glob allowed by pacman.conf(5)): hypr* libraries and tools, aquamarine, its portal. A
# lone held hyprland with a moved hyprutils breaks it; a held hyprutils with a moved hyprlock makes `pacman -Syu
# --noconfirm` refuse. They move together, ONLY by coquille/maj-hyprland.sh (our config checked by the new binary
# first). 🛑 coquille/maj-auto.sh REFUSES to run (code 7) unless hyprland, hyprutils and aquamarine are covered here;
# the VM writes the SAME line (vm_theme.sh, guard 132).
sed -i 's/^#\?IgnorePkg *=.*/IgnorePkg = hyprland hypr* aquamarine xdg-desktop-portal-hyprland/' "$m/etc/pacman.conf"
arch-chroot "$m" sh -c "locale-gen >/dev/null && useradd -m -G wheel '$utilisateur'"
# The coquille's build zone (tmpfs at startup, the user's: only root mounts, and the user builds). Guard 64.
sh "$depot/coquille/outils/chantier.sh" fstab "$(arch-chroot "$m" id -u "$utilisateur")" "$(arch-chroot "$m" id -g "$utilisateur")" >> "$m/etc/fstab"
# 🛑 Password through chpasswd's standard input, never in the text of a `sh -c` (readable in ps). Guard 71.
printf '%s:%s\n' "$utilisateur" "$MOTDEPASSE" | arch-chroot "$m" chpasswd
# No lecture (three rules in the middle of a product's own window, seen on 27/12/2026). Guard 200.
printf '%s\n' '%wheel ALL=(ALL:ALL) ALL' 'Defaults lecture=never' > "$m/etc/sudoers.d/10-wheel"; chmod 440 "$m/etc/sudoers.d/10-wheel"

echo "5/8 snapshots: snapper (before/after each pacman), /home excluded"
# Official dance (Arch wiki, Snapper): create-config creates its own /.snapshots; we replace it with @snapshots.
umount "$m/.snapshots"; rmdir "$m/.snapshots"
arch-chroot "$m" snapper --no-dbus -c root create-config / >/dev/null
btrfs subvolume delete "$m/.snapshots" >/dev/null; mkdir "$m/.snapshots"
mount -o "$o,subvol=@snapshots" "$racine" "$m/.snapshots"; chmod 750 "$m/.snapshots"
install -m 755 "$ici/revenir.sh" "$m/usr/local/bin/revenir"   # rollback in one command (flat layout)
sed -i -e 's/^TIMELINE_CREATE=.*/TIMELINE_CREATE="no"/' -e 's/^NUMBER_LIMIT=.*/NUMBER_LIMIT="10"/' "$m/etc/snapper/configs/root"
# Coquille package AFTER snapper: its instantanes.sh finds the root config in place (before, it tried create-config
# on an already mounted /.snapshots: « creating btrfs subvolume .snapshots failed », measured on 02/12).
# 🛑 From the SIGNED REPOSITORY (outils/depot-paquets.sh), never a .pkg file placed by -U: SigLevel = Required, the project's
#    key is added to the TARGET's keyring (pacman reads the signatures there) and signed locally. Guard 74.
if [ -z "$essai" ]; then
  # On the key the freshness was judged when it was MADE (outils/cle-usb.sh); here there is neither history nor network.
  v=$(sh "$ici/depot-paquets.sh" verifier ${cle:+signatures}) || refus "coquille repository: $(echo "$v" | tail -1)"
  d_paquets=$(echo "$v" | tail -1)
  fpr=$(gpg --show-keys --with-colons "$ici/coquille-depot.asc" 2>/dev/null | awk -F: '$1=="fpr"{print $10; exit}')
  pacman-key --gpgdir "$m/etc/pacman.d/gnupg" --add "$ici/coquille-depot.asc" >/dev/null 2>&1 || refus "repository key refused"
  pacman-key --gpgdir "$m/etc/pacman.d/gnupg" --lsign-key "$fpr" >/dev/null 2>&1 || refus "repository key not signed locally"
  # 🛑 GPGDir of the TARGET: pacstrap runs `pacman -r <target>` but keeps the HOST's keyring (pacstrap, GPGDir read
  #    in the conf); measured on 02/12 on the fake PC: « key C80E… is unknown ». Only here: at the 1st pacstrap (-K), the
  #    target's keyring is still empty and Arch's packages are checked with the host's.
  conf_coquille=$(mktemp)
  sed '/^#\?GPGDir/d' "$conf_pacman" | awk -v g="$m/etc/pacman.d/gnupg/" '{print} /^\[options\]/{print "GPGDir = " g}' > "$conf_coquille"
  sh "$ici/depot-paquets.sh" conf "$d_paquets" >> "$conf_coquille"
  # The tools package (forge, stack, assay, admit: zenonlab-outils, 20/12/2026) comes from the SAME signed repository,
  # then follows every update like the coquille. Never built from source here.
  pacstrap -C "$conf_coquille" "$m" coquille zenonlab-outils >/dev/null
  rm -f "$conf_coquille"
  # From the key (another person's PC): the ONLINE repository first, this copy when it does not answer (24/12/2026).
  # From Windows (the operator's PC): the copy alone. The installed system's pacman reads the LOCAL
  # COPY ($DEPOT_LOCAL), placed here then refreshed from D: at each startup (coquille-depot.service, package).
  # 🛑 Never D: directly in pacman.conf: missing file:// repository = ALL pacman -Syu fail (measured 02/12, VM).
  # D: mounted READ-ONLY (ntfs3; nofail + automount: missing, startup does not wait). Guard 74.
  sh "$depot/coquille/depot-local.sh" "$d_paquets" "$m$DEPOT_LOCAL" >/dev/null
  sh "$ici/depot-paquets.sh" conf ${cle:+en-ligne} >> "$m/etc/pacman.conf"
  mkdir -p "$m$MONTAGE_PAQUETS"
  [ -n "$cle" ] || printf 'PARTUUID=%s %s ntfs3 ro,nofail,noauto,x-systemd.automount,x-systemd.device-timeout=5s 0 0\n' \
    "$DEPOT_PARTUUID" "$MONTAGE_PAQUETS" >> "$m/etc/fstab"
fi
rm -f "$conf_pacman"

echo "6/8 boot: GRUB in ITS own ESP, the PC's boot order unchanged"
# TRIAL ONLY: serial console + root logged in on it, to drive the installed VM without a screen (never on the real machine).
if [ -n "$essai" ]; then
  sed -i 's/^GRUB_CMDLINE_LINUX_DEFAULT="/&console=ttyS0,115200 /' "$m/etc/default/grub"
  mkdir -p "$m/etc/systemd/system/serial-getty@ttyS0.service.d"
  printf '[Service]\nExecStart=\nExecStart=-/usr/bin/agetty --autologin root --keep-baud 115200 %%I $TERM\n' > "$m/etc/systemd/system/serial-getty@ttyS0.service.d/autologin.conf"
  arch-chroot "$m" systemctl enable serial-getty@ttyS0.service >/dev/null 2>&1
fi
# SECURE BOOT (on for the operator's PC): GRUB without shim, so --disable-shim-lock; under Secure Boot GRUB refuses to
# load an unsigned module from the disk ⇒ the needed modules are EMBEDDED in the signed binary.
#    Seen in the VM under enforced Secure Boot (01/12): grub.cfg loads part_msdos and the unicode.pf2 font from the disk ⇒
#    refused, GRUB stuck. So part_msdos embedded and menu in TEXT MODE (no font to load).
#    Then (same trial): the KERNEL refused too, « verification requested but nobody cares »: --disable-shim-lock removes the
#    only verifier (GRUB 2.16 manual, « UEFI secure boot and shim »). Official way without shim (manual, « Using
#    GPG-style digital signatures »): embedded public key (--pubkey ⇒ check_signatures=enforce) + .sig for each
#    file read (outils/grub-signer.sh, restarted by grub-signer.path at each change of /boot).
mods="part_gpt part_msdos fat btrfs zstd normal linux echo search search_fs_uuid search_label configfile test true \
loadenv gzio all_video regexp sleep reboot halt efifwsetup tpm pgp gcry_rsa gcry_sha256 gcry_sha512"
# Encrypted: what GRUB needs to open the disk is embedded too (Arch wiki, GRUB, « Encrypted /boot »).
if [ -n "${CHIFFRER:-}" ]; then
  mods="$mods cryptodisk luks2 argon2 pbkdf2 gcry_rijndael"
  sed -i '/^#\?GRUB_ENABLE_CRYPTODISK=/d' "$m/etc/default/grub"; echo 'GRUB_ENABLE_CRYPTODISK=y' >> "$m/etc/default/grub"
fi
sed -i 's/^#\?GRUB_TERMINAL_OUTPUT=.*/GRUB_TERMINAL_OUTPUT=console/' "$m/etc/default/grub"
# 🛑 DEFAULT kernel = linux, never linux-lts: grub-mkconfig sorts by name and « vmlinuz-linux-lts » goes first
#    (measured 02/12: « Loading Linux linux-lts »). Yet the RX 9060 XT (RDNA4) wants the recent kernel; lts stays in the menu,
#    as a fallback. Official way: GRUB_TOP_LEVEL (Arch wiki, GRUB page). Proof: essai-preuve.sh reads uname -r.
sed -i '/^#\?GRUB_TOP_LEVEL=/d' "$m/etc/default/grub"
echo 'GRUB_TOP_LEVEL="/boot/vmlinuz-linux"' >> "$m/etc/default/grub"
g=/var/lib/grub-gpg
mkdir -p "$m$g"; chmod 700 "$m$g"
# SIGNING key only (no subkey: GRUB reads the primary key), without a passphrase: signing is automatic.
arch-chroot "$m" gpg --homedir "$g" --batch --passphrase '' --quick-gen-key 'GRUB Arch' rsa4096 sign never >/dev/null 2>&1
arch-chroot "$m" sh -c "gpg --homedir $g --export > $g/grub.pub"
# SBAT (shim ≥ 15.3): 🛑 the « grub,N » generation MUST be the one COMPILED into GRUB, read in the warning of
# grub-install itself. Measured on 02/12: Arch's sbat.csv (grub 2:2.16-1) says grub,4, GRUB is compiled at level 6;
# the revocation of November 2025 (shim's SbatLevel_Variable.txt) requires grub,6: with 4, a PC that received it refuses GRUB.
# 🛑 Read in the INSTALLED system ("$m", GRUB placed by pacstrap), NEVER in WSL's Arch: measured on 02/12 (fake PC + new
#    WSL Arch), « cannot stat /usr/share/grub/sbat.csv »: a new PC does not have GRUB in WSL (guard 69).
cp "$m/usr/share/grub/sbat.csv" "$m$g/sbat.csv"
installer_grub() {
  arch-chroot "$m" grub-install --target=x86_64-efi --efi-directory=/efi --boot-directory=/boot --removable --no-nvram \
    --disable-shim-lock --sbat "$g/sbat.csv" --modules="$mods" --pubkey="$g/grub.pub" 2>&1 >/dev/null
}
avert=$(installer_grub)
n=$(echo "$avert" | sed -n 's/.*build-time Global SBAT level \([0-9]*\).*/\1/p' | head -1)
if [ -n "$n" ]; then sed -i "s/^grub,[0-9]*,/grub,$n,/" "$m$g/sbat.csv"; avert=$(installer_grub); fi
[ -z "${CHIFFRER:-}" ] || sh "$ici/grub-phrase.sh" "$m" "$mods" "$langue"
echo "$avert" | grep -q 'SBAT level' && { echo "REFUSED: inconsistent GRUB SBAT level: $avert"; exit 2; }
install -m 755 "$ici/grub-signer.sh" "$m/usr/local/bin/grub-signer"
# Package installed (above, step 5): a LINK to its copy, so every coquille update also updates the signer (guard 144).
[ -x "$m/usr/lib/coquille/grub-signer.sh" ] && ln -sf /usr/lib/coquille/grub-signer.sh "$m/usr/local/bin/grub-signer"
# 🛑 Its units come from the package, never written here (guard 229). --essai has no package: the SAME two files, copied.
[ -f "$m/usr/lib/systemd/system/grub-signer.path" ] \
  || install -m 644 "$depot/coquille/grub-signer.service" "$depot/coquille/grub-signer.path" "$m/etc/systemd/system/"
# OUR keys (sbctl, man sbctl(8) 0.18): GRUB and both kernels signed and REGISTERED (-s) to be signed again at
# each update. The ENROLMENT in the firmware happens at the first startup (premier-demarrage.sh), PC in
# « Setup Mode », with Microsoft's certificates (-m): Windows and the graphics cards stay validly signed.
# 🛑 NEVER --yolo (sbctl: « could brick devices »).
arch-chroot "$m" sbctl create-keys >/dev/null
for f in /efi/EFI/BOOT/BOOTX64.EFI /boot/vmlinuz-linux /boot/vmlinuz-linux-lts; do arch-chroot "$m" sbctl sign -s "$f" >/dev/null; done
# STARTUP WITHOUT BIOS (02/12): shim signed by Microsoft in front of GRUB, MokManager at the 1st startup (outils/poser-shim.sh).
sh "$ici/poser-shim.sh" "$m"
arch-chroot "$m" grub-mkconfig -o /boot/grub/grub.cfg >/dev/null 2>&1
arch-chroot "$m" grub-signer >/dev/null   # AFTER sbctl and grub-mkconfig: the .sig cover the final files
# paccache.timer (pacman-contrib): each week, keeps the LAST 3 versions of each package (official default -k3) =
# « 3 versions of the coquille » net: pacman -U /var/cache/pacman/pkg/coquille-<version> goes back.
arch-chroot "$m" systemctl enable grub-btrfsd.service NetworkManager.service greetd.service paccache.timer grub-signer.path >/dev/null 2>&1
# Windows' saved Wi-Fi networks (export made by installer-linux.ps1, WIFI_EXPORT = its Linux path; empty = none):
# Linux joins the user's Wi-Fi at its 1st startup. Keys never printed (outils/wifi-vers-nm.sh). Guard 71.
[ -z "${WIFI_EXPORT:-}" ] || sh "$ici/wifi-vers-nm.sh" "$WIFI_EXPORT" "$m"

echo "7/8 session: Hyprland at login, choice of sessions if it stops"
# 🛑 --essai ONLY (no coquille in the trial: essai-preuve.sh reads this automatic login). The real system logs in
# through the coquille's welcome screen (/etc/coquille/greetd.toml, drop-in of the package): an automatic login
# written here would be dead there, and WITHOUT a password if the drop-in ever went missing (12/12). Guard 69.
[ -n "$essai" ] && cat > "$m/etc/greetd/config.toml" <<FIN
[terminal]
vt = 1
[initial_session]
command = "start-hyprland"
user = "$utilisateur"
[default_session]
command = "tuigreet --time --remember --remember-session --sessions /usr/share/wayland-sessions"
user = "greeter"
FIN

echo "8/8 first startup: desktop + Claude's environment, as $utilisateur"
if [ -z "$essai" ]; then
  git clone -q "$depot" "$m/home/$utilisateur/Desktop/arch-config"
  # Delivered, nobody's work yet: its owner's own copy takes its place when it comes over (repliquer-projets.sh).
  git -C "$m/home/$utilisateur/Desktop/arch-config" config coquille.delivered "$(git -C "$m/home/$utilisateur/Desktop/arch-config" rev-parse HEAD)"
  mkdir -p "$m/home/$utilisateur/.config/autostart"
  printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=First startup' 'Name[fr]=Premier démarrage' \
    "Exec=sh /home/$utilisateur/Desktop/arch-config/outils/premier-demarrage.sh" > "$m/home/$utilisateur/.config/autostart/premier-demarrage.desktop"
  arch-chroot "$m" chown -R "$utilisateur:$utilisateur" "/home/$utilisateur"
  # 🛑 The desktop FILES (hyprland.lua...) are placed HERE, before the 1st session: Hyprland reads its config ONCE at
  # start and only then runs `hyprland.start` (coquille.service = bar, dock). Placed by premier-demarrage.sh only
  # (autostart, Hyprland already started), the 1st session had NO bar (fake PC bench, 12/12: « coquille running » red
  # in 60 s, ~/.config/hypr missing). `--fichiers` = the same door, files only: its settings need the session bus and
  # apply live at the first startup. Guard 69.
  arch-chroot "$m" runuser -u "$utilisateur" -- env -i HOME="/home/$utilisateur" PATH=/usr/bin LANG=C.UTF-8 \
    sh "/home/$utilisateur/Desktop/arch-config/poser-bureau.sh" "/home/$utilisateur/Desktop/arch-config" --fichiers
  # Rust build door of the OS (machine file, /usr/bin/cargo under its lock, units) set up around the SHIPPED tools:
  # root, so here, never at the first startup (user, no password asked). The package's install script ran it too;
  # replayed here because a scriptlet's refusal never stops pacstrap, this one stops the installer. Guard 64.
  arch-chroot "$m" sh /usr/lib/zenonlab/outils/poser-forge.sh
  # poser-bureau.sh and repliquer.sh run at the first startup (session bus, network, user systemd).
fi
# From the key, Linux becomes the default start, through THE one writer of the PC's boot order (Settings > Power uses it
# too: Windows stays in the list). Refused by the firmware = said, the disk is then chosen in the PC's own menu.
suite="choose the disk « $modele » in the PC's boot menu"
if [ -n "$cle" ]; then
  if arch-chroot "$m" sh /usr/lib/coquille/demarrage.sh defaut linux; then suite="Linux starts by itself"
  else echo "NOTE: the PC refused the new boot entry"; fi
  sh "$ici/cle-usb/cle-du-pc.sh" "$m/efi/MOK.cer"   # Secure Boot on: this PC's key, asked once at the first start
fi
sync; demonter "$m"; sh "$ici/disque-chiffre.sh" fermer
echo "INSTALLED: restart, $suite."
