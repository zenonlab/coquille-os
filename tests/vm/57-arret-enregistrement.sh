# couvre: coquille/coquille.service coquille/src/core.rs coquille/src/core_app.rs coquille/src/core_engine.rs coquille/src/dashboard/mod.rs coquille/src/dashboard/recording.rs
# plafond: 15
# --- BOUNDED stop during a recording (02/12: wf-recorder blocked the stop 90 s, no coquille during that
# time): KillMode=mixed + SIGTERM read by the coquille (signalfd), which closes the video then exits. Still screen on purpose.
# Typed exception « arret » of tests/statique/24-relances.sh: ONE stop, ONE start.
vid=$HOME/Vidéos/Enregistrements; v0=$(ls -t "$vid"/*.mp4 2>/dev/null | head -1)
journal_repere; ouvrir tableau enregistrer
# Red seen once (05/12, 2 s after 20-relance killed the coquille): wf-recorder alive, NO file, silent; never reproduced.
# The red names wf-recorder's state and what the coquille and its children wrote, to measure the cause next time.
attendre "[ \"\$(ls -t \"$vid\"/*.mp4 2>/dev/null | head -1)\" != \"$v0\" ]" || { w=$(pgrep -x wf-recorder)
  ko "stop: no recording started (wf-recorder ${w:-missing} $(cat /proc/"$w"/wchan 2>&1 | extrait '' 1); journal: $(journal_extrait '' 4))"; }
sleep 2   # DECLARED time: 2 s of video to close (no « filmed enough » event)
t0=$(date +%s); systemctl --user stop coquille.service; t1=$(date +%s)
v1=$(ls -t "$vid"/*.mp4 2>/dev/null | head -1)
d=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$v1" 2>/dev/null | cut -d. -f1)
[ $((t1 - t0)) -le 6 ] && ! pgrep -x wf-recorder >/dev/null && [ "${d:-0}" -ge 1 ] \
  && vert "stop during a recording: $((t1 - t0)) s, video closed at ${d} s" \
  || ko "stop during a recording: $({ (t1 - t0); } 2>&1 | extrait '' 3) s (bound 6), wf-recorder $({ pgrep -x wf-recorder || echo gone; } 2>&1 | extrait '' 3), video « $d » s ($(journalctl --user -u coquille.service --since -20s 2>&1 | extrait -i arr 1))"
systemctl --user start coquille.service
attendre "busctl --user call fr.coquille.Coquille /fr/coquille/Coquille fr.coquille.Coquille Pieces >/dev/null 2>&1" \
  && vert "coquille started again after the stop" || ko "coquille not started again after the stop"
