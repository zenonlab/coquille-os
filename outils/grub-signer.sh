#!/bin/sh
# GPG signatures of GRUB (installed in /usr/local/bin/grub-signer by outils/installer.sh).
# Why: under Secure Boot WITHOUT shim, GRUB 2.16 has no verifier (manual « UEFI secure boot and shim ») and refuses
# the kernel (« verification requested but nobody cares », measured in the VM on 01/12). The official way (GRUB 2.16 manual,
# « Using GPG-style digital signatures »): public key embedded by grub-install --pubkey ⇒ check_signatures=enforce,
# and EACH file read by GRUB has its detached .sig signature. Loop taken from the manual (cfg, lst, mod, vmlinuz, initrd,
# grubenv), plus ALL *.img (initramfs AND microcode amd-ucode.img, loaded as initrd: seen refused without .sig, 01/12).
# Restarted by grub-signer.path at each change of /boot (kernel, grub.cfg, grub-btrfs.cfg): a pass that signs nothing
# writes nothing ⇒ its own writes start one more pass, never a loop.
# 🛑 A FILE IS SIGNED OR NOT BY ITS CONTENT, NEVER BY ITS DATE (30/12/2026, the operator's real PC, one restart away from no Linux
#    at all): pacman gives a file the date it was BUILT; amd-ucode.img came with an update, dated before the signature of the
#    old one ⇒ « already signed » ⇒ GRUB: « bad signature ». $g/signed keeps what was signed: « <sha256 of the file> <sha256 of
#    its .sig> <file> »; anything else than that very pair is signed again. Missing (first pass, old version) = everything signed.
# 🛑 NEVER sign before sbctl: sbctl modifies the kernel (EFI signature); the .sig must cover the FINAL file. The
#    .path restarts after each write, so the order catches up by itself.
set -eu
g=/var/lib/grub-gpg
[ -d "$g" ] || { echo "REFUSED: GRUB key missing ($g)"; exit 2; }
n=0; t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
sums() { find /boot -type f "$@" -exec sha256sum {} + 2>/dev/null || true; }   # a file gone meanwhile: no line, judged below
sums > "$t/now"; [ -f "$g/signed" ] || : > "$g/signed"
# ⚠️ EVERY ordinary file of /boot (superset of the manual's list): a guessed list has already missed the microcode.
find /boot -type f ! -name '*.sig' | awk -v now="$t/now" -v kept="$g/signed" '
  BEGIN { while ((getline l < now) > 0) sum[substr(l, 67)] = substr(l, 1, 64)
          while ((getline l < kept) > 0) ok[l] = 1 }
  !((sum[$0] " " sum[$0 ".sig"] " " $0) in ok)' > "$t/due"
while IFS= read -r f; do
  # 🛑 --ignore-valid-from --ignore-time-conflict MANDATORY (GnuPG manual): clock late at startup (RTC at
  #    Windows' local time read as UTC, NTP not there yet) ⇒ key « created in the future » ⇒ signature REFUSED ⇒ kernel
  #    updated without .sig ⇒ GRUB refuses to start Linux. Measured in the VM on 02/12 (key « 3465 s in the future »). GRUB
  #    checks no date: these options remove no security.
  # 🛑 A file GONE between find and gpg is another tool's temporary write (grub-btrfs writes grub-btrfs.new then
  #    renames it; its rename restarts this .path): skipped, never fatal. Fake PC, 12/12: « impossible d'ouvrir
  #    /boot/grub/grub-btrfs.new », service failed, the rest of /boot left unsigned until the next trigger. A file still
  #    THERE that gpg cannot sign stays fatal (code 2). Guard 69.
  if ! gpg --homedir "$g" --batch --yes --ignore-valid-from --ignore-time-conflict --detach-sign -o "$f.sig" "$f" < /dev/null; then
    [ -e "$f" ] && exit 2
    rm -f "$f.sig"; continue
  fi
  n=$((n + 1))
done < "$t/due"
# The file's sum is the one read BEFORE its signature: changed in between, it no longer matches and the next pass signs it again.
if [ "$n" -gt 0 ]; then
  sums -name '*.sig' > "$t/sigs"
  awk -v sigs="$t/sigs" 'BEGIN { while ((getline l < sigs) > 0) s[substr(l, 67)] = substr(l, 1, 64) }
    { f = substr($0, 67); if ((f ".sig") in s) print substr($0, 1, 64) " " s[f ".sig"] " " f }' "$t/now" > "$g/signed.new"
  mv "$g/signed.new" "$g/signed"
fi
echo "grub-signer: $n file(s) signed"
