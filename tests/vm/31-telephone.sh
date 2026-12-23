# couvre: coquille/src/settings/phone.rs coquille/src/settings/mod.rs coquille/src/settings/display.rs coquille/src/settings/pages.rs coquille/src/settings/replies.rs coquille/src/settings/actions.rs coquille/src/settings/callbacks.rs paquets.txt coquille/kdeconnect-autostart.conf coquille/src/settings/audio coquille/src/settings/common.slint
# plafond: 15
# Nothing at rest (01/12): kdeconnect's XDG autostart started the daemon at EACH session; blocked by the drop-in of
# the packaging (kdeconnect-autostart.conf). Unit read as systemd sees it, never the file alone.
systemctl --user cat app-org.kde.kdeconnect.daemon@autostart.service 2>/dev/null | grep -q '^ConditionPathExists=/etc/coquille/kdeconnect-autostart$' \
  && vert "phone: KDE Connect autostart blocked (nothing at rest)" || ko "phone: KDE Connect's autostart would start the daemon at each session"
# --- Linked phone (Settings > Phone, KDE Connect). Nothing at rest; Activer starts kdeconnectd; a SIMULATED
# « phone » (2nd kdeconnectd, root account, its own bus, its OWN network namespace: telephone_lancer) is listed,
# paired with a click then accepted on its side; Désactiver stops the daemon. Real phone: known, not proven.
conf=$HOME/.config/coquille/telephone.conf
nom_tel=$(uname -n)   # the simulated phone announces itself under the VM's own host name, which differs per VM
# Start again from « off » THROUGH THE DOOR (an interrupted trial leaves it on): never by restarting the coquille.
# 🛑 Paid on 29/11: restarted at each trial (2 s), it exceeded systemd's limit (5 starts in 10 s,
# « start-limit-hit ») and stayed STOPPED: reds unrelated to the product.
telephone_eteint
# Debug journal of the DESKTOP daemon (started by D-Bus activation, hence by systemd --user): without it a destroyed
# link is read on the phone side only (flaky red of 05/12: "deviceLinkDestroyed" then 0 device). Removed at the end. Journald drops the Qt category prefix ("kdeconnect.core:"): filter by _COMM, never by category (05/12: blind).
systemctl --user set-environment 'QT_LOGGING_RULES=kdeconnect.*.debug=true'
journal_repere
ouvrir reglages telephone
# The section's state is SHOWN (« Activer », telephone_eteint's door) before judging « nothing at rest »: an event, never a delay.
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "« Activer »"' || ko "phone: Settings > Phone without « Activer » after the reset"
pgrep -x kdeconnectd >/dev/null && ko "phone: kdeconnectd running without having been activated" || vert "phone: nothing at rest (kdeconnectd missing)"
cliquer_nom coquille-reglages "Activer"
attendre 'pgrep -x kdeconnectd >/dev/null' && grep -qx "actif = oui" "$conf" && vert "phone: Activer starts KDE Connect and keeps the choice" \
  || ko "phone: Activer ($(journal_extrait phone 2))"
# Simulated phone: separate bus (known address to answer it), without a screen. It announces itself when starting;
# the section is opened again once it is ready (reopening does NOT restart a scan: see phone.rs).
# SIMULATED battery (`test_power` module, 50 %, placed by preparer.sh, never removed: see commun.sh): seen by UPower
# then by the battery plugin of the simulated phone.
telephone_lancer
T0="sudo -S busctl --timeout=1 --address=unix:path=/tmp/kc-tel-bus"
attendre "echo arch | $T0 call org.kde.kdeconnect /modules/kdeconnect org.kde.kdeconnect.daemon selfId >/dev/null 2>&1"; ouvrir reglages telephone
# NETWORK discovery (UDP 1716 broadcast + mDNS, `distant`): 3 s measured on 29/11, sometimes more (bench red at 5 s):
# 15 s at most, the list arrives through the daemon's signal (deviceAdded), never by polling from the coquille.
attendre "$J | grep -q 'phone: 1 device(s): $nom_tel (Found, not paired)'" 150 && vert "phone: simulated device listed « Found, not paired »" \
  || ko "phone: list ($(journal_extrait 'device(s)' 1)); known to the desktop daemon: $({ busctl --user --timeout=1 call org.kde.kdeconnect /modules/kdeconnect org.kde.kdeconnect.daemon devices bb false false 2>&1 | cut -c1-120; } 2>&1 | extrait '' 3); desktop journal: $(journalctl --user --since -25s -o cat _COMM=kdeconnectd 2>/dev/null 2>&1 | extrait -i 'link\|discover\|reachable\|destroy\|identity' 8); coquille: $(journal_extrait 'phone' 5); ports 1716:$(ss -uanp 2>/dev/null | grep -c ':1716'); daemons: $({ pgrep -a kdeconnectd | tr '\n' ' '; } 2>&1 | extrait '' 3); simulated phone: $({ echo arch | sudo -S tail -8 /tmp/kc-tel.log 2>/dev/null | tr '\n' ' ' | cut -c1-900; } 2>&1 | extrait '' 3)"
# The PHONE sees the computer reachable before the click (`devices bb true false` = reachable only). ⚠️ This does
# NOT prove the links settled: « reachable » turns true at the first link and stays true when a later discovery
# REPLACES it (kdeconnect-kde `LanDeviceLink::reset` deletes the old socket, read 17/12/2026). A pairing request
# lost that way is sent again by the coquille itself (`phone::RESEND_EVERY`): the cause is fixed in the product.
attendre "echo arch | $T0 call org.kde.kdeconnect /modules/kdeconnect org.kde.kdeconnect.daemon devices bb true false 2>/dev/null | grep -q '\"'" 100 \
  || ko "phone: the simulated phone never sees the computer reachable (known to the phone: $({ echo arch | $T0 call org.kde.kdeconnect /modules/kdeconnect org.kde.kdeconnect.daemon devices bb false false 2>&1; } 2>&1 | extrait '' 3); TCP links 1716: $(ss -tanp 2>/dev/null | grep -c ':171[4-9]'); phone journal: $({ echo arch | sudo -S tail -6 /tmp/kc-tel.log 2>/dev/null | tr '\n' ' ' | cut -c1-700; } 2>&1 | extrait '' 3))"
# Surfaces placed AT THE MOMENT of the click (diagnosis of a lost click: a notification card on the button?).
couches=$(hyprctl layers | grep -o 'namespace: [a-z-]*' | sort | uniq -c | tr '\n' ' ')
cliquer_nom coquille-reglages "Associer"
T="sudo -S busctl --timeout=1 --address=unix:path=/tmp/kc-tel-bus"; id=""
attendre "echo arch | $T call org.kde.kdeconnect /modules/kdeconnect org.kde.kdeconnect.daemon devices bb false false 2>/dev/null | grep -q '\"'" \
  && id=$(echo arch | $T call org.kde.kdeconnect /modules/kdeconnect org.kde.kdeconnect.daemon devices bb false false 2>/dev/null | grep -oE '"[^"]+"' | head -1 | tr -d '"')
# Phone side: each step NAMED in `cote_tel` (01/12: mute red, « accept on the phone » without knowing
# whether the request had arrived or whether the acceptance had left).
cote_tel="device « ${id:-none} »"
if attendre "echo arch | $T get-property org.kde.kdeconnect /modules/kdeconnect/devices/$id org.kde.kdeconnect.device isPairRequestedByPeer 2>/dev/null | grep -q true"; then
  echo arch | $T call org.kde.kdeconnect "/modules/kdeconnect/devices/$id" org.kde.kdeconnect.device acceptPairing >/dev/null 2>&1 \
    && cote_tel="$cote_tel, request received, accepted" || cote_tel="$cote_tel, request received, acceptPairing failed ($?)"
else
  # 02/12: intermittent red (green at 18:20 « Pairing done »), phone journal overwritten at the next run: it is
  # QUOTED here (links, reachable, pairing), so that the next red names the lost step without replaying.
  cote_tel="$cote_tel, request NEVER received (isPairRequestedByPeer: $(echo arch | $T get-property org.kde.kdeconnect /modules/kdeconnect/devices/$id org.kde.kdeconnect.device isPairRequestedByPeer 2>&1 | cut -c1-80)); phone journal: $(echo arch | sudo -S grep -ai 'pair\|reachable\|link\|ssl' /tmp/kc-tel.log 2>/dev/null | tail -6 | tr '\n' ' ' | cut -c1-600)"
fi
attendre "$J | grep -q 'device(s): $nom_tel (Linked'" && vert "phone: paired with a click, accepted by the phone: « Linked »" \
  || ko "phone: pairing ($(journal_extrait 'phone' 2)); phone side: $cote_tel; « associer » click: $(journal_extrait 'phone: associer ' 1); surfaces at the click: $couches; seen by the phone: $({ echo arch | $T call org.kde.kdeconnect /modules/kdeconnect org.kde.kdeconnect.daemon devices bb true false 2>&1; } 2>&1 | extrait '' 3)"
# --- 7/21: battery, notifications, files (KDE Connect's battery, sendnotifications, share plugins).
attendre "$J | grep -q '$nom_tel (Linked · battery 50%'" && vert "phone: phone battery shown (50 %)" \
  || ko "phone: battery missing ($(journal_extrait 'device(s)' 1); kernel batteries: $({ ls /sys/class/power_supply | tr '\n' ' '; } 2>&1 | extrait '' 3))"
# Notification FROM the phone: its sending plugin (off by default in KDE Connect) is turned on on its side, then
# a notification is emitted on ITS bus (the plugin listens as a monitor); it reaches us as a card.
pc=$(busctl --user call org.kde.kdeconnect /modules/kdeconnect org.kde.kdeconnect.daemon devices bb false false 2>/dev/null | grep -oE '"[^"]+"' | head -1 | tr -d '"')
echo arch | $T call org.kde.kdeconnect "/modules/kdeconnect/devices/$id" org.kde.kdeconnect.device setPluginEnabled sb kdeconnect_sendnotifications true >/dev/null 2>&1
attendre "echo arch | $T call org.kde.kdeconnect /modules/kdeconnect/devices/$id org.kde.kdeconnect.device loadedPlugins 2>/dev/null | grep -q kdeconnect_sendnotifications" \
  || ko "phone: the simulated phone never loaded its notification plugin (device « $id »)"
notif=$(echo arch | $T call org.freedesktop.Notifications /org/freedesktop/Notifications org.freedesktop.Notifications Notify susssasa{sv}i Messages 0 "" "Léa" "On mange ensemble ?" 0 0 5000 2>&1)
attendre "busctl --user call org.kde.kdeconnect /modules/kdeconnect/devices/$pc/notifications org.kde.kdeconnect.device.notifications activeNotifications 2>/dev/null | grep -q '^as [1-9]'" \
  && attendre 'hyprctl layers | grep -q "namespace: coquille-notif-1,"' && vert "phone: phone notification shown as a card" \
  || ko "phone: notification not received (active: $({ busctl --user call org.kde.kdeconnect /modules/kdeconnect/devices/$pc/notifications org.kde.kdeconnect.device.notifications activeNotifications 2>&1 | cut -c1-80; } 2>&1 | extrait '' 3); Notify: ${notif:-ok}; phone journal: $(echo arch | sudo -S cat /tmp/kc-tel.log 2>/dev/null | extrait -ai notif 4); phone plugins: $(echo arch | $T call org.kde.kdeconnect /modules/kdeconnect/devices/$id org.kde.kdeconnect.device loadedPlugins 2>&1 | extrait -o sendnotifications 1))"
# File FROM the phone: stored in Téléchargements, announced by OUR notification (KDE Connect shows none).
echo arch | sudo -S sh -c 'echo essai > /root/photo-essai.txt' 2>/dev/null
journal_repere
echo arch | $T call org.kde.kdeconnect "/modules/kdeconnect/devices/$id/share" org.kde.kdeconnect.device.share shareUrl s file:///root/photo-essai.txt >/dev/null 2>&1
attendre "$J | grep -q 'file received « photo-essai.txt »'" 100 && [ -f "$HOME/Téléchargements/photo-essai.txt" ] && vert "phone: file from the phone received in Téléchargements, notified" \
  || ko "phone: file not received ($(journal_extrait phone 1); Téléchargements: $({ ls "$HOME/Téléchargements" 2>&1 | tr '\n' ' '; } 2>&1 | extrait '' 3))"
# File TO the phone: « Envoyer un fichier » ⇒ the PORTAL's chooser, path typed, « Envoyer » button (accept_label) by its name
# (Enter in the address field does NOT validate, measured on 04/12) ⇒ received by the phone.
echo envoi > "$HOME/Documents/devis-essai.txt"
cliquer_nom coquille-reglages "Envoyer un fichier"
# 🛑 « / » opens GTK's address field and the next key gets LOST in it during the opening (« /mp/… » captured on
# 04/12, 1 trial out of 2): « / » alone, then the « Saisir un emplacement » subtitle awaited, then the rest (4 out of 4).
attendre 'coquille ordi liste xdg-desktop-portal-gtk 2>/dev/null | grep -q "« Envoyer »" && hyprctl activewindow | grep -qi "^[[:space:]]*class: xdg-desktop-portal-gtk"' \
  || ko "phone: the portal file chooser did not open with the keyboard ($(hyprctl activewindow 2>&1 | extrait class: 5))"
wtype /
attendre 'coquille ordi liste xdg-desktop-portal-gtk 2>/dev/null | grep -q "« Saisir un emplacement »"' \
  || ko "phone: « Saisir un emplacement » never shown after typing « / »"
LC_ALL=fr_FR.UTF-8 wtype "${HOME#/}/Documents/devis-essai.txt"
cliquer_nom xdg-desktop-portal-gtk Envoyer
attendre "echo arch | sudo -S test -f /root/Downloads/devis-essai.txt" 100 && vert "phone: file sent to the phone through the portal's chooser" \
  || ko "phone: sending ($(journal_extrait phone 2); window: $(hyprctl activewindow 2>&1 | extrait class: 5))"
fermer_fenetre xdg-desktop-portal-gtk
rm -f "$HOME/Documents/devis-essai.txt" "$HOME/Téléchargements/photo-essai.txt"
cliquer_nom coquille-reglages "Désactiver"
attendre '! pgrep -u "$(id -u)" -x kdeconnectd >/dev/null' && grep -qx "actif = non" "$conf" && vert "phone: Désactiver stops KDE Connect" \
  || ko "phone: Désactiver (daemon $({ pgrep -u "$(id -u)" -x kdeconnectd; } 2>&1 | extrait '' 3))"
fermer_ouverte coquille-reglages
# 🛑 Never `pkill -f`: the text of this route (bash -c) contains the bus command and would kill itself.
echo arch | sudo -S sh -c 'pkill -u 0 -x kdeconnectd; kill "$(cat /tmp/kc-tel-bus.pid)"; rm -f /tmp/kc-tel-bus.pid /root/photo-essai.txt /root/Downloads/devis-essai.txt' 2>/dev/null
systemctl --user unset-environment QT_LOGGING_RULES
rm -f "$conf"
