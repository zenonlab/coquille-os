# couvre: coquille/src/remote_desktop.rs coquille/src/main.rs coquille/src/switches.rs coquille/src/settings/network_private_piece.rs coquille/src/settings/mod.rs coquille/src/settings/display.rs coquille/src/settings/pages.rs coquille/src/settings/replies.rs coquille/src/settings/actions.rs coquille/src/settings/callbacks.rs coquille/coquille-bureau-distance.service coquille/parefeu.sh coquille/src/settings/vpn coquille/src/settings/common.slint
# plafond: 30
# --- Remote desktop (OS gap 4/21, doc coquille-bureau-distance.md): OFF by default; turned on in Settings >
# VPN and firewall, wayvnc listens on the Tailscale address ONLY, the account's user name and password (PAM, RSA-AES).
# SIMULATED Tailscale: dummy `tailscale0` interface (100.100.1.1/32), no tailscaled. REAL connection: vncviewer
# (TigerVNC, placed by tests/vm_materiel.sh) in RA2; `-AlertOnFatalError=0 -ReconnectOnError=0` = a refusal makes the client EXIT (no
# box to close, no delay).
# DELIVERED state = off (file missing, service stopped, no key), dummy interface removed: given back at the end.
conf=$HOME/.config/coquille/bureau-distance.conf; d=$HOME/.config/coquille/bureau-distance; moi=$(id -un)
# vncviewer is an X client: Xwayland's display READ in its sockets folder (never `:0` assumed).
export DISPLAY=":$(ls /tmp/.X11-unix 2>/dev/null | sed -n 's/^X\([0-9][0-9]*\)$/\1/p' | head -1)"
rm -rf "$conf" "$d"; systemctl --user stop coquille-bureau-distance.service 2>/dev/null
sudo -n ip link add tailscale0 type dummy 2>/dev/null; sudo -n ip addr replace 100.100.1.1/32 dev tailscale0; sudo -n ip link set tailscale0 up
! pgrep -x wayvnc >/dev/null && [ -z "$(ss -Hltn 'sport = :5900')" ] && vert "remote desktop: off by default, no wayvnc, port closed" || ko "remote desktop: on by default ($({ ss -Hltn 'sport = :5900'; } 2>&1 | extrait '' 3))"
sudo -n systemctl reload coquille-parefeu.service 2>/dev/null
sudo -n nft list chain inet coquille entree 2>/dev/null | grep -q 'iifname "tailscale0" tcp dport 5900 accept' && vert "remote desktop: firewall open on tailscale0 only" || ko "remote desktop: firewall rule missing ($({ systemctl is-active coquille-parefeu.service; } 2>&1 | extrait '' 3))"
ouvrir reglages vpn-parefeu
cliquer_nom coquille-reglages "Bureau à distance"
attendre "grep -qx 'actif = oui' $conf" && attendre "ss -Hltn 'sport = :5900' | grep -q '100.100.1.1:5900'" 50 \
  && vert "remote desktop: turned on, listening $(ss -Hltn 'sport = :5900' | awk '{print $4}' | tr '\n' ' ')" \
  || ko "remote desktop: wayvnc not listening ($({ journalctl --user -u coquille-bureau-distance -n 4 --no-pager -o cat 2>&1 | tr '\n' ' '; } 2>&1 | extrait '' 3))"
[ "$(ss -Hltn 'sport = :5900' | wc -l)" = 1 ] && vert "remote desktop: a single listener, never 0.0.0.0 or the local network" || ko "remote desktop: extra listeners ($({ ss -Hltn 'sport = :5900' | tr '\n' ' '; } 2>&1 | extrait '' 3))"
[ "$(stat -c %a "$d/rsa_key.pem" 2>/dev/null)" = 600 ] && ! grep -qi password "$d/config" && vert "remote desktop: server key 0600, no password written" || ko "remote desktop: key or config badly placed ($({ ls -l "$d" 2>&1 | tr '\n' ' '; } 2>&1 | extrait '' 3))"
# TigerVNC asks AT EACH RSA-AES connection to confirm the server's fingerprint, without an option to skip it (1.16.2:
# CSecurityRSAAES::verifyServer, « Server key fingerprint » box; master: « FIXME: Should save this for TOFU », read on
# 04/12). `fl_choice(nullptr, Yes, No)` (UserDialog.cxx): Yes = middle button = Enter (Fl_Message.cxx), like a
# user at the keyboard. REAL key (ydotool, code 28): wtype's arrives as Escape in Xwayland (evdev code 1
# read with the real keyboard's layout, « Authentication cancelled » measured on 04/12).
cle_acceptee() { attendre 'hyprctl activewindow | grep -q "title: Server key fingerprint"' 50 && ydotool key 28:1 28:0 >/dev/null \
  || ko "remote desktop: server fingerprint box never in the foreground ($({ tail -1 "$1" | tr '\n' ' '; } 2>&1 | extrait '' 3))"; }
# `timeout 10` bound = safety net against a frozen client (undecidable), never the wait for the refusal: the refusal makes the client exit.
VNC_USERNAME=$moi VNC_PASSWORD=faux timeout 10 vncviewer -AlertOnFatalError=0 -ReconnectOnError=0 -SecurityTypes RA2 100.100.1.1::5900 > /tmp/vnc-faux.txt 2>&1 & p=$!
# Refusal judged by the client's MESSAGE (TigerVNC 1.16 exits with code 0 without AlertOnFatalError, measured on 04/12) AND by PAM's
# refusal in the server's journal; 124 = frozen client, never a refusal.
cle_acceptee /tmp/vnc-faux.txt; wait $p; c=$?
[ "$c" != 124 ] && grep -q "Authentication failed" /tmp/vnc-faux.txt \
  && journalctl --user -u coquille-bureau-distance -n 20 --no-pager -o cat | grep -q "PAM authenticate failed" \
  && vert "remote desktop: wrong password refused (PAM)" \
  || ko "remote desktop: wrong password (code $c: $(extrait_fichier /tmp/vnc-faux.txt -m1 -iE 'auth|error' 5))"
VNC_USERNAME=$moi VNC_PASSWORD=arch vncviewer -AlertOnFatalError=0 -ReconnectOnError=0 -SecurityTypes RA2 100.100.1.1::5900 > /tmp/vnc-bon.txt 2>&1 &
cle_acceptee /tmp/vnc-bon.txt
attendre "wayvncctl --json client-list 2>/dev/null | grep -q '\"id\"'" 50 && vert "remote desktop: real VNC connection with the account's password" \
  || ko "remote desktop: client never connected ($({ tail -2 /tmp/vnc-bon.txt | tr '\n' ' '; } 2>&1 | extrait '' 3))"
pkill -x vncviewer
attendre "! wayvncctl --json client-list 2>/dev/null | grep -q '\"id\"'" 50 || ko "remote desktop: client left after closing"
cliquer_nom coquille-reglages "Bureau à distance"
attendre "grep -qx 'actif = non' $conf" && attendre "! pgrep -x wayvnc >/dev/null" 50 && [ -z "$(ss -Hltn 'sport = :5900')" ] \
  && vert "remote desktop: off again, 0 processes, port closed" || ko "remote desktop: the switch does not turn it off ($({ pgrep -ax wayvnc; } 2>&1 | extrait '' 3))"
fermer_ouverte coquille-reglages
rm -rf "$conf" "$d" /tmp/vnc-faux.txt /tmp/vnc-bon.txt; sudo -n ip link del tailscale0 2>/dev/null
