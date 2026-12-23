# MokManager screens of shim 16.1 (MokManager.c), in order: ONE list for the proof VM (outils/prouver-mok.sh) and the
# fake PC (outils/essai-disque.sh mok). Sourced, never run. 🛑 Never write the screens or the walk again elsewhere
# (16/12: walked from a scratch copy, the countdown of 10 s missed twice; guard 142).
# countdown, main menu (« Enroll MOK » 2nd), [Enroll MOK] (Continue 2nd), yes/no (Yes 2nd), password, menu with « Reboot » first.
MOK_ECRANS=6
# mok_ecran <n>: sets mok_texte (text that shows screen n on the serial console), mok_nom (step said), mok_touches
# (QEMU sendkey names; the password comes from $mok_mdp, never printed). 1 past the last screen.
mok_ecran() {
  case $1 in
    1) mok_texte="Press any key"; mok_nom="countdown answered"; mok_touches=ret ;;
    2) mok_texte="Enroll MOK"; mok_nom="Enroll MOK chosen"; mok_touches="down ret" ;;
    3) mok_texte="View key"; mok_nom="Continue chosen"; mok_touches="down ret" ;;
    4) mok_texte="Enroll the key"; mok_nom="Yes chosen"; mok_touches="down ret" ;;
    5) mok_texte="Password"; mok_nom="password typed"; mok_touches="$(printf %s "${mok_mdp:?}" | sed 's/./& /g')ret" ;;
    6) mok_texte="Reboot"; mok_nom="Reboot chosen"; mok_touches=ret ;;
    *) return 1 ;;
  esac
}
# mok_marcher <first screen> <serial log> <monitor socket> <offset file> <seconds>: from that screen to the last one.
# A key staged with « --timeout -1 » (outils/cle-usb/cle-du-pc.sh) has no countdown: its walk starts at screen 2.
mok_marcher() {
  _n=$1; while [ "$_n" -le "$MOK_ECRANS" ]; do mok_repondre "$_n" "$2" "$3" "$4" "$5" || { echo "MOK screen $_n not seen"; return 1; }; _n=$((_n + 1)); done
}
# mok_variables <target> [<json of variables>]: a virtual PC's firmware as sold, Microsoft's keys, Secure Boot on.
mok_variables() {
  [ -x /opt/virt-fw/bin/virt-fw-vars ] || { python -m venv /opt/virt-fw && /opt/virt-fw/bin/pip install -q virt-firmware; }
  /opt/virt-fw/bin/virt-fw-vars -i /usr/share/edk2/x64/OVMF_VARS.4m.fd -o "$1" --enroll-microsoft --microsoft-db all --microsoft-kek all --sb \
    ${2:+--set-json "$2"} >/dev/null 2>&1 || { echo "REFUSED: virt-fw-vars refused the variables"; return 2; }
}
# mok_moniteur <socket> <command>: one command at the QEMU monitor.
mok_moniteur() {
  printf '%s\n' "$2" | timeout 5 python3 -c "import socket,sys,time;s=socket.socket(socket.AF_UNIX);s.connect(sys.argv[1]);s.sendall(sys.stdin.buffer.read());time.sleep(0.3)" "$1" >/dev/null
}
# mok_repondre <n> <serial log> <monitor socket> <offset file> <seconds>: waits for screen n on the serial log AFTER the
# offset, then answers it. 🛑 The offset is taken BEFORE the keys: the next screen is drawn while they are sent (11/12).
# 1 = screen not seen within <seconds>.
mok_repondre() {
  mok_ecran "$1" || return 1
  _t=$(($(date +%s) + $5))
  until tail -c +"$(($(cat "$4") + 1))" "$2" | tr -d '\000' | grep -aqF "$mok_texte"; do [ "$(date +%s)" -lt "$_t" ] || return 1; sleep 0.1; done
  wc -c < "$2" > "$4"
  for _k in $mok_touches; do mok_moniteur "$3" "sendkey $_k"; done
  echo "MOK step $1: $mok_nom"
}
