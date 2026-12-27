# The bench VM is reached through a UNIX SOCKET (QEMU hostfwd=unix, lieux.sh VM_SSH_SOCKET), never a TCP port.
# Paid on 08/12/2026: WSL in mirrored networking shares TCP ports with Windows, an outgoing connection of claude.exe
# held 2222 as its SOURCE port, QEMU refused its forward and every bench was UNKNOWN (doc vm-port-ssh-pris.md); a
# « free port » picked first is still a race. Any ssh/scp to the VM by an address or a port = RED: `-F "$VM_SSH_CONF"
# arch-apercu` only (the config vm_ssh_conf writes at each cold start).
# couvre: vm_demarrer.sh vm_ssh.sh vm_copier_theme.sh vm_coquille.sh vm_emballage.sh vm_run.sh vm_capture.sh vm_arreter.sh tests/banc tests/vm coquille/outils/lieux.sh vm_instantane.sh vm_lire_config.sh vm_session.sh vm_theme.sh
# sabotage: an ssh line by address and port ; the forward back on TCP ; the ssh config no longer written ; nc -U gone
. "$(dirname "$0")/commun.sh"
fautes() {   # fautes <root>: one line per fault
  r=$1
  # ONE awk over every file (guards read in one pass): ssh/scp by port or by 127.0.0.1, or a TCP forward.
  set -- ; for f in "$r"/vm_*.sh "$r"/tests/banc/*.sh "$r"/tests/vm/*.sh; do [ -f "$f" ] && set -- "$@" "$f"; done
  awk -v r="$r/" '!/^[[:space:]]*#/ && (/(ssh|scp)[^|;]* -[pP] [0-9$"]/ || /sshpass.*arch@127\.0\.0\.1/ || /hostfwd=tcp/) {
    f = FILENAME; if (index(f, r) == 1) f = substr(f, length(r) + 1); print f ":" FNR ": VM reached by address or port (use -F \"$VM_SSH_CONF\" arch-apercu, lieux.sh)" }' "$@"
  # The QEMU command lives in vm_qemu (lieux.sh, 15/12/2026, the VM and its frozen copies): the forward is there,
  # vm_demarrer.sh hands it the bench VM's socket.
  { grep -q 'hostfwd=unix:\$_q_s-:22' "$r/coquille/outils/lieux.sh" && grep -q 'vm_qemu arch-apercu "\$VM_SSH_SOCKET"' "$r/vm_demarrer.sh"; } 2>/dev/null \
    || echo "vm_demarrer.sh (vm_qemu) does not forward SSH to the unix socket"
  grep -q 'rm -f "\$VM_SSH_SOCKET"; vm_ssh_conf' "$r/vm_demarrer.sh" 2>/dev/null || echo "vm_demarrer.sh does not write the ssh config (vm_ssh_conf)"
  grep -q 'ProxyCommand nc -U %s' "$r/coquille/outils/lieux.sh" 2>/dev/null || echo "lieux.sh: vm_ssh_conf lost its ProxyCommand nc -U"
}
d=$(fautes "$racine")
[ -z "$d" ] && ok "bench VM: SSH through its unix socket only, never an address nor a port" || ko "bench VM SSH: $(echo "$d" | tr '\n' ';')"
t=$(mktemp -d); mkdir -p "$t/tests/banc" "$t/tests/vm" "$t/coquille/outils"
cp "$racine"/vm_*.sh "$t/"; cp "$racine"/tests/banc/*.sh "$t/tests/banc/"; cp "$racine"/tests/vm/*.sh "$t/tests/vm/"; cp "$racine/coquille/outils/lieux.sh" "$t/coquille/outils/"
echo 'sshpass -p arch ssh -p "$port" arch@127.0.0.1 true' >> "$t/vm_capture.sh"; a=$(fautes "$t" | grep -c 'vm_capture.sh')
cp "$racine/vm_capture.sh" "$t/"; sed -i 's|hostfwd=unix:\$_q_s-:22|hostfwd=tcp:127.0.0.1:2222-:22|' "$t/coquille/outils/lieux.sh"; b=$(fautes "$t" | grep -c 'vm_demarrer.sh')
cp "$racine/coquille/outils/lieux.sh" "$t/coquille/outils/"; sed -i 's|; vm_ssh_conf$||' "$t/vm_demarrer.sh"; c=$(fautes "$t" | grep -c 'ssh config')
cp "$racine/vm_demarrer.sh" "$t/"; sed -i 's|ProxyCommand nc -U|ProxyCommand nc|' "$t/coquille/outils/lieux.sh"; e=$(fautes "$t" | grep -c 'nc -U')
rm -rf "$t"
[ "$a" -ge 1 ] && [ "$b" -ge 1 ] && [ "$c" -ge 1 ] && [ "$e" -ge 1 ] && ok "VM SSH guard seen red on its four sabotages" || ko "VM SSH guard BLIND (ssh line $a, forward $b, config $c, nc $e)"
exit $rouge
