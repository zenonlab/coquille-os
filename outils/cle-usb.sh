#!/bin/sh
# THE INSTALL USB KEY, in one command (goal of 23/12/2026: « the OS given to other people, and it works on their PC »).
# Usage (root, Arch, WSL's or the OS): sh outils/cle-usb.sh [<output folder, default /var/lib/coquille-cle>]
#   ⇒ <folder>/coquille.iso, to write on a USB key (any image writer), started on ANY UEFI PC, Secure Boot on or off.
#        sh outils/cle-usb.sh --sortie [<output folder>]   the key given to other people: made from HEAD, EVERY trial
#        sh outils/cle-usb.sh --essais [<output folder>]   the trials the last image made still lacks, nothing made again
# 🛑 ONLY WHAT THE CHANGE TOUCHES (operator, 27/12/2026: « we do not have 30 minutes each time »; a changed startup script
#    had remade the packages, the image and three installs). Without --sortie: nothing that installs changed since the key's
#    commit (`installe`) ⇒ nothing is made; otherwise the image and the FIRST trial. An unknown file counts as installing.
# 🛑 AN IMAGE NOBODY TRIED NEVER GETS THAT NAME (25/12/2026, the trials were started by hand): it is made in <folder>/neuve,
#    every line of ESSAIS is played on it (cle-usb/essai.sh, virtual PCs), and only all green does it take the name, its
#    trials written beside it (coquille.iso.essais). One red: the key before it stays, the new one is named and kept apart.
# On the key, and nothing else:
#   - an Arch live (archiso, Arch's own tool) whose first screen is outils/cle-usb/assistant.sh, with the whole desktop in it:
#     « Try the desktop » opens the real one (outils/cle-usb/essayer.sh), nothing written on the PC;
#   - EVERY package installer.sh can ask for, signed by Arch (paquets/), so the installation needs NO network;
#   - the coquille's signed repository (depot/): the newest coquille and tools, judged fresh HERE (the key cannot);
#   - Fedora's signed shim, GRUB and kernel to start it (cle-usb/demarrage-signe.sh), nothing to enrol first;
#   - the PUBLIC tree of the repository (outils/publier-public.sh --arbre) as ONE commit by a neutral author.
# 🛑 NEVER the working folder, its history, its author nor a file of publication-privee.txt: the key leaves this PC.
# 🛑 `copytoram=n` in the boot line: on a PC with enough memory archiso copies itself to RAM then UNMOUNTS the key, and
#    the packages with it. Two entries: the PC's own graphics driver, then `nomodeset` (« simple display », the firmware's
#    screen) for a PC whose driver shows nothing. GRUB lists the highest file name first: 01 before 00.
# The live, desktop included, is laid out in memory: `assez_de_place` measures it first and has the idle bench VM give way.
# 🛑 Heavy (packing): through the memory door (lancer_par_porte). Space: ONE image kept, the previous one replaced; the
#    packages are hard links to pacman's cache (no second copy). Work in memory. Guard 202.
set -eu
ici=$(cd "$(dirname "$0")" && pwd); depot=$(cd "$ici/.." && pwd)
. "$depot/coquille/outils/lieux.sh"
refus() { echo "REFUSED: $*"; exit 2; }
# The live's own packages: the commands installer.sh, choix.sh and assistant.sh call (proven by essai.sh).
VIVANT="base linux mkinitcpio mkinitcpio-archiso gptfdisk dosfstools btrfs-progs arch-install-scripts parted git gnupg
pacman-contrib gettext sbsigntools libarchive binutils openssl curl kmod efibootmgr libxkbcommon gum kbd mokutil"
# Packages of the desktop the live does WITHOUT: what develops the system, and the second browser that serves only that.
# Everything else of paquets.txt is there: what is tried is what will be installed.
SANS_ESSAI="rust nodejs npm mold cargo-deny time rsync tailscale android-tools chromium"
bureau_vivant() { grep -vE '^[[:space:]]*(#|-|$)' "$depot/paquets.txt" | grep -vxF "$(printf '%s\n' $SANS_ESSAI)"; printf '%s\n' linux-firmware coquille; }
# The PCs it is tried on, one per line, the options of cle-usb/essai.sh: each way of starting, of encrypting and each kind
# of disk is there at least once; the first is the most common one (sold with Windows, Secure Boot on).
ESSAIS='--avec-windows --sans-chiffrement
--avec-windows --sans-secure-boot
--'
# Files no installation reads: the bench proves them on its VM, the installed system receives them by its package or its
# copy of the repository. 🛑 Closed on what is not listed: any other file asks for an installation.
installe() {   # installe <path>: does an installation have to prove this file?
  case $1 in
    tests/*|spec/*|*.md|.git*|.assay*|.batch-backlog|assay.conf|forge.conf|stack.conf|vm_*.sh|publier.sh) return 1 ;;
    *.ps1|outils/essayer-os/*|outils/essayer-session.sh|outils/essai-*.sh|outils/cle-usb/session*) return 1 ;;
    coquille/src/*|coquille/crates/*|coquille/translations/*|coquille/voice/*|coquille/proto-*) return 1 ;;
    hyprland.lua|hyprlock.conf|hypridle.conf|hyprsunset.conf|foot.ini|gtk*|qt6ct*|mpv*|emojis-*.txt|mimeapps.list|thunar-apercu.xml) return 1 ;;
    outils/repliquer*|outils/claude-demarrage.sh) return 1 ;;
  esac
}
a_reinstaller() {   # a_reinstaller <commit of the key>: the changed files that ask for an installation, nothing = the key stands
  g() { git -c safe.directory='*' -c core.quotePath=false -C "$depot" "$@"; }
  [ -n "$1" ] && g cat-file -e "$1^{commit}" 2>/dev/null || { echo "no key of a known commit"; return 0; }
  g diff --name-only --no-renames "$1" HEAD | while IFS= read -r p; do if installe "$p"; then echo "$p"; fi; done
}
MIROIR='https://geo.mirror.pkgbuild.com/$repo/os/$arch'

conf_cle() {   # conf_cle <folder of the packages> <folder of the coquille's repository>: the live's pacman.conf
  # core and extra are Arch's OWN databases, frozen with the packages: the installed system finds its usual names.
  # CacheDir = the key itself: pacman reads each package where it lies, nothing is copied first (the live is in memory).
  printf '%s\n' '[options]' 'Architecture = auto' 'SigLevel = Required DatabaseOptional' 'LocalFileSigLevel = Optional' \
    "CacheDir = $1/" "CacheDir = $2/" '[core]' "Server = file://$1" '[extra]' "Server = file://$1"
}
transactions() {   # the package sets installer.sh asks pacman for, one per line (system + desktop; then each driver)
  sh "$ici/installer.sh" --paquets
  grep -vE '^[[:space:]]*(#|$)|^fichier ' "$ici/pilotes-graphiques.txt" | cut -d' ' -f3-
  echo "coquille zenonlab-outils"
}
depot_frais() {   # depot_frais <target>: the signed database and the NEWEST package of each name, nothing older
  v=$(sh "$ici/depot-paquets.sh" verifier) || refus "coquille repository: $(echo "$v" | tail -n 1)"
  s=$(echo "$v" | tail -n 1); mkdir -p "$1"
  for f in "$s"/coquille.db.tar.zst "$s"/coquille.files.tar.zst $(for n in coquille zenonlab-outils; do ls "$s/$n"-[0-9]*.pkg.tar.zst | sort -V | tail -n 1; done); do
    install -m 644 "$f" "$f.sig" "$1/"
  done
  for b in db files; do ln -sf "coquille.$b.tar.zst" "$1/coquille.$b"; ln -sf "coquille.$b.tar.zst.sig" "$1/coquille.$b.sig"; done
}
paquets_figes() {   # paquets_figes <work> <target> <repository>: every package of `transactions`, its signature, Arch's databases
  t=$1; mkdir -p "$t/base" "$2"; rm -f "$2"/*
  { printf '%s\n' '[options]' 'Architecture = auto' 'SigLevel = Required DatabaseOptional' 'ParallelDownloads = 5' '[core]' "Server = $MIROIR" '[extra]' "Server = $MIROIR"
    printf '%s\n' '[coquille]' 'SigLevel = Never' "Server = file://$3"; } > "$t/fabrique.conf"   # names only: checked by depot_frais
  pacman --config "$t/fabrique.conf" --dbpath "$t/base" -Sy >/dev/null || refus "Arch's databases not reachable"
  transactions > "$t/transactions"
  # Each set is resolved alone AND after the system: what pacman picks depends on what is already asked for.
  systeme=$(head -n 1 "$t/transactions")
  while read -r l; do
    # shellcheck disable=SC2086
    pacman --config "$t/fabrique.conf" --dbpath "$t/base" -Sp --print-format '%r %n %f' $systeme $l || exit 1
  done < "$t/transactions" > "$t/resolus" || refus "a package set does not resolve: $(tail -n 1 "$t/resolus")"
  awk '$1 != "coquille"' "$t/resolus" | sort -u > "$t/liste"
  cut -d' ' -f1,2 "$t/liste" | tr ' ' / | xargs pacman --config "$t/fabrique.conf" --dbpath "$t/base" --cachedir /var/cache/pacman/pkg -Sw --noconfirm > "$t/telecharges.log" 2>&1 \
    || refus "download: $(tail -n 2 "$t/telecharges.log" | tr '\n' ' ')"
  cut -d' ' -f3 "$t/liste" | while read -r f; do
    ln "/var/cache/pacman/pkg/$f" "/var/cache/pacman/pkg/$f.sig" "$2/" || exit 1
  done || refus "a package or its signature is missing from pacman's cache"
  install -m 644 "$t/base/sync/core.db" "$t/base/sync/extra.db" "$2/"
  echo "packages: $(grep -c . "$t/liste"), $(du -csm "$2"/*.zst | tail -n 1 | cut -f1) MiB"
}
prouver_ferme() {   # prouver_ferme <work> <packages> <repository>: the key ALONE answers every set (no network address left)
  t=$1/ferme; rm -rf "$t"; mkdir -p "$t"; conf_cle "$2" "$3" > "$t.conf"; sh "$ici/depot-paquets.sh" conf "$3" >> "$t.conf"
  sed -i 's/^SigLevel = Required$/SigLevel = Never/' "$t.conf"   # the key's signatures: judged by depot_frais, the target's keyring at install
  pacman --config "$t.conf" --dbpath "$t" -Sy >/dev/null || refus "the key's own databases do not read"
  systeme=$(head -n 1 "$1/transactions")
  while read -r l; do
    # shellcheck disable=SC2086
    pacman --config "$t.conf" --dbpath "$t" -Sp $systeme $l || exit 1
  done < "$1/transactions" > "$t.urls" || refus "the key does not answer a package set"
  sort -u "$t.urls" | sed 's#^file://##' | while read -r f; do [ -f "$f" ] && [ -f "$f.sig" ] || { echo "$f"; exit 1; }; done > "$t.absents" \
    || refus "missing on the key: $(cat "$t.absents")"
}
arbre_public() {   # arbre_public <target>: the public tree, one commit, neutral author
  m=$(mktemp); echo "Install key" > "$m"
  a=$(cd "$depot" && sh "$ici/publier-public.sh" "$m" --arbre | sed -n 's/^public tree: \([0-9a-f]*\).*/\1/p'); rm -f "$m"
  [ -n "$a" ] || refus "no public tree (outils/publier-public.sh --arbre)"
  mkdir -p "$1"; git -c safe.directory='*' -C "$depot" archive "$a" | tar -x -C "$1"
  g() { git -C "$1" -c core.autocrlf=false -c user.name=coquille -c user.email=coquille@localhost "$2" "$3" ${4:+"$4"} ${5:+"$5"}; }
  g "$1" init -q; g "$1" add -A; g "$1" commit -q -m "coquille"
  # What leaves is what was declared: the same tree, byte for byte.
  [ "$(git -C "$1" rev-parse 'HEAD^{tree}')" = "$a" ] || refus "the tree on the key is not the public tree"
}
profil() {   # profil <target> <repository of the signed kernel> <the coquille's repository>: archiso's profile (the public tree is made inside)
  r=$1/airootfs; mkdir -p "$r/etc/mkinitcpio.conf.d" "$r/etc/systemd/system/getty@tty1.service.d" "$r/etc/pacman.d" "$r/root" "$r/var/lib/coquille" "$r/var/cache/shim" "$1/efiboot/loader/entries"
  printf '%s\n' '# shellcheck shell=bash disable=SC2034' 'iso_name=coquille' 'iso_label=COQUILLE' 'iso_publisher=coquille' 'iso_application="coquille installation"' \
    'iso_version=1' 'install_dir=arch' "buildmodes=('iso')" "bootmodes=('uefi.systemd-boot')" 'pacman_conf=pacman.conf' 'airootfs_image_type=erofs' \
    "airootfs_image_tool_options=('-zlz4hc' -E 'ztailpacking')" 'file_permissions=(["/etc/shadow"]="0:0:400" ["/root"]="0:0:750")' > "$1/profiledef.sh"
  { printf '%s\n' "$VIVANT" | tr ' ' '\n'; bureau_vivant; } | sort -u > "$1/packages.x86_64"
  # `cle` FIRST: its `linux` (Fedora's signed kernel, checked by sha256) is the one the live gets, never Arch's.
  printf '%s\n' '[options]' 'Architecture = auto' 'SigLevel = Required DatabaseOptional' '[cle]' 'SigLevel = Never' "Server = file://$2" \
    '[core]' "Server = $MIROIR" '[extra]' "Server = $MIROIR" > "$1/pacman.conf"
  # The coquille's package: judged by depot_frais. Manuals and headers serve nobody here (the live is built in memory).
  printf '%s\n' '[coquille]' 'SigLevel = Never' "Server = file://$3" >> "$1/pacman.conf"
  sed -i '1a NoExtract = usr/share/man/* usr/share/doc/* usr/share/gtk-doc/* usr/include/* usr/lib/*.a' "$1/pacman.conf"
  printf 'timeout 2\ndefault 01-coquille.conf\n' > "$1/efiboot/loader/loader.conf"
  # `cow_spacesize`: what the live may write (in memory, taken only as it is used); archiso's 256 MB hold no session.
  entree() { printf '%s\n' "title   $1" 'linux   /%INSTALL_DIR%/boot/%ARCH%/vmlinuz-linux' 'initrd  /%INSTALL_DIR%/boot/%ARCH%/initramfs-linux.img' \
    'options archisobasedir=%INSTALL_DIR% archisosearchuuid=%ARCHISO_UUID% copytoram=n cow_spacesize=50% fbcon=nodefer systemd.firstboot=off quiet loglevel=3'"$2"; }
  entree coquille '' > "$1/efiboot/loader/entries/01-coquille.conf"
  entree 'coquille (simple display)' ' nomodeset' > "$1/efiboot/loader/entries/00-coquille.conf"
  # Read LAST (zz): the coquille's package adds its own hook there, for a system that has snapshots to go back to.
  echo 'HOOKS=(base udev modconf archiso block filesystems)' > "$r/etc/mkinitcpio.conf.d/zz-cle.conf"
  # Never on the key: the clock of a PC set over the network (Windows keeps it in local time), the updates of the copied
  # repository, and a console prompt where the desktop opens (tty3).
  for u in systemd-timesyncd.service coquille-depot.service autovt@tty3.service; do ln -s /dev/null "$r/etc/systemd/system/$u"; done
  echo 'root::14871::::::' > "$r/etc/shadow"; echo coquille > "$r/etc/hostname"; echo 'LANG=C.UTF-8' > "$r/etc/locale.conf"
  # The mirrors of the INSTALLED system (pacstrap copies this file); the live itself only knows the key.
  echo "Server = $MIROIR" > "$r/etc/pacman.d/mirrorlist"
  conf_cle /run/archiso/bootmnt/paquets /run/archiso/bootmnt/depot > "$r/etc/pacman.conf"
  ln -s /run/archiso/bootmnt/depot "$r$DEPOT_LOCAL"
  # The one screen: root's console starts the assistant; it ends ⇒ the console restarts it. tty2 stays a plain console.
  printf '%s\n' '[Service]' 'ExecStart=' 'ExecStart=-/usr/bin/agetty --skip-login --nonewline --noissue --autologin root --noclear %I $TERM' > "$r/etc/systemd/system/getty@tty1.service.d/assistant.conf"
  echo '[ "$(tty)" = /dev/tty1 ] && exec sh /root/coquille-os/outils/cle-usb/assistant.sh' > "$r/root/.bash_profile"
  : > "$r/root/.hushlogin"
  arbre_public "$r/root/coquille-os"
  # Microsoft's shim: outils/poser-shim.sh takes its pinned package from there instead of the network, and checks it.
  f=$(sh "$ici/cle-usb/demarrage-signe.sh" prendre "$(sed -n 's/^sha=//p' "$ici/poser-shim.sh")" "$(sed -n 's/^url=//p' "$ici/poser-shim.sh")") || refus "shim not available"
  install -m 644 "$f" "$r/var/cache/shim/"
}
# What the image is laid out in, in memory (said at the end of each run, « laid out in memory »). 🛑 MEASURED before anything
# is made: /dev/shm is shared (the bench's frozen VM alone held 1.5 GB), and an image out of room dies after minutes with a
# bare « No space left on device » (24/12/2026). The idle bench VM is asked to give way first, by its own door.
# 8,004 MiB measured on 24/12/2026, and room for the desktop to grow.
TRAVAIL_MO=8800
memoire_libre() { awk '/^MemAvailable:/ { print int($2 / 1024) }' "${MEMINFO:-/proc/meminfo}"; }
assez_de_place() {
  [ "$(memoire_libre)" -lt "$TRAVAIL_MO" ] || return 0
  sh "$depot/tests/banc/vm-idle-stop.sh" short
  # Then an idle build zone (lieux.sh, ONE door; kept while a build holds it): 24/12/2026, 4,220 MB held for a finished build.
  place_hote "$TRAVAIL_MO" || true
  l=$(memoire_libre); [ "$l" -ge "$TRAVAIL_MO" ] || refus "$l MiB of memory free, the image is laid out in $TRAVAIL_MO: close what holds it, then start again"
}
faire() {   # faire <output folder>
  sortie=$1; w=/dev/shm/coquille-cle; paquets=$sortie/paquets
  # Every mount of an interrupted run let go BEFORE anything is erased (its packages are hard links, its /proc is ours).
  liberer() { findmnt -rno TARGET | grep "^$w/" | sort -r | while read -r p; do umount "$p"; done; ! findmnt -rno TARGET | grep -q "^$w/" || refus "a mount is still held under $w"; rm -rf "$w"; }
  place=$(findmnt -bno SIZE /dev/shm); liberer; trap 's=$?; set +e; liberer; mount -o "remount,size=$place" /dev/shm; exit $s' EXIT
  rm -rf "$sortie/neuve"; mkdir -p "$w" "$sortie"; assez_de_place
  # Room for the image BESIDE what others already keep there, never a total that counts them out.
  mount -o "remount,size=$(($(df -m --output=used /dev/shm | tail -n 1) + TRAVAIL_MO))m" /dev/shm
  echo "1/4 packages"; depot_frais "$w/depot"; paquets_figes "$w" "$paquets" "$w/depot"; prouver_ferme "$w" "$paquets" "$w/depot"
  echo "2/4 live system"; sh "$ici/cle-usb/demarrage-signe.sh" paquet "$w/signe"; profil "$w/profil" "$w/signe" "$w/depot"
  # What the INSTALLED kernel drives, made from the key's own packages: the assistant tells before installing.
  sh "$ici/pilotes-du-pc.sh" table "$paquets" "$w/profil/airootfs/var/lib/coquille/pilotes" || refus "no drivers table"
  sh "$ici/pilotes-du-pc.sh" couverture "$w/profil/airootfs/var/lib/coquille/pilotes" || refus "less hardware supported than the last key"
  # Beside the live's compressed image, never inside it: read straight from the key, packed once by Arch already.
  mkdir -p "$w/travail/iso/paquets" "$w/travail/iso/depot" "$w/iso"
  # Placed before archiso runs: it copies the whole EFI folder of the image into the partition the PC starts from.
  sh "$ici/cle-usb/demarrage-signe.sh" efi "$w/travail/iso/EFI/BOOT"
  mount --bind "$paquets" "$w/travail/iso/paquets"; mount --bind "$w/depot" "$w/travail/iso/depot"
  echo "3/4 image"; mkarchiso -w "$w/travail" -o "$sortie/neuve" "$w/profil" > "$sortie/mkarchiso.log" 2>&1 || refus "mkarchiso: $(tail -n 3 "$sortie/mkarchiso.log" | tr '\n' ' ')"
  echo "laid out in memory: $(du -xsm "$w" | cut -f1) MiB for $TRAVAIL_MO"
  sh "$ici/cle-usb/demarrage-signe.sh" verifier "$(ls "$sortie"/neuve/*.iso)"
  mv "$sortie"/neuve/*.iso "$sortie/neuve/coquille.iso"
  (cd "$sortie/neuve" && sha256sum coquille.iso > coquille.iso.sha256)
  git -c safe.directory='*' -C "$depot" rev-parse HEAD > "$sortie/neuve/coquille.iso.commit"
  echo "4/4 image made ($(du -m "$sortie/neuve/coquille.iso" | cut -f1) MiB, commit $(git -c safe.directory='*' -C "$depot" rev-parse --short HEAD)), not tried yet"
}
essayer_puis_nommer() {   # essayer_puis_nommer <output folder> [<first trials only>]: all green, then the name; the first red stops there
  # The image waiting for its name, otherwise the named key: a trial already green on these very bytes is not played again.
  neuve=$1/neuve; n=0; [ -s "$neuve/coquille.iso" ] || neuve=$1; [ -s "$neuve/coquille.iso" ] || refus "no image to try in $1"
  touch "$neuve/coquille.iso.essais"
  while IFS= read -r options; do
    n=$((n + 1)); [ "$n" -le "${2:-$n}" ] || break
    [ "$options" != -- ] || options=
    ! grep -q "^trial $n green: " "$neuve/coquille.iso.essais" || continue
    # shellcheck disable=SC2086 # several options
    sh "$ici/cle-usb/essai.sh" $options "$neuve/coquille.iso" "/dev/shm/essai-cle-photos-$n" > "$1/essai-$n.log" 2>&1 < /dev/null \
      || refus "trial $n « $options » is red: $({ grep -aE 'RED|REFUSED' "$1/essai-$n.log" || tail -n 2 "$1/essai-$n.log"; } | head -n 1) ($1/essai-$n.log). The image stays in $neuve, the key before it is unchanged"
    echo "trial $n green: ${options:-new disk, encrypted, Secure Boot on} ($(grep -ac 'KEY-OS OK' "$1/essai-$n.log") checks)" | tee -a "$neuve/coquille.iso.essais"
  done <<E
$ESSAIS
E
  if [ "$neuve" != "$1" ]; then mv -f "$neuve"/coquille.iso* "$1/"; rmdir "$neuve"; fi
  install -m 644 "$ici/cle-usb/guide.txt" "$ici/cle-usb/guide.fr.txt" "$1/"   # handed out with the image
  echo "KEY READY: $1/coquille.iso, tried on $(grep -c ' green: ' "$1/coquille.iso.essais") of $(echo "$ESSAIS" | wc -l) PCs"
}
[ "$(id -u)" -eq 0 ] || refus "to be run as root"
# The job writes its own log: no redirection nor quoting crosses the door (WSL evaluates its command a second time).
if [ "${1:-}" = --faire ]; then faire "$2" > "$2/fabrique.log" 2>&1; exit 0; fi
if [ "${1:-}" = --essais ]; then essayer_puis_nommer "${2:-/var/lib/coquille-cle}"; exit 0; fi
combien=1; if [ "${1:-}" = --sortie ]; then combien=; shift; fi
sortie=${1:-/var/lib/coquille-cle}
commit=$(cat "$sortie/coquille.iso.commit" 2>/dev/null || true)
if [ -n "$combien" ]; then
  change=$(a_reinstaller "$commit")
  [ -n "$change" ] || { echo "KEY UNCHANGED: nothing that installs changed since its commit $commit; the bench proves the rest (--sortie makes the key of HEAD)"; exit 0; }
  echo "an installation is needed for: $(echo "$change" | tr '\n' ' ')"
elif [ "$commit" = "$(git -c safe.directory='*' -C "$depot" rev-parse HEAD)" ]; then essayer_puis_nommer "$sortie"; exit 0; fi
for p in mkarchiso mkfs.erofs xorriso mcopy pacman curl bsdtar zstd sbverify sfdisk; do command -v "$p" >/dev/null || refus "$p missing on the PC that makes the key (pacman -S archiso)"; done
[ -z "$(git -c safe.directory='*' -C "$depot" status --porcelain 2>/dev/null | head -n 1)" ] || [ "$ATELIER" = wsl ] || refus "uncommitted changes: the key carries HEAD"
assez_de_place
mkdir -p "$sortie"; journal=$sortie/fabrique.log; : > "$journal"
# The package follows the code first (built, signed, published by the real installation's own tool), outside the door's job.
sh "$ici/paquet-frais.sh" || refus "the coquille package could not be refreshed"
lancer_par_porte coquille-cle "install key" $((TRAVAIL_MO + 400)) "$(nproc)" sh "$ici/cle-usb.sh" --faire "$sortie"
p=$(systemctl show -p MainPID --value coquille-cle.service); [ "$p" = 0 ] || tail --pid="$p" -f /dev/null
cat "$journal"; grep -q '^4/4 image made ' "$journal" || exit 1
essayer_puis_nommer "$sortie" $combien
