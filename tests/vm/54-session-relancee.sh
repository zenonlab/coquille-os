# couvre: coquille/src/password
# plafond: 45
# --- Graphical session RESTARTED (logout then login again; preparer.sh does it when hyprlock stays deaf).
# coquille.service is not tied to the session: it SURVIVES (same pid, measured on 01/12). The password agent MUST
# follow the new session (login1's SessionNew/SessionRemoved signals, `polkit::inscription`); otherwise an
# administration request answers « InteractiveAuthorizationRequired » without any window (38-date-langue red on 01/12).
_u=/org/freedesktop/login1/user/_$(id -u)
_display() { busctl get-property org.freedesktop.login1 "$_u" org.freedesktop.login1.User Display | awk '{print $2}' | tr -d '"'; }
_pid=$(systemctl --user show -P MainPID coquille.service); _avant=$(_display); _sig=$HYPRLAND_INSTANCE_SIGNATURE
# 🛑 No administration request pending: a leftover pkexec (previous red, measure by hand) KEEPS the old
# session open, login1 still points at it for 38 s (measured on 02/12); clean, it closes in less than 1.5 s.
sudo -n pkill -x pkexec
_echec_avant=$(systemctl --user --failed --plain --no-legend | awk '{print $1}')
sudo -n systemctl restart getty@tty1
# Ceiling 30 s per wait: full Hyprland startup in software rendering (« undecidable » reason, bound of preparer.sh).
attendre "s=\$(ls -t $XDG_RUNTIME_DIR/hypr | head -1); [ \"\$s\" != '$_sig' ] && HYPRLAND_INSTANCE_SIGNATURE=\$s hyprctl version" 300 \
  || ko "restarted session: no new Hyprland after 30 s"
export HYPRLAND_INSTANCE_SIGNATURE=$(ls -t "$XDG_RUNTIME_DIR/hypr" | head -1)
# 🛑 The expected session = the NEW Hyprland's (its `session-N.scope` cgroup), never « Display changed »: login1
# first points at a TRANSIENT session (measured on 02/12: 571 then 572, the real one, 13 s later); a pkexec started between
# the two lives in 572 while the agent follows 571: no window (false red of the route, not of the product).
_hs=$(sed -n 's/.*session-\([0-9]*\)\.scope.*/\1/p' "/proc/$(hyprland_compositeur)/cgroup" | head -1)
# START WITHOUT A VISIBLE JUMP (operator 01/12: « like Windows, straight onto the screens »): the full desktop (bar AND dock)
# is placed less than 1 s after the new Hyprland process started (its start read by the kernel: /proc/<pid>/stat field 22,
# never a clock of this route). Screen mode at the 1st frame: Hyprland 0.57.2 applies the rule before its first commit
# (src/output/Monitor.cpp, read 12/12), nothing to measure here.
_hp=$(hyprland_compositeur)
attendre 'hyprctl layers | grep -q "namespace: coquille-barre," && hyprctl layers | grep -q "namespace: coquille-dock,"' 300 \
  || ko "restarted session: bar or dock never placed ($(hyprctl layers 2>&1 | extrait 'namespace' 6))"
_bureau=$(awk -v t="$(cut -d' ' -f22 "/proc/$_hp/stat")" -v hz="$(getconf CLK_TCK)" '{printf "%d", ($1 - t / hz) * 1000}' /proc/uptime)
jalon "restarted session: full desktop $_bureau ms after Hyprland started"
# BREAKDOWN (16/12: 1,950 ms, only ~1,060 explained by a hand measure): each milestone read on the journal's monotonic
# clock against the kernel's start of Hyprland, so a red names the stage to cut, never a guess. `?` = milestone absent.
_thp=$(awk -v t="$(cut -d' ' -f22 "/proc/$_hp/stat")" -v hz="$(getconf CLK_TCK)" 'BEGIN {printf "%.3f", t / hz}')
_mono() { sed -n '1s/^\[ *\([0-9.]*\)\].*/\1/p'; }
_apres_t0() { [ -n "$1" ] && awk -v a="$1" -v b="$_thp" 'BEGIN {printf "+%d ms", (a - b) * 1000}' || echo '?'; }
_cpid=$(systemctl --user show -P MainPID coquille.service)
# The start announces its end (PREMIERE_IMAGE) after the second wave: read the journal once it is there, never before.
attendre "journalctl --user _PID=$_cpid -o cat --since -40s | grep -q PREMIERE_IMAGE" 100 \
  || ko "restarted session: start never announced its first image ($(journalctl --user _PID="$_cpid" -o cat --since -40s 2>&1 | extrait 'coquille' 4))"
# systemd's own monotonic stamps (µs): unit left « inactive » = start asked; main process exec'd = coquille started.
_us() { systemctl --user show -P "$1" coquille.service | awk '$1 > 0 {printf "%.3f", $1 / 1000000}'; }
_ts=$(_us InactiveExitTimestampMonotonic)
_tc=$(_us ExecMainStartTimestampMonotonic)
_jc=$(journalctl --user _PID="$_cpid" -o short-monotonic --since -40s)
_tl=$(printf '%s\n' "$_jc" | grep -i 'output\|screen\|bar\|dock' | _mono)
# The shell's own lines: time of each piece's start (`start: bar N ms, dock N ms`, first wave first), then its first image.
_tw=$(printf '%s\n' "$_jc" | grep -m1 'coquille: start:' | sed 's/.*coquille: start: //' | cut -c1-120)
_tr=$(printf '%s\n' "$_jc" | grep -m1 'coquille: core ready in' | sed 's/.*core ready in //')
_td=$(printf '%s\n' "$_jc" | grep -m1 'coquille: first image delivered' | sed 's/.*first image delivered //')
_tw="core ${_tr:-?}, ${_tw:-?}, image delivered ${_td:-?}"
_ti=$(printf '%s\n' "$_jc" | grep 'PREMIERE_IMAGE' | _mono)
_detail="coquille start asked $(_apres_t0 "$_ts"), coquille process started $(_apres_t0 "$_tc"), first screen/bar log $(_apres_t0 "$_tl"), first wave (${_tw:-?}), first image announced $(_apres_t0 "$_ti"), seen by the route +$_bureau ms"
jalon "restarted session: breakdown from Hyprland start: $_detail"
# 🛑 JUDGED = the coquille's OWN share (operator 16/12/2026: « only the coquille in the VM, the 1 s on the real PC »):
# from its process start (systemd) to its first image flushed to the compositor, minus the wait for Hyprland's first
# answer (`registry`, Hyprland still starting). Measured on a VM copy 16/12: whole chain 1,020 ms, of which Hyprland
# 460 ms before starting us, 253 ms before answering, 90 ms per hyprctl call; ours 250 ms (debug program with coverage
# counters). Never judged from Hyprland's start here: the VM's slow Hyprland is not the product. The whole « < 1 s
# like Windows » is judged on the real PC (tests/banc/a-faire.txt, « Start WITHOUT a visible jump »).
_tdl=$(printf '%s\n' "$_jc" | grep -m1 'coquille: first image delivered' | _mono)
_reg=$(printf '%s\n' "$_tr" | sed -n 's/.*registry \([0-9]*\) ms.*/\1/p')
# 🛑 And Hyprland's first `configure` (16/12/2026: drawing 21 ms, image 1,414 ms after the first wave, the rest = this wait).
_conf=$(printf '%s\n' "$_td" | sed -n "s/.*compositor's first configure \([0-9]*\) ms.*/\1/p")
_part=$(awk -v d="$_tdl" -v c="$_tc" -v r="${_reg:-0}" -v f="${_conf:-0}" 'BEGIN { if (d == "" || c == "") print ""; else printf "%d", (d - c) * 1000 - r - f }')
[ -n "$_part" ] || ko "restarted session: coquille's share unreadable (first image delivered « $_tdl », process start « $_tc »; $_detail)"
[ "$_part" -le 400 ] && vert "restarted session: the coquille's own start $_part ms (process start to first image flushed, Hyprland's first answer ${_reg:-?} ms and first configure ${_conf:-?} ms aside)" \
  || ko "restarted session: the coquille's own start $_part ms, over 400 ms (process start to first image flushed, Hyprland's first answer ${_reg:-?} ms and first configure ${_conf:-?} ms aside; $_detail)"
[ -n "$_hs" ] || ko "restarted session: session of the new Hyprland unreadable ($(cat "/proc/$(hyprland_compositeur)/cgroup" 2>&1 | extrait '' 1))"
attendre "busctl get-property org.freedesktop.login1 $_u org.freedesktop.login1.User Display | grep -q '\"$_hs\"'" 300 \
  || ko "restarted session: login1 does not point at the session $_hs of the new Hyprland (Display $({ _display; } 2>&1 | extrait '' 3))"
_apres=$(_display)
# 🛑 Old Hyprland closed: the coquille exits CLEANLY (code 0, pidfd awaited within BORNE_FIN_COMPOSITEUR), never
# « compositor alive » (02/12: code 1 ⇒ systemd restarted it with the OLD signature, killed by PartOf 1 s later).
journalctl --user -u coquille --since -60s -o cat | grep -q 'compositor alive' \
  && ko "restarted session: coquille exited as « compositor alive » (spurious restart): $(journalctl --user -u coquille --since -60s -o cat 2>&1 | extrait -a 'loop stopped' 1)" \
  || vert "restarted session: coquille exited cleanly with the old Hyprland (no spurious restart)"
[ "$(systemctl --user show -P MainPID coquille.service)" = "$_pid" ] && vert "restarted session ($_avant ⇒ $_apres): the coquille survived (same pid)" \
  || echo "info   coquille restarted with the session (pid changed): the agent is checked anyway"
# 🛑 The coquille listens to the events of the NEW Hyprland (02/12: restarted by systemd with the OLD signature,
# 7 min on the dead instance, 3 red routes behind). Proof by the kernel (ss): a client of the new instance's
# `.socket2.sock` (8th field, peer inode) is a socket of the coquille (6th field of its lines).
attendre "for i in \$(ss -xp | awk -v s='/$HYPRLAND_INSTANCE_SIGNATURE/.socket2.sock' 'index(\$5, s) {print \$8}'); do ss -xp | awk '/\"coquille\"/ {print \$6}' | grep -qx \"\$i\" && exit 0; done; exit 1" \
  && vert "restarted session: the coquille listens to the events of the NEW Hyprland" \
  || ko "restarted session: the coquille does NOT listen to the new Hyprland ($(journalctl --user -u coquille --since -40s -o cat 2>&1 | extrait -a 'Hyprland\|compositor' 2))"
# 🛑 Wait through the CURRENT PID until « polkit agent registered » (02/12: a coquille stopped in the same second
# ALSO writes « enregistrement pour la session N »; pkexec gone before the real one registered ⇒ no window, false
# red measured: the same request, 1 min later, opened the window). Guard 79.
attendre "j=\$(journalctl --user -u coquille _PID=\$(systemctl --user show -P MainPID coquille.service) --since -40s -o cat | grep 'password'); echo \"\$j\" | grep -q 'registering for session $_apres\$' && echo \"\$j\" | tail -1 | grep -q 'polkit agent registered'" \
  && vert "password: agent registered again for the new session $_apres" \
  || ko "password: agent NOT registered again for $_apres ($(journalctl --user -u coquille --since -40s -o cat 2>&1 | extrait 'password' 2))"
# Proof of use: an administration request started IN the new session opens the window; Annuler ⇒ code 126.
sudo -n rm -f /tmp/pk-code
hyprctl dispatch "hl.dsp.exec_cmd(\"sh -c 'pkexec true; echo \$? > /tmp/pk-code'\")" >/dev/null
attendre 'coquille ordi liste coquille-motdepasse 2>/dev/null | grep -q "« Annuler »"' \
  && vert "password: window opened in the restarted session" \
  || ko "password: no window in the restarted session ($(journalctl --user -u coquille --since -10s -o cat 2>&1 | extrait 'password' 2))"
cliquer_nom coquille-motdepasse "Annuler"
attendre '[ -s /tmp/pk-code ]' && [ "$(cat /tmp/pk-code)" = 126 ] && vert "password: Annuler passed on (pkexec code 126)" \
  || ko "password: pkexec's answer « $(extrait_fichier /tmp/pk-code '' 1) » (expected 126)"
sudo -n pkill -x pkexec   # red: the request left open must not distort the next route
sudo -n rm -f /tmp/pk-code
# Delivered state: user units killed with the OLD session's display (Thunar, GTK portal: measured 15/12/2026) stay
# « failed » while the SSH session keeps the user manager alive; the probe after this route would name them. The
# product no longer counts them (`boot_health::failed_this_session`); the route clears only those it caused.
for _u in $(systemctl --user --failed --plain --no-legend | awk '{print $1}'); do
  printf '%s\n' "$_echec_avant" | grep -qx "$_u" || systemctl --user reset-failed "$_u"
done
