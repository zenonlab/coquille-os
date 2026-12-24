# The user's first gesture on a PC of the hardware matrix (23/12/2026; tests/vm/profils.txt, command `@navigateur`): a
# browser and a terminal open together. Sent by tests/banc/assay/profil.sh with commun.sh in front and `$_mo`, `$_coeurs`
# (what the profile promises, empty = the bench's). Its last line is what the machine held, read from the kernel.
# 🛑 An `oom_kill` is a program of the user ended for lack of memory: RED on the smallest PC as on the biggest.
_libre() { awk '/^MemAvailable:/ { printf "%d", $2 / 1024 }' /proc/meminfo; }
_total=$(awk '/^MemTotal:/ { printf "%d", $2 / 1024 }' /proc/meminfo)
[ -z "$_coeurs" ] || [ "$(nproc)" = "$_coeurs" ] || ko "this PC has $(nproc) processors, the profile promised $_coeurs"
# The kernel keeps a part for itself: a guest promised N MB shows a little less, never under 85 %, never over.
[ -z "$_mo" ] || { [ "$_total" -le "$_mo" ] && [ "$_total" -ge $((_mo * 85 / 100)) ]; } || ko "this PC has $_total MB, the profile promised $_mo"
[ -e /tmp/coquille-session-reached ] || ko "the session never came up"   # awaited by profil.sh, BEFORE commun.sh
_avant=$(_libre)
jalon "gesture starts, $(cut -d" " -f1 /proc/uptime) s after the start"
prof=$(mktemp -d)
hyprctl dispatch 'hl.dsp.exec_cmd("foot")' >/dev/null
hyprctl dispatch "hl.dsp.exec_cmd(\"firefox --profile $prof --new-instance\")" >/dev/null
attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: foot"' 200 && jalon "terminal open" || ko "terminal: no window"
attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: firefox"' 400 && vert "browser and terminal open" || ko "browser: no window"
attendre "grep -q 'reportingpolicy.firstRun' $prof/prefs.js" 400 && jalon "first start of the browser finished" || ko "browser: first start never finished"
_apres=$(_libre); _tues=$(awk '$1 == "oom_kill" { print $2 }' /proc/vmstat)
[ "$_tues" = 0 ] || ko "$_tues program(s) ended for lack of memory"
arreter firefox foot; jalon "both stopped"
rm -rf "$prof"
echo "machine: $(nproc) processors, $_total MB; desktop $((_total - _avant)) MB, browser and terminal $((_avant - _apres)) MB more, $_apres MB left, $_tues ended for lack of memory"
