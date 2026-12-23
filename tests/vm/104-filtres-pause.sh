# couvre: coquille/src/settings/access.rs coquille/src/settings/access_piece.rs coquille/src/settings/updates.rs coquille/src/settings/updates_piece.rs coquille/src/settings/updates_auto.rs coquille/src/settings/keys.rs
# plafond: 30
# --- COLOUR FILTERS (OS gap 18/21) AND PAUSE OF THE UPDATES (16/21), set by key, doc coquille-mises-a-jour-auto.md.
# Filters: Hyprland itself says whether it took the shader (option read back, no config error), the line is kept for the
# next session, « none » leaves the option empty. What the eye sees is proven by the QEMU capture of preuves.txt: `grim`
# copies the image BEFORE the screen shader.
# Pause: kept in a file, and the automatic pass stops on it BEFORE any network access.
# DELIVERED state given back: no filter, no shader file, no pause, switch off, outcome file as it was.
dossier=$HOME/.config/coquille
filtre="$HOPT decoration:screen_shader"
for f in greyscale deuteranopia protanopia tritanopia; do
  regler_cle colour-filter "$f"
  attendre "$filtre | grep -q '/filtre-$f[.]frag'" && [ -s "$dossier/filtre-$f.frag" ] && grep -q "filtre-$f" "$dossier/hyprland.lua" \
    && vert "filter $f: applied by Hyprland and kept for the next session" \
    || ko "filter $f: not applied or not kept ($({ $filtre; } 2>&1 | extrait '' 3))"
  erreurs=$(hyprctl configerrors 2>&1 | grep -v '^[[:space:]]*$' | grep -vi 'no errors')
  [ -z "$erreurs" ] || ko "filter $f: refused by Hyprland ($(printf '%s\n' "$erreurs" | extrait '' 3))"
done
regler_cle colour-filter none
attendre "! $filtre | grep -q '[.]frag'" && vert "filter: none, the screen is the shell's own again" \
  || ko "filter: still there after none ($({ $filtre; } 2>&1 | extrait '' 3))"
rm -f "$dossier"/filtre-*.frag

st=${XDG_STATE_HOME:-$HOME/.local/state}/coquille/maj-auto
sauve=/tmp/essai-pause
rm -f "$sauve"; [ -f "$st" ] && cp "$st" "$sauve"
regler_cle updates-pause 14
grep -q '14' "$dossier/pause-mises-a-jour" && vert "pause: 14 days kept" || ko "pause: not kept ($(extrait_fichier "$dossier/pause-mises-a-jour" '' 3))"
coquille reglage updates-pause 10 >/dev/null 2>&1
[ "$(coquille reglage lire updates-pause 2>/dev/null)" = 14 ] && vert "pause: a duration that is not offered (10) changes nothing" \
  || ko "pause: 10 days taken ($({ coquille reglage lire updates-pause; } 2>&1 | extrait '' 3))"
# The timer's own pass must not write over ours (route 94, 10/12/2026): stopped, then none running nor queued.
regler_cle automatic-updates on
attendre 'systemctl --user is-active -q coquille-maj-auto.timer' || ko "pause: the switch did not start the timer"
systemctl --user stop coquille-maj-auto.timer
attendre '! systemctl --user list-jobs --no-legend | grep -q coquille-maj-auto && [ "$(systemctl --user show -p ActiveState --value coquille-maj-auto.service)" != activating ]' \
  || ko "pause: a pass of the timer is still running"
sortie=$(coquille maj-auto 2>&1)
printf '%s\n' "$sortie" | grep -qi 'paused' && ! printf '%s\n' "$sortie" | grep -q 'news feed\|package(s) to update' \
  && vert "pause: the automatic update stops before any network access" \
  || ko "pause: the automatic update went on ($(printf '%s\n' "$sortie" | extrait '' 3))"
regler_cle updates-pause 0
[ ! -e "$dossier/pause-mises-a-jour" ] && vert "pause: resumed, nothing left" \
  || ko "pause: file left after resuming ($(extrait_fichier "$dossier/pause-mises-a-jour" '' 3))"
regler_cle automatic-updates off
if [ -f "$sauve" ]; then mv -f "$sauve" "$st"; else rm -f "$st"; fi
exit $rouge
