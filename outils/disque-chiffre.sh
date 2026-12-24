#!/bin/sh
# THE ENCRYPTED DISK (24/12/2026): a stolen laptop gives nothing. One place for everything that touches LUKS.
# Usage (root; the phrase ALWAYS on standard input, never an argument: readable in ps):
#   disque-chiffre.sh juger <word of clavier-xkb.sh>              is this phrase usable? code 0, or 2 = one of its signs is refused
#   disque-chiffre.sh poser <partition> <word>                    encrypts, opens it, prints the opened device
#   disque-chiffre.sh systeme <target root>                      what the installed system needs, BEFORE its packages
#   disque-chiffre.sh fermer                                     closes it (nothing open = nothing done)
# The WHOLE system is inside, /boot too: a snapshot keeps its own kernel, `revenir` and the snapshots menu stay as they are.
# So GRUB asks for the phrase, once; the kernel then opens the disk with a key kept INSIDE the encrypted disk.
# 🛑 GRUB reads the firmware's keyboard, an American one, whatever the owner's: an AZERTY owner would be locked out. The
#    phrase is stored TWICE: as an American keyboard reads the SAME KEYS (GRUB), and as it is written (a repair key).
#    A sign that needs AltGr, or the key American keyboards lack, has no equivalent: refused before any write.
# 🛑 Argon2id FIXED (256 MiB, 4 passes, 1 lane), never cryptsetup's own measure: it times THIS processor with all its
#    cores and up to 1 GiB, GRUB computes with one core in the firmware's memory (RFC 9106 asks 64 MiB and 3 passes at least).
set -eu
ici=$(cd "$(dirname "$0")" && pwd)
nom=coquille-root
refus() { echo "REFUSED: $*" >&2; exit 2; }
# touches <layout> <variant>: « code point, key, Shift or nothing » of every sign one key gives there. ASKED to xkbcli.
touches() {
  for p in $(seq 32 126) $(seq 161 255); do
    xkbcli how-to-type --disable-compose --layout "$1" --variant "$2" "$p" 2>/dev/null | awk -v p="$p" '
      /^=== Direct/ { d = 1; next } /^===/ { d = 0 }
      d && /^[0-9]/ { k = $1; m = $0; sub(/^.*\[ */, "", m); sub(/ *\].*$/, "", m)
        if ((m == "" || m == "Shift") && k != 94) { print p, k, (m == "" ? "-" : m); exit } }'
  done
}
# americaine <word>: the phrase of standard input, as an American keyboard reads the same keys.
americaine() {
  _d=${1%%/*}; _v=${1#*/}; _v=${_v%%/*}
  _t=$(mktemp -d); touches "${_d%%,*}" "${_v%%,*}" > "$_t/ici"; touches us "" > "$_t/us"
  _r=0; LC_ALL=C.UTF-8 awk -v us="$_t/us" -v la="$_t/ici" '
    BEGIN { while ((getline l < us) > 0) { split(l, a, " "); signe[a[2] a[3]] = sprintf("%c", a[1] + 0) }
            while ((getline l < la) > 0) { split(l, a, " "); touche[sprintf("%c", a[1] + 0)] = a[2] a[3] } }
    NR == 1 { n = split($0, c, ""); if (n < 8) exit 3
      for (i = 1; i <= n; i++) { if (!(c[i] in touche) || !(touche[c[i]] in signe)) exit 3; r = r signe[touche[c[i]]] }
      printf "%s", r }
    END { if (!NR) exit 3 }' || _r=2
  rm -rf "$_t"; return $_r
}
case ${1:-} in
  juger) americaine "${2:?"keyboard"}" > /dev/null || refus "phrase: 8 signs at least, each typed with one key (Shift allowed)" ;;
  poser)
    p=${2:?"partition"}
    [ -b "$p" ] || refus "$p is not a partition"
    IFS= read -r ecrite || [ -n "$ecrite" ] || refus "no phrase"
    grub=$(printf '%s\n' "$ecrite" | americaine "${3:?"keyboard"}") || refus "phrase: 8 signs at least, each typed with one key (Shift allowed)"
    modprobe dm-crypt 2>/dev/null || true
    umask 077; t=$(mktemp -d -p /dev/shm); trap 's=$?; set +e; rm -rf "$t"; exit $s' EXIT
    printf '%s' "$grub" > "$t/grub"; printf '%s' "$ecrite" > "$t/ecrite"; head -c 64 /dev/urandom > "$t/noyau"
    kdf="--pbkdf argon2id --pbkdf-memory 262144 --pbkdf-parallel 1 --pbkdf-force-iterations 4"
    # shellcheck disable=SC2086 # options, several words
    cryptsetup luksFormat -q --type luks2 --key-slot 0 $kdf --label coquille "$p" "$t/grub" >&2
    # The kernel's key is 64 random bytes: nothing to slow down, the start does not wait for a computation.
    cryptsetup luksAddKey -q --key-slot 2 --pbkdf pbkdf2 --pbkdf-force-iterations 1000 --key-file "$t/grub" "$p" "$t/noyau"
    # shellcheck disable=SC2086
    [ "$grub" = "$ecrite" ] || cryptsetup luksAddKey -q --key-slot 1 $kdf --key-file "$t/noyau" "$p" "$t/ecrite"
    cryptsetup open --allow-discards --key-file "$t/noyau" "$p" "$nom"
    # Kept beside the target until its root exists (systeme): root's memory only, erased there.
    rm -rf /run/coquille-chiffre; mkdir -p /run/coquille-chiffre
    cp "$t/noyau" /run/coquille-chiffre/noyau; cryptsetup luksUUID "$p" > /run/coquille-chiffre/uuid
    echo "/dev/mapper/$nom" ;;
  systeme)
    m=${2:?"target root"}; s=/run/coquille-chiffre; [ -s "$s/noyau" ] || refus "nothing encrypted by « poser »"
    mkdir -p "$m/etc/mkinitcpio.conf.d"; install -d -m 700 "$m/etc/cryptsetup-keys.d"
    install -m 600 "$s/noyau" "$m/etc/cryptsetup-keys.d/$nom.key"
    # crypttab(5): read in the initramfs; discard = the SSD learns which blocks are free (as Fedora and Ubuntu do).
    printf '%s UUID=%s /etc/cryptsetup-keys.d/%s.key discard\n' "$nom" "$(cat "$s/uuid")" "$nom" > "$m/etc/crypttab.initramfs"
    chmod 600 "$m/etc/crypttab.initramfs"
    # Placed before the packages: every initramfs, the first one included, carries it. The image itself is 600 and encrypted.
    printf '%s\n' "# The encrypted disk, opened by the kernel with its own key (outils/disque-chiffre.sh of the installer)." \
      'HOOKS+=(sd-encrypt)' "FILES+=(/etc/cryptsetup-keys.d/$nom.key)" > "$m/etc/mkinitcpio.conf.d/coquille-chiffre.conf"
    rm -rf "$s" ;;
  fermer) rm -rf /run/coquille-chiffre; [ ! -e "/dev/mapper/$nom" ] || cryptsetup close "$nom" ;;
  *) refus "usage: disque-chiffre.sh juger|poser|systeme|fermer" ;;
esac
