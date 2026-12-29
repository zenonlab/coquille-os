#!/bin/sh
# GAMES (Settings > Games, 29/12/2026): run as ROOT by `pkexec /usr/lib/coquille/jeux.sh` (polkit action fr.coquille.jeux,
# administrator password). 🛑 NO argument, nothing read from the caller: one fixed thing, idempotent (played twice = the
# second changes nothing).
# Installed: Steam, and Lutris for every OTHER store (GOG, Epic, Ubisoft, EA, Battle.net…), the official package that
# gathers them; `umu-launcher` = the official way to run Proton outside Steam (Lutris' own default), `lib32-gnutls` =
# what Lutris names for signing in to those stores.
#   1. the official `multilib` repository (Steam is a 32-bit program) opened in /etc/pacman.conf: the new file is judged by
#      pacman-conf BEFORE it takes the place of the old one;
#   2. the 32-bit twin of every graphics driver ALREADY installed. 🛑 The installed packages say which ones (what they
#      provide: vulkan-driver, opengl-driver), never a maker's name here (guard 150). 🛑 They MUST be named to pacman:
#      left alone, it takes the first provider in the alphabet, another maker's driver, and no game finds the card (Arch
#      wiki « Steam » § Installation);
#   3. ONE pacman transaction, whole system included: never a partial upgrade. snap-pac takes the snapshot before;
#      Hyprland stays held by IgnorePkg (maj-hyprland.sh alone moves it). 🛑 Until then the questions are asked to a COPY of
#      the package lists (as checkupdates does): refreshed lists over a system not updated would make the next
#      `pacman -S` of any program a partial upgrade.
# Proton is NOT a package: Steam and Lutris each download theirs, with the first Windows game.
# Standard output = one fact per line, read by settings/games.rs: `driver none` (no card driver: the processor draws).
# Codes read by games::message: 0 done · 3 multilib could not be opened · 4 no 32-bit driver matches this PC · 5 pacman failed.
set -u
# 🛑 pacman's output is parsed here: the C locale, always (test `parsed_programs_run_in_the_c_locale`).
export LC_ALL=C
conf=/etc/pacman.conf
new=$conf.coquille
lists=$(mktemp -d) || exit 5
trap 'rm -rf "$new" "$lists"' EXIT
opened() { pacman-conf --config "$1" --repo multilib Server 2>/dev/null | grep -q .; }
if ! opened "$conf"; then
  # Arch delivers the block commented out: its two lines are opened; a file without it gets one at the end.
  awk '
    !done && /^#[[:space:]]*\[multilib\][[:space:]]*$/ { print "[multilib]"; done = 1; inside = 1; next }
    inside && /^#[[:space:]]*(Include|Server)[[:space:]]*=/ { sub(/^#[[:space:]]*/, ""); print; next }
    { inside = 0; print }
    END { if (!done) print "\n[multilib]\nInclude = /etc/pacman.d/mirrorlist" }' "$conf" > "$new"
  if ! opened "$new"; then echo "jeux: the multilib repository cannot be opened: nothing changed" >&2; exit 3; fi
  chmod 644 "$new" && mv -f "$new" "$conf" || { echo "jeux: $conf not written: nothing changed" >&2; exit 3; }
fi
# pacman downloads under its own account: it must be able to enter the folder.
chmod 755 "$lists" && ln -s "$(pacman-conf DBPath)/local" "$lists/local" && pacman -Sy --dbpath "$lists" --logfile /dev/null >&2 \
  || { echo "jeux: package lists not refreshed: nothing installed" >&2; exit 5; }
served() { pacman -Si --dbpath "$lists" "$1" >/dev/null 2>&1; }
# provides <what>: names of the installed 64-bit packages that provide it, one per line.
provides() {
  pacman -Qi | awk -v what="$1" '
    /^Name[[:space:]]*:/ { name = $3 }
    /^Provides[[:space:]]*:/ { for (i = 3; i <= NF; i++) { p = $i; sub(/[<>=].*/, "", p); if (p == what && name !~ /^lib32-/) print name } }'
}
vulkan=$(provides vulkan-driver)
want="steam lutris umu-launcher lib32-gnutls"
if [ -z "$vulkan" ]; then echo "driver none"; vulkan=vulkan-swrast; want="$want $vulkan"; fi
found=no
for p in $vulkan; do
  if served "lib32-$p"; then want="$want lib32-$p"; found=yes; fi
done
[ "$found" = yes ] || { echo "jeux: no 32-bit twin of $vulkan: nothing installed" >&2; exit 4; }
for p in $(provides opengl-driver); do
  case " $want " in *" lib32-$p "*) continue ;; esac
  if served "lib32-$p"; then want="$want lib32-$p"; fi
done
# Windows' own way of waiting between threads, done by the kernel: Proton uses it when the module is there. The package
# (4 KB) loads it at each start; only a kernel that has it gets it.
if [ -n "$(provides NTSYNC-MODULE)" ] && served ntsync-autoload; then want="$want ntsync-autoload"; fi
echo "jeux: installing $want" >&2
# shellcheck disable=SC2086 # one word per package name
pacman -Syu --needed --noconfirm $want >&2 || { echo "jeux: pacman failed" >&2; exit 5; }
# This session too, without a restart; a kernel just replaced has no module folder any more: the next start loads it.
modprobe -q ntsync || echo "jeux: ntsync at the next startup" >&2
exit 0
