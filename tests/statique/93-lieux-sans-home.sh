# LIEUX.SH LOADABLE WITHOUT HOME (03/12/2026, paid: fake PC bench started by a systemd service, « HOME : variable
# sans liaison » in coquille/outils/lieux.sh under `set -u`, node tools never installed). Played for real: the
# « installed system » branch (outside WSL) loaded without HOME, under set -u, must give an absolute PAQUETS and key.
# 07/12/2026, paid AGAIN (statique RED: tests/statique/commun.sh read a bare $HOME, every check died in the detached
# bench): the CLASS is closed, not the file. What a systemd unit runs (the bench, its checks, the workshop scripts)
# never reads a bare $HOME: `${HOME:-$(getent passwd "$(id -u)" | cut -d: -f6)}`, or XDG first then that.
# couvre: coquille/outils tests/statique/commun.sh tests/verifier.sh tests/banc.sh tests/banc tests/banc/assay
# sabotage: bare $HOME put back into the installed system's branch ; bare $HOME put back into commun.sh
. "$(dirname "$0")/commun.sh"
charge() {   # charge <lieux.sh>: empty = compliant
  t=$(mktemp); sed 's|grep -qi microsoft /proc/version 2>/dev/null|false|' "$1" > "$t"
  r=$(env -u HOME -u XDG_CACHE_HOME sh -uc ". '$t' && echo \"\$PAQUETS|\$(cle_depot)\"" 2>&1); rm -f "$t"
  case "$r" in /*"|"/*) ;; *) echo "lieux.sh does not load without HOME: $r" ;; esac
}
c=$(charge "$racine/coquille/outils/lieux.sh")
[ -z "$c" ] && ok "lieux.sh loads without HOME (systemd service), absolute paths" || ko "$c"
t=$(mktemp -d); sed 's|\$_maison/.cache|$HOME/.cache|' "$racine/coquille/outils/lieux.sh" > "$t/l"
s=$(charge "$t/l"); rm -rf "$t"
case "$s" in *"without HOME"*) ok "lieux.sh without HOME guard seen red on its sabotage" ;; *) ko "lieux.sh without HOME guard BLIND: « $s »" ;; esac
nus() {   # nus <files...>: every non-comment line reading a bare $HOME (not `${HOME:-`)
  awk '!/^[[:space:]]*#/ { l = $0; gsub(/\$\{HOME:-/, "", l); if (l ~ /\$HOME([^A-Za-z0-9_]|$)|\$\{HOME\}/) print FILENAME ":" FNR }' "$@" | sed "s|$racine/||"
}
n=$(nus "$racine"/coquille/outils/*.sh "$racine/tests/statique/commun.sh" "$racine/tests/verifier.sh" "$racine/tests/banc.sh" "$racine"/tests/banc/*.sh "$racine"/tests/banc/assay/*.sh)
[ -z "$n" ] && ok "no bare \$HOME in what the detached bench runs" || ko "bare \$HOME where a systemd unit has none: $(echo "$n" | tr '\n' ' ')"
t=$(mktemp -d); sed 's|^MEMO=.*|MEMO=${MEMO:-$HOME/.cache/memo}|' "$racine/tests/statique/commun.sh" > "$t/commun.sh"
[ -n "$(nus "$t/commun.sh")" ] && ok "bare \$HOME guard seen red on commun.sh" || ko "bare \$HOME guard BLIND on commun.sh"; rm -rf "$t"
exit $rouge
