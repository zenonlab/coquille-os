#!/bin/sh
# SINGLE DOOR: places the desktop files in the current user's home folder, from folder $1
# (flat copy of the repository: /tmp/theme in the VM, the repository itself on the real machine). Called by vm_theme.sh (VM)
# AND by the real installation (outils/installer.sh, first boot): never a second copy of these lines.
# 🛑 Nothing specific to the VM here (password, frozen repositories, simulated sound): that stays in vm_theme.sh.
# ⚠️ gsettings and xfconf require the user's session bus (open session, or /run/user/<uid>/bus).
set -e
T=${1:?"source folder (flat copy of the arch-config repository)"}
H=~/.config/hypr
# 🛑 A file appears WHOLE or not at all, and an unchanged one is never touched: this door also runs INSIDE an open session,
# beside the programs that read these files. Copied in place, a program that opens one at that
# moment reads it empty or cut (guard 68 plays it). `cp` itself is this function here: no line below can go around it.
entier() {   # entier <new file> <its place>
  if [ -f "$2" ] && [ "$(sha256sum < "$1")" = "$(sha256sum < "$2")" ]; then rm -f "$1"; else mv -f "$1" "$2"; fi
}
cp() {   # cp <source...> <file or folder>
  for vers in "$@"; do :; done
  while [ $# -gt 1 ]; do
    la=$vers; [ ! -d "$la" ] || la=${la%/}/${1##*/}
    command cp "$1" "$la.nouveau"; entier "$la.nouveau" "$la"; shift
  done
}
mkdir -p $H ~/.config/foot ~/.config/gtk-3.0 ~/.config/gtk-4.0 ~/.config/mpv/script-opts
# Old configurations of the programs replaced by the coquille and old scripts: removed (dead paths).
rm -rf ~/.config/waybar ~/.config/wofi ~/.config/mako ~/.config/swayosd ~/.config/nwg-dock-hyprland
rm -f $H/alimentation.sh $H/presse-papiers.sh $H/emojis.sh $H/ne-pas-deranger.sh $H/mode-jeu.sh $H/aide.sh
cp $T/hyprland.lua $T/fond.sh $T/hyprlock.conf $T/hypridle.conf $T/hyprsunset.conf $H/
cp $T/foot.ini ~/.config/foot/foot.ini
cp $T/mimeapps.list ~/.config/mimeapps.list   # default apps (single source of the repository)
# emojis-<code>.txt (one per language) and hyprland.lua (help): read by the coquille's launcher; icone-lanceur.svg: model of the dock's drawing.
cp $T/emojis-*.txt $T/icone-lanceur.svg $H/
# The wallpaper a new PC starts with (drawn by outils/generer-fond.py); a wallpaper already chosen is never touched.
cp $T/fond-livre.jpg $H/
[ -e $H/fond.png ] || ln -sfn $H/fond-livre.jpg $H/fond.png
mkdir -p ~/.config/qt6ct/colors && cp $T/qt6ct-tokyo-night.conf ~/.config/qt6ct/colors/tokyo-night.conf
cp $T/qt6ct-tokyo-night-day.conf ~/.config/qt6ct/colors/tokyo-night-day.conf   # mode clair (12/21)
# ⚠️ qt6ct requires an ABSOLUTE path: the real home folder is written at placement (never « /home/arch » hard-coded on the real machine).
sed "s#/home/arch#$HOME#" $T/qt6ct.conf > ~/.config/qt6ct/qt6ct.conf.nouveau; entier ~/.config/qt6ct/qt6ct.conf.nouveau ~/.config/qt6ct/qt6ct.conf
cp $T/gtk-settings.ini ~/.config/gtk-3.0/settings.ini
cp $T/gtk-settings.ini ~/.config/gtk-4.0/settings.ini
cp $T/gtk4.css ~/.config/gtk-4.0/gtk.css
# GTK 3 (Thunar): colours GENERATED from gtk4.css (single source) + rules of gtk3.css, one set per mode (12/21);
# gtk.css = `@import` of the chosen set, rewritten by `coquille apparence` (below) and Settings > Wallpaper.
sh $T/gtk3.sh $T/gtk4.css $T/gtk3.css > ~/.config/gtk-3.0/sombre.nouveau; entier ~/.config/gtk-3.0/sombre.nouveau ~/.config/gtk-3.0/gtk-sombre.css
sh $T/gtk3.sh $T/gtk4.css $T/gtk3.css clair > ~/.config/gtk-3.0/clair.nouveau; entier ~/.config/gtk-3.0/clair.nouveau ~/.config/gtk-3.0/gtk-clair.css
printf '@import url("gtk-sombre.css");\n' > ~/.config/gtk-3.0/gtk.nouveau; entier ~/.config/gtk-3.0/gtk.nouveau ~/.config/gtk-3.0/gtk.css
cp $T/mpv.conf ~/.config/mpv/mpv.conf
cp $T/mpv-osc.conf ~/.config/mpv/script-opts/osc.conf
# Focus under the pointer was the default until 30/12/2026, and Settings keeps it beside any other mouse or keyboard choice:
# such a line would close every panel the mouse leaves. Turned ONCE to the click; a choice made after that stays.
ancien_focus() {
  mkdir -p ~/.config/coquille; garde=~/.config/coquille/hyprland.lua; fait=~/.config/coquille/focus-by-click
  [ ! -e "$fait" ] || return 0
  if [ -f "$garde" ]; then sed 's/follow_mouse = 1/follow_mouse = 2/' "$garde" > "$garde.nouveau"; entier "$garde.nouveau" "$garde"; fi
  : > "$fait"
}
ancien_focus
# ⚠️ GTK 4 / libadwaita apps (Loupe, Papers...) IGNORE gtk-settings.ini and GTK_THEME: they read the system's
# « color-scheme » preference (dconf, relayed by the portal). Without it: WHITE windows (seen on a capture on 28/11).
# `--fichiers` = FILES ONLY, stop here: the installer (chroot, no session) places them BEFORE the 1st session, because
# Hyprland reads hyprland.lua once, at start (12/12, fake PC: no bar otherwise). Everything below needs the session bus
# and applies LIVE: premier-demarrage.sh runs this door again, whole, in the session. 🛑 Never a bus faked in the
# chroot (measured 12/12: xfconfd killed before writing, thunar.xml.new left; dconf and Hyprland without XDG_RUNTIME_DIR).
[ "${2:-}" = --fichiers ] && exit 0
export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u)/bus   # through SSH, gsettings does not find dconf without the session bus
gsettings set org.gnome.desktop.interface color-scheme prefer-dark
gsettings set org.gnome.desktop.interface gtk-theme adw-gtk3-dark
gsettings set org.gnome.desktop.interface icon-theme Papirus-Dark
gsettings set org.gnome.desktop.interface cursor-theme capitaine-cursors
gsettings set org.gnome.desktop.interface font-name 'Inter 11'
# Light mode KEPT (12/21): the dark one above is the default; `coquille apparence` reapplies the user's
# choice (gsettings, gtk.css, qt6ct.conf). Missing (placement before the package): dark default, nothing to do.
if command -v coquille >/dev/null; then coquille apparence || echo "poser-bureau: light mode not reapplied" >&2; fi
# Modern Thunar (official xfconf settings, seen on a capture on 28/11): menu bar replaced by the ⋮ button,
# path as buttons (breadcrumb) instead of a text field.
xfconf-query -c thunar -p /last-menubar-visible -n -t bool -s false
xfconf-query -c thunar -p /last-location-bar -n -t string -s ThunarLocationButtons
# Quick preview (Ctrl+Space, PowerToys' Peek): custom action ADDED to the user's own (never
# overwritten), shortcut in accels.scm (format `<Actions>/ThunarActions/uca-action-<id>`, read in thunar on 29/11).
# Thunar closed first: it rewrites accels.scm when quitting. Space alone ruled out: under GTK 3 a window shortcut
# goes before typing, it would steal the address bar's space.
pkill -x thunar || true; U=$HOME/.config/Thunar; mkdir -p $U
[ -f $U/uca.xml ] || cp /etc/xdg/Thunar/uca.xml $U/uca.xml
grep -q '<unique-id>coquille-apercu</unique-id>' $U/uca.xml || { sed -i '/<\/actions>/d' $U/uca.xml; cat $T/thunar-apercu.xml >> $U/uca.xml; echo '</actions>' >> $U/uca.xml; }
grep -q 'uca-action-coquille-apercu' $U/accels.scm 2>/dev/null || echo '(gtk_accel_path "<Actions>/ThunarActions/uca-action-coquille-apercu" "<Primary>space")' >> $U/accels.scm
Hyprland --verify-config -c $H/hyprland.lua 2>&1 | tail -1
