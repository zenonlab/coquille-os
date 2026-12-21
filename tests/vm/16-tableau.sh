# couvre: coquille/src/dashboard coquille/src/bar
# plafond: 10
# --- Route 13: dashboard (Super+G / Super+A), task manager (Ctrl+Shift+Escape), recording
# (Super+Alt+R). Closed = NOTHING at rest: the mixer's PipeWire connection is THROWN AWAY (descriptors back to the count
# d'avant l'ouverture) ---
pidc=$(pgrep -x coquille); fd0=$(ls /proc/$pidc/fd | wc -l)
ouvrir tableau ''
# NORMAL WINDOW (rounded and bordered by Hyprland) floating 1040×600, centred under the bar, above the unfolded dock
# (top of the dock = screen height - 62 - 10, constants of coquille/src/dock); never a layer surface.
attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: coquille-tableau"'
info=$(fenetre coquille-tableau)
centre=$(hyprctl monitors | awk '/^\t[0-9]+x[0-9]+@/ {split($1, a, "[x@]"); w=a[1]; h=a[2]} /reserved:/ {print "at: " int((w-1040)/2) "," $3 + int((h-$3-$5-600)/2); exit}')
bas=$(printf '%s' "$info" | awk -F'[ ,]+' '/^\tat:/ {y=$3} /^\tsize:/ {print y + $3}')
dock=$(hyprctl monitors | awk '/^\t[0-9]+x[0-9]+@/ {split($1, a, "[x@]"); print a[2] - 72; exit}')
printf '%s' "$info" | grep -q 'floating: 1' && printf '%s' "$info" | grep -q 'size: 1040,600' && printf '%s' "$info" | grep -q "$centre" \
  && ! couche coquille-tableau && [ "${bas:-9999}" -le "$((dock - 8))" ] \
  && vert "dashboard: floating normal window 1040×600 centred, bottom at $bas (dock from $dock)" \
  || ko "dashboard: not a floating window 1040×600 centred above the dock ($centre, bottom $bas, dock $dock): $(printf '%s' "$info" 2>&1 | extrait -E 'floating|size|at:' 5)"
attendre 'pgrep -x playerctl' && vert "task manager: music followed (playerctl), panel open" || ko "task manager: playerctl missing"
# Switch BY NAME (AT-SPI, `coquille ordi`, without mouse): the dashboard is plugged into the reading (29/11: it was
# not, none of its commands existed for an AI). Two toggles: the state comes back as before.
npd="busctl --user call fr.coquille.Coquille /fr/coquille/Notifications fr.coquille.Notifications EtatNePasDeranger"
n0=$($npd | awk '{print $2}')
cliquer_nom coquille "Ne pas déranger" && attendre "[ \"\$($npd | awk '{print \$2}')\" != $n0 ]" \
  && vert "dashboard: « Ne pas déranger » toggled by its name" || ko "dashboard: « Ne pas déranger » not toggled by its name ($n0 ⇒ $({ $npd; } 2>&1 | extrait '' 3))"
cliquer_nom coquille "Ne pas déranger"; attendre "[ \"\$($npd | awk '{print \$2}')\" = $n0 ]" || ko "dashboard: do not disturb not restored ($({ $npd; } 2>&1 | extrait '' 3))"
sleep 0.3; wtype -k Escape
attendre '! hyprctl clients | grep -qi "^[[:space:]]*class: coquille-tableau"' && vert "dashboard: Escape closes" || ko "dashboard: Escape does not close"
attendre '! pgrep -x playerctl' && attendre "[ \$(ls /proc/$pidc/fd | wc -l) -le $fd0 ]" && vert "dashboard closed: playerctl stopped, PipeWire connection thrown away ($fd0 descriptors)" || ko "dashboard closed: $(ls /proc/$pidc/fd | wc -l) descriptors instead of $fd0, playerctl $({ pgrep -x playerctl; } 2>&1 | extrait '' 3)"
ouvrir tableau processus; attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: coquille-tableau"' && ouvrir tableau processus
attendre '! hyprctl clients | grep -qi "^[[:space:]]*class: coquille-tableau"' && vert "task manager: opened then closed by the same shortcut" || ko "task manager: does not open or close"
vid=$HOME/Vidéos/Enregistrements; v0=$(ls -t "$vid"/*.mp4 2>/dev/null | head -1)
ouvrir tableau enregistrer
attendre 'pgrep -x wf-recorder' && vert "recording: wf-recorder started without opening the panel" || ko "recording: wf-recorder missing ($(journalctl --user -u coquille.service --since -10s 2>&1 | extrait tableau 1))"
# 🛑 STILL screen during the stop (nothing moves): wf-recorder only stops at the next frame, which the bar's
# indicator turned off MUST deliver (`ask_stop`). Without it: 32 s, then killed (measured on 29/11).
# 🛑 The 2 s count from the FIRST FRAME written (new file present), never from the process: on a cold
# VM (30/11, 11:29 pm), wf-recorder took more than 1 s to output its 1st frame ⇒ 0 s video, false red.
attendre "[ \"\$(ls -t \"$vid\"/*.mp4 2>/dev/null | head -1)\" != \"$v0\" ]" || ko "recording: no file written by wf-recorder"
jalon "recording: first frame written (16/12: this step 6.9 s on 2 vCPUs, split to name its cost)"
sleep 2; ouvrir tableau enregistrer   # DECLARED time: 2 s of video to stop (no « filmed enough » event)
jalon "recording: stop asked"
attendre '! pgrep -x wf-recorder' 30 && vert "recording: stopped in less than 3 s, still screen" || ko "recording: wf-recorder still there 3 s after the stop (bar indicator not turned off?)"
v1=$(ls -t "$vid"/*.mp4 2>/dev/null | head -1)
d=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$v1" 2>/dev/null | cut -d. -f1)
[ "$v1" != "$v0" ] && [ "${d:-0}" -ge 1 ] && vert "recording: stopped, readable video of ${d} s ($(basename "$v1"))" || ko "recording: video « $v1 » duration « $d »"
ouvrir notifications fermer-tout
