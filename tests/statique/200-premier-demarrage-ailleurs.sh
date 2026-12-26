# FIRST STARTUP ON SOMEBODY ELSE'S PC (operator, 23/12/2026: « I want to hand the OS to certain people, and it must work
# on their machine »): outils/premier-demarrage.sh is PLAYED in a throwaway home, with stand-ins for the desktop door,
# the disks and the replication. A PC without the operator's environment (no Windows, or a Windows home that has
# Claude alone) ends green, replicates nothing and never comes back; the PC that holds it still replicates it.
# No window there and nothing written in its firmware, even one without any key; the operator's PC gets both.
# couvre: outils/premier-demarrage.sh outils/installer.sh
# sabotage: Secure Boot off sent to a key enrolment ; a missing Windows home refused again ; any home with Claude replicated ; environment never replicated ; a window for everybody ; a stranger's firmware written ; no window for the operator ; environment forgotten while Windows is out of sight
. "$(dirname "$0")/commun.sh"
joue() {   # joue <premier-demarrage.sh> <none|claude|whole|hidden>: one line « code entry replicated window keys »
  h=$(mktemp -d); mkdir -p "$h/d/outils" "$h/bin" "$h/.config/autostart" "$h/w/Users/x"
  cp "$1" "$h/d/outils/premier-demarrage.sh"; : > "$h/.config/autostart/premier-demarrage.desktop"
  : > "$h/d/poser-bureau.sh"; echo ': > "$HOME/replicated"' > "$h/d/outils/repliquer.sh"
  mkdir -p "$h/d/coquille/outils"; cp "$racine/coquille/outils/lieux.sh" "$h/d/coquille/outils/"
  # Installed from its Windows: the table holds the packages' disk (installer.sh). A stranger's PC, from the key: not.
  echo 'UUID=x / btrfs rw 0 0' > "$h/fstab"; case $2 in none|claude) false;; esac && echo "PARTUUID=y /mnt/disque-paquets ntfs3 ro 0 0" >> "$h/fstab"
  [ "$2" = hidden ] && rm -rf "$h/w"   # its Windows disks out of sight: the entry stays for the next session
  case $2 in none|hidden) ;; *) mkdir -p "$h/w/Users/x/.claude";; esac
  [ "$2" = whole ] && mkdir -p "$h/w/Users/x/Desktop/ctxroute-release"
  # A firmware without keys (Setup Mode); `sudo` is the only way to it. `foot` = the window: its command is run.
  printf '#!/bin/sh\necho "Setup Mode: Enabled"\n' > "$h/bin/sbctl"; printf '#!/bin/sh\ncase $* in *disques-windows.sh) ls -d "%s/w" || :;; *) : > "%s/keys";; esac\n' "$h" "$h" > "$h/bin/sudo"
  printf '#!/bin/sh\n: > "%s/window"\nexec "$@"\n' "$h" > "$h/bin/foot"; chmod +x "$h/bin/"*
  HOME=$h FSTAB=$h/fstab XDG_STATE_HOME= PATH="$h/bin:$PATH" sh "$h/d/outils/premier-demarrage.sh" >/dev/null 2>&1; c=$?
  e=gone; [ -e "$h/.config/autostart/premier-demarrage.desktop" ] && e=kept
  r=no; [ -e "$h/replicated" ] && r=yes
  w=no; [ -e "$h/window" ] && w=yes; k=no; [ -e "$h/keys" ] && k=yes
  rm -rf "$h"; echo "$c $e $r $w $k"
}
f="$racine/outils/premier-demarrage.sh"
v="$(joue "$f" none) / $(joue "$f" claude) / $(joue "$f" whole) / $(joue "$f" hidden)"
[ "$v" = "0 gone no no no / 0 gone no no no / 0 gone yes yes yes / 0 kept no yes no" ] && ok "first startup ends on a PC without the operator's environment, replicates it where it is; window and keys there only" ||
  ko "first startup on another PC (code, startup entry, replicated, window, keys; no Windows / Claude alone / whole / Windows out of sight): $v"
# Secure Boot OFF (a PC installed from the USB key): nothing to enrol, said; the steps of the blue screen never shown.
securise() {   # securise <premier-demarrage.sh> <0|1>: its line on Secure Boot
  h=$(mktemp -d); mkdir -p "$h/bin" "$h/v"; printf '\6\0\0\0'"\\$2" > "$h/v/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c"
  printf '#!/bin/sh\nexit 0\n' > "$h/bin/sbctl"; chmod +x "$h/bin/sbctl"
  { echo 'set -eu; trouve='; awk '/^efivars=/ { p = 1 } p { print } p && /^else / { exit }' "$1"; } > "$h/s"
  EFIVARS=$h/v PATH="$h/bin:$PATH" sh "$h/s" 2>&1; rm -rf "$h"
}
v="$(securise "$f" 0 | grep -c 'not enrolled') $(securise "$f" 1 | grep -c 'not enrolled')"
[ "$v" = "0 1" ] && ok "first startup: Secure Boot off = nothing to enrol, on = the steps" || ko "first startup and Secure Boot (off, on): « $v »"
t=$(mktemp); sed 's/| tr -d . .)" = 0 \]/)" = never ]/' "$f" > "$t"; sb=$(securise "$t" 0 | grep -c 'not enrolled'); rm -f "$t"
[ "$sb" = 1 ] || ko "first startup guard BLIND: Secure Boot off"
t=$(mktemp)
awk '/^if \[ -n "\$trouve" \]; then$/ && !d { print "[ -n \"$trouve\" ] || exit 2"; d = 1 } { print }' "$f" > "$t"; a=$(joue "$t" none)
sed 's/ && \[ -d "$(dirname "$c")\/Desktop\/ctxroute-release" \]//; s/de_windows=; if/de_windows=1; if/' "$f" > "$t"; b=$(joue "$t" claude)
sed '/repliquer\.sh" --avec-secrets/d' "$f" > "$t"; d=$(joue "$t" whole)
sed 's/ && { \[ -n "$de_windows" \] || \[ -f "$passage" \]; }; then/; then/' "$f" > "$t"; w=$(joue "$t" none)
sed 's/^if \[ -n "$trouve" \] && sbctl/if sbctl/' "$f" > "$t"; k=$(joue "$t" none)
sed '/^  exec foot sh/d' "$f" > "$t"; o=$(joue "$t" whole)
sed 's/; encore=1$//' "$f" > "$t"; n=$(joue "$t" hidden); rm -f "$t"
[ "$a" = "2 kept no no no" ] && [ "$b" = "0 gone yes yes yes" ] && [ "$d" = "0 gone no yes yes" ] && [ "$w" = "0 gone no yes no" ] &&
  [ "$k" = "0 gone no no yes" ] && [ "$o" != "0 gone yes yes yes" ] && [ "$n" = "0 gone no yes no" ] && ok "first startup guard seen red on its seven sabotages" ||
  ko "first startup guard BLIND (refused: $a; Claude alone: $b; never replicated: $d; window: $w; keys: $k; no window: $o; forgotten: $n)"
# The startup entry the installer writes starts the script bare: a terminal there would show for everybody.
entree() { appelle "$1" 'Exec=sh /home/.*premier-demarrage[.]sh'; }
t=$(mktemp); sed 's/Exec=sh \/home/Exec=foot sh \/home/' "$racine/outils/installer.sh" > "$t"
if ! entree "$racine/outils/installer.sh"; then ko "installer.sh: the first startup's entry opens a window for everybody"
elif entree "$t"; then ko "first startup guard BLIND: the entry's own terminal"; else ok "first startup's entry starts it bare"; fi; rm -f "$t"
exit $rouge
