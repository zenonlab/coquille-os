# THE FAKE PC NEVER FAILS SILENTLY (03/12/2026, paid: 7 min of greeter screen, no line on the serial console,
# disk intact after the stop (snapshot=on layer) ⇒ undecidable cause): the bench mode of essai-disque.sh copies the
# journal to the serial console (journald ForwardToConsole, TRIAL disk only), and essai-banc.sh writes its
# first line BEFORE any wait. 12/12/2026: the session is opened by the REAL welcome screen (keys typed by
# `essai-disque.sh connecter`), never by a session the bench writes (initial_session), and the user's desktop (coquille)
# must run: the fake PC wrote `start-hyprland` itself and never saw the real PC die on the session the screen chose (uwsm).
# couvre: outils/essai-disque.sh outils/essai-banc.sh
# sabotage: retour not replayable ; retour delete not recursive ; armed trial not returned declared ; welcome screen ready before it holds the keyboard ; journal not copied to the console ; first line written after the session wait ; session written by the bench (initial_session added back) ; user's desktop not checked ; fake PC processors hard-coded ; password typed without the welcome screen's layout ; password typed by monitor sendkey ; session judged without waiting for active ; Hyprland read before the wait ; coquille service read once ; package not refreshed ; earlier witness kept ; earlier VM kept ; mute BANC-OS red
. "$(dirname "$0")/commun.sh"
muet() {   # muet <essai-disque.sh> <essai-banc.sh>: empty = compliant
  d=$(grep -v '^[[:space:]]*#' "$1"); b=$(grep -v '^[[:space:]]*#' "$2")
  has "$d" 'ForwardToConsole=yes' && has "$d" 'TTYPath=/dev/ttyS0' \
    || echo "essai-disque.sh no longer copies the fake PC's journal to the serial console"
  has "$d" 'initial_session' && echo "essai-disque.sh writes the session itself (initial_session): the real welcome screen is skipped"
  has "$d" 'input-send-event' || echo "essai-disque.sh no longer types into the real welcome screen (connecter, QMP input-send-event)"
  has "$d" '"sendkey ' && echo "essai-disque.sh types with monitor sendkey (delayed queue, keys dropped: Enter lost)"
  has "$d" 'xkbcli how-to-type --layout "$clavier"' && echo "$d" | grep -q 'XKBLAYOUT.*etc/vconsole.conf' \
    || echo "essai-disque.sh types QEMU key positions without the welcome screen's layout (AZERTY: digits typed as the symbols of their keys)"
  has "$b" 'BANC-OS greeter ready' && has "$b" 'pgrep -u "$u" -x coquille' \
    || echo "essai-banc.sh no longer waits for the welcome screen or no longer checks the user's desktop (coquille)"
  # 17/12/2026: « ready » = the welcome window holds the keyboard (activewindow), never the process alone (keys lost).
  has "$b" 'until pgrep -u greeter -x coquille >/dev/null && accueil_actif;' && echo "$b" | grep -q "hyprctl activewindow.*class: coquille-accueil" \
    || echo "essai-banc.sh calls the welcome screen ready before its window holds the keyboard (password typed into nothing)"
  has "$d" '-smp "$(nproc)"' || echo "essai-disque.sh caps the fake PC's processors (duration ceilings distorted)"
  l_debut=$(echo "$b" | grep -n 'BANC-OS start' | head -1 | cut -d: -f1)
  l_attente=$(echo "$b" | grep -n 'loginctl list-sessions' | head -1 | cut -d: -f1)
  [ -n "$l_debut" ] && [ -n "$l_attente" ] && [ "$l_debut" -lt "$l_attente" ] \
    || echo "essai-banc.sh no longer writes its first line before waiting for the session"
  has "$b" 'until actif;' && has "$b" 'State --value)" = active' \
    || echo "essai-banc.sh judges the session without waiting for logind's active state (« opening »: false red)"
  # 17/12/2026: the trial VM's start is ASKED to the door's unit (alive = waiting, said once), never judged by a fixed delay.
  has "$d" 'systemctl is-active -q essai-vm.service' && ! has "$d" 'QEMU not alive after' \
    || echo "essai-disque.sh judges the trial VM's start by a fixed delay (a door that only waits is called dead)"
  # 17/12/2026: `retour` replayed on the same disk = the earlier trial's snapshot deleted first (File exists otherwise).
  # 17/12/2026: RECURSIVE (a nested @ inside 999 made every delete fail) and fail-closed (a failed delete went on).
  has "$d" 'btrfs subvolume delete -R "$m/@snapshots/999/snapshot"' && has "$d" 'could not be deleted' \
    || echo "essai-disque.sh retour cannot be replayed (an earlier trial's snapshot 999 makes it fail)"
  # 17/12/2026: an ARMED trial (witness present) that did not return is RED, never « declared: not armed » (false green).
  has "$b" 'elif [ -e /var/lib/coquille/temoin-apres-maj ]; then' \
    || echo "essai-banc.sh calls an armed next-boot trial that did not return « not armed » (false green)"
  # 17/12/2026: the Hyprland timed is read AFTER the layers appeared, an unreadable start is a named red (a pid read
  # before the wait, gone after, made « 11,610 ms » out of the kernel's uptime).
  echo "$b" | grep -q 'hp=$(compositeur "$u")$' && has "$b" 'start of Hyprland $hp unreadable' \
    && [ "$(echo "$b" | grep -n 'namespace: coquille-dock,' | head -1 | cut -d: -f1)" -lt "$(echo "$b" | grep -n '^hp=$(compositeur' | cut -d: -f1)" ] \
    || echo "essai-banc.sh times the desktop from a Hyprland read before the wait, or from an unreadable start (uptime called a delay)"
  # 17/12/2026: the coquille's service is AWAITED active at systemd (read once while « activating » = false red at 0 s).
  has "$b" 'until pgrep -u "$u" -x coquille >/dev/null && ca;' \
    || echo "essai-banc.sh judges the user's coquille service without waiting for it to be active"
  # 17/12/2026: demarrer stops an earlier trial VM first (« essai-vm.service was already loaded », chain lost).
  has "$d" 'systemctl stop essai-vm.service 2>/dev/null || true; systemctl reset-failed essai-vm.service' \
    || echo "essai-disque.sh demarrer starts beside an earlier trial VM (already loaded: chain lost)"
  # 17/12/2026: an earlier trial's witness and essai are removed BEFORE snapshot 999 (else they ride into it).
  [ "$(echo "$d" | grep -n 'rm -f "$m/@/var/lib/coquille/temoin-apres-maj" "$m/@/var/lib/coquille/essai"' | head -1 | cut -d: -f1)" -lt "$(echo "$d" | grep -n 'btrfs subvolume snapshot "$m/@" "$m/@snapshots/999/snapshot"' | cut -d: -f1)" ] 2>/dev/null \
    && has "$b" 'returned: witness' \
    || echo "essai-disque.sh retour snapshots an earlier trial's witness into 999 (returned trial judged red), or the red does not name its state"
  # 17/12/2026: the bench judges the NEWEST signed package (r775 judged while r780 carried the fixes).
  has "$d" 'depot-paquets.sh" verifier' && has "$d" 'depot-local.sh" "$DEPOT_PAQUETS" "$m$DEPOT_LOCAL"' \
    && has "$d" 'arch-chroot "$m" pacman -Sy --noconfirm --needed coquille' && has "$d" 'arch-chroot "$m" grub-signer' \
    || echo "essai-disque.sh banc judges the package already on the fake PC, never the newest signed one (stale package)"
}
m=$(muet "$racine/outils/essai-disque.sh" "$racine/outils/essai-banc.sh")
[ -z "$m" ] && ok "readable fake PC: journal on the serial console, first line before the wait, login through the real welcome screen, desktop checked" || ko "$(echo "$m" | tr '\n' ';')"
t=$(mktemp -d)
sed 's/ForwardToConsole=yes/ForwardToConsole=no/' "$racine/outils/essai-disque.sh" > "$t/d"
{ grep -v 'BANC-OS start' "$racine/outils/essai-banc.sh"; echo 'echo "BANC-OS start"'; } > "$t/b"
{ cat "$racine/outils/essai-disque.sh"; echo 'printf "[initial_session]"'; } > "$t/s"
grep -v 'x coquille' "$racine/outils/essai-banc.sh" > "$t/c"; c=$(muet "$racine/outils/essai-disque.sh" "$t/c")
a=$(muet "$t/d" "$racine/outils/essai-banc.sh"); b=$(muet "$racine/outils/essai-disque.sh" "$t/b"); s=$(muet "$t/s" "$racine/outils/essai-banc.sh")
sed 's/-smp "$(nproc)"/-smp 2/' "$racine/outils/essai-disque.sh" > "$t/p"; p=$(muet "$t/p" "$racine/outils/essai-banc.sh")
grep -v 'xkbcli' "$racine/outils/essai-disque.sh" > "$t/k"; k=$(muet "$t/k" "$racine/outils/essai-banc.sh")
{ cat "$racine/outils/essai-disque.sh"; echo 'echo "sendkey ret" | nc -NU /dev/shm/essai-moniteur.sock'; } > "$t/q"; q=$(muet "$t/q" "$racine/outils/essai-banc.sh")
grep -v "until actif;" "$racine/outils/essai-banc.sh" > "$t/o"; o=$(muet "$racine/outils/essai-disque.sh" "$t/o")
case "$a|$b|$s|$p|$c|$k|$q|$o" in *"serial console"*"|"*"before waiting"*"|"*"real welcome screen is skipped"*"|"*"caps the fake PC's processors"*"|"*"user's desktop"*"|"*"without the welcome screen's layout"*"|"*"monitor sendkey"*"|"*"logind's active state"*) ok "readable fake PC guard seen red on its eight sabotages" ;;
  *) ko "readable fake PC guard BLIND: « $a » « $b » « $s » « $p » « $c » « $k » « $q » « $o »" ;; esac
sed 's/systemctl is-active -q essai-vm.service ||/false ||/' "$racine/outils/essai-disque.sh" > "$t/w"; w=$(muet "$t/w" "$racine/outils/essai-banc.sh")
case "$w" in *"fixed delay"*) ok "guard seen red on a start judged without the door's unit" ;; *) ko "readable fake PC guard BLIND (start judged by a delay): « $w »" ;; esac
sed 's/ && accueil_actif;/;/' "$racine/outils/essai-banc.sh" > "$t/f"; f=$(muet "$racine/outils/essai-disque.sh" "$t/f")
case "$f" in *"holds the keyboard"*) ok "guard seen red on a welcome screen called ready before it holds the keyboard" ;; *) ko "readable fake PC guard BLIND (ready = process alone): « $f »" ;; esac
grep -v 'btrfs subvolume delete' "$racine/outils/essai-disque.sh" > "$t/r"; r=$(muet "$t/r" "$racine/outils/essai-banc.sh")
case "$r" in *"cannot be replayed"*) ok "guard seen red on a retour that cannot be replayed" ;; *) ko "readable fake PC guard BLIND (retour not replayable): « $r »" ;; esac
sed 's/subvolume delete -R /subvolume delete /' "$racine/outils/essai-disque.sh" > "$t/r"; r=$(muet "$t/r" "$racine/outils/essai-banc.sh")
case "$r" in *"cannot be replayed"*) ok "guard seen red on a retour whose delete is not recursive" ;; *) ko "readable fake PC guard BLIND (non-recursive delete of 999): « $r »" ;; esac
grep -v 'temoin-apres-maj ]; then' "$racine/outils/essai-banc.sh" > "$t/b"; r=$(muet "$racine/outils/essai-disque.sh" "$t/b")
case "$r" in *"(false green)"*) ok "guard seen red on an armed trial called not armed" ;; *) ko "readable fake PC guard BLIND (armed trial not returned = declared): « $r »" ;; esac
grep -v '^hp=$(compositeur "$u")$' "$racine/outils/essai-banc.sh" | sed 's/^hp0=$(compositeur "$u")$/hp0=$(compositeur "$u"); hp=$hp0/' > "$t/b"; r=$(muet "$racine/outils/essai-disque.sh" "$t/b")
case "$r" in *"uptime called a delay"*) ok "guard seen red on a desktop timed from the Hyprland read before the wait" ;; *) ko "readable fake PC guard BLIND (Hyprland read before the wait): « $r »" ;; esac
sed 's/until pgrep -u "$u" -x coquille >\/dev\/null && ca;/until pgrep -u "$u" -x coquille >\/dev\/null;/' "$racine/outils/essai-banc.sh" > "$t/b"; r=$(muet "$racine/outils/essai-disque.sh" "$t/b")
case "$r" in *"without waiting for it to be active"*) ok "guard seen red on the coquille's service judged without waiting" ;; *) ko "readable fake PC guard BLIND (service read once): « $r »" ;; esac
grep -v 'pacman -Sy --noconfirm --needed coquille' "$racine/outils/essai-disque.sh" > "$t/n"; r=$(muet "$t/n" "$racine/outils/essai-banc.sh")
case "$r" in *"(stale package)"*) ok "guard seen red on a bench that keeps the fake PC's old package" ;; *) ko "readable fake PC guard BLIND (package not refreshed): « $r »" ;; esac
grep -v 'rm -f "$m/@/var/lib/coquille/temoin-apres-maj"' "$racine/outils/essai-disque.sh" > "$t/n"; r=$(muet "$t/n" "$racine/outils/essai-banc.sh")
case "$r" in *"earlier trial's witness"*) ok "guard seen red on a retour that keeps an earlier trial's witness" ;; *) ko "readable fake PC guard BLIND (earlier witness kept): « $r »" ;; esac
grep -v 'systemctl stop essai-vm.service 2>/dev/null || true' "$racine/outils/essai-disque.sh" > "$t/n"; r=$(muet "$t/n" "$racine/outils/essai-banc.sh")
case "$r" in *"already loaded: chain lost"*) ok "guard seen red on a demarrer beside an earlier trial VM" ;; *) ko "readable fake PC guard BLIND (earlier VM kept): « $r »" ;; esac
# 20/12/2026: a BANC-OS red said no word (« a job admitted by this system's memory door »). v is EXECUTED: a red
# carries the last line its command wrote, a green stays green.
vrouge() { sh -c "$(awk '/^v\(\) \{/ { a = 1 } a { print } a && /fi; \}$/ { exit }' "$1")"'
v "probe" "echo cause-du-rouge; false"; v "fine" "true"' 2>&1; }
r=$(vrouge "$racine/outils/essai-banc.sh")
case "$r" in *"BANC-OS ROUGE probe (code 1: cause-du-rouge"*"BANC-OS vert  fine"*) ok "a BANC-OS red carries its cause" ;; *) ko "a BANC-OS red says no cause: « $r »" ;; esac
sed '/^v() {/,/fi; }$/c\
v() { if eval "$2"; then echo "BANC-OS vert  $1"; else echo "BANC-OS ROUGE $1"; fi; }' "$racine/outils/essai-banc.sh" > "$t/v"
case "$(vrouge "$t/v")" in *"ROUGE probe (code 1: cause-du-rouge"*) ko "guard BLIND to a mute BANC-OS red" ;; *) ok "guard seen red on a mute BANC-OS red" ;; esac
rm -rf "$t"
exit $rouge
