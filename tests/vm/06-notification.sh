# couvre: coquille/src/notifications
# plafond: 10
# --- Route 5: notification (notify-send): card placed, closed by CloseNotification ---
id=$(notify-send -p 'Trial' 'Coquille card' 2>/dev/null)
attendre 'hyprctl layers | grep -q "namespace: coquille-notif-1,"' && vert "notification: card placed (id $id)" || ko "notification: no card"
busctl --user call org.freedesktop.Notifications /org/freedesktop/Notifications org.freedesktop.Notifications CloseNotification u "${id:-0}" >/dev/null 2>&1
attendre '! hyprctl layers | grep -q "namespace: coquille-notif-1,"' && vert "notification: card removed on closing" || ko "notification: card stayed"
