# couvre: coquille/src/dnd_schedule.rs coquille/src/notifications/mod.rs coquille/src/notifications/images.rs coquille/src/switches.rs coquille/src/settings/keys.rs coquille/src/settings/mod.rs coquille/src/settings/display.rs coquille/src/settings/pages.rs coquille/src/settings/replies.rs coquille/src/settings/actions.rs coquille/src/settings/callbacks.rs coquille/src/settings/switches_piece.rs
# plafond: 25
# --- SCHEDULED Do not disturb (OS gap, code of 07/12, doc coquille-ne-pas-deranger-horaire.md): the switch turned on
# by its key with a window around now ⇒ do not disturb ON at once (first look inside the window); window moved away
# ⇒ OFF at the next look (boundary crossed). The look is asked through `Ouvrir notifications ne-pas-deranger-horaire`
# (CHECK_DND_SCHEDULE, what Settings sends); the core's aligned minute calls the SAME check_schedule (unit tests of
# `transition`), never waited here (up to 60 s). Hours file written here as a test fixture only.
npd() { busctl --user call fr.coquille.Coquille /fr/coquille/Notifications fr.coquille.Notifications EtatNePasDeranger 2>/dev/null | awk '{print $2}'; }
f="$HOME/.config/coquille/ne-pas-deranger-heures.conf"; sauve=/tmp/essai-npd-heures.conf
rm -f "$sauve"; [ -f "$f" ] && cp "$f" "$sauve"
ouvrir notifications ne-pas-deranger:0
attendre "[ \"\$(busctl --user call fr.coquille.Coquille /fr/coquille/Notifications fr.coquille.Notifications EtatNePasDeranger | awk '{print \$2}')\" = false ]" 50 || ko "schedule: do not disturb not off at the start ($({ npd; } 2>&1 | extrait '' 3))"
mkdir -p "${f%/*}"
printf 'debut = %s\nfin = %s\n' "$(date -d '-1 hour' +%H:%M)" "$(date -d '+1 hour' +%H:%M)" > "$f"
[ "$(coquille reglage do-not-disturb-schedule on)" = on ] || ko "schedule: key do-not-disturb-schedule on refused"
ouvrir notifications ne-pas-deranger-horaire
attendre "[ \"\$(busctl --user call fr.coquille.Coquille /fr/coquille/Notifications fr.coquille.Notifications EtatNePasDeranger | awk '{print \$2}')\" = true ]" 50 \
  && vert "schedule: switch on with a window around now ⇒ do not disturb on at once" || ko "schedule: not on inside the window ($({ npd; } 2>&1 | extrait '' 3); $(extrait_fichier "$f" '' 5))"
printf 'debut = %s\nfin = %s\n' "$(date -d '+3 hour' +%H:%M)" "$(date -d '+4 hour' +%H:%M)" > "$f"
ouvrir notifications ne-pas-deranger-horaire
attendre "[ \"\$(busctl --user call fr.coquille.Coquille /fr/coquille/Notifications fr.coquille.Notifications EtatNePasDeranger | awk '{print \$2}')\" = false ]" 50 \
  && vert "schedule: window moved away ⇒ do not disturb off at the next look" || ko "schedule: still on outside the window ($({ npd; } 2>&1 | extrait '' 3); $(extrait_fichier "$f" '' 5))"
# Delivered state: switch off, hours file as it was, do not disturb off.
[ "$(coquille reglage do-not-disturb-schedule off)" = off ] || ko "schedule: key do-not-disturb-schedule off refused"
if [ -f "$sauve" ]; then mv -f "$sauve" "$f"; else rm -f "$f"; fi
[ "$(npd)" = false ] || ko "schedule: do not disturb left on ($({ npd; } 2>&1 | extrait '' 3))"
exit $rouge
