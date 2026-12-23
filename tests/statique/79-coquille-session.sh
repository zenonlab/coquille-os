# COQUILLE TIED TO THE GRAPHICAL SESSION (02/12/2026, official route of Hyprland 0.57: it stops graphical-session.target
# when it closes, waiting for the tied services, then removes HYPRLAND_INSTANCE_SIGNATURE from systemd). Without `PartOf`, the
# coquille survives the session and can be restarted with an OUTDATED signature (7 min on the dead instance on 02/12).
# `WantedBy=` the target is FORBIDDEN: Hyprland starts the import and the target in parallel, the coquille would leave without the
# variables qu'importe hyprland.lua (AQ_DRM_DEVICES, GSK_RENDERER…).
# couvre: coquille/coquille.service coquille/src/core.rs coquille/src/core_app.rs coquille/src/core_engine.rs coquille/src/dashboard/mod.rs coquille/src/dashboard/recording.rs tests/vm/54-session-relancee.sh
# sabotage: PartOf removed ; WantedBy=graphical-session.target added ; judgement by the pidfd removed ; judgement without waiting (delay 0) put back ; KillMode=mixed removed ; route 54's wait without the current pid
. "$(dirname "$0")/commun.sh"
juge() {   # juge <service>
  grep -qx 'PartOf=graphical-session.target' "$1" && grep -qx 'After=graphical-session.target' "$1" \
    && ! grep -q '^WantedBy=graphical-session.target' "$1"
}
s="$racine/coquille/coquille.service"
juge "$s" && ok "coquille.service: stopped with the graphical session, started by hyprland.lua only" \
  || ko "coquille.service: PartOf/After=graphical-session.target missing, or WantedBy= the target"
t=$(mktemp); grep -v '^PartOf=' "$s" > "$t"
juge "$t" && ko "session guard BLIND (PartOf removed)" || ok "session guard seen red without PartOf"
cat "$s" > "$t"; printf '[Install]\nWantedBy=graphical-session.target\n' >> "$t"
juge "$t" && ko "session guard BLIND (WantedBy)" || ok "session guard seen red on WantedBy= the target"
rm -f "$t"
# Death of the compositor = its PIDFD (pid given by the kernel, SO_PEERCRED), never only the `wayland-1` file that the
# next Hyprland takes over (02/12: « Broken pipe (compositor alive) », restarts in a loop).
noyau() {   # noyau <noyau.rs>
  grep -q 'let end_compositor = pid_of_compositor(&conn).and_then(pidfd_of);' "$1" \
    && grep -q 'Some(fd) => !process_finished_inside(fd.as_fd(), BOUND_END_COMPOSITOR),' "$1" && grep -q 'libc::SO_PEERCRED' "$1"
}
n="$racine/coquille/src/core.rs"
noyau "$n" && ok "core: compositor death judged by its pidfd (SO_PEERCRED)" \
  || ko "core: compositor death no longer judged by its pidfd (back to the wayland-1 file?)"
t=$(mktemp); sed 's/Some(fd) => !process_finished_inside(fd.as_fd(), BOUND_END_COMPOSITOR),/Some(_) => true,/' "$n" > "$t"
noyau "$t" && ko "pidfd guard BLIND" || ok "pidfd guard seen red on a removed judgement"
# Socket broken BEFORE the end of the process (02/12, session restarted): judged without waiting = « alive » ⇒ code 1 ⇒
# spurious restart with the old signature. The bounded wait for the end MUST stay.
sed 's/!process_finished_inside(fd.as_fd(), BOUND_END_COMPOSITOR)/!process_finished(fd.as_fd())/' "$n" > "$t"
noyau "$t" && ko "compositor wait guard BLIND" || ok "compositor wait guard seen red on a delay 0"
rm -f "$t"
# BOUNDED stop and video file closed (02/12: wf-recorder blocked the stop 90 s): SIGTERM to the coquille only
# (KillMode=mixed), which it reads through signalfd and broadcasts (Event::Stop); the dashboard closes the recording.
arret() {   # arret <service> <noyau.rs> <dashboard/mod.rs> <dashboard/recording.rs>
  grep -qx 'KillMode=mixed' "$1" && grep -q 'libc::signalfd(' "$2" && grep -A5 '^pub fn start' "$2" | grep -q 'let fd_stop = signal_stop();' && grep -q 'Event::Stop' "$2" \
    && grep -q 'Event::Stop =>' "$3" && grep -q 'ctx.keep_output(false);' "$4"
}
ta="$racine/coquille/src/dashboard/mod.rs"; tr="$racine/coquille/src/dashboard/recording.rs"
arret "$s" "$n" "$ta" "$tr" && ok "stop: SIGTERM to the coquille only, recording closed before exit" \
  || ko "stop: KillMode=mixed, signalfd or end of recording at stop missing (wf-recorder will block 90 s)"
t=$(mktemp); grep -v '^KillMode=' "$s" > "$t"
arret "$t" "$n" "$ta" "$tr" && ko "stop guard BLIND" || ok "stop guard seen red without KillMode=mixed"
rm -f "$t"
# ROUTE 54 (02/12): the expected registration is the one of the CURRENT coquille (`_PID=` of MainPID) up to « agent
# polkit enregistré »; a coquille stopped in the same second also writes « enregistrement pour la session N ».
attente54() { grep -q "_PID=.*polkit agent registered" "$1"; }
p54="$racine/tests/vm/54-session-relancee.sh"
attente54 "$p54" && ok "route 54: waits for the agent registered by the CURRENT coquille" \
  || ko "route 54: registration wait without the current pid (a dying coquille fakes it)"
t=$(mktemp); sed 's/ _PID=[^)]*)//' "$p54" > "$t"
attente54 "$t" && ko "route 54 wait guard BLIND" || ok "route 54 wait guard seen red without the current pid"
rm -f "$t"
exit $rouge
