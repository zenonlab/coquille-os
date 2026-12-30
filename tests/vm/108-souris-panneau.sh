# couvre: hyprland.lua coquille/src/bridge/events.rs coquille/src/settings/input.rs
# plafond: 20
# --- THE MOUSE CROSSES A WINDOW WHILE A PANEL IS OPEN ABOVE IT (30/12/2026, real PC: the launcher, the power menu and the
# notification centre closed at once, the PC could not be switched off). The panel stays; CHOOSING the window
# still closes it, as on Windows.
arreter foot
hyprctl dispatch 'hl.dsp.exec_cmd("foot")' >/dev/null
attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: foot"' || ko "mouse: the window underneath never opened"
la='hyprctl clients | grep -qi "^[[:space:]]*class: coquille-lanceur"'
# Both ways: the delivered setting, then the user's own « the keyboard follows the mouse », suspended while a panel is open.
# The second way plays one panel: the handlers are the same for all (guard 234 plays every class).
for suivi in off on; do
regler_cle focus-follows-mouse "$suivi"; choix=2; modes="applications alimentation"; [ "$suivi" = off ] || { choix=1; modes=applications; }
attendre "[ \"\$(\$HOPT input:follow_mouse)\" = $choix ]" || ko "mouse: the setting « $suivi » never came"
for mode in $modes; do
  ouvrir lanceur "$mode"
  attendre "$la" && attendre 'hyprctl activewindow | grep -qi "^[[:space:]]*class: coquille-lanceur"' || ko "mouse ($suivi): panel $mode never opened"
  pointer 60 400; attendre '[ "$(hyprctl cursorpos)" = "60, 400" ]' || ko "mouse: pointer never on the window"
  pointer 90 430; attendre '[ "$(hyprctl cursorpos)" = "90, 430" ]' || ko "mouse: pointer never on the window"
  attendre "! $la" 10 && ko "mouse ($suivi): panel $mode closed because the mouse crossed a window" || vert "mouse ($suivi): panel $mode stays open while the mouse crosses the window underneath"
  hyprctl dispatch 'hl.dsp.focus({ window = "class:foot" })' >/dev/null
  attendre "! $la" && vert "mouse ($suivi): panel $mode closes when the window underneath is chosen" || ko "mouse ($suivi): panel $mode still open after another window was chosen"
  attendre "[ \"\$(\$HOPT input:follow_mouse)\" = $choix ]" && vert "mouse ($suivi): the user's choice is back once panel $mode is closed" || ko "mouse ($suivi): the choice did not come back after panel $mode"
done
done
regler_cle focus-follows-mouse off
arreter foot
exit $rouge
