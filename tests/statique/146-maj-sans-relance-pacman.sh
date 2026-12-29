#!/bin/sh
# NEVER RESTART THE COQUILLE FROM A PACKAGE TRANSACTION (13/12/2026). pacman started from Settings runs INSIDE
# coquille.service's cgroup: a restart there (post_upgrade, a pacman hook) kills pacman mid-transaction
# (KillMode=mixed). The coquille restarts ITSELF once alone in its service (core.rs, doc coquille-maj-en-direct.md).
# Refused in coquille.install and in every pacman hook text (`Exec = …`, written by a script): restart/stop/kill of coquille,
# pkill/killall coquille.
# couvre: coquille/coquille.install *.sh coquille/marque-version.hook
# sabotage: a `systemctl --user restart coquille.service` in post_upgrade ; a `pkill -x coquille` in a pacman hook
. "$(dirname "$0")/commun.sh"
fautes() {   # fautes <files...>: forbidden restarts, one per line
  LC_ALL=C awk '/^[[:space:]]*#/ { next }
    FILENAME !~ /\.install$/ && !/Exec[[:space:]]*=/ { next }
    /systemctl[^#]*(restart|stop|kill|try-restart|reload-or-restart)[^#]*coquille(\.service)?([^-.[:alnum:]]|$)/ ||
    /(pkill|killall)[^#]*coquille([^-.[:alnum:]]|$)/ { print FILENAME ":" FNR ": " $0 }' "$@"
}
# tests/statique is left out: a guard's sabotage writes the very text it refuses (this file's own, seen 13/12).
fichiers=$(cd "$racine" && git ls-files coquille/coquille.install '*.sh' '*.hook' ':!tests/statique' | sed "s|^|$racine/|")
d=$(fautes $fichiers)
[ -z "$d" ] && ok "no restart of the coquille from a package transaction" || ko "restart from pacman: $(echo "$d" | tr '\n' ';')"
t=$(mktemp -d)
cp "$racine/coquille/coquille.install" "$t/a.install"; printf 'post_upgrade() {\n  systemctl --user restart coquille.service\n}\n' >> "$t/a.install"
[ -n "$(fautes "$t/a.install")" ] && ok "seen red: restart in post_upgrade" || ko "guard BLIND: restart in post_upgrade"
printf '[Action]\nExec = /usr/bin/pkill -x coquille\n' > "$t/b.hook"
[ -n "$(fautes "$t/b.hook")" ] && ok "seen red: pkill in a pacman hook" || ko "guard BLIND: pkill in a pacman hook"
printf '[Action]\nExec = /usr/bin/systemctl restart coquille-depot.service\n' > "$t/c.hook"
[ -z "$(fautes "$t/c.hook")" ] && ok "a neighbour service is not the coquille" || ko "false red: neighbour service"
rm -rf "$t"
exit $rouge
