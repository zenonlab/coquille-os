#!/bin/sh
# GUARDED Hyprland update (« Hyprland updated only through a guarded path », 07/12/2026): run as ROOT by
# `pkexec /usr/lib/coquille/maj-hyprland.sh` (polkit action fr.coquille.maj-hyprland, wheel without password), started
# by `coquille maj-auto` (updates_auto.rs) once the rest of the system is up to date and healthy.
# Hyprland is in 0.x and has broken configs before (0.51/0.52): it and its libraries stay in IgnorePkg, the automatic
# update NEVER moves them (maj-auto.sh refuses otherwise). Here, and only here:
#   1. the HELD packages with an update are the ones `pacman -Qu` marks `[ignored]`; any other pending update ⇒ code 10
#      (never a partial upgrade: the system is updated first); none ⇒ code 11;
#   2. they are DOWNLOADED (pacman -Sw, signatures checked, into a throwaway folder) with a pacman.conf copy WITHOUT
#      the IgnorePkg lines, then UNPACKED aside (bsdtar) in a throwaway root;
#   3. the NEW Hyprland binary checks OUR config (`--verify-config`, as the user of the session, the new libraries
#      first on the library path): anything but « config ok » ⇒ code 6, NOTHING installed;
#   4. accepted ⇒ snapshot BEFORE (number in /var/lib/coquille/maj-auto-pre: maj-auto-retour.sh's target), the SAME
#      downloaded files installed (same cache folder), snapshot after, next-boot trial armed. Effective at the next
#      startup: the running Hyprland is never touched. 🛑 NEVER a reboot (guard 132).
# 🛑 NO argument, nothing read from the caller except PKEXEC_UID (set by pkexec itself: whose config is checked).
# The throwaway folder lives on disk (/var/tmp, never /tmp in RAM) and is removed at the end, whatever happens.
# Codes read by updates::end_hyprland: 0 installed · 6 config refused, nothing installed · 10 other updates pending
# · 11 nothing held to update · 2 no user config · 3/4 snapshot · 5 pacman failed (snapshot stays) · 12 download/unpack.
set -u
# 🛑 pacman's and Hyprland's output is PARSED here (`[ignored]`, `config ok`): the C locale, always. pkexec keeps the
# session's LANG; a French pacman TRANSLATES the `[ignored]` mark and every held update looked like another one (code 10 forever,
# route 93 on 16/12/2026). Test `parsed_programs_run_in_the_c_locale`.
export LC_ALL=C
uid=${PKEXEC_UID:-}
user=$(getent passwd "$uid" | cut -d: -f1)
home=$(getent passwd "$uid" | cut -d: -f6)
cfg=$home/.config/hypr/hyprland.lua
[ -n "$user" ] && [ -r "$cfg" ] || { echo "maj-hyprland: no Hyprland config for uid '$uid': nothing done" >&2; exit 2; }
pending=$(pacman -Qu 2>/dev/null)
if printf '%s\n' "$pending" | grep -v '\[ignored\]$' | grep -q .; then
  echo "maj-hyprland: other updates pending, the system is updated first: nothing done" >&2; exit 10
fi
targets=$(printf '%s\n' "$pending" | awk '/\[ignored\]$/ {print $1}')
[ -n "$targets" ] || { echo "maj-hyprland: nothing held to update" >&2; exit 11; }
tmp=$(mktemp -d /var/tmp/coquille-hyprland.XXXXXX) || exit 12
trap 's=$?; set +e; rm -rf "$tmp"; exit $s' EXIT
chmod 755 "$tmp"
sed '/^[[:space:]]*IgnorePkg[[:space:]]*=/d' /etc/pacman.conf > "$tmp/pacman.conf"
mkdir -p "$tmp/cache" "$tmp/root"
# shellcheck disable=SC2086 # one word per package name
pacman --config "$tmp/pacman.conf" -Sw --noconfirm --cachedir "$tmp/cache" $targets >&2 \
  || { echo "maj-hyprland: download failed: nothing installed" >&2; exit 12; }
for p in "$tmp"/cache/*.pkg.tar.*; do
  case $p in *.sig) continue ;; esac
  bsdtar -xf "$p" -C "$tmp/root" --exclude '.PKGINFO' --exclude '.BUILDINFO' --exclude '.MTREE' --exclude '.INSTALL' \
    || { echo "maj-hyprland: $p not unpacked: nothing installed" >&2; exit 12; }
done
# Only libraries or tools of the family moved: the INSTALLED Hyprland checks the config against the new libraries.
bin=$tmp/root/usr/bin/Hyprland
[ -x "$bin" ] || bin=/usr/bin/Hyprland
# 🛑 Hyprland refuses to start, --verify-config included, without XDG_RUNTIME_DIR, and runuser does not set it
# (route 93 on 16/12/2026: « XDG_RUNTIME_DIR is not set », every update refused). A PRIVATE one, never the session's
# /run/user/<uid>: the check must not touch the running Hyprland's sockets.
install -d -m 700 -o "$uid" "$tmp/run" || exit 12
out=$(runuser -u "$user" -- env XDG_RUNTIME_DIR="$tmp/run" LD_LIBRARY_PATH="$tmp/root/usr/lib" "$bin" --verify-config -c "$cfg" 2>&1)
if ! printf '%s\n' "$out" | grep -qx 'config ok'; then
  echo "maj-hyprland: the new Hyprland REFUSES the config: nothing installed" >&2
  printf '%s\n' "$out" | tail -5 >&2
  exit 6
fi
snapper -c root list >/dev/null 2>&1 || { echo "maj-hyprland: no snapper config root: nothing installed" >&2; exit 3; }
pre=$(snapper -c root create --type pre --print-number --cleanup-algorithm number --description "coquille: Hyprland update") \
  || { echo "maj-hyprland: snapshot before failed: nothing installed" >&2; exit 4; }
case "$pre" in ''|*[!0-9]*) echo "maj-hyprland: snapshot number unreadable: $pre" >&2; exit 4 ;; esac
mkdir -p /var/lib/coquille
printf '%s\n' "$pre" > /var/lib/coquille/maj-auto-pre.new && mv -f /var/lib/coquille/maj-auto-pre.new /var/lib/coquille/maj-auto-pre
# shellcheck disable=SC2086
pacman --config "$tmp/pacman.conf" -S --noconfirm --cachedir "$tmp/cache" $targets >&2
r=$?
snapper -c root create --type post --pre-number "$pre" --cleanup-algorithm number --description "coquille: Hyprland update" \
  || echo "maj-hyprland: snapshot after failed (the one before, $pre, stays)" >&2
printf '%s 2\n' "$pre" > /var/lib/coquille/essai.new && mv -f /var/lib/coquille/essai.new /var/lib/coquille/essai
[ "$r" -eq 0 ] || { echo "maj-hyprland: pacman failed (code $r): snapshot $pre stays" >&2; exit 5; }
echo "maj-hyprland: installed ($targets), effective at the next startup" >&2
exit 0
