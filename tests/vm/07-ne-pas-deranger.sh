# couvre: coquille/src/notifications coquille/src/bar
# plafond: 10
# --- Route 6: do not disturb (Super+N): toggle, a normal notification is no longer placed, toggle back ---
etat_npd() { busctl --user call fr.coquille.Coquille /fr/coquille/Notifications fr.coquille.Notifications EtatNePasDeranger 2>/dev/null | awk '{print $2}'; }
avant=$(etat_npd); ouvrir notifications ne-pas-deranger
attendre "[ \"\$(busctl --user call fr.coquille.Coquille /fr/coquille/Notifications fr.coquille.Notifications EtatNePasDeranger | awk '{print \$2}')\" != '$avant' ]"
pendant=$(etat_npd)
if [ "$avant" = false ] && [ "$pendant" = true ]; then
  # notify-send returns on the server's reply, sent AFTER its decision (receive + refresh); one more call answered by the
  # coquille = a later turn of its loop, its Wayland requests of that decision already flushed to Hyprland.
  notify-send 'Quiet' 'Must not appear' || ko "do not disturb: notify-send got no answer from the server"
  attendre "busctl --user call fr.coquille.Coquille /fr/coquille/Notifications fr.coquille.Notifications EtatNePasDeranger | grep -q '^bbb true'" \
    || ko "do not disturb: the coquille no longer answers, or turned off by itself ($({ etat_npd; } 2>&1 | extrait '' 3))"
  couche coquille-notif-1 && ko "do not disturb: the card is placed anyway" || vert "do not disturb: on, the notification waits"
else ko "do not disturb: $avant ⇒ $pendant (expected false ⇒ true)"; fi
ouvrir notifications ne-pas-deranger; attendre "[ \"\$(busctl --user call fr.coquille.Coquille /fr/coquille/Notifications fr.coquille.Notifications EtatNePasDeranger | awk '{print \$2}')\" = false ]"
[ "$(etat_npd)" = false ] && vert "do not disturb: toggled back" || ko "do not disturb: does not turn off"
ouvrir notifications fermer-tout
