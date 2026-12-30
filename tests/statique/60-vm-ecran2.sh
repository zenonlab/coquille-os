# COLD VM = copy loop towards screen 2 (measured on 01/12/2026: Hyprland in software rendering retries ~94 times per
# second the copy towards Virtual-2, 157 % CPU, routes ×1.44; screen turned off then on ⇒ 0 %). The
# VM's preparation MUST detect the loop in the journal and run this cycle, with a named red if it survives; and
# after a route that left a NEW Hyprland (10/12: after 54, 9 routes ×2), assay's `between` MUST put it back through
# the repair declared in assay.conf (C28), which plays the SAME ecran2.sh. ONE remedy, no copy in the launcher.
# couvre: tests/vm/preparer.sh tests/vm/ecran2.sh tests/vm/ecran2-reparer.sh assay.conf tests/banc.sh tests/vm/lancer.sh
# sabotage: a remedy without the screen 2 cycle; a launcher that never hands the probe to assay between; no repair declared for hyprland; a repair through the locked vm_run.sh; a preparation that does not put screen 1 back; a preparation that does not render desktop 1; a preparation that leaves the proxy
. "$(dirname "$0")/commun.sh"
defauts() {   # defauts <preparer.sh>
  c=$(grep -v '^[[:space:]]*#' "$1")
  has "$c" 'ecran2_rode || { echo "ROUGE' || echo "preparation never runs the screen 2 remedy (named red)"
  # 01/12: a screen trial surviving the lock made the routes run at scale 1.25.
  echo "$c" | grep -q 'output = "Virtual-1".*scale = 1.*transform = 0' && has "$c" 'put back to its delivered state' || echo "screen 1 never put back to its shipped state (scale 1, landscape)"
  # 14/12: 56 kept Virtual-1 at 2944x0 (« Conserver » keeps every screen); 02, 15, 24, 25, 26, 28 red. POSITION judged
  # and every kept screen line removed.
  echo "$c" | grep -q "END {print s + 0, t + 0, p}" && echo "$c" | grep -q "'1 0 0x0'" && echo "$c" | grep -q "sed -i '/^-- coquille:ecran/,+1d'" \
    || echo "screen 1 position never put back to 0x0, or kept screen lines left (14/12: launcher on the 2nd screen)"
  # 04/12: focus left on Virtual-2 ⇒ launcher and centre opened on the 2nd screen, desktop 1 missing (02, 08, 53, 56).
  echo "$c" | grep -q "hl.dsp.focus({ workspace = \"1\" })" && has "$c" 'desktop 1 not given back on Virtual-1' || echo "desktop 1 never rendered on Virtual-1 with the focus"
  # 30/12: a terminal left by a manual capture became the state to give back (113).
  has "$c" 'hl.dsp.window.close({ window = ' && has "$c" 'windows left open by the previous gesture' || echo "windows of a previous gesture never closed"
  # 04/12: fake proxy surviving, restarted coquille inheriting it ⇒ checkupdates through a nonexistent proxy (41, 63).
  has "$c" 'dconf reset -f /system/proxy/' && has "$c" 'unset-environment http_proxy' \
    && has "$c" 'proxy not put back to its delivered state' || echo "proxy never put back to its shipped state (dconf, systemd, coquille)"
}
# Cause closed ⇒ no more « budget not judged on a cold VM » exception (it hid the loop since 29/11).
grep -v '^[[:space:]]*#' "$racine/tests/banc.sh" "$racine/tests/vm/lancer.sh" | grep -q 'vm-froide\|vm_froide' \
  && ko "bench: « cold VM » exception back (budget not judged): the cause is the screen 2 loop, not the VM's age" \
  || ok "bench: routes' budget always judged, no « cold VM » exception"
remede() {   # remede <ecran2.sh> <lancer.sh> <assay.conf> <ecran2-reparer.sh>
  e=$(grep -v '^[[:space:]]*#' "$1"); l=$(grep -v '^[[:space:]]*#' "$2"); a=$(grep -v '^[[:space:]]*#' "$3"); r=$(grep -v '^[[:space:]]*#' "$4")
  echo "$e" | grep -q "grep -c 'No renderer attached'" || echo "screen 2 loop never detected"
  echo "$e" | grep -q 'output = "Virtual-2".*disabled = true' && echo "$e" | grep -q 'output = "Virtual-2".*disabled = false' || echo "screen 2 never turned off then on"
  has "$e" '_e2_boucle && _e2_boucle && return 1' || echo "surviving loop not reported"
  echo "$l" | grep -q 'cat "$ici/ecran2.sh" "$ici/preparer.sh"' || echo "launcher does not load ecran2.sh before the preparation"
  echo "$l" | grep -q "_sonde='echo \"assay-probe hyprland=" && has "$l" 'assay between vm "$p"' && has "$l" 'assay between vm -' \
    || echo "launcher never hands Hyprland's pid to assay between (baseline and after each route)"
  echo "$a" | grep -q "^repairs hyprland 'sh tests/vm/ecran2-reparer.sh'" && echo "$a" | grep -q '^findings state=repair' || echo "assay.conf: no repair of a new Hyprland (findings state=repair, repairs hyprland)"
  echo "$r" | grep -q 'cat "$ici/ecran2.sh"' && has "$r" 'ecran2_rode ||' && echo "$r" | grep -q 'vm_ssh.sh' && ! echo "$r" | grep -q 'vm_run.sh' \
    || echo "ecran2-reparer.sh: not the ONE remedy through vm_ssh.sh (vm_run.sh waits for the lock its caller holds)"
}
v="$racine/tests/vm"
r=$(remede "$v/ecran2.sh" "$v/lancer.sh" "$racine/assay.conf" "$v/ecran2-reparer.sh")
[ -z "$r" ] && ok "VM: ONE screen 2 remedy, at preparation and repaired by assay after any new Hyprland" || ko "VM: $(echo "$r" | tr '\n' ';')"
t2=$(mktemp -d)
grep -v 'disabled = true' "$v/ecran2.sh" > "$t2/e.sh"; [ -n "$(remede "$t2/e.sh" "$v/lancer.sh" "$racine/assay.conf" "$v/ecran2-reparer.sh")" ] && ok "screen 2 guard seen red on a remedy without the cycle" || ko "screen 2 guard BLIND (cycle)"
sed 's/assay between vm "$p"/true/' "$v/lancer.sh" > "$t2/l.sh"; [ -n "$(remede "$v/ecran2.sh" "$t2/l.sh" "$racine/assay.conf" "$v/ecran2-reparer.sh")" ] && ok "seen red: launcher that never hands the probe to assay" || ko "guard BLIND (between)"
grep -v '^repairs ' "$racine/assay.conf" > "$t2/a.conf"; [ -n "$(remede "$v/ecran2.sh" "$v/lancer.sh" "$t2/a.conf" "$v/ecran2-reparer.sh")" ] && ok "seen red: no repair declared for hyprland" || ko "guard BLIND (repairs)"
sed 's/vm_ssh.sh/vm_run.sh/' "$v/ecran2-reparer.sh" > "$t2/r.sh"; [ -n "$(remede "$v/ecran2.sh" "$v/lancer.sh" "$racine/assay.conf" "$t2/r.sh")" ] && ok "seen red: repair through the locked vm_run.sh" || ko "guard BLIND (lock)"
rm -rf "$t2"
d=$(defauts "$racine/tests/vm/preparer.sh")
[ -z "$d" ] && ok "VM: screen 2 loop detected and stopped at preparation (otherwise named red)" || ko "VM: $(echo "$d" | tr '\n' ';')"
t=$(mktemp -d); grep -v 'ecran2_rode' "$racine/tests/vm/preparer.sh" > "$t/p.sh"
grep -v "output = \"Virtual-1\"" "$racine/tests/vm/preparer.sh" > "$t/q.sh"; [ -n "$(defauts "$t/q.sh")" ] && ok "guard seen red on a preparation that does not put screen 1 back" || ko "screen 1 guard BLIND"
[ -n "$(defauts "$t/p.sh")" ] && ok "guard seen red on a preparation without the screen 2 remedy" || ko "preparation guard BLIND (remedy)"
grep -v 'workspace = "1" })' "$racine/tests/vm/preparer.sh" > "$t/b.sh"; [ -n "$(defauts "$t/b.sh")" ] && ok "guard seen red on a preparation that does not render desktop 1" || ko "desktop 1 guard BLIND"
sed "s/'1 0 0x0'/'1 0'/" "$racine/tests/vm/preparer.sh" > "$t/y.sh"; [ -n "$(defauts "$t/y.sh")" ] && ok "guard seen red on a preparation that never judges screen 1's position" || ko "screen 1 position guard BLIND"
grep -v "coquille:ecran/,+1d" "$racine/tests/vm/preparer.sh" > "$t/z.sh"; [ -n "$(defauts "$t/z.sh")" ] && ok "guard seen red on a preparation that leaves kept screen lines" || ko "kept screen lines guard BLIND"
grep -v 'hl.dsp.window.close' "$racine/tests/vm/preparer.sh" > "$t/w.sh"; [ -n "$(defauts "$t/w.sh")" ] && ok "guard seen red on a preparation that leaves windows open" || ko "open windows guard BLIND"
grep -v 'dconf reset -f /system/proxy/' "$racine/tests/vm/preparer.sh" > "$t/x.sh"; [ -n "$(defauts "$t/x.sh")" ] && ok "guard seen red on a preparation that leaves the proxy" || ko "proxy guard BLIND"
rm -rf "$t"
exit $rouge
