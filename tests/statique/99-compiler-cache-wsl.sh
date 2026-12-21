# BUILD: WSL's file cache is emptied BEFORE any refusal or any cut on the commit (04/12/2026,
# measured: 2 builds cut at 2,971 MB, including 2.7 GB of WSL cache; emptied ⇒ 4,892 MB). Since 06/12/2026 the
# build goes through forge: its `make-room` (forge.conf) runs BEFORE the start refusal AND before any
# cut (forge contract F12, tested in Desktop/forge), so its FIRST command MUST be outils/rendre-cache.sh, which
# MUST hand the memory back through lieux.sh's rendre_memoire_hote: under WSL drop the cache (drop_caches = 1,
# cache only) and compact (800 MB kept otherwise), before the bench VM; on the native OS a success that does nothing.
# couvre: forge.conf coquille/outils/rendre-cache.sh coquille/outils/lieux.sh coquille/outils/compiler.ps1
# sabotage: emptying removed from make-room ; emptying after the VM ; drop removed ; compaction removed ; door not called
. "$(dirname "$0")/commun.sh"
juge() {   # juge <forge.conf> <rendre-cache.sh> <lieux.sh>: empty if compliant
  m=$(grep -v '^[[:space:]]*#' "$1" | sed -n 's/^make-room[[:space:]]\{1,\}//p')
  premiere=$(echo "$m" | cut -d';' -f1)
  echo "$premiere" | grep -q 'sh outils/rendre-cache\.sh' || echo "make-room does not start with outils/rendre-cache.sh (WSL cache emptied before the VM, the refusal and the cut)"
  grep -v '^[[:space:]]*#' "$2" | grep -qx 'rendre_memoire_hote' || echo "rendre-cache.sh does not call lieux.sh's rendre_memoire_hote"
  # The WSL branch (the first definition) drops and compacts; the native one does nothing.
  h=$(grep -v '^[[:space:]]*#' "$3" | grep 'rendre_memoire_hote()' | head -1)
  has "$h" 'echo 1 > /proc/sys/vm/drop_caches' || echo "WSL cache emptying missing"
  has "$h" 'echo 1 > /proc/sys/vm/compact_memory' || echo "WSL memory compaction missing (800 MB kept)"
}
f="$racine/forge.conf"; r="$racine/coquille/outils/rendre-cache.sh"; l="$racine/coquille/outils/lieux.sh"
d=$(juge "$f" "$r" "$l")
[ -z "$d" ] && ok "build: WSL cache emptied first by forge's make-room, before refusal and cut" || ko "build: $(echo "$d" | tr '\n' ';')"
t=$(mktemp -d)
sed 's|{linux} sh outils/rendre-cache.sh ; ||' "$f" > "$t/a.conf"
sed 's|^make-room \(.*\) ; \(.*\)$|make-room \2 ; \1|' "$f" > "$t/b.conf"
sed 's|echo 1 > /proc/sys/vm/drop_caches && ||' "$l" > "$t/c.sh"; sed 's| && echo 1 > /proc/sys/vm/compact_memory||' "$l" > "$t/d.sh"
grep -v '^rendre_memoire_hote$' "$r" > "$t/e.sh"
[ -n "$(juge "$t/a.conf" "$r" "$l")" ] && ok "guard seen red without emptying in make-room" || ko "guard BLIND to make-room without emptying"
[ -n "$(juge "$t/b.conf" "$r" "$l")" ] && ok "guard seen red with the emptying after the VM" || ko "guard BLIND to the order"
[ -n "$(juge "$f" "$r" "$t/c.sh")" ] && ok "guard seen red without drop_caches" || ko "guard BLIND to the drop"
[ -n "$(juge "$f" "$r" "$t/d.sh")" ] && ok "guard seen red without compaction" || ko "guard BLIND to the compaction"
[ -n "$(juge "$f" "$t/e.sh" "$l")" ] && ok "guard seen red when rendre-cache.sh skips the door" || ko "guard BLIND to the door"
rm -rf "$t"
exit $rouge
