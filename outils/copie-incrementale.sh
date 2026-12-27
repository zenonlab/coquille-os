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
  _r=0; rsync "$@" || _r=$?
  [ "$_r" = 24 ] || return "$_r"
  echo "  (files removed by Windows during the copy: nothing left to bring)"
}
copier() {
  _de=$1; _vers=$2; shift 2
  command -v rsync >/dev/null || { echo "REFUSED: rsync missing (paquets.txt: rsync)"; return 2; }
  (cd "$_de" && synchro -aR "$@" "$_vers/")
}
