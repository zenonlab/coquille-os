# Packages: each started programme has its package in paquets.txt (binary:package table, unknown binary = RED).
# Sources: hyprland.lua (`exec_cmd("prog` and `return "prog`) + fond.sh (1st word of each command, outside the
# shell's words) + the coquille's CLOSED list `coquille/src/programs.rs`
# (PROGRAMS: the coquille REFUSES to start a missing programme). Packages of the Arch base: not listed.
# Packages REPLACED by the coquille (« -paquet » lines of paquets.txt, single source): never installed, never started
# by hyprland.lua (otherwise two bars; mako present = the coquille does not take the notification server).
# Default applications (mimeapps.list, single source): each cited application has its package in paquets.txt.
# couvre: hyprland.lua fond.sh paquets.txt coquille/src/programs.rs mimeapps.list
# sabotage: an unknown programme started (hyprland.lua or fond.sh), a replaced package put back in paquets.txt, a default application without package
. "$(dirname "$0")/commun.sh"
table="systemd-cat:systemd systemd-run:systemd coquille:coquille foot:foot thunar:thunar hyprlock:hyprlock swaybg:swaybg hypridle:hypridle systemctl:systemd busctl:systemd
wl-paste:wl-clipboard wl-copy:wl-clipboard cliphist:cliphist ddcutil:ddcutil brightnessctl:brightnessctl wtype:wtype hyprsunset:hyprsunset
xdg-user-dirs-update:xdg-user-dirs grim:grim playerctl:playerctl wpctl:wireplumber loupe:loupe hyprctl:hyprland
sh:bash env:coreutils gio:glib2 satty:satty wf-recorder:wf-recorder curl:curl sha256sum:coreutils tar:tar tesseract:tesseract
awww:awww awww-daemon:awww pgrep:procps-ng pkill:procps-ng pidwait:procps-ng readlink:coreutils stat:coreutils mkdir:coreutils
cat:coreutils df:coreutils du:coreutils mv:coreutils rm:coreutils printf:coreutils ffmpeg:ffmpeg notify-send:libnotify ffmpegthumbnailer:ffmpegthumbnailer
checkupdates:pacman-contrib arch-audit:arch-audit pacman:pacman pkexec:polkit snapper:snapper nmcli:networkmanager lp:cups lpadmin:cups lpinfo:cups lpoptions:cups lpstat:cups gsettings:glib2 fc-list:fontconfig fprintd-enroll:fprintd dconf:dconf orca:orca squeekboard:squeekboard pkill:procps-ng hyprsunset:hyprsunset plocate:plocate updatedb:plocate scanimage:sane pw-play:pipewire ip:iproute2"
base="systemd bash coreutils procps-ng"
# Packages of THIS repository (coquille: its own signed repository, never paquets.txt).
nous="coquille"
# Default application (`.desktop` of mimeapps.list): its package.
applis="thunar.desktop:thunar org.gnome.Loupe.desktop:loupe org.gnome.Papers.desktop:papers mpv.desktop:mpv firefox.desktop:firefox org.xfce.mousepad.desktop:mousepad"
# 1st word of each command of a shell script (line start, after `{`, `&&`, `||`, `;`, `$(`), outside the shell's words
# and assignments (`x=`). What is started elsewhere (argument) is not there: reading simple on purpose.
mots_shell="case esac if then else elif fi for while until do done in exit echo kill sleep set export return true false"
# 🛑 No process per item below (2026-12-06: printf|grep|cut per programme, ~1,600 processes, 1.1 s of CPU): lookups are
# `case` on strings built ONCE, with the same meaning (whole line for grep -x, substring for grep -q/-F).
# 🛑 The PROGRAM of a text tool between single quotes (awk '{ s = 1; print s }', sed 's/…/…/') is its data, never a
# command: dropped before reading (10/12/2026: fond.sh's awk read as « print » and « s », red). `sh -c '…'` is not a
# text tool and stays read.
programmes_script() { grep -v '^[[:space:]]*#' "$1" | sed -E 's/\$\(\([^)]*\)\)//g' \
  | sed -E "s/(^|[^a-z])(awk|gawk|sed|grep|jq)(( +-[^ ']*('[^']*')?)*) +'[^']*'/\\1\\2\\3/g" | grep -oE '(^|[{;(]|&&|\|\|)[[:space:]]*[a-z][a-z0-9_-]*([[:space:]]|$)' \
  | sed -E 's/^[^a-z]*//; s/[[:space:]]*$//' | sort -u | grep -vxF "$(printf '%s\n' $mots_shell)"; }
NL='
'
ligne_de() { case "$NL$2$NL" in *"$NL$1$NL"*) return 0 ;; esac; return 1; }   # ligne_de <text> <lines>: grep -qx
valeur() { _v=; _s=" $2 "; case "$_s" in *" $1:"*) _r=${_s#*" $1:"}; _v=${_r%% *} ;; esac; }   # valeur <key> <k:v list> => $_v
programmes_coquille() { sed -n '/^pub const PROGRAMS: &\[&str\] = &\[/,/^\];/p' "$1" | grep -oE '^ *"[a-z0-9-]+"' | tr -d ' "'; }
defauts() { h=$1; pq=$2; pr=$3; mi=$4; fs=$5   # defauts <hyprland.lua> <paquets.txt> <programmes.rs> <mimeapps.list> <fond.sh>
  [ "$(grep -c '\.desktop$' "$mi")" -ge 10 ] || echo "mimeapps.list: default applications unreadable (blind reading)"
  _pq=$(cat "$pq"); _tab=$(echo $table)
  for a in $(grep -vE '^[[:space:]]*(#|\[|$)' "$mi" | cut -d= -f2 | tr ';' '\n' | sort -u); do
    p=; for e in $applis; do case "$e" in *"$a:"*) p=${e#*:}; p=${p%%:*}; break ;; esac; done   # grep -F "$a:" | cut -d: -f2
    if [ -z "$p" ]; then echo "default application without an entry in the table: $a"
    elif ! ligne_de "$p" "$_pq"; then echo "package missing from paquets.txt: $p (default application $a)"; fi
  done
  [ "$(programmes_coquille "$pr" | wc -l)" -ge 5 ] || echo "programs.rs: PROGRAMS list unreadable (blind reading)"
  programmes_script "$fs" | grep -qx awww || echo "fond.sh: programmes unreadable (blind reading)"
  for b in $( { grep -oE '(exec_cmd\(|return )"[a-z0-9-]+' "$h" | sed -E 's/.*"//'; programmes_coquille "$pr"; programmes_script "$fs"; } | sort -u); do
    valeur "$b" "$_tab"; p=$_v
    if [ -z "$p" ]; then echo "started programme without an entry in the table: $b"
    else case " $base $nous " in *" $p "*) ;; *) ligne_de "$p" "$_pq" || echo "package missing from paquets.txt: $p (for $b)" ;; esac; fi
  done
  retires=$(grep -E '^-[a-z0-9-]+$' "$pq" | cut -c2-)
  [ "$(echo $retires | wc -w)" -ge 8 ] || echo "paquets.txt: list of removed packages unreadable or cut"
  _lances=$(grep -vE '^[[:space:]]*--' "$h" | grep -E '(exec_cmd|return )')
  for b in $retires nm-applet nm-connection-editor makoctl swayosd-client blueman-manager; do
    ligne_de "$b" "$_pq" && echo "package replaced by the coquille still installed: $b"
    case "$_lances" in *"$b"*) echo "programme replaced by the coquille still started: $b" ;; esac
  done
  # 🛑 Wi-Fi/network hardware runs on the KERNEL's drivers only (USB key 2357:012d = rtw88_8822bu, measured on the
  # real PC 11/12): an out-of-tree driver (DKMS, vendor rtl88xx/8812/8814/8821/88x2 build) is never installed, as on
  # Windows where the vendor driver is blocked. Linux never fetches a driver by itself: this list is the only door.
  grep -vE '^[[:space:]]*(#|$|-)' "$pq" | grep -iE 'dkms|^rtl8|^rtw8|88x2|8812|8814|8821|^r8[0-9]+|tp-?link' \
    | sed 's/^/out-of-tree driver package in paquets.txt (kernel drivers only): /'
}
d=$(defauts "$racine/hyprland.lua" "$racine/paquets.txt" "$racine/coquille/src/programs.rs" "$racine/mimeapps.list" "$racine/fond.sh")
[ -z "$d" ] && ok "packages: started programmes and default applications in paquets.txt, replaced packages absent" || ko "packages: $(echo "$d" | tr '\n' ';')"
t=$(mktemp -d); { cat "$racine/hyprland.lua"; echo 'hl.exec_cmd("fantome")'; } > "$t/h.lua"; { cat "$racine/paquets.txt"; echo waybar; echo rtl88x2bu-dkms-git; } > "$t/p.txt"
{ cat "$racine/mimeapps.list"; echo 'image/png=imv.desktop'; } > "$t/m.list"
{ cat "$racine/fond.sh"; echo '[ -x /x ] && spectre -i x'; echo "x=\$(awww query | awk -F': ' '{ s = 1; print s }')"; } > "$t/f.sh"
s=$(defauts "$t/h.lua" "$t/p.txt" "$racine/coquille/src/programs.rs" "$t/m.list" "$t/f.sh")
has "$s" 'fantome' && has "$s" 'still installed: waybar' && echo "$s" | grep -q 'without an entry in the table: imv.desktop' \
  && has "$s" 'without an entry in the table: spectre' && ! has "$s" 'table: print' \
  && echo "$s" | grep -q 'out-of-tree driver package in paquets.txt (kernel drivers only): rtl88x2bu-dkms-git' \
  && ok "package guard seen red on five sabotages, an awk program never read as commands" || ko "packages guard BLIND"
rm -rf "$t"
exit $rouge
