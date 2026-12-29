# INSTALLER (goal of 01/12/2026): outils/installer.sh writes on Théo's REAL disk, beside his Windows data.
# This check refuses any version that would lose a protection of Windows or a rollback safety net:
# - Windows: confirmation by the disk's model, existing partitions checked intact, NEVER a command that
#   erases/recreates the table (sgdisk -o/-Z/-z/-d, wipefs, parted mklabel; an old Linux replaced = guard 231), NEVER the boot order (--no-nvram --removable);
# - safety nets: btrfs + separate @home, snapper + snap-pac + grub-btrfs, linux AND linux-lts, IgnorePkg hyprland, paccache.timer;
# - btrfs: features DERIVED from the running kernel (`-O list-all`), never a list written by hand, never beyond WSL's kernel.
# couvre: outils/installer.sh poser-bureau.sh outils/essai-disque.sh outils/essai-preuve.sh outils/premier-demarrage.sh outils/revenir.sh outils/grub-signer.sh
# sabotage: sbat.csv read in the host ; pacstrap with the host's hooks ; coquille step conf without the target's hooks ; --no-nvram removed ; an sgdisk -o added ; linux-lts removed ; exit cleanup (gpg-agent, unmount) removed ; fstab check removed ; default kernel (GRUB_TOP_LEVEL) removed ; desktop files not placed before the 1st session ; poser-bureau --fichiers removed ; greetd automatic login outside --essai ; grub-signer skips every gpg failure ; disk formatted from the USB key that WSL cannot mount
. "$(dirname "$0")/commun.sh"
juger() {   # juger <installer.sh>: shows each defect
  s=$(grep -v '^[[:space:]]*#' "$1")
  for motif in 'CONFIRMER' 'existing partition modified' '--no-nvram' '--removable' 'subvol=@home' 'snap-pac' 'grub-btrfs' \
      ' linux-lts ' 'IgnorePkg = hyprland' 'paccache.timer' 'revenir.sh' 'sbctl sign -s' '--disable-shim-lock' '--pubkey' 'grub-signer.path' 'mkfs.btrfs -O list-all' 'LOCAL' 'trap fin_propre EXIT' 'GRUB_TOP_LEVEL="/boot/vmlinuz-linux"' 'mount left under' 'fstab with a device without UUID'; do
    has "$s" "$motif" || echo "missing « $motif »"   # fixed text: `has`, no process (25 × 14 runs, guard 172)
  done
  echo "$s" | grep -qE 'sgdisk[^|;]* -(o|Z|z|d)\b|wipefs|mklabel' && echo "command that erases a table or a partition"
  echo "$s" | grep -qE 'efibootmgr +-[cCbBo]' && echo "write of the boot order"
  # greetd's own file with an automatic login: trial only (the real system logs in through the coquille's screen).
  echo "$s" | grep -F 'etc/greetd/config.toml' | grep -vqF '[ -n "$essai" ] && cat >' \
    && echo "greetd automatic login written outside --essai (password-less login if the coquille's drop-in is missing)"
  # The desktop placed BEFORE the 1st session (Hyprland reads hyprland.lua once, at start): 12/12, no bar otherwise.
  echo "$s" | grep -qE 'Desktop/arch-config/poser-bureau\.sh" "[^"]*" --fichiers$' \
    || echo "desktop files not placed at installation (poser-bureau.sh --fichiers): the 1st session has no bar"
  # conf_coquille (signed repository step) MUST derive from conf_pacman: same hooks, plus the target's keyring.
  echo "$s" | grep -E '^[[:space:]]*pacstrap ' | grep -vqE -- '-C "\$conf_(pacman|coquille)"' && echo "pacstrap without the config with the TARGET's hooks (host's hooks run in the installed system)"
  has "$s" '-C "$conf_coquille"' && ! echo "$s" | grep -qE 'sed [^|]*"\$conf_pacman" *\|[^>]*> *"\$conf_coquille"' && echo "conf_coquille does not derive from conf_pacman (host's hooks at the coquille step)"
  echo "$s" | grep -qE '(^|[;&|[:space:]])(cp|cat|install)( +-[^ ]+)* +"?/usr/share/' && echo "file read in WSL's Arch (/usr/share of the host): missing on a new PC, read it in \$m"
}
m="$racine/outils/installer.sh"; d=$(juger "$m")
a=""; for sab in 's/ --no-nvram//' 's/^sgdisk -n "0:\$debut/sgdisk -o "$disque"; &/' 's/ linux-lts / /' 's/^trap fin_propre EXIT//' 's/^echo .GRUB_TOP_LEVEL.*//' 's/fstab with a device without UUID/x/' 's|^cp "$m/usr/share/grub|cp "/usr/share/grub|' 's|^pacstrap -C "$conf_pacman" -K|pacstrap -K|' 's#"$conf_pacman" | awk -v g#/etc/pacman.conf | awk -v g#' 's/ --fichiers$//' 's/^\[ -n "\$essai" \] && cat > "\$m\/etc\/greetd/cat > "$m\/etc\/greetd/'; do
  t=$(mktemp); sed "$sab" "$m" > "$t"; [ -n "$(juger "$t")" ] || a="$a [$sab blind]"; rm -f "$t"
done
# grub-signer.sh: a file gone before gpg (grub-btrfs.new, renamed) is skipped; one still there and unsigned = fatal.
signe() { grep -v '^[[:space:]]*#' "$1" | grep -q 'if ! gpg .*--detach-sign' && grep -v '^[[:space:]]*#' "$1" | grep -q '\[ -e "$f" \] && exit 2'; }
signe "$racine/outils/grub-signer.sh" || d="$d grub-signer.sh: a temporary file gone before gpg fails the whole signing (or an unsigned file still there is skipped)"
t=$(mktemp); sed 's/\[ -e "$f" \] && exit 2/true/' "$racine/outils/grub-signer.sh" > "$t"; signe "$t" && a="$a [grub-signer skips every failure: blind]"; rm -f "$t"
# poser-bureau.sh --fichiers stops BEFORE the first line that needs the session bus (the installer has none).
arret() { awk '/^[[:space:]]*#/ {next} /--fichiers/ && /exit 0/ {print "f"; exit} /gsettings|xfconf-query|DBUS_SESSION_BUS_ADDRESS/ {print "b"; exit}' "$1"; }
[ "$(arret "$racine/poser-bureau.sh")" = f ] || d="$d poser-bureau.sh: --fichiers does not stop before the session bus"
t=$(mktemp); sed '/--fichiers/d' "$racine/poser-bureau.sh" > "$t"; [ "$(arret "$t")" = f ] && a="$a [poser-bureau --fichiers removed: blind]"; rm -f "$t"
# The feature choice is PLAYED: whatever kernel installs, the disk stays readable by the 5.15 one of WSL.
btrfs_pour() {   # btrfs_pour <installer.sh> <running kernel>: features turned off
  ( noyau=$2; uname() { echo "$noyau"; }; mkfs.btrfs() { printf 'fst - x (compat=4.5, safe=4.9)\nzoned - y (compat=5.12)\nblock-group-tree - z (compat=6.1, safe=6.6)\n'; }
    eval "$(grep -E '^(k=|trop=|\[ "[$]k" )' "$1")"; echo "$trop" )
}
for n in 5.15.167 6.18.2-arch1-1; do [ "$(btrfs_pour "$m" "$n")" = ',^block-group-tree' ] || d="$d btrfs: a disk formatted under $n is not readable by WSL's kernel"; done
t=$(mktemp); sed '/^\[ "[$]k" -le 5015 \]/d' "$m" > "$t"; [ -z "$(btrfs_pour "$t" 6.18.2-arch1-1)" ] || a="$a [btrfs beyond WSL's kernel: blind]"; rm -f "$t"
[ -z "$d" ] && ok "installer: Windows protected, safety nets present" || ko "installer: $d"
[ -z "$a" ] && ok "installer guard seen red on its thirteen sabotages" || ko "installer guard BLIND:$a"
exit $rouge
