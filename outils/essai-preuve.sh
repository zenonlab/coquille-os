#!/bin/sh
# PROOF OF THE SAFETY NETS in the trial VM (placed by `essai-disque.sh preuve`, started at each startup by essai-preuve.service).
# The state lives in /home (subvolume @home): it SURVIVES the rollback of @, which is itself a proof.
# Startup 1: kernels and snapshots in the menu; pacman ⇒ before/after snapshots (snap-pac); /etc witness set BEFORE,
#               broken AFTER; rollback (snapper rollback); restart.
# Startup 2: /etc witness back, trial package missing, /home witness intact ⇒ NETS GREEN; shutdown.
# Each verdict goes out on the serial console: « PREUVE vert|ROUGE <fact> », read by the host.
e=/home/essai-etat; mkdir -p "$e"
v() { if eval "$2"; then echo "PREUVE vert  $1"; else echo "PREUVE ROUGE $1"; fi; }
if [ ! -f "$e/demarrage1" ]; then
  touch "$e/demarrage1"
  v "linux kernel in the menu"       "grep -q \"vmlinuz-linux'\\|vmlinuz-linux \" /boot/grub/grub.cfg"
  v "linux-lts kernel in the menu"   "grep -q vmlinuz-linux-lts /boot/grub/grub.cfg"
  v "started on the default linux kernel (lts as a fallback)" "! uname -r | grep -q lts"
  v "Hyprland retenu (IgnorePkg)"    "grep -q '^IgnorePkg = hyprland' /etc/pacman.conf"
  v "boot order not touched"         "! efibootmgr 2>/dev/null | grep -qi 'arch\\|grub'"
  v "fallback Plasma installed (session listed)"   "[ -f /usr/share/wayland-sessions/plasma.desktop ]"
  v "Hyprland listed next to it"                   "ls /usr/share/wayland-sessions/ | grep -qi hyprland"
  v "Plasma never started by default (Hyprland alone at login)" \
    "sed -n '/^\[initial_session\]/,/^\[/p' /etc/greetd/config.toml | grep -q 'start-hyprland'"
  # Net (d): 4 versions of a witness package (made by essai-disque.sh), version 4 installed, back to 2 from the
  # cache, then paccache (default -k3) keeps only 3.
  c=/var/cache/pacman/pkg; cp /usr/local/share/essai/essai-version-*.pkg.tar.zst "$c/"
  pacman -U --noconfirm "$c/essai-version-4-1-any.pkg.tar.zst" >/dev/null 2>&1
  pacman -U --noconfirm "$c/essai-version-2-1-any.pkg.tar.zst" >/dev/null 2>&1
  v "back to a previous version from the cache (4 → 2)" "[ \"\$(pacman -Q essai-version | cut -d' ' -f2)\" = 2-1 ]"
  paccache -r -c "$c" >/dev/null 2>&1
  v "paccache keeps the last 3 versions (1 erased)" \
    "[ \$(ls $c/essai-version-*.pkg.tar.zst | wc -l) -eq 3 ] && [ ! -e $c/essai-version-1-1-any.pkg.tar.zst ]"
  echo avant > /etc/temoin-essai
  avant=$(snapper -c root list --columns number | tail -1 | tr -d ' ')
  pacman -S --noconfirm --needed tree >/dev/null 2>&1
  apres=$(snapper -c root list --columns number | tail -1 | tr -d ' ')
  v "pacman ⇒ before/after snapshots (snap-pac)" "[ \"\$apres\" -ge \"\$((avant + 2))\" ]"
  pre=$(snapper -c root list --columns number,description | awk '/pacman -S/ {print $1; exit}' | tr -d ' ')
  rm -f /etc/temoin-essai
  echo intact > /home/temoin-essai
  v "rollback to the snapshot from before pacman ($pre)" "revenir $pre"
  grub-mkconfig -o /boot/grub/grub.cfg >/dev/null 2>"$e/mkconfig.err"
  v "snapshots in the menu (grub-btrfs)" "[ -s /boot/grub/grub-btrfs.cfg ]"
  [ -s /boot/grub/grub-btrfs.cfg ] || { tail -4 "$e/mkconfig.err"; ls -la /boot/grub/; } | sed "s/^/PREUVE info /"
  # Secure Boot: firmware in Setup Mode (OVMF secboot VM, empty variables) ⇒ enrolment with Microsoft, like the PC.
  # shim (BOOTX64.EFI, signed by Microsoft) and MokManager (mmx64.efi, signed by Fedora) do NOT carry our key: intended.
  v "boot files signed (sbctl verify, except shim and MokManager)" \
    "! sbctl verify 2>&1 | grep 'is not signed' | grep -v '/EFI/BOOT/BOOTX64.EFI \|/EFI/BOOT/mmx64.efi ' | grep -q ."
  # The VM's clock DELIBERATELY 1 h late (RTC in UTC read as Windows' local time): the signer must hold.
  v "GRUB's GPG signer succeeded despite the late clock" "! systemctl is-failed --quiet grub-signer.service"
  v "automatic re-signing on update (sbctl's pacman hook)" "ls /usr/share/libalpm/hooks/ | grep -q sbctl"
  # Two trial firmwares: Setup Mode (enrolment -m) OR factory Microsoft keys (`demarrer ms`, the shim way of
  # 02/12: the operator's PC as it is, NO key enrolled by us, Secure Boot already enforced from this 1st startup).
  if sbctl status 2>/dev/null | grep -i 'setup mode' | grep -qi enabled; then
    v "keys enrolled with Microsoft (sbctl enroll-keys -m)" "sbctl enroll-keys -m >/dev/null 2>&1"
  else
    v "started by shim UNDER enforced Secure Boot, factory keys (no BIOS)" "sbctl status 2>/dev/null | grep -i 'secure boot' | grep -qi enabled && ls /sys/firmware/efi/efivars/ | grep -q '^MokListRT-'"
  fi
  echo "PREUVE restart"; systemctl reboot
else
  v "system back: /etc witness from before present" "[ -f /etc/temoin-essai ]"
  v "system back: trial package missing"            "! command -v tree >/dev/null"
  v "/home intact after rollback"                    "[ \"\$(cat /home/temoin-essai 2>/dev/null)\" = intact ]"
  v "started UNDER enforced Secure Boot (GRUB and kernel signed)" "sbctl status 2>/dev/null | grep -i 'secure boot' | grep -qi enabled"
  echo "PREUVE fin"; systemctl poweroff
fi
