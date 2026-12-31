# SHARED LIBRARY of the VM routes (tests/vm/NN-*.sh). 🛑 SINGLE SOURCE: session environment,
# vert/ko, attendre, ouvrir, couche, fenetre, pointer, cliquer, regl, empreinte. A route NEVER redefines one
# of these functions (tests/statique/13-parcours-vm.sh). It is never run alone: tests/vm/lancer.sh sends it to the VM IN FRONT OF
# each route (SSH = text of a bash -c), then `exit $rouge`.
# ⚠️ Waits (`attendre`) observe the compositor or the bus, ceiling 5 s: never a fixed pause « to see ».
export XDG_RUNTIME_DIR=/run/user/1000
export HYPRLAND_INSTANCE_SIGNATURE=$(ls -t "$XDG_RUNTIME_DIR/hypr" | head -1)
export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus
# 🛑 systemd's start counter reset before EACH route (systemd.unit: `StartLimitBurst` 5 in 10 s;
# « systemctl reset-failed » empties this counter). Paid on 29/11: restarts piled up from one route to the next, coquille
# left STOPPED (« start-limit-hit »), reds unrelated to the product. Restarts WITHIN a route: typed exception
# de tests/statique/24-relances.sh.
systemctl --user reset-failed coquille.service 2>/dev/null
# 🛑 ydotoold's socket (real keys, real pointer), started by preparer.sh: set HERE for ALL the routes.
# Paid on 29/11: set in 15-capture only, dictation, Wi-Fi and Bluetooth typed into the void once
# the single script was split (tests/statique/13-parcours-vm.sh refuses ydotoold or YDOTOOL_SOCKET in a route).
export YDOTOOL_SOCKET=/tmp/.ydotool_socket
export WAYLAND_DISPLAY=wayland-1 LC_ALL=fr_FR.UTF-8   # ⚠️ without a UTF-8 locale, wtype refuses « fusée » (Failed to deencode)
# Position of the kernel journal at the start of the route: lancer.sh only reads a VM freeze AFTER it.
# ORPHAN pacman lock (route cut in the middle of an installation) removed if NO pacman is running (exact
# observation; same line in vm_theme.sh, guard tests/statique/57-pacman-verrou.sh). Paid on 30/11: mute installation.
pgrep -x pacman >/dev/null || sudo -n rm -f /var/lib/pacman/db.lck
sudo -n journalctl -k -n 0 --show-cursor --no-pager 2>/dev/null | sed -n 's/^-- cursor: //p' > /tmp/banc-curseur
rouge=0
_t0=$(date +%s%N)
# Time milestone (ms since the start of the route): ONLY tool to know where a route spends its time.
jalon() { echo "   jalon $(_ms) ms: $1"; }
_ms() { echo $(( ($(date +%s%N) - _t0) / 1000000 )); }
vert() { echo "vert   $1 [$(_ms) ms]"; }
ko() { echo "ROUGE  $1 [$(_ms) ms]"; rouge=1; }
# 🛑 SIMULATED BATTERY (kernel test_power module, VM only): loaded ONCE by preparer.sh, NEVER removed by
# a route. Its removal SLEEPS 10 s in the kernel (`ssleep(10)` of test_power_exit; measured 10,345 ms on 04/12: 31,
# 39 and 60 paid 30 s per series). `regler_batterie <on|off> <state>`: mains and USB, charge state. A route that
# changes it MUST end with `rendre_batterie` (mains plugged, discharging, 50 %: values of the loaded module). Guard 21.
_tp=/sys/module/test_power/parameters
regler_batterie() { echo "$1" | sudo -n tee $_tp/ac_online $_tp/usb_online >/dev/null && echo "$2" | sudo -n tee $_tp/battery_status >/dev/null; }
rendre_batterie() { regler_batterie on discharging && echo 50 | sudo -n tee $_tp/battery_capacity >/dev/null; }
# 🛑 TEMPORARY polkit authorisations revoked before EACH route: `auth_admin_keep` keeps the right a few
# minutes after a typed password. Paid on 30/11: 38, 45, 46 red in the background queue (password window never
# shown, action passed WITHOUT a password), the neighbouring route had just typed « arch ». `pkcheck --revoke-temp` only
# applies to the CALLER's session ⇒ started BY Hyprland (from SSH: « session differs », measured). 100 ms
# measured; marker file awaited 2 s at most (DECLARED time: Hyprland's exec, no event readable from here).
# Garde : tests/statique/51-polkit-revoque.sh.
rm -f /tmp/banc-pk
hyprctl dispatch "hl.dsp.exec_cmd(\"sh -c 'pkcheck --revoke-temp; echo \$? > /tmp/banc-pk'\")" >/dev/null 2>&1
_pk=0; while [ ! -s /tmp/banc-pk ] && [ $_pk -lt 20 ]; do sleep 0.1; _pk=$((_pk+1)); done
[ "$(cat /tmp/banc-pk 2>/dev/null)" = 0 ] || ko "polkit: temporary authorisations not revoked (code « $(cat /tmp/banc-pk 2>/dev/null) »)"
# 🛑 FAILED-PASSWORD COUNTER (pam_faillock: 3 failures in 15 min lock the account 10 min) reset before EACH route, and
# again by lancer.sh's epilogue after it. Routes type a WRONG password on purpose (40, 48, 54…): added up across
# routes, they locked « arch » on 12/12/2026: 40 saw the RIGHT password refused, then every SSH login of the next
# routes was refused (sshpass code 5, 65 and 85 red « without a ko »). Measured in the VM journal: « pam_faillock
# (polkit-1:auth): Consecutive login failures for user arch account temporarily locked ». Guard 145.
sudo -n faillock --user "$(id -un)" --reset || ko "faillock: failed-password counter not reset"
# attendre <command> [tenths]: replays the command (observation) up to 5 s, or the given ceiling (simulated radio:
# Bluetooth scan, WPA handshake and DHCP last more than 5 s, ceilings written in the route with their reason).
# 🛑 Internal variables prefixed `_a_`: sh has no `local`, and `n`/`m` overwrote those of the route (seen on 29/11:
# « for m in aide alimentation » showed « 50 : s'ouvre »). Every helper of this file MUST prefix its own (tests/statique/13-parcours-vm.sh).
# 🛑 After the route's FIRST red, each wait is capped at 1 s (10 tenths): the verdict is already red,
# the rest only serves clean-up and diagnosis (30/11/2026, measured: 51 red = 48.8 s, of which ~25 s of useless waits
# after its 1st red). Clean-up ALWAYS RUNS (never an early exit: dirty state for the next route).
# 🛑 The successful command is NEVER replayed: its code IS the answer. Paid on 30/11: the old ending replayed the
# command once more to return its code; on an ACTION (`coquille ordi activer`), each click went TWICE
# 24 ms apart (« Compte suivant » ×2 = back to the same account, 51 red for 2 days). Guard 47-attendre.sh.
# 🛑 The ceiling is a TIME, not only a number of tries: a slow command made the 50 tries of « 5 s » last 50 s, and 47 was
# cut at its limit instead of naming its red (24/12/2026). No new try starts past twice the ceiling (plus 1 s): a slow
# machine keeps its margin. Guard 47-attendre.sh.
attendre() { _a_n=0; _a_m=${2:-50}; [ "$rouge" -ne 0 ] && [ "$_a_m" -gt 10 ] && _a_m=10
  _a_fin=$((SECONDS + _a_m / 5 + 1))
  while :; do sh -c "$1" >/dev/null 2>&1 && return 0; { [ $_a_n -ge "$_a_m" ] || [ "$SECONDS" -ge "$_a_fin" ]; } && return 1; sleep 0.1; _a_n=$((_a_n+1)); done; }
ouvrir() { busctl --user call fr.coquille.Coquille /fr/coquille/Coquille fr.coquille.Coquille Ouvrir ss "$1" "$2" >/dev/null; }
# One MCP session of `coquille ordi mcp`: initialize, then ONE tool call; prints the call's answer line (id 2).
# mcp_un <tool> <arguments JSON> (routes 73, 85; guard 13: never redefined in a route).
mcp_un() { printf '%s\n' \
  '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{},"clientInfo":{"name":"essai","version":"1"}}}' \
  '{"jsonrpc":"2.0","method":"notifications/initialized"}' \
  "{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"tools/call\",\"params\":{\"name\":\"$1\",\"arguments\":$2}}" \
  | timeout 30 coquille ordi mcp 2>/dev/null | grep '"id":2,'; }
# sans_fenetre <step>: a setting changed BY ITS KEY never opens the Settings window (routes 73, 85).
sans_fenetre() { hyprctl clients | grep -qi '^[[:space:]]*class: coquille-reglages' && ko "key: the Settings window opened ($1)"; true; }
# palier_memoire v1 … v10 (KiB written after each closing): true = plateau, false = leak. PURE JUDGE, replayed OUTSIDE the VM
# on the series really measured by guard tests/statique/85-palier-memoire.sh (noise already seen = never red).
# Measured on 02/12: bounded warm-up (~130 KiB over 7 openings) then plateau; noise of ONE point, peak (4,384 among 41xx) or
# dip of the given-back heap (3,964 among 40xx). 🛑 MEDIAN per group of 3, never maximum (peak) or minimum (dip).
# 4th ≤ 1st + 200 (without malloc_trim: +2,340); median 8th-10th ≤ median 5th-7th + 60 (leak ≥ 25 KiB per opening: false).
palier_memoire() { [ $# -eq 10 ] || return 2
  _pm_a=$(printf '%s\n' "$5" "$6" "$7" | sort -n | sed -n 2p); _pm_b=$(printf '%s\n' "$8" "$9" "${10}" | sort -n | sed -n 2p)
  [ "$4" -le $(( $1 + 200 )) ] && [ "$_pm_b" -le $(( _pm_a + 60 )) ]; }
# palier_confirme v1 … v20: a series palier_memoire REFUSED, ten openings later. 23/12/2026 (pass 1797988340): medians of 3
# read +72 for 60 on a flat memory; 40 openings on a copy went 3,540-3,716 KiB from the 2nd to the 40th (a 177 KiB block
# of the live heap comes and goes). Noise does not grow with the openings, a leak does: medians of TEN, ten openings apart,
# +100 at most = 10 KiB per opening, STRICTER than the first judge (60 over 3 openings = 20). Never a margin raised there.
palier_confirme() { [ $# -eq 20 ] || return 2
  _pc_a=$(printf '%s\n' "$@" | head -n 10 | sort -n | sed -n 6p); _pc_b=$(printf '%s\n' "$@" | tail -n 10 | sort -n | sed -n 6p)
  [ "$4" -le $(( $1 + 200 )) ] && [ "$_pc_b" -le $(( _pc_a + 100 )) ]; }
# tas_sans_fuite <live heap after opening 1> … <after 10> (bytes, `Memoire` of the coquille, 15/12/2026): a LEAK is
# held bytes that keep growing with the openings once the caches are warm. The live heap is the WHOLE process: the
# clock, D-Bus and the other pieces move it too (measured 15/12 on a copy: ±150 bytes between openings, one jump of
# 4.5 KiB at rest, and after 26 openings it was back at the level of the 3rd). Hence MEDIANS (an isolated jump never
# decides) and TAS_MARGE = 512 bytes: a leak of ≥ 128 bytes per opening is red (5 openings apart), noise is not.
# 🛑 Smaller leaks are the exact detector's job (unreachable blocks, a-faire.txt), never a lower margin here.
# Openings 2-5 judged by their UPPER median (3rd of 4): a leak only goes UP; a dip is memory another piece gave back
# (16/12 pass 1797436130: openings 2 and 3 at -4.7 and -177 KiB, flat 6-10, judged a leak by the lower median).
# A leak never comes back down: refused only if the LOWEST of 6-10 is above the lowest of 2-5 too, same margin (29/12
# pass 1798572296: a 4.6 KiB block that comes and goes, present in 1, 2, 6, 8, 9, 10 and absent in 3, 4, 5, 7).
TAS_MARGE=512
tas_sans_fuite() { [ $# -eq 10 ] || return 2
  _tf_a=$(printf '%s\n' "$2" "$3" "$4" "$5" | sort -n | sed -n 3p); _tf_b=$(printf '%s\n' "$6" "$7" "$8" "$9" "${10}" | sort -n | sed -n 3p)
  _tf_c=$(printf '%s\n' "$2" "$3" "$4" "$5" | sort -n | sed -n 1p); _tf_d=$(printf '%s\n' "$6" "$7" "$8" "$9" "${10}" | sort -n | sed -n 1p)
  [ "$_tf_b" -le $(( _tf_a + TAS_MARGE )) ] || [ "$_tf_d" -le $(( _tf_c + TAS_MARGE )) ]; }
# fermer_fenetre <class>: closes the window of this class (Hyprland). echap_si <class>: Escape ONLY if the
# active window is of this class (otherwise the key goes elsewhere). Paid on 30/11: 34 and 11 copies in the routes.
# 🛑 Shell functions of the route: never in an `attendre` string (sh -c does not know them). Guard 59.
# fermer_fenetre <class>: closes EVERY window of that class, case IGNORED (Thunar is « thunar » or « Thunar » depending
# on how it was started), by its address, then WAITS until none is left (the next probe reads `windows=`). 15/12/2026
# pass 1797345198: 11, 28, 33 red, a Thunar window still there (« class:thunar » missed « Thunar »; close not awaited).
fermer_fenetre() {
  for _a in $(hyprctl clients | awk -v c="$1" '/^Window /{a=$2} /^[[:space:]]+class: /{ if (tolower($2) == tolower(c)) print a }'); do
    hyprctl dispatch "hl.dsp.window.close({ window = \"address:0x$_a\" })" >/dev/null
  done
  attendre "! hyprctl clients | grep -qix '[[:space:]]*class: $1'" || ko "window « $1 » still open after closing it ($(hyprctl clients 2>&1 | extrait -i "class: $1" 2))"
}
# fermer_ouverte <class>: closes a window the route JUST OPENED. Waits until it is ON SCREEN first: a journal line the
# piece writes at opening comes BEFORE its window maps, so fermer_fenetre found nothing, said green, and the window
# appeared after (15/12/2026, pass 1797354138: 29 « windows (none) -> coquille-reglages », measured on a copy).
# fermer_fenetre stays for a defensive close (window maybe absent: 14 routes close Settings before opening it).
fermer_ouverte() {
  attendre "hyprctl clients | grep -qix '[[:space:]]*class: $1'" || ko "window « $1 » never appeared, nothing to close"
  fermer_fenetre "$1"
}
# derriere <label>: Settings went BEHIND the program that opens (kept, never closed: coquille/src/bus/hypr_front.rs).
derriere() {
  attendre 'hyprctl clients | awk -v RS= "/class: coquille-reglages\n/" | grep -q "special:coquille-behind"' \
    && vert "$1: seen, Settings behind it" || ko "$1: Settings not behind it ($(fenetre coquille-reglages 2>&1 | extrait 'workspace:' 2))"
}
# revenue <label>: the program left, Settings is back WITH the keyboard, its page kept (coquille/src/bridge/front.rs).
revenue() {
  attendre 'hyprctl activewindow | grep -qi "^[[:space:]]*class: coquille-reglages"' \
    && vert "$1: Settings back with the keyboard" || ko "$1: Settings not back in front ($(hyprctl activewindow 2>&1 | extrait -E 'class:|Invalid' 1); $(fenetre coquille-reglages 2>&1 | extrait 'workspace:' 1))"
}
# arreter <program>...: stops a program and waits until it is REALLY gone, its windows included (by its pids, never a
# class written here). A bare `pkill` returns before the window leaves: the probe that follows the route still saw it
# (23/12/2026, GitHub 51226572758: 02 « windows (none) -> foot,foot », every check green). Guard 161.
arreter() {
  for _n in "$@"; do
    _arretes=$(pgrep -x "$_n" | paste -sd'|'); [ -n "$_arretes" ] || continue
    pkill -x "$_n" 2>/dev/null || sudo -n pkill -x "$_n"
    attendre "! pgrep -r D,R,S,T -x '$_n' | grep -qxE '$_arretes' && ! hyprctl clients | grep -qxE '[[:space:]]*pid: ($_arretes)'" || ko "« $_n » still there after being stopped ($(pgrep -ax "$_n" 2>&1 | extrait '' 3))"
  done
}
echap_si() { hyprctl activewindow | grep -qi "^[[:space:]]*class: $1" && wtype -k Escape; }
# journal_repere: `$J` = command that reads the coquille's journal FROM now. A STRING, not a function:
# it serves in `attendre "$J | grep -q …"` (sh -c) AND elsewhere through `sh -c "$J"`. Paid on 30/11: 3 dialects copied
# (J=…, journal(), inline journalctl) in 11 routes. Guard 59.
journal_repere() { J="journalctl --user -u coquille --since @$(date +%s) --no-pager -o cat"; }
# EVIDENCE OF A RED = ONE DOOR (10/12/2026, guard 137). `<source> | extrait [grep options] <pattern> <n>`: the last n
# matching lines on ONE line (« | » between them, 300 characters); NOTHING matches ⇒ it says so, with the size of the
# source and its last line; empty source ⇒ said too. 🛑 Never `$(… | grep … | tail …)` in a ko: an empty extract made
# the red mute (93 on 10/12: no line began with `error:`, the cause stayed invisible), and that pipe was copied ~60
# times. `journal_extrait …` = the same on the coquille journal since `journal_repere`. Empty pattern '' = last n lines.
extrait() {
  _xo=; while :; do case "$1" in --) shift; break ;; -?*) _xo="$_xo $1"; shift ;; *) break ;; esac; done
  _xt=$(cat); _xs=$(printf '%s\n' "$_xt" | grep $_xo -- "$1" | tail -n "$2" | tr '\n' '|' | sed 's/|$//' | cut -c1-300)
  if [ -n "$_xs" ]; then printf '%s' "$_xs"
  elif [ -z "$_xt" ]; then printf 'EMPTY source (nothing to read)'
  else printf 'nothing matches « %s » (%s lines; last: %s)' "$1" "$(printf '%s\n' "$_xt" | wc -l)" "$(printf '%s\n' "$_xt" | tail -1 | cut -c1-160)"; fi
}
# 🛑 Without `journal_repere` before (mdp_admin's ko, any route), `$J` is unset: under `set -u` the evidence itself died
# (« J : variable sans liaison », 72 on 14/12). Then the last 200 lines of the coquille's journal, said as such.
journal_extrait() { sh -c "${J:-journalctl --user -u coquille --no-pager -o cat -n 200}" 2>&1 | extrait "$@"; }
# extrait_fichier <file> [grep options] <pattern> <n>: same, the file read only if it exists (a `< missing` redirection
# would make the extract EMPTY: the mute red again); `sudo -n cat <file> 2>&1 | extrait …` for a root file.
extrait_fichier() { if [ -r "$1" ]; then _xf=$1; shift; extrait "$@" < "$_xf"; else printf 'file %s missing or unreadable' "$1"; fi; }
# Gestures of PAIRS of routes (anti-copy audit of 30/11, guard 59): thunar_images = Thunar alone, opened on ~/Images
# (33, 53); awww_pss = PSS memory of the wallpaper daemon in KiB, awww_arret = daemon stopped and awaited (30, 32);
# instantanes_avant = number of snapper « pre » snapshots (41, 42); config_hypr_ok = the desktop config is
# read again without error (35, 36).
# Declared DIFFERENT (same audit, one line each, no logic copied): `cliquer_nom coquille-motdepasse
# "Annuler"` (38, 40, 41: helper call); `arreter foot; ouvrir notifications fermer-tout` and the wait for the
# capture layer (15, 26: helper calls); `pacman -Rns l3afpad` (42, 43: clean-up of THIS route); modprobe of the simulated
# stick (14, 34: own image and options); CloseNotification "${id}" (06, 52: own identifier).
thunar_images() { mkdir -p ~/Images; fermer_fenetre thunar; attendre '! pgrep -x thunar'
  hyprctl dispatch 'hl.dsp.exec_cmd("thunar /home/arch/Images")' >/dev/null; attendre 'hyprctl clients | grep -q "title: Images - Thunar"'; }
# foot started BY THE COQUILLE (launcher): its real environment, one variable per line (cards 29, proxy 66).
lancer_foot() {
  arreter foot; ouvrir lanceur applications
  chercher_lanceur foot && wtype -k Return
  attendre 'pgrep -x foot >/dev/null' && tr '\0' '\n' < /proc/$(pgrep -nx foot)/environ
}
awww_pss() { awk '/^Pss:/ {s += $2} END {print s}' /proc/$(pgrep -x awww-daemon)/smaps_rollup 2>/dev/null; }
awww_arret() { awww kill >/dev/null 2>&1; attendre '! pgrep -x awww-daemon >/dev/null'; }
# archive_locale on|off: core and extra synced from a LOCAL copy of the VM's own frozen databases (they come from the
# frozen archive, so identical), never from the Internet (10/12/2026: 93 red, pacman code 1 at « synchronizing package
# lists », network fine the next morning). The file:// server goes FIRST in the mirrorlist and also serves every
# package of the route reserve (paquet_reserve); a package in neither still falls back to the archive. `off` gives the
# delivered mirrorlist back. Every route that syncs the databases OR installs a package MUST call it (guard 149).
# paquet_reserve <name|package file>...: these packages (with their missing dependencies) ARE in $_RESERVE, a store
# pacman's cache cleaning never touches (route 43 empties /var/cache/pacman/pkg); the absent file is NAMED. It only CHECKS:
# vm_theme.sh places them (bureau step) from tests/donnees/paquets-essai.txt, a route never downloads (23/12/2026, GitHub
# run 51283704887: 41 red on one failed fetch of the archive). Routes 41, 42, 43 (guard 149: an install needs it before).
_RESERVE=/var/lib/banc-paquets
paquet_reserve() { for _res_p; do
    case $_res_p in *.pkg.tar.*) _res_l=$_res_p ;; *) _res_l=$(LC_ALL=C pacman -Sp --print-format %f "$_res_p" 2>/dev/null) ;; esac
    [ -n "$_res_l" ] || { ko "route reserve: $_res_p unknown to pacman"; return 1; }
    for _res_f in $_res_l; do [ -f "$_RESERVE/$_res_f" ] || { ko "route reserve: $_res_f not placed by the bureau step (tests/donnees/paquets-essai.txt)"; return 1; }; done
  done; }
archive_locale() {
  if [ "$1" = on ]; then
    sudo -n mkdir -p /tmp/archive-locale/core /tmp/archive-locale/extra \
      && sudo -n cp /var/lib/pacman/sync/core.db /tmp/archive-locale/core/ && sudo -n cp /var/lib/pacman/sync/extra.db /tmp/archive-locale/extra/ \
      && { [ ! -d $_RESERVE ] || sudo -n sh -c "for f in $_RESERVE/*.pkg.tar.*; do [ -e \"\$f\" ] && ln -sf \"\$f\" /tmp/archive-locale/core/ && ln -sf \"\$f\" /tmp/archive-locale/extra/; done; true"; } \
      && sudo -n sed -i '1i Server = file:///tmp/archive-locale/$repo' /etc/pacman.d/mirrorlist
  else
    sudo -n sed -i '\|^Server = file:///tmp/archive-locale/|d' /etc/pacman.d/mirrorlist; sudo -n rm -rf /tmp/archive-locale
  fi
}
instantanes_avant() { snapper --jsonout -c root list 2>/dev/null | grep -c '"type": "pre"'; }
config_hypr_ok() { Hyprland --verify-config -c "$HOME/.config/hypr/hyprland.lua" 2>&1 | grep -q "config ok"; }
# regler_cle <key> <value>: a setting set BY ITS KEY (`coquille reglage`, doc coquille-reglages-par-cle.md), NAMED red if
# the answer is not the value asked (routes 75, 92; one copy, 08/12/2026).
regler_cle() { [ "$(coquille reglage "$1" "$2")" = "$2" ] || ko "key $1: « $2 » not applied ($(coquille reglage lire "$1" 2>&1))"; }
# chercher_lanceur <text>: launcher ALREADY open; types the text when it has the keyboard, then waits for the END of the
# file search (« recherche : N fichier(s) » line of the journal, any N) and the keyboard still its own.
# After: the list is stable, Tab or Enter aim at the right result. Paid on 30/11: 28 and 50 typed Tab right
# after the text (list still empty or changing: « Tab opens nothing »). Guard: tests/statique/52-tab-apres-recherche.sh.
chercher_lanceur() { _cl_t=$(date +%s)
  attendre 'hyprctl activewindow | grep -qi "^[[:space:]]*class: coquille-lanceur"' || return 1
  wtype "$1"
  # 🛑 Only the APPLICATIONS mode searches files (2 characters at least): in the AI mode, emojis, clipboard, never call it
  # (16/12/2026: 27 red, Return never sent). Its failure is NAMED, never a mute `return 1` blamed on the next step.
  attendre "journalctl --user -u coquille --since @$_cl_t --no-pager -o cat | grep -q 'launcher: search: [0-9]* file'" \
    || { ko "chercher_lanceur « $1 »: no file search ran (applications mode, 2 characters at least) ($(journalctl --user -u coquille --since @$_cl_t --no-pager -o cat 2>&1 | extrait 'launcher' 3))"; return 1; }
  attendre 'hyprctl activewindow | grep -qi "^[[:space:]]*class: coquille-lanceur"'; }
# Text put into the clipboard. 🛑 wl-copy stays in the background to SERVE the selection: launched bare, it keeps the
# route's SSH output open and the route only ends at its cut (measured 05/12: 04 red at 9 s, cut at 40 s; same
# wl-copy with its output on /dev/null: session ended at once). Guard: tests/statique/13-parcours-vm.sh.
copier_texte() { wl-copy -- "$1" >/dev/null 2>&1; }
couche() { hyprctl layers | grep -q "namespace: $1,"; }
# Normal coquille window (launcher, notification centre, Settings, dashboard): its paragraph of `hyprctl clients`.
fenetre() { hyprctl clients | awk -v RS= "/class: $1\n/"; }
# ecran_champ <screen> <field>: value of a field of `hyprctl monitors all` (screens off included), e.g.
# `ecran_champ Virtual-2 mirrorOf`. For a message or a direct test; in `attendre`, write the command.
ecran_champ() { hyprctl monitors all | awk -v e="$1" -v c="$2:" '$1 == "Monitor" {m = ($2 == e)} m && $1 == c {print $2; exit}'; }

# The session's password (« arch ») then Enter, by real KEYS, on a lock screen: ONLY after `attendre "$_prise"` (103 says why).
mdp() { case "$($HOPT input:kb_layout)" in fr*) _lettre_a=16 ;; *) _lettre_a=30 ;; esac
  for touche in $_lettre_a 19 46 35 28; do ydotool key $touche:1 $touche:0 >/dev/null; done; }
# Take a mark in the journal; `$_prise` then says that the lock takes keys (« onLockLocked », hyprlock's own word).
repere_prise() { _prise="journalctl --user --after-cursor='$(journalctl --user -n 0 --show-cursor --no-pager | sed -n 's/^-- cursor: //p')' -t coquille-verrou --no-pager -o cat | grep -q 'onLockLocked'"; }
# UNLOCKED session: hypridle locks the VM left alone 10 min, and typing (wtype, ydotool) would then go into
# hyprlock (seen on 29/11: the test Wi-Fi password typed into the lock screen). SIGUSR1 = unlock
# (documented signal of hyprlock). VM only: this script is never run on the real machine.
pkill -USR1 -x hyprlock; attendre '! pgrep -x hyprlock' || ko "locked session: hyprlock does not unlock"

# Helpers shared by several routes (capture, Wi-Fi, Bluetooth).
# 🛑 Cursor put back EXACTLY after the shake (+1/-1 of ydotool, which wakes the hover): the pointer
# acceleration does not always make both steps equal (capture area 321×180 instead of 320×180, 29/11).
pointer() { hyprctl dispatch "hl.dsp.cursor.move({ x = $1, y = $2 })" >/dev/null; ydotool mousemove -x 1 -y 0 >/dev/null; ydotool mousemove -x -1 -y 0 >/dev/null
  hyprctl dispatch "hl.dsp.cursor.move({ x = $1, y = $2 })" >/dev/null; }
# The click waits for Hyprland to REPORT the pointer at the target (`hyprctl cursorpos` = « x, y »), never a delay.
cliquer() { pointer "$1" "$2"; attendre "[ \"\$(hyprctl cursorpos)\" = '$1, $2' ]" || ko "click: pointer never at $1, $2 ($({ hyprctl cursorpos; } 2>&1 | extrait '' 1))"
  ydotool click "${3:-0xC0}" >/dev/null; }
# sur_bureau <n>: that desktop is in front of the user, waited for. ONE copy of the words hyprctl says (112 red on 30/12: a
# route looked for « workspace ID 1 », a form this version never writes).
sur_bureau() { attendre "hyprctl activeworkspace | grep -q '^workspace $1 '"; }
# souris <window> "<name>" [droit]: the REAL mouse goes to the element of that name, where the eye sees it, and clicks (left,
# or right). Its place = the window's (layers, else clients) + the element's in it (`coquille ordi ou`, AT-SPI): never a
# coordinate in a route. This is the way of the USER (routes 112, 113); `cliquer_nom` stays the way of an AI, without mouse.
souris() { _so=$(souris_point "$1" "$2") || { ko "mouse: « $2 » nowhere in $1 (seen: $(coquille ordi liste "$1" 2>&1 | tr -s ' \n' ' ' | cut -c1-300))"; return 1; }
  case "${3:-gauche}" in droit) _sc=0xC1 ;; *) _sc=0xC0 ;; esac
  cliquer ${_so% *} ${_so#* } "$_sc"; }
souris_point() {   # « x y » of the middle of an element, waited for (bounded ~5 s)
  attendre "coquille ordi ou '$1' \"$2\" >/dev/null 2>&1" || return 1
  # Seen by nobody = not clicked: a dock still folded says a place under its screen (113 red on 30/12), asked again.
  _si=0; until souris_lieu "$1" "$2"; do _si=$((_si + 1)); [ $_si -lt 25 ] || return 1; sleep 0.1; done; }
souris_lieu() {   # one look: « x y », 1 when the element is outside every screen
  # One bar per screen, the same names in each: the first screen by its name, the order the bar itself tells them in
  # (bar/mod.rs `named_in_order`). Paid on 30/12: a place read in one bar, clicked in the other (18, 19 red).
  # A name that ONE bar alone shows belongs to the active window: the bar of its screen (112 red, window on screen 2).
  _sm=""; [ "$(coquille ordi liste "$1" | grep -cF "« $2 »")" != 1 ] || _sm=$(hyprctl activeworkspace | sed -n 's/.* on monitor \(.*:\)$/\1/p')
  _sf=$(hyprctl layers | awk -v n="namespace: $1," '/^Monitor/ {m = $2} index($0, n) {for (i = 1; i < NF; i++) if ($i == "xywh:") print m, $(i + 1), $(i + 2)}' | sort | awk -v m="$_sm" 'NR == 1 || $1 == m {p = $2 " " $3} END {print p}')
  [ -n "$_sf" ] || _sf=$(fenetre "$1" | awk -F'[ ,]+' '/^\tat:/ {print $2, $3; exit}')
  [ -n "$_sf" ] || return 1
  { hyprctl monitors; echo "place $_sf $(coquille ordi ou "$1" "$2")"; } | awk '/^\t[0-9]+x[0-9]+@/ {split($1, a, "[x@]"); split($3, b, "x"); n++; w[n] = a[1]; h[n] = a[2]; l[n] = b[1]; t[n] = b[2]}
    $1 == "scale:" {w[n] /= $2; h[n] /= $2}
    $1 == "place" && NF == 7 {x = int($2 + $4 + $6 / 2); y = int($3 + $5 + $7 / 2)
      for (i = 1; i <= n; i++) if (x >= l[i] && x < l[i] + w[i] && y >= t[i] && y < t[i] + h[i]) f = 1
      if (f) print x, y} END {exit !f}'; }
# tirer <x1> <y1> <x2> <y2>: real drag, button held, through the middle.
tirer() { pointer "$1" "$2"; sleep 0.1; ydotool click 0x40 >/dev/null; sleep 0.1; pointer $((($1 + $3) / 2)) $((($2 + $4) / 2)); sleep 0.1   # DECLARED time: ydotool's moves and press reach Hyprland through uinput (ydotoold), the warps through hyprctl IPC: no event says the uinput queue is drained
  pointer "$3" "$4"; sleep 0.1; ydotool click 0x80 >/dev/null; }   # DECLARED time: same uinput/IPC ordering, no drained-queue event
# cliquer_bureau: a click on the bare desktop, left edge under the bar: the gesture that puts a panel away.
cliquer_bureau() { cliquer 3 200; }
# 🛑 SINGLE DOOR for clicks INSIDE A WINDOW: by the element's NAME, through the AT-SPI accessibility standard
# (`coquille ordi`, src/computer.rs), the SAME path as an AI: the element is activated INSIDE its window, the mouse does not
# move. Never a hard-coded coordinate (guard tests/statique/20-clics.sh). Paid on 29/11: a message placed
# above a list shifted it by 34 px and the « Associer » click missed 1 to 3 times out of 20.
# cliquer_nom <app or window> "<name>": waits until the element exists (bounded ~5 s), activates it.
# Not found = named RED with what the standard sees, code 1: never a random click.
# mdp_admin <context>: the coquille's password request (polkit agent) awaited, « arch » typed, Valider.
# SINGLE SOURCE (30/11/2026: the same line copied 10 times in 41 to 48, diverging delays and messages). NAMED red
# « <context>: no password request ». Guard: tests/statique/54-mdp-admin.sh.
# mdp_admin <context> [en]: `en` = the shell shows English at that moment (route 72, system language not French
# yet given back): the window's controls are then asked for by their English source names.
# No window: the red names what ran (pkexec, polkit agent), the open windows and the coquille's last password lines
# (14/12: route 90 red « no password request » with nothing else, cause unreadable).
mdp_admin() { attendre 'coquille ordi liste coquille-motdepasse 2>/dev/null | grep -q "« Mot de passe »"' 50 || { ko "$1: no password request (running: $({ pgrep -a -f '[p]kexec|[p]olkit' | cut -c1-70; } 2>&1 | extrait '' 4); windows: $({ hyprctl clients | grep -oi '^[[:space:]]*class: [a-z-]*'; } 2>&1 | extrait '' 8); journal: $(journal_extrait 'password\|polkit\|pkexec\|accounts' 3))"; return 1; }
  cliquer_nom coquille-motdepasse "Mot de passe"; wtype "arch"; cliquer_nom coquille-motdepasse "Valider"; }
cliquer_nom() {
  _n=0
  until coquille ordi activer "$1" "$2" 2>/dev/null; do
    _n=$((_n+1)); [ $_n -ge 50 ] && { ko "click « $2 »: missing or inactive in $1 (seen: $(coquille ordi liste "$1" 2>&1 | tr -s ' \n' ' ' | cut -c1-300); coquille: $(coquille ordi liste coquille 2>&1 | tr -s ' \n' ' ' | cut -c1-200); windows: $(hyprctl clients | grep -oi '^[[:space:]]*class: [a-z-]*' | tr '\n' ' '))"; return 1; }
    sleep 0.1
  done; }
# FOLDED « Advanced » area of a Settings section (AdvancedHeader, 08/12): a folded line is no target at all, so a route
# that reads or clicks an advanced setting unfolds it first, by its name (« Avancé pour DP-1 »). One copy: routes 36, 55, 78; guard 136 refuses a route that forgets.
deplier_avance() { cliquer_nom coquille "Avancé pour $1" && attendre "coquille ordi liste coquille 2>/dev/null | grep -q \"Rotation suivante de $1\"" 50 || ko "advanced: « Avancé pour $1 » did not unfold the screen options"; }
# The COMPOSITOR's pid is ASKED to Hyprland (`hyprctl instances`, its own record), never guessed from the process
# list: Hyprland forks children (exec-once, exec) that carry its name until their exec, and a double fork hands them
# to systemd --user (17/12/2026, fake PC: « 973 then 971 » with pgrep -n, « 918 then 939 » with the parent rule).
# Same as compositeur() of outils/essai-banc.sh (installed alone, it cannot read this file); guard 167.
hyprland_compositeur() { hyprctl instances 2>/dev/null | sed -n "s/^[[:space:]]*pid: *//p" | tail -1; }
regl() { hyprctl clients | awk -v RS= '/class: coquille-reglages/' | awk -F'[ ,]+' -v dx="$1" -v dy="$2" '/^\tat:/ {print $2 + dx, $3 + dy}'; }
empreinte() { set -- $(regl "$1" "$2") "$3" "$4"; grim -g "$1,$2 ${3}x$4" - 2>/dev/null | md5sum | cut -c1-12; }
# SIMULATED Bluetooth (routes 19 and 91): bt_virtuel = 2 linked controllers of bluez's btvirt -l2 (hci0 = the computer,
# hci1 = the device), pairings of a previous run erased, both powered; 1 when btvirt is missing (tests/vm_materiel.sh).
# 🛑 bluetoothd MASKED during the clean-up: the coquille queries org.bluez and D-Bus RESTARTS bluetoothd, which rewrites
# the folder during the rm (29/11 under KVM: « Directory not empty », pairing of a previous run kept). bt_fin = stopped.
bt_virtuel() { [ -x "$HOME/.cache/vm-essai/btvirt" ] || return 1
  sudo -n systemctl mask --runtime -q bluetooth; bt_fin
  sudo -n systemd-run -q --unit=btvirt-essai "$HOME/.cache/vm-essai/btvirt" -l2; attendre '[ -e /sys/class/bluetooth/hci1 ]'
  sudo -n sh -c 'rm -rf /var/lib/bluetooth/* && [ -z "$(ls -A /var/lib/bluetooth)" ]' || ko "Bluetooth: pairings of a previous run left"
  _bt_depart=$(date +%s); sudo -n systemctl unmask --runtime -q bluetooth; sudo -n systemctl start bluetooth
  attendre "busctl get-property org.bluez /org/bluez/hci1 org.bluez.Adapter1 Powered | grep -q true && busctl get-property org.bluez /org/bluez/hci0 org.bluez.Adapter1 Powered | grep -q true" \
    || ko "Bluetooth: the two simulated controllers never powered"; }
# THE device-side « user » (agent_appareil <log> [<bluetoothctl lines separated by ;>]): a default bluetoothctl agent that
# answers yes. 🛑 Started only once the COQUILLE SAID its own default agent is set (journal since bt_virtuel started bluez):
# bluez keeps the LAST default agent and the coquille's request answers on its own time; started first, the device's
# questions (AuthorizeService of hci1) went to the coquille and reopened Settings after the route closed it (19 red on
# 16/12, 19/12 and 20/12: an ORDER « after Rechercher » was assumed). Then bluetoothctl's own success is the proof.
agent_appareil() { _ba_j="journalctl --user -u coquille --since @$_bt_depart --no-pager -o cat"
  attendre "$_ba_j | grep -q 'bluetooth default agent set'" \
    || ko "Bluetooth: the coquille never said its default agent was set ($($_ba_j 2>&1 | extrait 'agent' 3))"
  pkill -x bluetoothctl; : > "$1"; _ba_plus=$(printf '%s' "${2-}" | tr ';' '\n')
  setsid sh -c "{ echo default-agent; printf '%s\n' \"\$1\"; i=0; while [ \$i -lt 40 ]; do sleep 1; echo yes; i=\$((i+1)); done; } | bluetoothctl >\"\$2\" 2>&1" _ "$_ba_plus" "$1" </dev/null >/dev/null 2>&1 &
  attendre "grep -q 'Default agent request successful' '$1'" \
    || ko "Bluetooth: the device's agent never became the default one ($(extrait_fichier "$1" 'agent' 3))"; }
# 🛑 bt_fin = THE end of simulated Bluetooth (bluetoothd AND btvirt stopped): a route never stops bluetooth itself.
#    Bluetooth gone = WirePlumber elects its default output/input AGAIN; the route gives the delivered state back only
#    once both defaults answer (16/12/2026: 19 then 91 left sound and mic « (none) » to the probe, residue repaired
#    by assay, routes red; a stop of bluetooth alone on a copy left them set: the gap is short). Guard 159.
# 🛑 The device's agent (bluetoothctl) dies AFTER bluetoothd, never before: bluez keeps its default agents in a queue, the
#    device's going hands the role BACK to the coquille's while bluetoothd still runs, and hci1's next question opens
#    Settings again (20/12/2026, pass 1797771226: AuthorizeService of hci1 asked to the coquille after the route closed it).
bt_fin() { sudo -n systemctl stop bluetooth 2>/dev/null; pkill -x bluetoothctl; sudo -n systemctl stop btvirt-essai 2>/dev/null; sudo -n systemctl reset-failed btvirt-essai 2>/dev/null
  attendre 'wpctl inspect @DEFAULT_AUDIO_SINK@ 2>/dev/null | grep -q node.name && wpctl inspect @DEFAULT_AUDIO_SOURCE@ 2>/dev/null | grep -q node.name' \
    || ko "Bluetooth stopped: no default output or input came back ($(wpctl status 2>/dev/null | extrait '' 8))"; }
# SIMULATED Wi-Fi (routes 18 and 21): kernel radio (mac80211_hwsim, 2 radios); wlan1 = WPA2 trial access point (hostapd +
# dnsmasq), wlan0 = ONLY radio managed by NetworkManager (eth0 not managed through 90-vm-essai.conf: otherwise SSH drops).
# Tools placed by tests/vm_materiel.sh, NEVER in paquets.txt; NetworkManager started by wifi_essai, STOPPED by wifi_fin.
etat_wlan="nmcli -g GENERAL.STATE device show wlan0"
# SINGLE READING of a Hyprland option: `$HOPT <option>` ⇒ value alone (true/false, 1, 1.500000, fr). 🛑 The TYPE
# depends on the option and the version (animations:enabled = bool in 0.57.2; 49 expected « int: 0 », never true:
# red of 01/12); three home-made readers diverged. Script placed in /tmp (and not a function) to serve ALSO
# in `attendre` (`sh -c` does not know functions). Guard: 35-option-hypr.sh (no getoption outside here).
# CSS gaps (general:gaps_in/gaps_out): 0.57.2 answers `css` with the four sides GLUED, « 7777 » (measured 08/12, route 75);
# `custom` « 7 7 7 7 » (older form) is read without its spaces, the same « 7777 ».
export HOPT=/tmp/banc-hopt
cat > "$HOPT" <<'FIN'
#!/bin/sh
hyprctl getoption "$1" -j | tr -d ' \n' | sed 's/.*"\(bool\|int\|str\|float\|custom\|css\)":"\{0,1\}\([^",}]*\).*/\2/'
FIN
chmod +x "$HOPT"
# ⚡ wpa_pairwise_update_count=1 (hostapd.conf: tries of message 1/4, 4 by default): wrong password refused at the
# 1st try, never 4 retries by the access point.
ap_essai() { sudo -n pkill -x hostapd; attendre '! pgrep -x hostapd'
  printf 'interface=wlan1\ndriver=nl80211\nssid=Essai-Coquille\nhw_mode=g\nchannel=6\nwpa=2\nwpa_key_mgmt=WPA-PSK\nrsn_pairwise=CCMP\nwpa_pairwise_update_count=1\nwpa_passphrase=%s\n' "$1" > /tmp/ap-essai.conf
  sudo -n ip netns exec essai-box hostapd -B /tmp/ap-essai.conf >/dev/null; }
wifi_essai() {   # code 1 = tools missing (tests/vm_materiel.sh never run in the VM)
  [ -f /etc/NetworkManager/conf.d/90-vm-essai.conf ] && command -v hostapd >/dev/null || return 1
  # 🛑 Journal follower of a CUT route (ceiling + 30 s) still alive: it wrote into the next one's file and
  # passed a check by default (seen on 29/11). Stopped here, by its noted pid, never by a pattern.
  kill "$(cat /tmp/wifi-suivi.pid 2>/dev/null)" 2>/dev/null; rm -f /tmp/wifi-suivi.pid /tmp/wifi-journal
  sudo -n systemctl stop NetworkManager; sudo -n pkill -x hostapd; sudo -n pkill -x dnsmasq
  # ⚠️ Glob expanded by ROOT (`sh -c`): the connections folder is unreadable for arch, a direct `rm` found
  # nothing and the profile of a previous run skipped the « password » step (seen on 29/11).
  sudo -n sh -c 'rm -f /etc/NetworkManager/system-connections/Essai-Coquille*.nmconnection /etc/NetworkManager/system-connections/Partage*.nmconnection /var/lib/NetworkManager/internal-*-wlan0.lease'
  jalon "old Wi-Fi stopped"; sudo -n ip netns del essai-box 2>/dev/null
  sudo -n modprobe -r mac80211_hwsim; sudo -n modprobe mac80211_hwsim radios=2; attendre '[ -e /sys/class/net/wlan1 ]'
  # 🛑 ACCESS POINT in ITS network namespace (`essai-box`), like a real router: its radio (wlan1), hostapd and dnsmasq never see
  # the computer's firewall there. Paid on 30/11: access point on the same machine, the firewall ON (delivered state) dropped
  # the DHCP requests it received (0 DHCPDISCOVER), Wi-Fi never connected. Guard: tests/statique/53-box-netns.sh.
  sudo -n ip netns add essai-box; sudo -n iw phy "$(cat /sys/class/net/wlan1/phy80211/name)" set netns name essai-box
  sudo -n ip netns exec essai-box ip link set lo up; sudo -n ip netns exec essai-box ip addr add 10.42.99.1/24 dev wlan1
  ap_essai bon-mot-de-passe
  sudo -n ip netns exec essai-box dnsmasq --interface=wlan1 --bind-interfaces --port=0 --dhcp-range=10.42.99.10,10.42.99.50,1h --dhcp-leasefile=/tmp/dnsmasq-essai.leases
  jalon "simulated radio, access point and DHCP placed"; sudo -n systemctl start NetworkManager
  attendre "$etat_wlan | grep -q '^30'"; jalon "NetworkManager ready"; }
# box_relevee: to call after any cut of the PC's radio. rfkill cuts ALL the machine's Wi-Fi radios,
# the access point's included (a real access point is never touched). MEASURED on 30/11: in its network namespace, hostapd never
# brings wlan1 back up after turning on again (still DOWN 5 s later; 18 red, « Essai-Coquille » missing) ⇒ access point restarted
# with ITS password (the one of /tmp/ap-essai.conf), then awaited UP.
box_relevee() { ap_essai "$(sed -n 's/^wpa_passphrase=//p' /tmp/ap-essai.conf)"
  attendre "sudo -n ip netns exec essai-box ip -br link show wlan1 | grep -q ' UP '" 50; }
# fond_garde / fond_rendu: startup wallpaper link (`~/.config/hypr/fond.png`) noted then put back to its DELIVERED state
# (30, 32, 68; copied 3 times on 05/12). Link pointing at itself (old version of 30) removed, never followed;
# no link before (VM without an image of its own) ⇒ the one the route created is REMOVED (otherwise a dead link to an erased trial).
fond_garde() { _fr=$HOME/.config/hypr/fond.png; [ "$(readlink "$_fr")" = "$_fr" ] && rm -f "$_fr"; _fond_avant=$(readlink -e "$_fr"); true; }
fond_rendu() { if [ -n "$_fond_avant" ]; then ln -sfn "$_fond_avant" "$_fr"; else rm -f "$_fr"; fi; }
# nm_essai <conf.d> <interface...>: NetworkManager started, these interfaces MANAGED in addition to wlan0 (VPN: 46, 67).
# An argument holding « : » is a whole device spec of NetworkManager.conf (`type:bt`, route 91: the TYPE nmcli reports), else a name.
# Same key as 90-vm-essai.conf, rewritten by a LATER file of conf.d (the last read wins): eth0 stays
# for SSH. nm_fin <conf.d>: stopped, file removed (delivered state: NetworkManager stopped in the VM).
nm_essai() { _nc=$1; shift; _nl=except:interface-name:wlan0
  for _ni; do case $_ni in *:*) _nl="$_nl;except:$_ni" ;; *) _nl="$_nl;except:interface-name:$_ni" ;; esac; done
  printf '[keyfile]\nunmanaged-devices=%s\n' "$_nl" | sudo -n tee "$_nc" >/dev/null
  sudo -n systemctl start NetworkManager; attendre 'nmcli -t general status >/dev/null 2>&1' || ko "NetworkManager absent"; }
nm_fin() { sudo -n systemctl stop NetworkManager; sudo -n rm -f "$1"; }
# wifi_reglages: Settings > Wi-Fi open AND trial network seen by the client radio (18, 21; copied 2 times on 30/11).
wifi_reglages() { jalon "open Wi-Fi settings"; ouvrir reglages wifi; attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: coquille-reglages"'
  attendre 'nmcli -g SSID device wifi list ifname wlan0 | grep -qx Essai-Coquille' 100; }
wifi_fin() { fermer_fenetre coquille-reglages
  sudo -n systemctl stop NetworkManager; sudo -n systemctl stop wpa_supplicant; sudo -n pkill -x hostapd; sudo -n pkill -x dnsmasq
  sudo -n ip netns del essai-box 2>/dev/null; sudo -n modprobe -r mac80211_hwsim
  sudo -n sh -c "rm -f /etc/NetworkManager/system-connections/Partage*.nmconnection"; }   # sharing (65): delivered state = none
# 🛑 RESET at the start of EACH route: no trial window of another route (or of a cut 1st trial,
# replayed by lancer.sh) stays. Paid on 29/11: terminal left by a cut trial, active window cut in two
# (capture « 618x738 » instead of 1250x738). Same family as `set -u`: nothing inherited.
arreter foot thunar mpv
for _c in coquille-lanceur coquille-reglages coquille-tableau coquille-historique; do
  hyprctl dispatch "hl.dsp.window.close({ window = \"class:$_c\" })" >/dev/null 2>&1; done
busctl --user call fr.coquille.Coquille /fr/coquille/Coquille fr.coquille.Coquille Ouvrir ss notifications fermer-tout >/dev/null 2>&1
attendre '! hyprctl clients | grep -qEi "^[[:space:]]*class: (foot|thunar|mpv|coquille-)"'
# Screen width (clicks on the bar, Wi-Fi and Bluetooth): set HERE. Paid on 29/11: defined in Wi-Fi
# only, Bluetooth inherited it in the old single script; split, it clicked at x = -140.
larg=$(hyprctl monitors | awk '/^\t[0-9]+x[0-9]+@/ {split($1, a, "[x@]"); print a[1]; exit}')
# cle_brancher: REAL USB stick simulated by the kernel (dummy_hcd + g_mass_storage, removable medium), FAT image named
# ESSAI, mounted by the coquille on /run/media/arch/ESSAI. ⚠️ FAT like a real stick: an ext4 image is NEVER
# mounted by itself (e2fsprogs' 64-ext4.rules sets UDISKS_AUTO=0, measured on 28/11). Non-zero code = simulation impossible.
# cle_retirer: unplugs and erases the image. SINGLE DOOR (14 USB stick, 59 sounds). sudo -n: no password in the VM.
_cle_img=/tmp/cle-essai.img
cle_retirer() { sudo -n modprobe -r g_mass_storage 2>/dev/null; sudo -n modprobe -r dummy_hcd 2>/dev/null; rm -f $_cle_img; }
cle_brancher() { cle_retirer; truncate -s 16M $_cle_img && mkfs.vfat -n ESSAI $_cle_img >/dev/null \
  && sudo -n modprobe dummy_hcd && sudo -n modprobe g_mass_storage file=$_cle_img removable=1; }
# telephone_lancer: the SIMULATED phone (2nd kdeconnectd, root, its own D-Bus at /tmp/kc-tel-bus) in ITS network
# namespace `essai-tel`, on a veth pair (computer 10.43.0.1, phone 10.43.0.2), like the Wi-Fi box (guard 53).
# 🛑 MEASURED on 07/12/2026 (desktop daemon journal): on the computer's own network stack, the desktop found the phone AT
# ITS OWN ADDRESS (« Discovered … at 10.0.2.15 », repeated), links reopened again and again, « deviceLinkDestroyed »
# on the phone side: the source of route 31's link races since 29/11 (7 symptom fixes). A real phone has its own
# address: so does this one. Its default route goes through the veth so its broadcast reaches the computer.
telephone_lancer() {
  echo arch | sudo -S sh -c 'ip netns del essai-tel 2>/dev/null; ip link del veth-tel 2>/dev/null
    ip netns add essai-tel && ip link add veth-tel type veth peer name veth-tel0 && ip link set veth-tel0 netns essai-tel \
      && ip addr add 10.43.0.1/24 dev veth-tel && ip link set veth-tel up \
      && ip netns exec essai-tel sh -c "ip link set lo up && ip addr add 10.43.0.2/24 dev veth-tel0 && ip link set veth-tel0 up && ip route add default via 10.43.0.1" \
      || exit 1
    dbus-daemon --session --address=unix:path=/tmp/kc-tel-bus --fork --nopidfile --print-pid >/tmp/kc-tel-bus.pid
    DBUS_SESSION_BUS_ADDRESS=unix:path=/tmp/kc-tel-bus HOME=/root QT_QPA_PLATFORM=offscreen QT_LOGGING_RULES=kdeconnect.*.debug=true QT_FORCE_STDERR_LOGGING=1 ip netns exec essai-tel setsid kdeconnectd >/tmp/kc-tel.log 2>&1 &' 2>/dev/null \
    || ko "phone: the simulated phone network (essai-tel, veth-tel) not placed"
}
# telephone_eteint: Settings > Phone open, KDE Connect TURNED OFF and forgotten (daemons killed, settings erased).
# 🛑 SINGLE DOOR of this reset (31 and 33): paid on 29/11, 31 cut at 45 s left the phone ON and
# 33 no longer found « Activer » (cascading red, unrelated to what it proves).
telephone_eteint() {
  ouvrir reglages telephone
  # 🛑 Wait for the window AND one of the two buttons before acting: Settings is CREATED on opening (29/11), a click
  # sent right away was not taken, silently (« Désactiver » left, route 31 red at « Activer »).
  attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -qE "« (Activer|Désactiver) »"' \
    || ko "phone: neither « Activer » nor « Désactiver » in Settings"
  coquille ordi liste coquille-reglages 2>/dev/null | grep -q "« Désactiver »" && cliquer_nom coquille-reglages "Désactiver"
  # 🛑 The COMPUTER's daemon: stopped through the DOOR only (« Désactiver » above), NEVER by pkill (that is what
  # the user does, and that is what we prove). 29/11: after repeated pkills, the session bus no longer started
  # the daemon (StartServiceByName without an answer, no « Activer » taken any more); killed while starting: NOT
  # reproduced to date, cause unknown, VM restarted. Only the SIMULATED phone (root, its own bus) is killed here.
  echo arch | sudo -S sh -c 'pkill -u 0 -x kdeconnectd; [ -f /tmp/kc-tel-bus.pid ] && kill "$(cat /tmp/kc-tel-bus.pid)"; rm -f /tmp/kc-tel-bus.pid; ip netns del essai-tel; ip link del veth-tel' 2>/dev/null
  # 🛑 Erase AFTER the daemons died, never before: kdeconnectd rewrites its config when exiting (trusted
  # devices). Paid on 29/11: erased while it was dying, the simulated phone kept the computer « known »,
  # cut the link (« deviceLinkDestroyed ») and route 31 turned red, cut, leaving a daemon alive.
  attendre '! pgrep -x kdeconnectd >/dev/null' || ko "phone: kdeconnectd survives SIGTERM ($(pgrep -a kdeconnectd | tr '\n' ' '))"
  rm -rf "$HOME/.config/kdeconnect"; echo arch | sudo -S rm -rf /root/.config/kdeconnect /tmp/kc-tel-bus 2>/dev/null
  attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "« Activer »"' \
    || ko "phone: « Activer » missing after reset ($(coquille ordi liste coquille-reglages 2>&1 | grep -o '« [A-Za-zé]* »' | tr '\n' ' '))"
}
# 🛑 VM MEMORY SAFETY NET, before EACH route: /tmp (tmpfs = RAM) filled beyond 25 % ⇒ RED that
# NAMES the biggest files. Paid on 30/11: 973 MiB of coverage counters, /tmp full at 100 %, 8 routes
# red together (« no memory »), diagnosed one by one. Whatever the future writer, it is named at the 1st route.
_tmp_pct=$(df --output=pcent /tmp 2>/dev/null | tail -1 | tr -dc 0-9)
[ "${_tmp_pct:-0}" -le 25 ] || ko "VM: /tmp (RAM) full at ${_tmp_pct} % before the route: $(du -xam /tmp 2>/dev/null | sort -rn | sed -n '2,4p' | tr '\t\n' ': ')"
# PROCESSOR PER PROCESS during a route (03/12/2026, a-faire « foreground within its budget »): vm-ages.tsv shows
# routes of 0.7 s grown to 6 s RIGHT AFTER a heavy route (screen, restarted session), unrelated to the age of the
# VM: the next one pays for what the previous one leaves running. `cpu_releve` before (lancer.sh), `cpu_bilan` after: the 3
# biggest consumers (seconds of processor, /proc/<pid>/stat utime+stime, name read up to the LAST parenthesis)
# on ONE « CPU <route>: … » line of the journal. No extra SSH round trip (same command as the route).
cpu_releve() { cat /proc/[0-9]*/stat 2>/dev/null; }
# Declared limit: a process born AND dead during the route is not seen (its /proc is gone at the 2nd reading).
cpu_bilan() {  # cpu_bilan <reading from before> <route>
  _cl=$({ printf '%s\n' "$1"; echo '--'; cpu_releve; } | awk -v hz="$(getconf CLK_TCK)" '
    /^--$/ { apres = 1; next }
    { match($0, /\(.*\)/); n = substr($0, RSTART + 1, RLENGTH - 2); split(substr($0, RSTART + RLENGTH + 1), a, " ")
      k = $1 " " n; t = a[12] + a[13]; if (apres) { if (t > av[k]) tot[n] += t - av[k] } else av[k] = t }
    END { for (n in tot) if (tot[n] >= hz / 10) printf "%.1f %s\n", tot[n] / hz, n }' | sort -rn | head -3 \
    | awk '{ s = $1; $1 = ""; sub(/^ /, ""); printf "%s%s %s s", (NR > 1 ? ", " : ""), $0, s }')
  echo "CPU  $2 : ${_cl:-less than 0.1 s per process}"
}
# 🛑 MANDATORY, LAST: a variable read without having been set STOPS the route (non-zero exit = RED).
# Closes the class « state inherited from another route » (ydotool socket, screen width: 2 cases on 29/11). DO NOT REMOVE.
set -u
