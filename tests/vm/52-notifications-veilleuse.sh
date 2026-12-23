# couvre: coquille/src/notifications/rules.rs coquille/src/notifications/state.rs coquille/src/notifications/mod.rs coquille/src/notifications/images.rs coquille/src/settings/nightlight.rs coquille/src/settings/nightlight_piece.rs coquille/src/settings/people coquille/src/settings/display coquille/src/settings/common.slint
# plafond: 30
# --- Feature 16, like a user, BY NAME. Notifications per app: the trial app notifies (card);
# « Bannières » off ⇒ no more card (centre only); « Autoriser » off ⇒ thrown away; rule written by the notifications
# piece (owner). Night light (Settings > Screens): start shifted ⇒ hyprsunset's file rewritten AND
# hyprsunset restarted (new pid); off ⇒ no temperature profile. Clean-up through the public doors.
F=$HOME/.config/coquille/notifications-applis.txt; H=$HOME/.config/hypr/hyprsunset.conf
carte='hyprctl layers | grep -q "namespace: coquille-notif-1,"'
menage() { ouvrir notifications "regle:110:essai notif"
  fermer_fenetre coquille-reglages
  busctl --user call org.freedesktop.Notifications /org/freedesktop/Notifications org.freedesktop.Notifications CloseNotification u "${id:-0}" >/dev/null 2>&1; }
id=0; menage
cp /tmp/theme/hyprsunset.conf "$H" || ko "night light: starting setting missing (/tmp/theme emptied at VM restart?)"
id=$(notify-send -p -a "Essai Notif" "Essai" "un" 2>/dev/null)
attendre "$carte" && attendre "grep -q 'essai notif' '$F'" && vert "notifications: app noted at its 1st notification, card shown" || ko "notifications: app not noted or without a card"
busctl --user call org.freedesktop.Notifications /org/freedesktop/Notifications org.freedesktop.Notifications CloseNotification u "${id:-0}" >/dev/null 2>&1
attendre "! $carte" || ko "notifications: card left"
ouvrir reglages notifications
cliquer_nom coquille-reglages "Bannières : Essai Notif"
attendre "grep -q '^essai notif.*100$' '$F'" && vert "notifications: banners off, rule kept by the piece" || ko "notifications: rule not written ($(extrait_fichier "$F" 'essai notif' 5))"
id=$(notify-send -p -a "Essai Notif" "Essai" "deux" 2>/dev/null)
attendre "$carte" 10 && ko "notifications: card shown despite banners off" || vert "notifications: no card (centre only)"
cliquer_nom coquille-reglages "Autoriser : Essai Notif"
attendre "grep -q '^essai notif.*000$' '$F'" && vert "notifications: app off" || ko "notifications: turning off not written ($(extrait_fichier "$F" 'essai notif' 5))"
menage
attendre "grep -q '^essai notif.*110$' '$F'" && vert "notifications: rule put back through the public door" || ko "notifications: rule not put back"
avant=$(pgrep -x hyprsunset)
ouvrir reglages ecrans
cliquer_nom coquille-reglages "Début plus tard"
attendre "grep -q 'time = 21:00' '$H'" && attendre "[ -n \"\$(pgrep -x hyprsunset)\" ] && [ \"\$(pgrep -x hyprsunset)\" != '$avant' ]" \
  && vert "night light: start at 21:00 written, hyprsunset restarted" || ko "night light: start not applied ($(extrait_fichier "$H" time 5), pid $avant ⇒ $({ pgrep -x hyprsunset; } 2>&1 | extrait '' 3))"
cliquer_nom coquille-reglages "Veilleuse programmée"
attendre "! grep -q temperature '$H'" && vert "night light: off (normal colours all day)" || ko "night light: still scheduled"
cliquer_nom coquille-reglages "Veilleuse programmée"
cliquer_nom coquille-reglages "Début plus tôt"
attendre "grep -q 'time = 20:30' '$H' && grep -q 'temperature = 4500' '$H'" && vert "night light: back on, schedule put back" || ko "night light: schedule not put back"
menage
exit $rouge
