#!/bin/sh
# In the VM: automatic login of « arch » on tty1, and Hyprland started at login with software rendering
# (VirtualBox's 3D breaks Hyprland; LIBGL_ALWAYS_SOFTWARE gives the exact design, less smoothly).
set -e
echo arch | sudo -S true
sudo mkdir -p /etc/systemd/system/getty@tty1.service.d
printf '[Service]\nExecStart=\nExecStart=-/usr/bin/agetty --autologin arch --noclear %%I $TERM\n' | sudo tee /etc/systemd/system/getty@tty1.service.d/autologin.conf >/dev/null
cat > /home/arch/.bash_profile <<'EOF'
if [ "$(tty)" = /dev/tty1 ] && [ -z "$WAYLAND_DISPLAY" ]; then
  export LIBGL_ALWAYS_SOFTWARE=1 WLR_NO_HARDWARE_CURSORS=1 AQ_NO_ATOMIC=1
  # As on the real PC (hyprland-coquille.desktop); the package may not be there yet at the first login.
  l=/usr/lib/coquille/hyprland-lancer.sh
  [ -x "$l" ] && exec start-hyprland --path "$l" > /tmp/hypr.log 2>&1
  exec start-hyprland > /tmp/hypr.log 2>&1 || exec Hyprland > /tmp/hypr.log 2>&1
fi
EOF
# 🛑 NEVER LIBGL_ALWAYS_SOFTWARE for the user's services (environment.d): the coquille would pass it to
# every app and « automatic » in Settings > Graphics cards would force software (route 29 red on 29/11).
# Set on 29/11 for hyprpolkitagent (crashed in OpenGL), removed with it: the password window is the coquille.
rm -f /home/arch/.config/environment.d/90-vm-rendu-logiciel.conf
sudo systemctl daemon-reload
sudo systemctl restart getty@tty1
echo session-ok
