# couvre: tout coquille/coquille.service
# plafond: 10
# --- A crash (kill -9) does NOT leave the desktop without a coquille: systemd restarts it (observed in systemd, 5 s) ---
# --- Then MEMORY AT REST of a fresh coquille (only route that restarts it: clean measure, nothing opened before):
# PRIVATE memory above the ceiling of tests/banc/memoire.txt = RED (goal of 29/11: « RAM at rest never going up »).
# 🛑 EXCLUDING the programme file: the development binary (debug + counters, 33 MB of PSS) grows with the
# code and would hide what matters (heap, libraries, fonts). The --release package is measured separately.
# The ceiling only GOES DOWN (tests/statique/27-memoire.sh); a feature that exceeds it gets fixed.
avant=$(systemctl --user show -p MainPID --value coquille.service)
kill -9 "$avant" 2>/dev/null
attendre "a=\$(systemctl --user show -p MainPID --value coquille.service); [ \"\$a\" != $avant ] && [ \"\$a\" != 0 ] && systemctl --user is-active -q coquille.service"
apres=$(systemctl --user show -p MainPID --value coquille.service)
[ "$apres" != "$avant" ] && [ "$apres" != 0 ] && vert "coquille restarted after kill -9 (pid $avant ⇒ $apres)" || ko "coquille not restarted after kill -9"
# Rest = the service answers AND the bar is placed (last surface of startup); then 2 s for the first
# frames (DECLARED time: « finished starting » has no event).
attendre "busctl --user call fr.coquille.Coquille /fr/coquille/Coquille fr.coquille.Coquille Pieces >/dev/null 2>&1 && hyprctl layers | grep -q 'namespace: coquille-barre,'"
sleep 2   # DECLARED time: first frames after startup, no event (see above)
# 🛑 EXCLUDING the programme file: the DEVELOPMENT programme (130 MB, not optimised, coverage counters) weighs
# 33 MB on its own and grows with EACH line of code, even never executed (measured on 29/11: 46 MB of which 33 from
# /usr/bin/coquille). What counts at rest = what the coquille ALLOCATES and loads (heap, libraries, fonts).
exe=$(readlink "/proc/$apres/exe")
# 🛑 Memory WRITTEN by the coquille (Private_Dirty: heap, stack, data), never PSS or Private_Clean: both
# depend on OTHER programmes (29/11: font cache 564 ⇒ 1,128 KiB when a neighbour stops; a file page
# is « private » as soon as the coquille is alone in opening it). Private_Dirty: NOT stable within 4 KiB (29/11 claim
# refuted 15/12: two identical restarts on the same frozen copy gave 3,412 then 3,384, the heap 2,660 then 2,636).
pss=$(awk -v exe="$exe" '/^[0-9a-f]+-[0-9a-f]+ / {f = $6} /^Private_Dirty:/ && f != exe {s += $2} END {print s}' "/proc/$apres/smaps" 2>/dev/null)
max=$(echo "$_memoire" | awk '$1 == "coquille-repos-kio" {print $2}')   # tests/banc/memoire.txt, passed by lancer.sh
[ -n "$pss" ] && [ -n "$max" ] && [ "$pss" -le "$max" ] && vert "memory at rest: $pss KiB written excluding the programme (ceiling $max)" \
  || ko "memory at rest: ${pss:-unreadable} KiB written, ceiling ${max:-missing} (tests/banc/memoire.txt)"
