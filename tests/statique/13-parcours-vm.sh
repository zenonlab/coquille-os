# VM ROUTES (tests/vm, played by lancer.sh): each declares `# couvre:` and `# plafond:` (≤ 60 s: a test of
# more than a minute does not exist), redefines NO function of commun.sh (single source), and each piece of the
# coquille (pieces.rs) is covered by at least one route. VM under KVM (vm_demarrer.sh), never VirtualBox.
# couvre: tests/vm assay.conf tests/banc/assay vm_demarrer.sh coquille/outils/lieux.sh coquille/src/pieces.rs *.sh tests/banc
# sabotage: a two-digit route pattern in assay.conf and in a script ; nine route faults on a copy (one of them a dead couvre) ; an old « dispatch exec » ; a script that drives VirtualBox ; a helper that overwrites a variable ; the bench's SSH put back in the user class ; ; a NetworkManager, wallpaper or MCP-session gesture copied, a helper removed
#   an attendre that calls a function of the script ; a pkill of the computer's KDE Connect daemon ; a --vt route without a checked return, a preparation that no longer puts tty1 back ; the processor reading removed from lancer.sh ; a sudo command redirected by the user shell
. "$(dirname "$0")/commun.sh"
parcours_defauts() {   # parcours_defauts <tests/vm folder> <pieces.rs>
  # ONE awk pass over all the routes (measured on 29/11: 715 ms with a grep per file and per function, read through 9P).
  communes=$(grep -oE '^[a-z_]+\(\)' "$1/commun.sh" | tr -d '()' | paste -sd' ')
  # `set -u` MUST stay the last instruction of commun.sh: a variable inherited from another route stops dead.
  [ "$(grep -v '^[[:space:]]*#' "$1/commun.sh" | grep -v '^[[:space:]]*$' | tail -1)" = 'set -u' ] || echo "commun.sh no longer ends with set -u"
  # Frozen VM: lancer.sh reads the kernel journal AFTER the attempt's cursor (placed by commun.sh), never over a
  # time window (29/11: the 1st attempt's freeze, written at the thaw, classed UNKNOWN a 2nd attempt that was really red).
  { grep -v '^[[:space:]]*#' "$1/lancer.sh" | grep -q -- '--after-cursor' && grep -q '^[^#]*--show-cursor.*banc-curseur' "$1/commun.sh" \
    && ! grep -v '^[[:space:]]*#' "$1/lancer.sh" | grep -q 'journalctl[^|]*--since'; } || echo "lancer.sh reads the frozen VM without the cursor of the attempt"
  # Preview VM = WSL's QEMU/KVM, started when needed (29/11: VirtualBox in « snail » mode froze the VM 56 s).
  grep -v '^[[:space:]]*#' "$1/lancer.sh" | grep -q 'vm_demarrer\.sh' || echo "lancer.sh no longer starts the VM through vm_demarrer.sh"
  # 🛑 A `# couvre:` that names NO file never replays its route (30/11: « settings/majs » for
  # updates.rs and updates_piece.rs, route 41 never chosen again). Patterns (*) and `tout` excepted.
  # List read BEFORE `set -f` (otherwise the routes' pattern itself is no longer expanded: blind guard, seen on 30/11).
  ( l=$(sed -n 's/^# couvre: //p' "$1"/[0-9]*.sh | tr ' ' '\n' | sort -u); set -f; for c in $l; do
      case "$c" in tout|*'*'*) ;; *) [ -e "$racine/$c" ] || echo "« # couvre: $c » names no file" ;; esac
    done )
  pieces=$(grep -o 'coquille_[a-z]*::' "$2" | sed 's/coquille_//; s/:://' | grep -vx foundation | sort -u | paste -sd' ')
  awk -v communes="$communes" -v pieces="$pieces" '
    function fin() { if (n == "") return; if (!couvre) print n " without « # couvre: »"
      if (plafond == "" || plafond + 0 > 60) print n ": ceiling « " plafond " » missing or > 60 s" }
    FNR == 1 { fin(); n = FILENAME; sub(/.*\//, "", n); couvre = 0; plafond = "" }
    /^# couvre: ./ { couvre = 1; for (i = 3; i <= NF; i++) vu[$i] = 1 }
    /^# plafond:/ { plafond = $3 }
    /^[^#]*(ydotoold|YDOTOOL_SOCKET=)/ { print n " starts ydotoold or sets YDOTOOL_SOCKET (reserved to preparer.sh and commun.sh)" }
    # Text typed by wtype: the SAME line or the previous one MUST give the keyboard to its window (wait for
    # `activewindow`, or click in it); otherwise the typing leaves before the focus (emoji lost 1 time in 4, 29/11).
    /^[^#]*wtype \047/ && $0 !~ /activewindow|cliquer/ && prec !~ /activewindow|cliquer/ { print n " types without waiting for its window to have the keyboard: " $0 }
    { prec = $0 }
    /^[[:space:]]*[a-z_]+\(\)/ { f = $1; sub(/^[[:space:]]*/, "", f); sub(/\(\).*/, "", f)
      if (index(" " communes " ", " " f " ")) print n " redefines " f "() of commun.sh" }
    END { fin(); k = split(pieces, p, " "); for (i = 1; i <= k; i++) if (!vu["coquille/src/" p[i]]) print "piece " p[i] " covered by no route" }
  ' "$1"/[0-9]*.sh
}
d="$racine/tests/vm"; pr="$racine/coquille/src/pieces.rs"
[ -z "$(parcours_defauts "$d" "$pr")" ] && ok "VM routes: $(ls "$d"/[0-9]*.sh | wc -l) routes, headers, ceilings ≤ 60 s, common helpers, every piece covered" \
  || ko "VM routes: $(parcours_defauts "$d" "$pr" | tr '\n' ';' | head -c 300)"
t=$(mktemp -d); cp "$d"/commun.sh "$d"/lancer.sh "$d"/0[0-2]-*.sh "$t"/; sed -i 's/--after-cursor=[^ ]*/--since -60s/; s/vm_demarrer\.sh/vm_ssh.sh/' "$t/lancer.sh"; sed -i 's/^# plafond: .*/# plafond: 90/' "$t/02-lanceur.sh"; sed -i '/^set -u$/d' "$t/commun.sh"
printf '# couvre: x\n# plafond: 10\nattendre() { :; }\nexport YDOTOOL_SOCKET=/tmp/x\nwtype '"'"'perdu'"'"'\n' > "$t/03-sabotage.sh"
s=$(parcours_defauts "$t" "$pr")
has "$s" 'ceiling' && has "$s" 'redefines attendre' && has "$s" 'piece dashboard covered by no' \
  && has "$s" 'sets YDOTOOL_SOCKET' && has "$s" 'set -u' && has "$s" 'types without waiting' && has "$s" 'without the cursor' && has "$s" 'vm_demarrer' && has "$s" 'couvre: x » names no' && ok "VM routes guard seen red on nine sabotages" || ko "VM routes guard BLIND"; rm -rf "$t"

# 🛑 The bench's VM runs under KVM, never under VirtualBox (no script drives it: « snail » mode, 56 s freezes).
vbox() { grep -l '^[^#]*VBoxManage' "$@" 2>/dev/null | grep -q .; }
# The demarrer step goes through its wrapper (tests/banc/assay/demarrer.sh, guard 101), which calls vm_demarrer.sh.
{ grep -q '^[^#]*accel=kvm' "$racine/coquille/outils/lieux.sh" && grep -q '^[^#]*vm_qemu arch-apercu' "$racine/vm_demarrer.sh" && grep -q '^run sh tests/banc/assay/demarrer\.sh$' "$racine/assay.conf" \
  && grep -q '^[^#]*sh vm_demarrer\.sh' "$racine/tests/banc/assay/demarrer.sh" \
  && ! vbox "$racine"/*.sh "$racine"/tests/*.sh "$racine"/tests/vm/*.sh "$racine"/tests/banc/*.sh "$racine"/tests/banc/assay/*.sh; } \
  && ok "preview VM under KVM (vm_demarrer.sh), no script drives VirtualBox" || ko "preview VM: KVM missing from vm_demarrer.sh, assay.conf without it, or VBoxManage called"
t=$(mktemp); echo 'VBoxManage startvm arch-apercu' > "$t"; vbox "$t" && ok "KVM guard seen red on a sabotage" || ko "KVM guard BLIND"; rm -f "$t"

# A helper of commun.sh writes ONLY variables prefixed `_` (sh has no `local`: `attendre` overwrote the route's
# `m`, seen on 29/11). Only exception: `rouge`, the wanted global counter. awk's `-v x=` do not count.
fuites() { grep -E '^[a-z_]+\(\) *\{' "$1" | sed 's/-v [a-z]*=//g' | grep -oE '[;{ ][a-z][a-z0-9_]*=' | tr -d ';{ =' | grep -vx rouge; }
[ -z "$(fuites "$d/commun.sh")" ] && ok "VM common helpers: no route variable overwritten" || ko "commun.sh writes unprefixed variables: $(fuites "$d/commun.sh" | tr '\n' ' ')"
t=$(mktemp); printf 'attendre() { n=0; sh -c "$1"; }\n' > "$t"
[ "$(fuites "$t")" = n ] && ok "overwritten variables guard seen red on a sabotage" || ko "overwritten variables guard BLIND"; rm -f "$t"

# `attendre` passes its command to `sh -c`, a NEW shell where the script's functions do not exist (`attendre '! f'`
# always true). Paid on 28/11: 3 dictation checks GREEN without checking anything. Function of the script cited in
# the argument of `attendre` = RED; put the command in a STRING (`echap_seul="..."`, `attendre "$echap_seul"`).
attendre_aveugle() { f=$(grep -oE '^[a-z_]+\(\) \{' "$1" | sed 's/().*//' | grep -vx attendre | tr '\n' '|' | sed 's/|$//')
  # String between single quotes: anything but « ' » (it often HOLDS double quotes: `'[ "$(f x)" = 1 ]'`, blind
  # until 01/12, route 49 red without cause); between double quotes: anything but « " ». A CALL = isolated name, never
  # glued to a dash or a colon (« title: fenetre-a » does not call `fenetre`).
  [ -n "$f" ] && grep -nE "attendre +'([^']*[^-:/[:alnum:]_])?($f)([[:space:];|)&\"']|\$)|attendre +\"([^\"]*[^-:/[:alnum:]_])?($f)([[:space:];|)&'\"]|\$)" "$1"; }
# Every route at once, in ONE awk (2026-12-06: the loop above ran ~10 processes per route, 74 routes = the check's
# CPU): for each route, the functions of commun.sh + the route, the SAME pattern as attendre_aveugle, line numbers of
# « commun.sh then the route » as before. Equality with attendre_aveugle proven on a planted route (sabotage below).
aveugles_tous() {   # aveugles_tous <commun.sh> <route>...: « route:line:text » per blind attendre
  _q="'"; _d='"'
  _p="attendre +${_q}([^${_q}]*[^-:/[:alnum:]_])?(@F@)([[:space:];|)&${_d}${_q}]|\$)|attendre +${_d}([^${_d}]*[^-:/[:alnum:]_])?(@F@)([[:space:];|)&${_q}${_d}]|\$)"
  awk -v pat="$_p" '
    function nom(l) { if (match(l, /^[a-z_]+\(\) \{/)) { l = substr(l, 1, RSTART + RLENGTH - 1); sub(/\(\).*/, "", l); return l } return "" }
    function juger(   f, k, n, re, i) { f = ""; for (k in CF) if (k != "attendre") f = f (f == "" ? "" : "|") k
      for (k in RF) if (k != "attendre" && !(k in CF)) f = f (f == "" ? "" : "|") k
      if (f == "") return; re = pat; gsub(/@F@/, f, re); n = 0
      for (i = 1; i <= nc; i++) { n++; if (C[i] ~ re) print route ":" n ":" C[i] }
      for (i = 1; i <= nr; i++) { n++; if (R[i] ~ re) print route ":" n ":" R[i] } }
    FNR == NR { C[++nc] = $0; k = nom($0); if (k != "") CF[k] = 1; next }
    FNR == 1 { if (route != "") juger(); route = FILENAME; sub(/.*\//, "", route); nr = 0; delete RF }
    { R[++nr] = $0; k = nom($0); if (k != "") RF[k] = 1 }
    END { if (route != "") juger() }' "$@"
}
t=$(mktemp); a=$(aveugles_tous "$d/commun.sh" "$d"/[0-9]*.sh)
[ -z "$a" ] && ok "VM routes: no attendre calls a function of the script" || ko "blind attendre (function in sh -c): $a"
# The batch reader finds EXACTLY what attendre_aveugle finds, on a planted route (route function and commun.sh helper).
p=$(mktemp -d); { cat "$d/00-services.sh"; echo "opt() { :; }; attendre '[ \"\$(opt x)\" = 1 ]' && vert x"; echo "attendre \"! couche coquille-barre\""; } > "$p/99-plante.sh"
cat "$d/commun.sh" "$p/99-plante.sh" > "$t"; u=$(attendre_aveugle "$t" | sed 's|^|99-plante.sh:|'); v=$(aveugles_tous "$d/commun.sh" "$d/00-services.sh" "$p/99-plante.sh")
[ -n "$u" ] && [ "$u" = "$v" ] && ok "blind attendre: batch reader equal to the one-route reader on a planted route" \
  || ko "blind attendre: batch reader differs ($(echo "$v" | head -2 | tr '\n' ' ') against $(echo "$u" | head -2 | tr '\n' ' '))"
rm -rf "$p"
cat "$d/commun.sh" "$d/00-services.sh" > "$t"; echo "attendre '! couche coquille-barre' && vert x" >> "$t"
[ -n "$(attendre_aveugle "$t")" ] && ok "blind attendre guard seen red on a sabotage" || ko "attendre guard BLIND"
cat "$d/commun.sh" "$d/00-services.sh" > "$t"; echo "opt() { :; }; attendre '[ \"\$(opt x)\" = 1 ]' && vert x" >> "$t"
[ -n "$(attendre_aveugle "$t")" ] && ok "blind attendre guard seen red on a function AFTER a double quote" || ko "attendre guard BLIND (function after a double quote)"
# The computer's daemon stopped through the door, never killed by a route (29/11: after repeated pkills, no more
# D-Bus activation; exact cause not reproduced): only the simulated phone (`-u 0`) is killed.
tue_kdc() { grep -nE 'pkill[^;|&]*kdeconnectd' "$@" | grep -v ':[[:space:]]*#' | grep -v -- '-u 0 -x kdeconnectd'; }
k=$(tue_kdc "$d"/*.sh)
[ -z "$k" ] && ok "VM routes: the computer's KDE Connect daemon stops through the door, never by pkill" || ko "pkill of the computer's daemon: $k"
echo 'pkill -u "$(id -u)" -x kdeconnectd' > "$t"
[ -n "$(tue_kdc "$t")" ] && ok "KDE Connect pkill guard seen red on a sabotage" || ko "KDE Connect pkill guard BLIND"
# Hyprland 0.57 (Lua config): `hyprctl dispatch exec ...` is the OLD form, refused silently (29/11: pkexec
# never started, route 40 red without visible cause). Starting = `hl.dsp.exec_cmd("...")`.
vieux_exec() { grep -nE 'hyprctl dispatch +exec' "$@" | grep -v ':[[:space:]]*#'; }
v=$(vieux_exec "$d"/*.sh)
[ -z "$v" ] && ok "VM routes: start through hl.dsp.exec_cmd (never the old dispatch exec)" || ko "old « hyprctl dispatch exec » (refused by Hyprland 0.57): $v"
echo 'hyprctl dispatch exec "foot"' > "$t"
[ -n "$(vieux_exec "$t")" ] && ok "old dispatch exec guard seen red on a sabotage" || ko "old dispatch exec guard BLIND"
# `sudo -n cmd > $W/f`: the redirect is done by the USER shell, before sudo; into a root-owned work folder it fails and
# the command never runs (measured 2026-12-05, 70-ikev2: "configuration refused" with an empty output). Redirect
# inside `sudo -n sh -c "…"` or through `sudo -n tee`.
redir_user() { grep -nE '^[^#]*sudo -n [^"|;]*[^2&]>>? *\$[A-Za-z_]' "$@"; }
v=$(redir_user "$d"/*.sh)
[ -z "$v" ] && ok "VM routes: a root command's output is redirected by root" || ko "sudo command redirected by the user shell (fails on a root-owned folder): $v"
echo 'sudo -n swanctl --load-all > $W/load.out 2>&1' > "$t"
[ -n "$(redir_user "$t")" ] && ok "user-shell redirect guard seen red on a sabotage" || ko "user-shell redirect guard BLIND"
# A bare wl-copy in a route keeps the SSH output open (it stays to serve the selection): the route ends only at
# its cut (05/12, 04: 30 s lost). Clipboard text = `copier_texte` of commun.sh.
wl_nu() { grep -nE '(^|[;&|{(]|then|do)[[:space:]]*wl-copy([[:space:]]|$)' "$@" | grep -v ':[[:space:]]*#'; }
v=$(wl_nu "$d"/[0-9]*.sh)
[ -z "$v" ] && ok "VM routes: clipboard text through copier_texte (SSH session never held)" || ko "bare wl-copy in a route (holds the SSH session until the cut): $v"
echo "ouvrir notifications fermer-tout; wl-copy 'avant'" > "$t"
[ -n "$(wl_nu "$t")" ] && ok "bare wl-copy guard seen red on a sabotage" || ko "bare wl-copy guard BLIND"
# lancer.sh GLUES commun.sh in front of each route (text sent through SSH, no file beside it): a route that
# loads it itself fails in the VM (« ./commun.sh: no such file », 8 routes on 30/11, noise at each attempt).
charge_commun() { grep -nE '^[^#]*\. .*commun\.sh' "$@"; }
v=$(charge_commun "$d"/[0-9]*.sh)
[ -z "$v" ] && ok "VM routes: commun.sh given by lancer.sh, never loaded by the route" || ko "route that loads commun.sh (already glued by lancer.sh): $v"
echo '. "$(dirname "$0")/commun.sh"' > "$t"
[ -n "$(charge_commun "$t")" ] && ok "loaded commun.sh guard seen red on a sabotage" || ko "loaded commun.sh guard BLIND"
# Bench SSH in the `background` class (02/12): otherwise logind elects the SSH as the display and the password agent follows it.
ssh_fond() { grep -q '^[^#]*XDG_SESSION_CLASS DEFAULT=background' "$1" && grep -q '^[^#]*conffile=\$_pam.*/etc/pam.d/sshd' "$1" \
  && grep -q '^[^#]*ROUGE  preparation: bench SSH in class user' "$1"; }
ssh_fond "$racine/tests/vm/preparer.sh" && ok "preparation: bench SSH in the background class, named refusal otherwise" \
  || ko "preparation: the bench SSH is no longer placed in the background class (tests/vm/preparer.sh)"
grep -v 'XDG_SESSION_CLASS' "$racine/tests/vm/preparer.sh" > "$t"
ssh_fond "$t" && ko "background-class SSH guard BLIND" || ok "background-class SSH guard seen red on a sabotage"
rm -f "$t"
# Active terminal = tty1 (03/12): a route left on tty2 (greetd --vt 2) prevents any tty1 session from activating,
# Hyprland crashes in a loop. preparer.sh puts it back before each series (named refusal); a route that opens a `--vt`
# MUST check its return to tty1.
vt_rendu() {   # vt_rendu <preparer.sh> <routes folder>: one defect per line
  grep -q '^[^#]*chvt 1' "$1" && grep -q '^[^#]*ROUGE  preparation: active terminal' "$1" || echo "preparer.sh no longer puts tty1 back"
  for p in "$2"/[0-9]*.sh; do
    grep -q '^[^#]*--vt ' "$p" || continue
    grep -q '^[^#]*tty0/active' "$p" || echo "$(basename "$p") opens a --vt without checking the return to tty1"
  done
}
d=$(vt_rendu "$racine/tests/vm/preparer.sh" "$racine/tests/vm")
[ -z "$d" ] && ok "active terminal: tty1 put back by the preparation, return checked by every --vt route" || ko "active terminal: $d"
s=$(mktemp -d); grep -v 'tty0/active' "$racine/tests/vm/51-connexion.sh" > "$s/51-connexion.sh"
grep -v 'ROUGE  preparation: active terminal' "$racine/tests/vm/preparer.sh" > "$s/p"
d=$(vt_rendu "$s/p" "$s")
case "$d" in *"no longer puts tty1 back"*"51-connexion.sh opens"*) ok "active terminal guard seen red on its two sabotages" ;; *) ko "active terminal guard BLIND: « $d »" ;; esac
rm -rf "$s"
# PROCESSOR PER PROCESS (03/12): each route MUST end with its « CPU » line (reading before, summary after, in the
# same SSH command), otherwise a slow route becomes a number without cause again.
cpu_nomme() {   # cpu_nomme <lancer.sh> <commun.sh>: empty = compliant
  grep -q '_cpu0=\\$(cpu_releve)' "$1" || echo "lancer.sh no longer reads the processor before the route"
  grep -q 'cpu_bilan \\"\\$_cpu0\\" \$1' "$1" || echo "lancer.sh no longer sums up the processor after the route"
  grep -q '^cpu_releve()' "$2" && grep -q '^cpu_bilan()' "$2" || echo "commun.sh no longer has cpu_releve and cpu_bilan"
}
d=$(cpu_nomme "$racine/tests/vm/lancer.sh" "$racine/tests/vm/commun.sh")
[ -z "$d" ] && ok "processor per process read at each route (CPU line)" || ko "$d"
s=$(mktemp); grep -v '_cpu0=' "$racine/tests/vm/lancer.sh" > "$s"
case "$(cpu_nomme "$s" "$racine/tests/vm/commun.sh")" in *"no longer reads"*) ok "processor reading guard seen red on a sabotage" ;; *) ko "processor reading guard BLIND" ;; esac
rm -f "$s"
# GESTURES COPIED IN ONE LINE (05/12, under jscpd's threshold: guard 90): trial NetworkManager = `nm_essai`/`nm_fin`,
# wallpaper link noted then put back = `fond_garde`/`fond_rendu`, one MCP session = `mcp_un`, Settings window still
# absent = `sans_fenetre` (08/12, routes 73 and 85).
# ONE grep per pattern over all the routes, commun.sh excluded.
copies_ligne() {   # copies_ligne <routes folder>: one defect per line
  grep -l '^[^#]*unmanaged-devices=' "$1"/[0-9]*.sh 2>/dev/null | sed 's|.*/||; s/$/ writes the NetworkManager conf: nm_essai/'
  grep -l '^[^#]*ln -sfn "\$avant"' "$1"/[0-9]*.sh 2>/dev/null | sed 's|.*/||; s/$/ puts the wallpaper link back by hand: fond_garde, fond_rendu/'
  grep -lE '^[[:space:]]*(mcp_un|sans_fenetre)\(\)' "$1"/[0-9]*.sh 2>/dev/null | sed 's|.*/||; s/$/ redefines a helper of commun.sh (mcp_un, sans_fenetre)/'
  for a in nm_essai nm_fin fond_garde fond_rendu mcp_un sans_fenetre; do grep -q "^$a()" "$1/commun.sh" || echo "commun.sh no longer has $a"; done
}
d=$(copies_ligne "$racine/tests/vm")
[ -z "$d" ] && ok "trial NetworkManager and wallpaper link: commun.sh helpers only" || ko "copied gesture: $d"
s=$(mktemp -d); grep -v '^fond_garde()' "$racine/tests/vm/commun.sh" > "$s/commun.sh"
printf '[ -n "$avant" ] && ln -sfn "$avant" "$retenu"\nprintf "[keyfile]\\nunmanaged-devices=except:interface-name:wlan0\\n"\nmcp_un() { coquille ordi mcp; }\n' > "$s/99-essai.sh"
case "$(copies_ligne "$s")" in *"nm_essai"*"fond_garde"*"helper of commun.sh"*"no longer has fond_garde"*) ok "copied gestures guard seen red on its four sabotages" ;; *) ko "copied gestures guard BLIND" ;; esac
rm -rf "$s"

# 🛑 A route is a file `<number>-<name>.sh`, WHATEVER the number of digits (paid on 23/12/2026: 100-claviers and
# 101-navigateur never played, the bench GREEN, because assay.conf, the launcher and twelve checks only knew two digits).
# ① the bench's own pattern takes every route of the folder ② no script counts the digits of a route.
non_choisis() {   # non_choisis <assay.conf> <tests/vm folder>
  _m=$(awk '$1 == "step" { s = $2 } s == "vm" && $1 == "tests" { print $2 }' "$1"); _v=0
  for _f in "$2"/[0-9]*.sh; do _v=$((_v + 1)); case "tests/vm/${_f##*/}" in $_m) ;; *) echo "${_f##*/} never chosen by « $_m »" ;; esac; done
  [ "$_v" -gt 100 ] || echo "only $_v routes read"
}
_c='[0-9]'; deux="$_c$_c-"; _q='?'; joker="vm/$_q$_q-"
chiffres_comptes() { grep -rnF -e "$deux" -e "$joker" "$@" | grep -v ':[[:space:]]*#' | cut -c1-120; }
f=$(non_choisis "$racine/assay.conf" "$racine/tests/vm"; chiffres_comptes "$racine/assay.conf" "$racine/tests" --include='*.sh' --include='*.conf' --include='*.awk')
[ -z "$f" ] && ok "every route is chosen by the bench, whatever its number of digits" || ko "routes left out in silence: $(echo "$f" | tr '\n' ';')"
t=$(mktemp -d); sed "s|^tests tests/vm/.*|tests tests/$joker*.sh|" "$racine/assay.conf" > "$t/assay.conf"
printf 'ls %s*.sh\n' "$deux" > "$t/x.sh"
s=$(non_choisis "$t/assay.conf" "$racine/tests/vm"; chiffres_comptes "$t/x.sh" /dev/null)
has "$s" '100-claviers.sh never chosen' && has "$s" "x.sh:1:" && ok "left-out routes guard seen red on its two sabotages" || ko "left-out routes guard BLIND: $s"
rm -rf "$t"
exit $rouge
