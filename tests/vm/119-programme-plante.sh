# couvre: coquille/pannes coquille/src/scopes.rs coquille/src/disk_space.rs coquille/src/disks/space.rs coquille/src/dock/crashes.rs coquille/src/folder_watch.rs coquille/src/dock/mod.rs
# plafond: 45
# --- A PROGRAM CRASHES ALONE (operator, 31/12/2026: « the user must be told »). As on macOS: said, with a button to open
# it again; NEVER opened again by itself; and a window closed by hand says nothing.
arreter thunar; ouvrir notifications fermer-tout; journal_repere
hyprctl dispatch 'hl.dsp.exec_cmd("thunar")' >/dev/null
attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: thunar"' || ko "program crash: Thunar never opened ($(hyprctl clients 2>&1 | extrait 'class:' 3))"
_plante=$(pgrep -x thunar); kill -SEGV "$_plante"
attendre "$J | grep -q 'dock: thunar crashed, said'" 100 && vert "program crash: said" \
  || ko "program crash: not said ($(journal_extrait 'dock' 4) ; $({ ls -t /var/lib/systemd/coredump; } 2>&1 | extrait '' 2))"
pgrep -x thunar >/dev/null && ko "program crash: opened again by itself ($({ pgrep -a -x thunar; } 2>&1 | extrait '' 2))" || vert "program crash: never opened again by itself"
cliquer_nom coquille "Rouvrir"
attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: thunar"' 100 && vert "program crash: « Reopen » opens it again" || ko "program crash: « Reopen » opened nothing ($(journal_extrait 'dock' 4))"
fermer_fenetre thunar; attendre '! pgrep -x thunar' || ko "program crash: Thunar never left ($({ pgrep -a -x thunar; } 2>&1 | extrait '' 2))"
[ "$(sh -c "$J" 2>/dev/null | grep -c 'crashed, said')" -eq 1 ] && vert "program crash: a window closed by hand says nothing" || ko "program crash: said for a window closed by hand ($(journal_extrait 'crashed' 4))"
# MEMORY FULL: closed by the kernel in its own scope, named as the coquille names it.
systemd-run --user --scope -q --collect --slice=app.slice --unit=app-coquille-thunar-1 -p MemoryMax=40M -p MemorySwapMax=0 \
  sh -c 'head -c 200M /dev/urandom | tail -c 200M > /dev/null' >/dev/null 2>&1
attendre "$J | grep -q '« thunar » closed, the memory was full'" && vert "memory full: the application closed is named" || ko "memory full: nothing said ($(journal_extrait 'dock' 4))"
attendre 'coquille ordi liste coquille 2>/dev/null | grep -q "mémoire était pleine"' && vert "memory full: message on screen" || ko "memory full: no message on screen ($({ coquille ordi liste coquille; } 2>&1 | extrait '' 8))"
# DISK ALMOST FULL: the user's own limit, set above what the disk has.
_plein=${XDG_CONFIG_HOME:-$HOME/.config}/coquille/disque-plein.conf; mkdir -p "${_plein%/*}"; echo 100000 > "$_plein"
ouvrir disques place
attendre "$J | grep -q 'disks: almost full'" && vert "disk almost full: said" || ko "disk almost full: not said ($(journal_extrait 'disks' 4))"
rm -f "$_plein"; ouvrir disques place; cliquer_nom coquille "Libérer de la place"
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "Stockage"' && vert "disk almost full: the button opens the storage page" || ko "disk almost full: button without effect ($(hyprctl clients 2>&1 | extrait 'class:' 4))"
fermer_ouverte coquille-reglages
# FROZEN: Hyprland asks (its window needs a real card: here, the question's own program is what is seen).
hyprctl dispatch 'hl.dsp.exec_cmd("thunar")' >/dev/null
attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: thunar"' || ko "frozen program: Thunar never opened ($(hyprctl clients 2>&1 | extrait 'class:' 3))"
_plante=$(pgrep -x thunar); kill -STOP "$_plante"
attendre 'pgrep -f "^hyprland-dialog" >/dev/null' 150 && vert "frozen program: the question is asked" || ko "frozen program: nothing asked ($(hyprctl clients 2>&1 | extrait 'class:' 3))"
kill -CONT "$_plante"; pkill -f '^hyprland-dialog'; fermer_fenetre thunar; attendre '! pgrep -x thunar' || ko "frozen program: Thunar never left ($({ pgrep -a -x thunar; } 2>&1 | extrait '' 2))"
# EVERY SERVICE THAT RUNS, read by the real systemd: none given up, whichever package brought it (no list here either).
_abandon() {   # _abandon [--user]
  systemctl "$@" show '*.service' -p Id,Type,Restart,StartLimitIntervalUSec,DefaultDependencies,FragmentPath,ActiveState,TriggeredBy | awk -v RS= -v FS='\n' '
    { delete v; for (i = 1; i <= NF; i++) { k = $i; sub(/=.*/, "", k); sub(/^[^=]*=/, "", $i); v[k] = $i } }
    v["ActiveState"] != "active" || v["Type"] == "oneshot" || v["DefaultDependencies"] == "no" || v["Id"] ~ /@/ || v["TriggeredBy"] ~ /[.]timer/ { next }
    v["FragmentPath"] !~ /^\/usr\/lib\/systemd/ || !system("test -e /usr/share/applications/" substr(v["Id"], 1, length(v["Id"]) - 8) ".desktop") { next }
    { n++ } v["Restart"] == "no" || v["StartLimitIntervalUSec"] != "0" { print v["Id"] } END { if (n < 5) print "only " n + 0 " seen" }' | tr '\n' ' '
}
_s="$(_abandon)$(_abandon --user)"; [ -z "$_s" ] && vert "services: every one started again for ever" || ko "services given up after a fall: $_s"
_avant=$(systemctl show -p MainPID --value udisks2); sudo -n systemctl kill -s KILL udisks2
attendre "p=\$(systemctl show -p MainPID --value udisks2); [ \"\$p\" != 0 ] && [ \"\$p\" != '$_avant' ]" && [ "$(systemctl show -p NRestarts --value udisks2)" -ge 1 ] && vert "services: one that its package never starts again comes back" || ko "services: the disks service never came back ($(systemctl status udisks2 --no-pager 2>&1 | extrait '' 4))"
[ "$(systemctl --user show -p KillMode --value hypridle)" = process ] && vert "the lock screen outlives hypridle" || ko "hypridle takes the lock screen along"
ouvrir notifications fermer-tout
