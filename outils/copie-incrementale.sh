# INCREMENTAL COPY of the replication (read by outils/repliquer.sh; 02/12/2026, a-faire: « repliquer.sh replayed = ALL
# copied again, ~15 min in the VM through 9p »). Usage: copier <source folder> <target folder> [--exclude=… …] <relative paths…>
# rsync -aR: paths kept relative to the source, dates and permissions kept; an unchanged file (size + date) is
# NEITHER read again NOR rewritten. 🛑 Exclusions = those of tar, same patterns: a pattern with « / » aims at the path from the source
# (`.claude/projects`), without « / » it aims at any name (`node_modules`). 🛑 NEVER --delete: a file created on the Linux side
# (venv, local config) does not disappear, as with tar. Guard: tests/statique/66-repliquer-chemins.sh (2nd pass = 0).
# 🛑 Windows LIVES while it is read: a file its programs remove between the list and the copy is not a failure, it no longer
# exists (rsync(1): code 24; 27/12/2026: four state files gone, the whole environment stopped there). Any other code
# still stops. Every rsync of the replication goes through `synchro`.
synchro() {   # synchro <arguments of rsync...>
  _dit=$(mktemp); _r=0; rsync "$@" 2> "$_dit" || _r=$?
  cat "$_dit" >&2
  # 🛑 Code 23 = « some did not go » and the REST is copied (30/12/2026, real PC: three Windows junctions the kernel's NTFS
  # driver cannot read, and everything after them, Claude Code included, never came). What Windows' side cannot READ is
  # named and left; a line of our own side (receiver, generator: disk full, rights) still stops.
  if [ "$_r" = 23 ] && grep -q '^rsync: \[sender\]' "$_dit" && ! grep -qE '^rsync: \[(receiver|generator)\]' "$_dit"; then
    echo "  LEFT ON WINDOWS, unreadable from here: $(grep -c '^rsync: \[sender\]' "$_dit") (named above); the rest is copied"; _r=0
  fi
  rm -f "$_dit"
  [ "$_r" = 24 ] || return "$_r"
  echo "  (files removed by Windows during the copy: nothing left to bring)"
}
copier() {
  _de=$1; _vers=$2; shift 2
  command -v rsync >/dev/null || { echo "REFUSED: rsync missing (paquets.txt: rsync)"; return 2; }
  (cd "$_de" && synchro -aR "$@" "$_vers/")
}
