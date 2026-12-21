#!/bin/sh
# GPG signatures of GRUB (installed in /usr/local/bin/grub-signer by outils/installer.sh).
# Why: under Secure Boot WITHOUT shim, GRUB 2.16 has no verifier (manual « UEFI secure boot and shim ») and refuses
# the kernel (« verification requested but nobody cares », measured in the VM on 01/12). The official way (GRUB 2.16 manual,
# « Using GPG-style digital signatures »): public key embedded by grub-install --pubkey ⇒ check_signatures=enforce,
# and EACH file read by GRUB has its detached .sig signature. Loop taken from the manual (cfg, lst, mod, vmlinuz, initrd,
# grubenv), plus ALL *.img (initramfs AND microcode amd-ucode.img, loaded as initrd: seen refused without .sig, 01/12).
# Restarted by grub-signer.path at each change of /boot (kernel, grub.cfg, grub-btrfs.cfg): only signs what has
# no .sig or whose file is newer than its .sig ⇒ its own writes restart nothing (no loop).
# 🛑 NEVER sign before sbctl: sbctl modifies the kernel (EFI signature); the .sig must cover the FINAL file. The
#    .path restarts after each write, so the order catches up by itself.
set -eu
g=/var/lib/grub-gpg
[ -d "$g" ] || { echo "REFUSED: GRUB key missing ($g)"; exit 2; }
n=0
# ⚠️ EVERY ordinary file of /boot (superset of the manual's list): a guessed list has already missed the microcode.
for f in $(find /boot -type f ! -name '*.sig'); do
  [ -f "$f.sig" ] && [ ! "$f" -nt "$f.sig" ] && continue
  # 🛑 --ignore-valid-from --ignore-time-conflict MANDATORY (GnuPG manual): clock late at startup (RTC at
  #    Windows' local time read as UTC, NTP not there yet) ⇒ key « created in the future » ⇒ signature REFUSED ⇒ kernel
  #    updated without .sig ⇒ GRUB refuses to start Linux. Measured in the VM on 02/12 (key « 3465 s in the future »). GRUB
  #    checks no date: these options remove no security.
  # 🛑 A file GONE between find and gpg is another tool's temporary write (grub-btrfs writes grub-btrfs.new then
  #    renames it; its rename restarts this .path): skipped, never fatal. Fake PC, 12/12: « impossible d'ouvrir
  #    /boot/grub/grub-btrfs.new », service failed, the rest of /boot left unsigned until the next trigger. A file still
  #    THERE that gpg cannot sign stays fatal (code 2). Guard 69.
  if ! gpg --homedir "$g" --batch --yes --ignore-valid-from --ignore-time-conflict --detach-sign -o "$f.sig" "$f"; then
    [ -e "$f" ] && exit 2
    rm -f "$f.sig"; continue
  fi
  n=$((n + 1))
done
echo "grub-signer: $n file(s) signed"
