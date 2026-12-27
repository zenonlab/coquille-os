# LOCAL COPY OF THE REPOSITORY: THE MOST RECENT WINS (02/12/2026). coquille/depot-local.sh refreshes the copy pacman reads
# from D: (Windows, read-only); the installed OS ALSO publishes into this copy. D: must replace it only if it
# carries a MORE RECENT package, otherwise a publication made under Linux would be overwritten at boot (downgrade).
# Run for real on throwaway folders: older D: ⇒ copy kept; more recent D: ⇒ copied (links
# redone, folder 2775); D: missing ⇒ copy kept.
# couvre: coquille/depot-local.sh vm_copier_theme.sh
# sabotage: version comparison removed (older D: overwrites the copy)
# sabotage: compared on the coquille alone (newer tools package never copied)
# sabotage: the bench VM given the coquille's packages only (the database names tools it cannot see)
. "$(dirname "$0")/commun.sh"
command -v vercmp >/dev/null || { ko "vercmp missing (pacman package): local copy not judged"; exit $rouge; }
depot_de() {   # depot_de <folder> <version>: fake repository (real files only, as on D:)
  mkdir -p "$1"; : > "$1/coquille-0.1.0.$2-1-x86_64.pkg.tar.zst"; : > "$1/coquille-0.1.0.$2-1-x86_64.pkg.tar.zst.sig"
  echo "$2" > "$1/coquille.db.tar.zst"; : > "$1/coquille.db.tar.zst.sig"; : > "$1/coquille.files.tar.zst"; : > "$1/coquille.files.tar.zst.sig"
}
juger() {   # juger <depot-local.sh>: shows each defect
  # cmp = diffutils, missing from the base group and from a new WSL Arch (« cmp: command not found », fake PC of 02/12).
  grep -vE '^[[:space:]]*#' "$1" | grep -qE '(^|[^a-z_])cmp( |$)' && echo "cmp used (diffutils missing from the installed system)"
  t=$(mktemp -d)
  depot_de "$t/d" r10; depot_de "$t/local" r12
  sh "$1" "$t/d" "$t/local" >/dev/null 2>&1
  [ "$(cat "$t/local/coquille.db.tar.zst" 2>/dev/null)" = r12 ] || echo "older D: (r10) overwrote the local copy (r12)"
  rm -rf "$t/d"; depot_de "$t/d" r14; chmod 755 "$t/d"/*   # D: seen under Linux: everything executable (NTFS)
  sh "$1" "$t/d" "$t/local" >/dev/null 2>&1
  [ "$(stat -c %a "$t/local/coquille-0.1.0.r14-1-x86_64.pkg.tar.zst" 2>/dev/null)" = 644 ] || echo "package copied executable (NTFS permissions kept)"
  [ "$(cat "$t/local/coquille.db.tar.zst" 2>/dev/null)" = r14 ] || echo "more recent D: (r14) not copied"
  [ -L "$t/local/coquille.db" ] || echo "lien coquille.db non refait"
  [ "$(stat -c %a "$t/local" 2>/dev/null)" = 2775 ] || echo "local copy without group permissions (2775): publication from the OS impossible"
  # A newer TOOLS package beside an unchanged coquille is newer (20/12/2026: judged on the coquille alone, never copied).
  : > "$t/d/zenonlab-outils-0.r5.100-1-x86_64.pkg.tar.zst"; : > "$t/d/zenonlab-outils-0.r5.100-1-x86_64.pkg.tar.zst.sig"; echo o5 > "$t/d/coquille.db.tar.zst"
  sh "$1" "$t/d" "$t/local" >/dev/null 2>&1
  [ -f "$t/local/zenonlab-outils-0.r5.100-1-x86_64.pkg.tar.zst" ] && [ "$(cat "$t/local/coquille.db.tar.zst" 2>/dev/null)" = o5 ] || echo "newer tools package on D: (coquille unchanged) not copied"
  sh "$1" "$t/d" "$t/local" 2>&1 | grep -q '^local copy up to date$' || echo "same repository on both sides: « up to date » not said (comparison broken)"
  sh "$1" "$t/absent" "$t/local" >/dev/null 2>&1
  [ "$(cat "$t/local/coquille.db.tar.zst" 2>/dev/null)" = o5 ] || echo "missing D: touched the local copy"
  rm -rf "$t"
}
s="$racine/coquille/depot-local.sh"
# The real script and its 3 sabotages are judged AT ONCE (each in its own throwaway folders): 16 runs of
# depot-local.sh one after the other made this the slowest check (1.6 s, 13/12). `wait` = the shell knows when each ends.
w=$(mktemp -d)
sed '/vercmp/,/^fi$/d' "$s" > "$w/s1"; sed 's/install -m 0644 /cp /g' "$s" > "$w/s2"; sed 's/^if meme /if cmp -s /' "$s" > "$w/s3"
sed 's/^for nom in .*; do$/for nom in coquille; do/' "$s" > "$w/s4"
juger "$s" > "$w/v0" & juger "$w/s1" > "$w/v1" & juger "$w/s2" > "$w/v2" & juger "$w/s3" > "$w/v3" & juger "$w/s4" > "$w/v4" &
wait
[ -s "$w/v0" ] && ko "local copy of the repository: $(tr '\n' ';' < "$w/v0")" || ok "local copy of the repository: the most recent wins, missing D: without effect"
[ -s "$w/v1" ] && ok "local copy guard seen red on a removed comparison" || ko "local copy guard BLIND"
[ -s "$w/v2" ] && ok "local copy guard seen red on a copy that keeps D:'s permissions" || ko "permissions guard BLIND"
[ -s "$w/v3" ] && ok "local copy guard seen red on a return to cmp" || ko "cmp guard BLIND"
grep -q 'tools package' "$w/v4" && ok "local copy guard seen red on a comparison of the coquille alone" || ko "per-name guard BLIND"
# What the bench VM is given of the repository: the line of vm_copier_theme.sh EXECUTED on a fake one, every package in it.
donne() {   # donne <vm_copier_theme.sh>: the packages missing from the VM's copy
  mkdir -p "$w/p"; for x in coquille-0.1-1 zenonlab-outils-0.r5-1; do : > "$w/p/$x-x86_64.pkg.tar.zst"; : > "$w/p/$x-x86_64.pkg.tar.zst.sig"; done
  : > "$w/p/coquille.db.tar.zst"; : > "$w/p/coquille.files.tar.zst"
  { echo "DEPOT_PAQUETS=$w/p; c=$w"; grep '^ *(cd "$DEPOT_PAQUETS" && tar ' "$1"; } > "$w/donne.sh"; sh "$w/donne.sh" 2>&1 | tar -tf - > "$w/liste" 2>&1
  for x in "$w"/p/*; do grep -qE "^depot/(\./)?${x##*/}\$" "$w/liste" || echo "${x##*/}"; done; }
g=$(donne "$racine/vm_copier_theme.sh"); [ -z "$g" ] && ok "the bench VM is given the whole repository" || ko "the bench VM is not given: $(echo "$g" | tr '\n' ' ')"
sed 's# \./\*\.pkg# coquille-*.pkg#' "$racine/vm_copier_theme.sh" > "$w/s5"
has "$(donne "$w/s5")" zenonlab-outils && ok "whole repository guard seen red on the coquille's packages alone" || ko "whole repository guard BLIND"
rm -rf "$w"
exit $rouge
