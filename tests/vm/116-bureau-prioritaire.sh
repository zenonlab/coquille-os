# couvre: coquille/hyprland-lancer.sh coquille/reprise.sh coquille/priorite
# plafond: 20
# --- EVERY CORE BUSY, THE POINTER STAYS SMOOTH (31/12/2026, real PC: a compilation on 10.5 cores of 12).
# The kernel itself says how long Hyprland waited for a processor (/proc/<pid>/schedstat, microseconds below) while the
# pointer moves 40 times and twice as many programs as cores never stop. Before: 45 000 to 85 000; in real time: 24.
_hp=$(hyprland_compositeur)
chrt -p "$_hp" | grep -q SCHED_RR && vert "busy cores: Hyprland in real time" || ko "busy cores: Hyprland has no priority ($(chrt -p "$_hp" 2>&1 | extrait '' 2); allowed: $(extrait_fichier "/proc/$_hp/limits" 'realtime priority' 1))"
systemd-run --user -q --unit=coquille-charge --slice=app.slice sh -c 'for i in $(seq $(($(nproc) * 2))); do while :; do :; done & done; wait'
attendre '[ "$(systemctl --user show -P TasksCurrent coquille-charge)" -gt "$(nproc)" ]' || ko "busy cores: the load never started"
_a=$(cut -d' ' -f2 "/proc/$_hp/schedstat")
for _i in $(seq 40); do hyprctl dispatch "hl.dsp.cursor.move({ x = $((_i * 20)), y = 300 })" >/dev/null; done
_us=$((($(cut -d' ' -f2 "/proc/$_hp/schedstat") - _a) / 1000))
[ "$_us" -lt 5000 ] && vert "busy cores: Hyprland waited $_us us in 40 moves" || ko "busy cores: Hyprland waited $_us us for a processor, 5000 at most"
_e=$(systemctl --user show -P MainPID coquille.service)
chrt -p "$_e" | grep -q SCHED_OTHER && vert "busy cores: what the desktop opens has no such right" || ko "busy cores: the priority is inherited ($(chrt -p "$_e" 2>&1 | extrait '' 2))"
systemctl --user stop coquille-charge
