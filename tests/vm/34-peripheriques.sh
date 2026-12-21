# couvre: coquille/src/hardware.rs coquille/src/settings
# plafond: 15
# --- Device manager (Settings > Devices). The hardware is read from the kernel (sysfs) on entering
# the section; a REAL simulated USB stick (dummy_hcd + g_mass_storage, like route 14) plugged in WHILE the
# page is open MUST appear by itself (kernel messages), then disappear on removal. Nothing at rest: the kernel
# listener (netlink socket) only exists while the section is open, closed with the panel (descriptors back to the count).
journal_repere
lus() { sh -c "$J" | grep 'device(s) read' | tail -1 | sed 's/.*: \([0-9]*\) device.*/\1/'; }
pid=$(pgrep -x coquille)
sockets() { ls -l /proc/$pid/fd 2>/dev/null | grep -c 'socket:'; }
avant=$(sockets)
img=/tmp/cle-peripheriques.img
sudo -n modprobe -r g_mass_storage 2>/dev/null; sudo -n modprobe -r dummy_hcd 2>/dev/null
ouvrir reglages peripheriques
attendre "$J | grep -q 'device(s) read'" && n=$(lus) && [ "${n:-0}" -ge 5 ] && vert "devices: $n devices read on opening" || ko "devices: nothing read ($(journal_extrait '' 2))"
[ "$(sockets)" -gt "$avant" ] && vert "devices: kernel listener opened with the section" || ko "devices: no kernel listener opened"
rm -f $img; truncate -s 16M $img && mkfs.vfat -n PERIPH $img >/dev/null
if sudo -n modprobe dummy_hcd && sudo -n modprobe g_mass_storage file=$img removable=1; then
  attendre "[ \"\$($J | grep 'device(s) read' | tail -1 | sed 's/.*: \([0-9]*\) device.*/\1/')\" -gt $n ]" \
    && vert "devices: plugged USB stick seen without touching anything ($n ⇒ $(lus))" || ko "devices: stick plugged, list unchanged ($({ lus; } 2>&1 | extrait '' 3))"
  sudo -n modprobe -r g_mass_storage; sudo -n modprobe -r dummy_hcd
  attendre "[ \"\$($J | grep 'device(s) read' | tail -1 | sed 's/.*: \([0-9]*\) device.*/\1/')\" -eq $n ]" \
    && vert "devices: stick removed, list back to $n" || ko "devices: stick removed, list at $({ lus; } 2>&1 | extrait '' 3) instead of $n"
else ko "devices: cannot simulate the stick (dummy_hcd / g_mass_storage)"; fi
rm -f $img
# Closed by the compositor (Super+Q gesture), never by an Escape that depends on the focus: after the USB stick, the focus
# could be elsewhere, the panel stayed open with its listener (background red of 30/11, 12 sockets for 11).
fermer_ouverte coquille-reglages
attendre "[ \$(ls -l /proc/$pid/fd | grep -c 'socket:') -eq $avant ]" && vert "devices: panel closed, kernel listener given back (sockets $avant)" \
  || ko "devices: panel closed, sockets $({ sockets; } 2>&1 | extrait '' 3) instead of $avant (listener left open; window: $(fenetre coquille-reglages | grep -c class))"
