# AN IDLE LINUX GIVES ITS MEMORY BACK BEFORE A BIG WINDOWS JOB WAITS, AND A LINUX IN USE IS NEVER STOPPED (28/12/2026: an install
# refused after ten minutes, 1.2 GB short, beside a WSL that kept 2.7 GB for nothing).
# (1) outils/linux-au-repos.sh, EXECUTED on given processes and units: anything left running is seen, WSL's own login is not;
# (2) outils/disque-wsl.ps1 holds the one `--shutdown` of outils/: after the other Linux, the open windows and that answer;
# (3) the three that ask much ask it first: the fake PC's install, the window's trial, the window; the person can refuse it.
# couvre: outils/linux-au-repos.sh outils/linux-au-repos.ps1 outils/disque-wsl.ps1 outils/essai-faux-pc.ps1 outils/essayer-os.ps1 outils/*.ps1
# (4) between EACH such stop and the request it is for, not a word to WSL nor an install: it would wake and hold its memory again.
# (5) a background trial asks AGAIN while a job runs in Linux (its end frees the room); the window somebody opens asks once.
# sabotage: asked only once ; the window waits for a job ; Linux woken again before the door ; asked before the install ; program left running not seen ; job not seen ; Linux in use stopped ; window open ignored ; second way to stop ; setting ignored ; asked after the door
. "$(dirname "$0")/commun.sh"
o=$racine/outils; d=$(mktemp -d); a=""
regles() {   # regles <linux-au-repos.sh>: what it sees wrong
  { sed -n '/^laisses() {/,/^}/p' "$1"; sed -n '/^unites() {/,/^}/p' "$1"; } > "$d/f.sh"
  mkdir -p "$d/u/x.service.d"; : > "$d/u/chantier-bail.service"; : > "$d/u/session-c1.scope"
  vu() { printf '%s\n' "$1" | sh -c '. "$1"; laisses 9' x "$d/f.sh"; }
  [ -z "$(vu '9 0::/non-systemd sh
1 0::/non-systemd /init
5 0::/user.slice/session-c1.scope login
5 0::/user.slice/session-c1.scope -bash
2 0::/system.slice/dbus.service dbus')" ] || echo "an idle Linux passes for a busy one"
  has "$(vu '7 0::/non-systemd vim notes')" vim || echo "a program left running is not seen"
  has "$(vu '5 0::/user.slice/session-c1.scope login
5 0::/user.slice/session-c1.scope -bash
5 0::/user.slice/session-c1.scope make')" make || echo "a program under a login is not seen"
  u() { sh -c '. "$1"; unites "$2"' x "$d/f.sh" "$d/u"; }
  [ -z "$(u)" ] || echo "the zone's lease passes for a job"
  : > "$d/u/banc-fond.service"; [ "$(u)" = banc-fond.service ] || echo "a job is not seen"; rm -f "$d/u/banc-fond.service"
  avant "$1" 'chantier[.]sh rendre .*[|][|] occupe' '^echo IDLE' || echo "a build is not asked for its zone"
}
arret() {   # arret <disque-wsl.ps1>
  avant "$1" '[-]ne .archlinux.[)] [{] return' 'linux-au-repos[.]sh' && avant "$1" "[-]ne 'IDLE'[)] [{] return" '[-]-shutdown' || echo "a Linux in use can be stopped"
  [ "$(grep -v '^ *#' "$1" | grep -c "Get-Process -Name 'wsl'.*return")" = 2 ] || echo "an open window does not keep Linux"
}
seul() { c=$(grep -H -e '--shutdown' "$@" | grep -v ':[[:space:]]*#' | grep -vc '/disque-wsl[.]ps1:'); [ "$c" = 0 ] || echo "WSL stopped outside disque-wsl.ps1"; }
reglage() { avant "$1" "COQUILLE_LINUX_AU_REPOS -eq 'keep'[)] [{] return" 'Stop-LinuxLibre' && avant "$1" '[$]place -ge [$]BesoinMo[)] [{] return' 'Stop-LinuxLibre' || echo "stopped against the setting, or for nothing"; }
appels() {   # appels <essai-faux-pc.ps1> <essayer-os.ps1>
  avant "$1" 'Clear-LinuxAuRepos [(][$]BesoinWslMo [+] [$]BesoinDisqueMo' 'admit run .*[$]BesoinWslMo' && avant "$1" 'Clear-LinuxAuRepos [0-9]' 'admit run .*fake-pc-window' || echo "the fake PC asks the door first"
  awk '/^ *#/ { next } /Clear-LinuxAuRepos [(0-9]/ { vu = 1; n++; next } /admit run / { vu = 0 } vu && /wsl[.]exe| -Preparer | -Installer / { r = 1; exit } END { exit !(r || n != 2) }' "$1" && echo "Linux is woken again before the door is asked"
  [ "$(grep -v '^ *#' "$1" | grep -c 'Clear-LinuxAuRepos .* -PatienceS [1-9]')" = 2 ] || echo "the fake PC asks a busy Linux only once"
  grep -v '^ *#' "$2" | grep -q 'PatienceS' && echo "the window somebody opens waits for a job"
  avant "$2" '^if [(][$]porte .*Clear-LinuxAuRepos' 'admit[.]exe run' || echo "the window asks the door first"
}
patience() { avant "$1" 'while [(][$]true[)]' 'Stop-LinuxLibre' && avant "$1" 'Stop-LinuxLibre' 'Test-LinuxFinira [$]dit[)] -or .*-ge [$]PatienceS[)] [{] return' \
  && avant "$1" '-ge [$]PatienceS[)] [{] return' 'Start-Sleep' || echo "a busy Linux is asked only once, or without an end"; }
v=$(regles "$o/linux-au-repos.sh"); [ -z "$v" ] && ok "idle Linux: anything left running is seen" || ko "linux-au-repos.sh: $(echo "$v" | tr '\n' ';')"
v=$(arret "$o/disque-wsl.ps1"; seul "$o"/*.ps1; reglage "$o/linux-au-repos.ps1"; patience "$o/linux-au-repos.ps1"); [ -z "$v" ] && ok "idle Linux: one way to stop it, never in use, never against the setting" || ko "$(echo "$v" | tr '\n' ';')"
v=$(appels "$o/essai-faux-pc.ps1" "$o/essayer-os.ps1"); [ -z "$v" ] && ok "idle Linux: gives its room before the door is asked" || ko "$v"
sab() { sed "$3" "$2" > "$d/s"; [ "$(cat "$d/s")" != "$(cat "$2")" ] || a="$a [$1: nothing changed]"; }
sab "program left running not seen" "$o/linux-au-repos.sh" '/non-systemd.*print/d'; [ -n "$(regles "$d/s")" ] || a="$a [program left running not seen]"
sab "job not seen" "$o/linux-au-repos.sh" 's/chantier-bail[.]service|session/*.service|session/'; [ -n "$(regles "$d/s")" ] || a="$a [job not seen]"
sab "Linux in use stopped" "$o/disque-wsl.ps1" "/-ne 'IDLE'/d"; [ -n "$(arret "$d/s")" ] || a="$a [Linux in use stopped]"
sab "window open ignored" "$o/disque-wsl.ps1" "/Get-Process -Name 'wsl'/d"; [ -n "$(arret "$d/s")" ] || a="$a [window open ignored]"
sab "setting ignored" "$o/linux-au-repos.ps1" '/-eq .keep/d'; [ -n "$(reglage "$d/s")" ] || a="$a [setting ignored]"
sab "asked only once" "$o/linux-au-repos.ps1" '/Start-Sleep/d; /while (/d'; [ -n "$(patience "$d/s")" ] || a="$a [asked only once]"
sab "trial asks once" "$o/essai-faux-pc.ps1" 's/ -PatienceS 600//'; [ -n "$(appels "$d/s" "$o/essayer-os.ps1")" ] || a="$a [trial asks once]"
sab "the window waits for a job" "$o/essayer-os.ps1" 's/Clear-LinuxAuRepos ([^)]*)/& -PatienceS 600/'; [ -n "$(appels "$o/essai-faux-pc.ps1" "$d/s")" ] || a="$a [the window waits for a job]"
sab "asked after the door" "$o/essayer-os.ps1" '/Clear-LinuxAuRepos/d'; [ -n "$(appels "$o/essai-faux-pc.ps1" "$d/s")" ] || a="$a [asked after the door]"
sab "Linux woken again" "$o/essai-faux-pc.ps1" 's/^\( *\)Clear-LinuxAuRepos [(].*/&\n\1Invoke-Natif wsl.exe -d x true/'; [ -n "$(appels "$d/s" "$o/essayer-os.ps1")" ] || a="$a [Linux woken again]"
sab "asked before the install" "$o/essai-faux-pc.ps1" 's/^\( *\)[.] .*linux-au-repos[.]ps1"; [$]eteint = .*/&\n\1Clear-LinuxAuRepos 3052/; s/^ *Clear-LinuxAuRepos 3052 .*$//'; [ -n "$(appels "$d/s" "$o/essayer-os.ps1")" ] || a="$a [asked before the install]"
echo '$null = Invoke-Natif wsl.exe --shutdown' > "$d/autre.ps1"; [ -n "$(seul "$d/autre.ps1")" ] || a="$a [second way to stop]"
rm -rf "$d"
[ -z "$a" ] && ok "idle Linux guard seen red on its sabotages" || ko "idle Linux guard BLIND:$a"
exit $rouge
