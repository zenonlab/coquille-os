# couvre: coquille/src/cleanup.rs coquille/src/main.rs coquille/src/switches.rs coquille/src/settings/space.rs coquille/src/settings/space_piece.rs coquille/coquille-nettoyage.service coquille/coquille-nettoyage.timer coquille/src/settings/storage coquille/src/settings/common.slint
# plafond: 30
# --- Automatic clean-up (OS gap 3/21, doc coquille-nettoyage.md): OFF by default; turned on in Settings >
# Storage, it is the systemd timer that starts `coquille nettoyer` (short process). Trash older than 30 days and
# cache not read for 30 days removed, the recent kept, the coquille's cache spared.
# DELIVERED state = off (file missing, timer disabled), no report: given back at the end.
conf=$HOME/.config/coquille/nettoyage.conf; bilan=$HOME/.local/state/coquille/nettoyage
t=$HOME/.local/share/Trash; k=$HOME/.cache/essai-nettoyage
rm -f "$conf" "$bilan"; systemctl --user disable --now coquille-nettoyage.timer 2>/dev/null
mkdir -p $t/files $t/info $k $HOME/.cache/coquille
printf 'vieux' > $t/files/essai-vieux; printf '[Trash Info]\nPath=/tmp/essai-vieux\nDeletionDate=2026-01-01T00:00:00\n' > $t/info/essai-vieux.trashinfo
printf 'recent' > $t/files/essai-recent; printf '[Trash Info]\nPath=/tmp/essai-recent\nDeletionDate=%s\n' "$(date +%Y-%m-%dT%H:%M:%S)" > $t/info/essai-recent.trashinfo
printf 'cache' > $k/vieux; touch -a -d '60 days ago' $k/vieux; printf 'garde' > $HOME/.cache/coquille/essai-garde; touch -a -d '60 days ago' $HOME/.cache/coquille/essai-garde
coquille nettoyer 2>&1 | grep -q "off in Settings" && [ -f $t/files/essai-vieux ] && vert "clean-up: off by default, nothing removed" || ko "clean-up: off, yet it acted"
[ "$(systemctl --user is-enabled coquille-nettoyage.timer 2>/dev/null)" = disabled ] && vert "clean-up: timer delivered disabled" || ko "clean-up: timer active by default ($({ systemctl --user is-enabled coquille-nettoyage.timer 2>&1; } 2>&1 | extrait '' 3))"
ouvrir reglages stockage
cliquer_nom coquille-reglages "Nettoyage automatique"
attendre "grep -qx 'actif = oui' $conf" && attendre '[ "$(systemctl --user is-active coquille-nettoyage.timer)" = active ]' \
  && vert "clean-up: turned on, timer set" || ko "clean-up: the switch does not turn on the timer ($({ systemctl --user is-active coquille-nettoyage.timer 2>&1; } 2>&1 | extrait '' 3))"
systemctl --user start coquille-nettoyage.service
[ ! -e $t/files/essai-vieux ] && [ ! -e $t/info/essai-vieux.trashinfo ] && [ -f $t/files/essai-recent ] && vert "clean-up: trash older than 30 days removed, recent kept" || ko "clean-up: trash badly sorted ($({ ls $t/files | tr '\n' ' '; } 2>&1 | extrait '' 3))"
[ ! -e $k/vieux ] && [ -f $HOME/.cache/coquille/essai-garde ] && vert "clean-up: unread cache removed, the coquille's cache spared" || ko "clean-up: cache badly sorted"
grep -Eq '^[0-9]+ [0-9]+ [0-9]+$' "$bilan" && vert "clean-up: report written ($(cat "$bilan"))" || ko "clean-up: no report"
[ "$(systemctl --user is-active coquille-nettoyage.service)" = inactive ] && vert "clean-up: process gone, 0 at rest" || ko "clean-up: service not back at rest ($({ systemctl --user is-active coquille-nettoyage.service; } 2>&1 | extrait '' 3); $({ systemctl --user show -p Result,ExecMainStatus --value coquille-nettoyage.service | tr '\n' ' '; } 2>&1 | extrait '' 3))"
cliquer_nom coquille-reglages "Nettoyage automatique"
attendre "grep -qx 'actif = non' $conf" && attendre '[ "$(systemctl --user is-enabled coquille-nettoyage.timer)" = disabled ]' \
  && vert "clean-up: off again, timer disabled" || ko "clean-up: the switch does not turn the timer off"
fermer_ouverte coquille-reglages
rm -rf "$conf" "$bilan" $k $t/files/essai-recent $t/info/essai-recent.trashinfo $HOME/.cache/coquille/essai-garde
