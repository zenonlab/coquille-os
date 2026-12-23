# couvre: coquille/src/settings coquille/50-coquille-heure.rules coquille/src/hour.rs coquille/theme/components.slint
# plafond: 20
# --- Settings > Date and language (timedate1, locale1: system bus). Like a user, BY NAME (AT-SPI):
# time zone searched then chosen ⇒ the SYSTEM changes at once, WITHOUT a password (polkit rule of the package); automatic
# time toggled back and forth; system language ⇒ the polkit agent ASKS for the password (cancelled: nothing changes).
# Everything is put back as before through the same door (an SSH session is not « local active »: polkit would refuse it).
td() { timedatectl show -p "$1" --value; }
z0=$(td Timezone); n0=$(td NTP); l0=$(localectl status | sed -n 's/.*LANG=\([^ ]*\).*/\1/p' | head -1)
ouvrir reglages date-langue
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "« Chercher un fuseau »"' || ko "date: search field missing"
cliquer_nom coquille-reglages "Chercher un fuseau"; wtype "paris"
cliquer_nom coquille-reglages "Paris (Europe)" \
  && attendre '[ "$(timedatectl show -p Timezone --value)" = Europe/Paris ]' \
  && vert "date: time zone searched then chosen by its name, system in Europe/Paris without a password" \
  || ko "date: time zone left at « $({ td Timezone; } 2>&1 | extrait '' 3) » ($(journalctl --user -u coquille --since -20s -o cat 2>&1 | extrait -i 'fuseau\|date' 2))"
[ "$(readlink /etc/localtime)" = /usr/share/zoneinfo/Europe/Paris ] || [ "$(readlink /etc/localtime)" = ../usr/share/zoneinfo/Europe/Paris ] \
  && vert "date: /etc/localtime follows ($(readlink /etc/localtime))" || ko "date: /etc/localtime « $({ readlink /etc/localtime; } 2>&1 | extrait '' 3) »"
cliquer_nom coquille-reglages "Chercher un fuseau"; wtype "$z0"
cliquer_nom coquille-reglages "$z0"; attendre "[ \"\$(timedatectl show -p Timezone --value)\" = $z0 ]" || ko "date: time zone not put back ($({ td Timezone; } 2>&1 | extrait '' 3))"
journal_repere
cliquer_nom coquille-reglages "Régler l'heure automatiquement"
attendre "[ \"\$(timedatectl show -p NTP --value)\" != $n0 ]" && vert "date: automatic time toggled by its name ($n0 ⇒ $(td NTP))" \
  || ko "date: automatic time unchanged ($({ td NTP; } 2>&1 | extrait '' 3))"
# The 2nd click only counts once the coquille has reread the 1st: before, it asks for the value already set.
attendre "$J | grep -q 'settings: Automatic time changed'" || ko "date: the coquille never acknowledged the 1st toggle ($(journal_extrait 'settings' 3))"
# The coquille's OWN acknowledgement, never timedatectl: timedated answers before the coquille handles the SetNTP reply,
# whose reread came after « Langue suivante » and lost the pending choice (15/12, pass 1797346837, journal 15:01:20).
journal_repere
cliquer_nom coquille-reglages "Régler l'heure automatiquement"; attendre "[ \"\$(timedatectl show -p NTP --value)\" = $n0 ]" || ko "date: automatic time not put back ($({ td NTP; } 2>&1 | extrait '' 3))"
attendre "$J | grep -q 'settings: Automatic time changed'" || ko "date: the coquille never acknowledged the automatic time ($(journal_extrait 'settings' 3))"
# Language: choose the next one and apply ⇒ polkit ASKS for the password: the coquille's password window
# (motdepasse piece) opens; « Annuler » by its name ⇒ nothing changes.
cliquer_nom coquille-reglages "Langue suivante"; cliquer_nom coquille-reglages "Appliquer la langue"
attendre 'coquille ordi liste coquille-motdepasse 2>/dev/null | grep -q "« Annuler »"' \
  && vert "date: the system language asks for the password (coquille window)" \
  || ko "date: no password request ($(journalctl --user -u coquille --since -10s -o cat 2>&1 | extrait -i 'language\|password' 2))"
cliquer_nom coquille-motdepasse "Annuler"
attendre '! hyprctl clients | grep -qi "^[[:space:]]*class: coquille-motdepasse"' || ko "date: password window left after Annuler"
[ "$(localectl status | sed -n 's/.*LANG=\([^ ]*\).*/\1/p' | head -1)" = "$l0" ] && vert "date: cancelled, system language unchanged ($l0)" || ko "date: language changed without a password"
fermer_ouverte coquille-reglages
