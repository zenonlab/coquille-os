# WORKSHOP ZONE: ONE SINGLE MOUNT (02/12/2026). Measured under WSL: a `wsl -u root` shell and the systemd units (bench)
# live in two mount namespaces; / is « private » there, /run « shared » (same group, mount seen from both sides).
# Zone under /mnt = the same ext4 file mounted TWICE (loop0 on the systemd side, loop1 on the shell side, seen at the same time):
# guaranteed corruption. The mount point lives in lieux.sh ONLY (ZONE), under /run; no script hard-codes it.
# couvre: coquille/outils/lieux.sh coquille/outils/chantier.sh coquille/outils/compiler.sh tests/banc/carte.sh vm_coquille.sh
# sabotage: ZONE put back under /mnt ; zone path copied hard-coded into a script
. "$(dirname "$0")/commun.sh"
juger() {   # juger <lieux.sh> <files…>: shows each defect
  l=$1; shift
  z=$(sed -n 's/^ZONE=//p' "$l")
  case "$z" in /run/?*) ;; *) echo "lieux.sh's ZONE outside /run ($z): mounted once per mount namespace" ;; esac
  for f in "$@"; do
    grep -vE '^[[:space:]]*#' "$f" | grep -qE '/(mnt|run)/chantier-coquille([/"'"'"' ]|$)' && echo "zone path hard-coded in $f (lieux.sh ZONE only)"
  done
}
fichiers="$racine/coquille/outils/chantier.sh $racine/coquille/outils/compiler.sh $racine/tests/banc/carte.sh $racine/vm_coquille.sh"
d=$(juger "$racine/coquille/outils/lieux.sh" $fichiers)
[ -z "$d" ] && ok "workshop zone: one single mount, under /run, written in lieux.sh only" || ko "workshop zone: $(echo "$d" | tr '\n' ';')"
t=$(mktemp -d)
sed 's#^ZONE=.*#ZONE=/mnt/chantier-coquille#' "$racine/coquille/outils/lieux.sh" > "$t/lieux.sh"
sed 's#^bin=\$ZONE/#bin=/run/chantier-coquille/#' "$racine/vm_coquille.sh" > "$t/vm_coquille.sh"
[ -n "$(juger "$t/lieux.sh")" ] && [ -n "$(juger "$racine/coquille/outils/lieux.sh" "$t/vm_coquille.sh")" ] \
  && ok "zone guard seen red (ZONE under /mnt, hard-coded path)" || ko "zone guard BLIND"
rm -rf "$t"
exit $rouge
