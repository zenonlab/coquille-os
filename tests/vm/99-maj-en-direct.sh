# couvre: coquille/src/core.rs coquille/src/core_app.rs coquille/src/core_engine.rs coquille/src/bus/dbus.rs coquille/coquille.service
# plafond: 40
# --- Live update (13/12/2026): an app opened from the launcher lives in ITS OWN scope (app-coquille-…scope), so a
# restart of the coquille never kills it (KillMode=mixed kills what stays in the service); and when the coquille's
# program file is REPLACED on disk (what pacman does), the running coquille restarts itself on the new file, no login. ---
pkill -x foot; ouvrir lanceur applications
attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: coquille-lanceur"' || ko "launcher not opened ($(hyprctl clients 2>&1 | extrait class: 5))"
chercher_lanceur 'foot' && wtype -k Return || ko "launcher: search « foot » never finished or keyboard lost ($(hyprctl activewindow 2>&1 | extrait class: 5))"
attendre 'pgrep -x foot' || ko "launcher: foot did not open"
foot=$(pgrep -nx foot)
attendre "grep -q 'app-coquille-.*foot.*\.scope' /proc/$foot/cgroup" && vert "app opened from the launcher lives in its own scope" \
  || ko "app still in the coquille's service: $(extrait_fichier /proc/$foot/cgroup '' 3) ; $(journal_extrait 'own scope' 3)"
# Replace the program like a package update: the bench's development program is a bind mount on /usr/bin/coquille
# (vm_coquille.sh) ⇒ unmounted, then the package's file underneath is copied and RENAMED over its own name (the kernel
# says IN_MOVED_TO to the coquille). The coquille then restarts on that file; the bench's program is put back after.
# The package's file underneath may be OLDER than the bench's program: a word it does not know yet (`coquille sante`,
# Wants= of coquille.service) started a second desktop on 14/12/2026. Masked for the swap only (--runtime: /run, no disk).
systemctl --user mask --runtime -q coquille-sante.service || ko "health check not masked for the swap"
avant=$(systemctl --user show -p MainPID --value coquille.service)
journal_repere
echo arch | sudo -S sh -c 'umount -l /usr/bin/coquille 2>/dev/null; cp --reflink=auto /usr/bin/coquille /usr/bin/.coquille-essai && mv /usr/bin/.coquille-essai /usr/bin/coquille' 2>/dev/null \
  || ko "program not replaced on disk: $(ls -l /usr/bin/coquille 2>&1 | extrait '' 2)"
attendre "a=\$(systemctl --user show -p MainPID --value coquille.service); [ \"\$a\" != $avant ] && [ \"\$a\" != 0 ] && systemctl --user is-active -q coquille.service" \
  && vert "program replaced on disk: the coquille restarted itself on it (pid $avant ⇒ $(systemctl --user show -p MainPID --value coquille.service))" \
  || ko "coquille not restarted after its program was replaced: $(journal_extrait -E 'replaced|restart|scope' 5) ; what runs beside it in its service: $({ systemd-cgls --user-unit coquille.service --no-pager; } 2>&1 | extrait '' 8)"
attendre "$J | grep -q 'program updated on disk: restarting on the new one'" && vert "restart through the stop path (pieces told, recording closed)" \
  || ko "restart not through the stop path: $(journal_extrait -E 'replaced|restart|stop' 5)"
attendre "hyprctl layers | grep -q 'namespace: coquille-barre,'" && vert "bar back after the live update" || ko "bar not back after the live update: $(hyprctl layers 2>&1 | extrait coquille 5)"
kill -0 "$foot" 2>/dev/null && vert "foot opened before the update still alive (its own scope)" || ko "foot killed with the coquille's restart: $(journal_extrait -E 'scope|foot' 5)"
# Bench's development program put back (same file, same fingerprint for lancer.sh), then ONE restart onto it
# (typed exception « maj » of tests/statique/24-relances.sh).
echo arch | sudo -S sh -c '[ -f /run/coquille-dev/coquille ] && mount --bind /run/coquille-dev/coquille /usr/bin/coquille' 2>/dev/null \
  || ko "bench program not put back: $(ls -l /run/coquille-dev 2>&1 | extrait '' 2)"
systemctl --user unmask --runtime -q coquille-sante.service || ko "health check left masked"
systemctl --user restart coquille.service
attendre "busctl --user call fr.coquille.Coquille /fr/coquille/Coquille fr.coquille.Coquille Pieces >/dev/null 2>&1 && hyprctl layers | grep -q 'namespace: coquille-barre,'" \
  || ko "coquille not back on the bench program: $(journal_extrait -E 'error|panicked' 5)"
pkill -x foot
