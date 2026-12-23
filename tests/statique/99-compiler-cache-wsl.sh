# BUILD: WSL's file cache is emptied BEFORE any refusal or any cut on the commit (04/12/2026,
# measured: 2 builds cut at 2,971 MB, including 2.7 GB of WSL cache; emptied ⇒ 4,892 MB). Since 06/12/2026 the
# build goes through forge: its `make-room` (forge.conf) runs BEFORE the start refusal AND before any
# cut (forge contract F12, tested in Desktop/forge), so its FIRST command MUST be outils/rendre-cache.sh, which
# MUST hand the memory back through lieux.sh's rendre_memoire_hote: under WSL drop the cache (drop_caches = 1,
# cache only) and compact (800 MB kept otherwise), before the bench VM; on the native OS a success that does nothing.
# couvre: forge.conf coquille/outils/rendre-cache.sh coquille/outils/lieux.sh coquille/outils/compiler.ps1
# A heavy start (lancer_par_porte) drops that cache ONLY when it is big: alleger_memoire_hote is RUN on fake memory
# readings (23/12/2026: every VM copy emptied it, QEMU and the VM's disk read cold for each route).
# WSL's own limit is seen by no door: place_hote is RUN too, the idle build zone given back only when the job does not fit.
# sabotage: zone kept when the job does not fit ; zone given back for nothing ; a start that always empties ; a start that never does ; emptying removed from make-room ; emptying after the VM ; drop removed ; compaction removed ; door not called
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
# depart <lieux.sh>: the drop decision of a heavy start, RUN. Shared memory (a tmpfs) is never cache. Empty if compliant.
depart() {
  _m=$(mktemp -d); awk '/^alleger_memoire_hote\(\) \{/,/^\}/' "$1" > "$_m/f"
  vide() { printf 'MemTotal: 16000 kB\nBuffers: 100 kB\nCached: %s kB\nShmem: 5000 kB\n' "$1" > "$_m/i"
    ( MEMINFO=$_m/i; rendre_memoire_hote() { echo dropped-9k; }; . "$_m/f"; alleger_memoire_hote ); }
  [ -z "$(vide 5800)" ] || echo "a heavy start empties a small cache (QEMU and the VM disk read cold for each copy)"
  has "$(vide 6000)" 'dropped-9k' || echo "a heavy start keeps a big cache (Windows does not get its memory back)"
  appelle "$1" 'alleger_memoire_hote 2>' || echo "lancer_par_porte does not go through alleger_memoire_hote"
  rm -rf "$_m"
}
# place <lieux.sh>: the room made inside WSL before a heavy start, RUN on fake readings. Empty if compliant.
place() {
  _p=$(mktemp -d); mkdir -p "$_p/coquille/outils"; echo 'echo "$1 $BIBLIOTHEQUES zone-7q"' > "$_p/coquille/outils/chantier.sh"
  awk '/^place_hote\(\) \{/,/^\}/' "$1" > "$_p/f"; echo 'MemAvailable: 5120000 kB' > "$_p/i"
  demande() ( ATELIER=$1; MEMINFO=$_p/i; ARBRE_COMPILE=$_p; BIBLIOTHEQUES_MACHINE=/d; unset BIBLIOTHEQUES; . "$_p/f"; place_hote "$2" )
  has "$(demande wsl 5001)" 'rendre /d zone-7q' || echo "a job that does not fit in WSL starts beside an idle build zone (killed by the kernel)"
  [ -z "$(demande wsl 5000)" ] || echo "the build zone is given back though the job fits"
  [ -z "$(demande natif 9000)" ] || echo "native: the zone is the door's lease, never given back beside it"
  appelle "$1" 'place_hote "[$]_lpp_max"' || echo "lancer_par_porte does not make room inside WSL"
  rm -rf "$_p"
}
f="$racine/forge.conf"; r="$racine/coquille/outils/rendre-cache.sh"; l="$racine/coquille/outils/lieux.sh"
d=$(juge "$f" "$r" "$l")
[ -z "$d" ] && ok "build: WSL cache emptied first by forge's make-room, before refusal and cut" || ko "build: $(echo "$d" | tr '\n' ';')"
d=$(depart "$l")
[ -z "$d" ] && ok "heavy start: WSL's cache dropped only when it is big" || ko "heavy start: $(echo "$d" | tr '\n' ';')"
d=$(place "$l")
[ -z "$d" ] && ok "heavy start: an idle build zone leaves WSL when the job does not fit beside it" || ko "heavy start: $(echo "$d" | tr '\n' ';')"
t=$(mktemp -d)
sed 's/^place_hote() {$/&\n  return 0/' "$l" > "$t/i.sh"; sed 's|/ 1024 < m)|< 0)|' "$l" > "$t/j.sh"; sed 's|exit !(.2 / 1024 < m)|exit 0|' "$l" > "$t/k.sh"
[ -n "$(place "$t/i.sh")" ] && [ -n "$(place "$t/j.sh")" ] && ok "guard seen red on a zone kept when the job does not fit" || ko "guard BLIND to a zone kept"
[ -n "$(place "$t/k.sh")" ] && ok "guard seen red on a zone given back for nothing" || ko "guard BLIND to a zone given back for nothing"
sed 's/ || return 0$/ || true/' "$l" > "$t/g.sh"; sed 's/ || return 0$/; return 0/' "$l" > "$t/h.sh"
[ -n "$(depart "$t/g.sh")" ] && ok "guard seen red on a start that always empties" || ko "guard BLIND to a drop at each start"
[ -n "$(depart "$t/h.sh")" ] && ok "guard seen red on a start that never empties" || ko "guard BLIND to a cache never given back"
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
