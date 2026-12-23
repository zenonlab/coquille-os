# couvre: coquille/src/settings/updates.rs coquille/src/settings/updates/health.rs coquille/src/settings/updates_auto.rs coquille/src/bus/hypr.rs coquille/coquille-maj-auto.timer
# plafond: 30
# --- AUTOMATIC UPDATE NEVER DISTURBS running work (doc coquille-maj-auto.md): switch on, a pass due, a FULL-SCREEN
# window ⇒ `coquille maj-auto` stops BEFORE any network access, writes « postponed » (tried again at the next hourly
# tick) and starts nothing (no curl, no pkexec). Heavy work in the memory door (`admit jobs`) and the daily gap are
# judged by the unit tests of `updates::postpone` / `updates::due`.
# DELIVERED state given back: switch off, outcome file as it was, full screen left, foot closed.
st=${XDG_STATE_HOME:-$HOME/.local/state}/coquille/maj-auto
sauve=/tmp/essai-maj-reportee
rm -f "$sauve"; [ -f "$st" ] && cp "$st" "$sauve"
regler_cle automatic-updates on
# 🛑 Turning the switch on starts the timer, and `Persistent=true` catches up the tick missed while it was off: a REAL
# pass starts at once and writes its outcome over the route's (10/12/2026: « no-news » written in the same second as
# our « postponed »). Asked to systemd, never a delay: timer active, then stopped (no more ticks during the route),
# then no pass running nor queued; only then the outcome file is ours.
attendre 'systemctl --user is-active -q coquille-maj-auto.timer' || ko "postponed: the switch did not start the timer"
systemctl --user stop coquille-maj-auto.timer
attendre '[ "$(systemctl --user show -p ActiveState --value coquille-maj-auto.service)" != activating ] && ! systemctl --user list-jobs --no-legend | grep -q coquille-maj-auto' \
  || ko "postponed: a timer pass still running ($({ systemctl --user show -p ActiveState --value coquille-maj-auto.service; } 2>&1 | extrait '' 3))"
rm -f "$st"
lancer_foot >/dev/null
attendre 'hyprctl activewindow | grep -qi "^[[:space:]]*class: foot"' || ko "postponed: no foot window to put full screen"
hyprctl dispatch 'hl.dsp.window.fullscreen()' >/dev/null
attendre 'hyprctl activewindow | grep -q "fullscreen: [23]"' || ko "postponed: the window did not go full screen ($(hyprctl activewindow 2>&1 | extrait fullscreen 5))"
sortie=$(coquille maj-auto 2>&1)
printf '%s\n' "$sortie" | grep -q 'postponed (admit jobs' && grep -q ' postponed$' "$st" \
  && ! printf '%s\n' "$sortie" | grep -q 'news feed\|package(s) to update' \
  && vert "postponed: full-screen window ⇒ pass postponed before any network access, outcome written" \
  || ko "postponed: pass not postponed ($(printf '%s\n' "$sortie" | extrait '' 2); $(extrait_fichier "$st" '' 3))"
# Delivered state.
hyprctl dispatch 'hl.dsp.window.fullscreen()' >/dev/null
fermer_fenetre foot
regler_cle automatic-updates off
if [ -f "$sauve" ]; then mv -f "$sauve" "$st"; else rm -f "$st"; fi
exit $rouge
