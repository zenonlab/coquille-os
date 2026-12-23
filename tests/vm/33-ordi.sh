# couvre: coquille/src/atspi.rs coquille/src/computer.rs coquille/src/targets.rs coquille/src/core.rs coquille/src/core_app.rs coquille/src/core_engine.rs coquille/src/bridge coquille/theme/components.slint
# plafond: 15
# --- Route 33: using the computer BY NAME, through the AT-SPI standard (`coquille ordi`), WITHOUT the mouse ---
# The coquille AND a GTK app (Thunar) through the same door; the user's pointer never moves; the coquille
# answers the registry's `Peer.Ping` (without which it drops it after 30 s, paid on 29/11).
a=$(busctl --user call org.a11y.Bus /org/a11y/bus org.a11y.Bus GetAddress | sed 's/^s "//; s/"$//')
coquille ordi liste coquille | grep -q 'application « coquille »' && vert "AT-SPI: the coquille is registered with the standard" || ko "AT-SPI: coquille missing from the registry"
moi=""; for n in $(busctl --address="$a" list --no-legend 2>/dev/null | awk '{print $1}' | grep '^:'); do
  [ "$(busctl --address="$a" call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus GetConnectionUnixProcessID s "$n" 2>/dev/null | awk '{print $2}')" = "$(pgrep -x coquille)" ] && moi=$n; done
busctl --address="$a" call "$moi" / org.freedesktop.DBus.Peer Ping >/dev/null 2>&1 && vert "AT-SPI: the registry's Peer.Ping answered (never dropped)" || ko "AT-SPI: Ping refused by the coquille ($moi)"
# Coquille: activate the phone's « Activer », mouse still.
telephone_eteint; attendre 'hyprctl activewindow | grep -qi "^[[:space:]]*class: coquille-reglages"'
p0=$(hyprctl cursorpos); cliquer_nom coquille-reglages "Activer"
attendre 'pgrep -x kdeconnectd' && vert "AT-SPI: the coquille's « Activer » activated by its name" || ko "AT-SPI: « Activer » without effect"
[ "$(hyprctl cursorpos)" = "$p0" ] && vert "AT-SPI: the user's mouse still ($p0)" || ko "AT-SPI: the mouse moved ($p0 ⇒ $({ hyprctl cursorpos; } 2>&1 | extrait '' 3))"
cliquer_nom coquille-reglages "Désactiver"; attendre '! pgrep -u "$(id -u)" -x kdeconnectd' || ko "AT-SPI: « Désactiver » without effect"
fermer_fenetre coquille-reglages
# Writing BY NAME (EditableText): « fusée » then « chat » REPLACES (without Ctrl+A: « fuséechat », no row).
ouvrir lanceur emojis; attendre 'hyprctl activewindow | grep -qi "^[[:space:]]*class: coquille-lanceur"'
premiere() { coquille ordi liste coquille-lanceur | grep -v 'Mode :\|Recherche\|frame' | head -1; }
coquille ordi taper coquille-lanceur Recherche "fusée" && coquille ordi taper coquille-lanceur Recherche "chat" \
  && attendre "coquille ordi liste coquille-lanceur | grep -v 'Mode :\|Recherche\|frame' | head -1 | grep -q '« chat »'" \
  && vert "AT-SPI: « Recherche » written by its name, text replaced (1st row « chat »)" || ko "AT-SPI: writing by name ($({ premiere; } 2>&1 | extrait '' 3))"
coquille ordi taper coquille-lanceur "Mode : Émojis" "x" 2>/dev/null && ko "AT-SPI: a button accepted text" || vert "AT-SPI: a button refuses writing"
fermer_fenetre coquille-lanceur
# Thunar (GTK): same door, same tool.
thunar_images
p0=$(hyprctl cursorpos); cliquer_nom thunar "Ouvrir le dossier parent"
attendre 'hyprctl clients | grep -q "title: arch - Thunar"' && vert "AT-SPI: Thunar goes up a folder by « Ouvrir le dossier parent »" || ko "AT-SPI: Thunar ($(hyprctl clients 2>&1 | extrait 'title:.*Thunar' 5))"
[ "$(hyprctl cursorpos)" = "$p0" ] && vert "AT-SPI: mouse still in Thunar too" || ko "AT-SPI: the mouse moved in Thunar"
fermer_fenetre thunar
