#!/bin/sh
# THE DESKTOP TRIED FROM THE INSTALL KEY, before installing anything (24/12/2026: screen, sound, Wi-Fi seen working first).
# The SAME desktop as the installed one: the same package, the same files (poser-bureau.sh), the language and the keyboard
# just chosen. It opens on console 3; closed, the assistant (console 1) goes on where it was: one path, never a second key.
# Usage (root, on the key): essayer.sh ouvrir <locale> <keyboard: layout/variant/options/console> <disk of the key>
#   environment: ESSAI_INSTALLER (name of the « Install » icon), ESSAI_MOT (welcome sentence)
#   exit 0 = « Install » clicked in the desktop; 3 = session closed; 1 = the desktop could not open on this PC
# Called by itself only: compte (as the trial's user, before the session), session (inside it), installer (the icon).
# 🛑 NOTHING IS WRITTEN ON THE PC, held by the KERNEL and not by care: every disk but the key is read-only while the desktop
#    is open (blockdev --setro: opening it for writing and mounting it read-write are refused), so are the firmware's
#    variables (start order). The clock is never set either (systemd-timesyncd masked on the key, cle-usb.sh).
# 🛑 No password (nobody chose one): hence no locking nor sleep (hypridle skipped), and an empty answer where one is asked.
# Guard: tests/statique/202-cle-usb.sh. Trial: outils/cle-usb/essai.sh.
set -eu
ici=$(cd "$(dirname "$0")" && pwd); arbre=$(cd "$ici/../.." && pwd)
E=${ESSAI_ETAT:-/run/essai}; compte=demo; vu=/run/coquille-os; efivars=/sys/firmware/efi/efivars
proteger() {   # proteger <disk of the key>: every other writable disk becomes read-only; one that does not = refused
  lsblk -dnrpo NAME,TYPE,RO | awk -v cle="$1" '$2 == "disk" && $3 == 0 && $1 != cle { print $1 }' > "$E/disques"
  while read -r x; do
    blockdev --setro "$x" && [ "$(blockdev --getro "$x")" = 1 ] || { echo "REFUSED: $x stays writable"; return 1; }
  done < "$E/disques"
  ! mountpoint -q "$efivars" || mount -o remount,ro "$efivars"
}
rendre() {   # what `proteger` closed, opened again for the installer
  findmnt -rno TARGET | grep "^/run/media/$compte/" | sort -r | while read -r p; do umount "$p" || true; done
  [ ! -f "$E/disques" ] || while read -r x; do blockdev --setrw "$x" || true; done < "$E/disques"
  ! mountpoint -q "$efivars" || mount -o remount,rw "$efivars" || true
}
ouvrir() {
  langue=$1; clavier=$2; cle=$3
  mkdir -p "$E"; rm -f "$E/ouvert" "$E/installer" "$E/disques"
  echo "LANG=$langue" > /etc/locale.conf
  localedef -i "${langue%%.*}" -f UTF-8 "$langue"
  systemctl set-environment "LANG=$langue"
  sh "$ici/../clavier-xkb.sh" vconsole "$clavier" > /etc/vconsole.conf
  id "$compte" >/dev/null 2>&1 || { useradd -m -G wheel "$compte"; passwd -d "$compte"; }
  chown "$compte" "$E"
  # root's folder is closed to the trial's user: the tree is shown to them elsewhere, never copied into memory.
  mkdir -p "$vu"; mountpoint -q "$vu" || mount --bind -o ro "$arbre" "$vu"
  printf '%s\n' '[Desktop Entry]' 'Type=Application' "Name=$ESSAI_INSTALLER" 'Icon=system-software-install' 'Terminal=false' \
    "Exec=sh $vu/outils/cle-usb/essayer.sh installer" > /usr/share/applications/coquille-installer.desktop
  runuser -u "$compte" -- env -i "HOME=/home/$compte" "USER=$compte" PATH=/usr/bin "LANG=$langue" "ESSAI_INSTALLER=$ESSAI_INSTALLER" "ESSAI_MOT=$ESSAI_MOT" \
    sh "$vu/outils/cle-usb/essayer.sh" compte
  systemctl --no-block start NetworkManager.service
  trap 's=$?; set +e; chvt 1; loginctl terminate-user "$compte" 2>/dev/null; rendre; exit $s' EXIT
  proteger "$cle"
  # The console first: a session that starts on a console nobody looks at is given no screen (logind).
  chvt 3
  # 🛑 `setpriv`: systemd hands this session one right of its own (wake_alarm, by PAM), which every program of the desktop would
  # inherit; the sandbox that opens images (bwrap) then refuses to start: black wallpaper, no thumbnail, no picture
  # (24/12, « Unexpected capabilities but not setuid »). greetd drops it for the installed system.
  # greetd's way without greetd (its unit stops the console the assistant lives on): a login session on console 3.
  systemd-run --quiet --collect --unit=essai-session --working-directory="/home/$compte" -p "User=$compte" -p PAMName=login \
    -p TTYPath=/dev/tty3 -p TTYReset=yes -p TTYVHangup=yes -p StandardInput=tty -p StandardOutput=journal \
    -E XDG_SEAT=seat0 -E XDG_VTNR=3 -E XDG_SESSION_TYPE=wayland -E XDG_SESSION_CLASS=user -E "LANG=$langue" /bin/sh -lc 'exec setpriv --inh-caps=-all --ambient-caps=-all start-hyprland'
  p=$(systemctl show -p MainPID --value essai-session.service); n=0
  # DECLARED time: 90 s, a graphics driver that hangs says nothing. The desktop itself says when it is open (session).
  while [ ! -e "$E/ouvert" ] && [ "$p" != 0 ] && kill -0 "$p" 2>/dev/null; do
    [ "$n" -lt 90 ] || { systemctl stop essai-session.service; break; }
    n=$((n + 1)); timeout 1 tail --pid="$p" -f /dev/null || true
  done
  [ -e "$E/ouvert" ] || { journalctl -u essai-session.service -n 20 -o cat --no-pager; return 1; }
  tail --pid="$p" -f /dev/null
  [ -e "$E/installer" ] || return 3
}
case ${1:-} in
  ouvrir) shift; ouvrir "$@" ;;
  compte)
    sh "$arbre/poser-bureau.sh" "$arbre" --fichiers
    c=$HOME/.config; mkdir -p "$c/systemd/user" "$c/autostart" "$c/coquille"
    # 🛑 SKIPPED by a condition, never masked: the session restarts the coquille and hypridle in ONE systemctl, and systemd
    # refuses the whole call for a masked unit (24/12: a desktop without bar nor dock).
    mkdir -p "$c/systemd/user/hypridle.service.d"
    printf '%s\n' '[Unit]' "ConditionPathExists=!$E" > "$c/systemd/user/hypridle.service.d/essai.conf"
    printf '%s\n' coquille-installer thunar firefox foot org.gnome.Loupe > "$c/coquille/dock-epingles"
    printf '%s\n' "$ESSAI_MOT" > "$c/coquille/essai-mot"
    printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=Trial' "Exec=sh $arbre/outils/cle-usb/essayer.sh session" > "$c/autostart/essai.desktop" ;;
  session)
    : > "$E/ouvert"
    sh "$arbre/poser-bureau.sh" "$arbre"
    # The bar shows it: its name on the bus is waited for (an event), 30 s at most, a desktop without it says so by itself.
    gdbus wait --session --timeout 30 org.freedesktop.Notifications
    notify-send -a coquille -i system-software-install "$(sed -n 's/^Name=//p' /usr/share/applications/coquille-installer.desktop)" "$(cat "$HOME/.config/coquille/essai-mot")" ;;
  installer) : > "$E/installer"; exec hyprctl dispatch 'hl.dsp.exit()' ;;
  *) echo "usage: sh $0 ouvrir <locale> <keyboard> <disk of the key>"; exit 2 ;;
esac
