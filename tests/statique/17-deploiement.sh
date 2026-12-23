# Bench deployment: what goes into the VM = the lists of vm_copier_theme.sh (COPIES_RACINE, COPIES_AUTRES);
# the « bureau » fingerprint of assay.conf (bureau step) = `vm_copier_theme.sh empreinte` over these SAME lists (+ COPIES_LOGIQUE).
# Copied file changed ⇒ bureau placed again (29/11: route 30 red on the OLD fond.sh); non-copied file changed ⇒
# nothing (02/12: vm_coquille.sh touched = 5.3 s of bureau for nothing). Judged on a REAL small git repository.
# couvre: vm_copier_theme.sh assay.conf vm_theme.sh poser-bureau.sh fond.sh gtk3.sh *.conf *.txt *.lua *.ini *.css *.list *.xml *.svg
# sabotage: a bench setting copied ; a desktop file no longer copied ; path written in an scp ; fingerprint without the files outside the root ; fingerprint of the whole root ; a second SSH connection
. "$(dirname "$0")/commun.sh"
d=$(mktemp -d)
juge() {   # juge <vm_copier_theme.sh> <assay.conf> <folder>: empty if compliant
  r="$3"
  grep -v '^[[:space:]]*#' "$1" | grep -E '(scp|tar) ' | grep -qE '\$(src|ici)/' && echo "an scp or a tar copies a path written by hand (outside the lists)"
  # ⚡ ONE connection (06/12/2026): each sshpass = a password handshake (~0.5 s); 4 of them made the bureau step slow.
  [ "$(grep -v '^[[:space:]]*#' "$1" | grep -c 'sshpass ')" -le 1 ] || echo "more than one SSH connection to copy (0.5 s each)"
  appelle "$2" '^fingerprint sh vm_copier_theme[.]sh empreinte ' || echo "assay.conf no longer draws the bureau fingerprint from vm_copier_theme.sh"
  rm -rf "$r"; mkdir -p "$r/tests/donnees" "$r/coquille/outils" "$r/outils"; cp "$1" "$r/vm_copier_theme.sh"
  for f in hyprland.lua paquets.txt fond.sh vm_coquille.sh vm_theme.sh tests/donnees/faux-ia.py coquille/outils/lieux.sh outils/depot-paquets.sh; do echo x=1 > "$r/$f"; done
  ( cd "$r" && git init -q && git add -A && git -c user.name=g -c user.email=g@g commit -qm a )
  e() { ( cd "$r" && git add -A && git -c user.name=g -c user.email=g@g commit -qm "$1" ) ; sh "$r/vm_copier_theme.sh" empreinte HEAD; }
  a=$(sh "$r/vm_copier_theme.sh" empreinte HEAD)
  echo x=2 > "$r/vm_coquille.sh"; b=$(e non-copie); [ "$a" = "$b" ] || echo "NON-copied file (vm_coquille.sh) changes the fingerprint"
  for f in hyprland.lua tests/donnees/faux-ia.py vm_theme.sh; do
    echo x=2 > "$r/$f"; c=$(e "$f"); [ "$c" != "$b" ] || echo "copied file ($f) does not change the fingerprint"; b=$c
  done
}
C="$racine/vm_copier_theme.sh"; B="$racine/assay.conf"
# ⚡ The real one and its 4 sabotages judged IN PARALLEL, each in ITS repository (04/12: 4 × a git repository with 5 commits in a
# row = 3.0 s, critical path of the static step, over budget).
{ cat "$C"; echo 'sshpass -p arch scp $src/outils/x.sh vm:/tmp/'; } > "$d/scp.sh"
{ cat "$C"; echo 'sshpass -p arch ssh vm true'; } > "$d/deux.sh"
sed 's/-- \$COPIES_AUTRES \$COPIES_LOGIQUE/-- $COPIES_LOGIQUE/' "$C" > "$d/hors.sh"
sed 's/for _p in \$COPIES_RACINE; do case/echo "$_h $_n"; for _p in $COPIES_RACINE; do case/' "$C" > "$d/racine.sh"
juge "$C" "$B" "$d/r0" > "$d/vrai" & for c in scp hors racine deux; do juge "$d/$c.sh" "$B" "$d/r-$c" > "$d/$c" & done; wait
[ -s "$d/vrai" ] && ko "deployment: $(tr '\n' ';' < "$d/vrai")" || ok "deployment: bureau placed again if and only if a file copied into the VM changes"
s=""; [ -s "$d/scp" ] || s="$s [written scp]"; [ -s "$d/hors" ] || s="$s [without outside the root]"; [ -s "$d/racine" ] || s="$s [whole root]"; [ -s "$d/deux" ] || s="$s [two connections]"
rm -rf "$d"
[ -z "$s" ] && ok "deployment guard seen red on its sabotages" || ko "deployment guard BLIND:$s"

# 🛑 What is copied = what the desktop READS, both ways (23/12/2026): a root file copied that no placing script names makes
# the desktop placed again for nothing; a file they read (`$T/<name>`) that is not copied is missing in the VM.
ecarts() {   # ecarts <vm_copier_theme.sh>
  _l=$(sed -n "s/^COPIES_RACINE='\(.*\)'$/\1/p" "$1"); [ -n "$_l" ] || { echo "no COPIES_RACINE read"; return; }
  ( cd "$racine" || exit; _c=" $(ls -d $_l 2>/dev/null | tr '\n' ' ')"
    _lus=" $(for f in $(cat vm_theme.sh poser-bureau.sh | grep -v '^[[:space:]]*#' | grep -oE '[$]T/[A-Za-z0-9_.*-]+' | cut -c4- | sort -u); do ls -d $f 2>/dev/null; done | tr '\n' ' ')"
    for f in $_c; do case "$_lus poser-bureau.sh " in *" $f "*) ;; *) echo "$f copied, read by no placing script" ;; esac; done
    for f in $_lus; do case "$_c" in *" $f "*) ;; *) echo "$f read by a placing script, never copied" ;; esac; done )
}
e=$(ecarts "$C"); [ -z "$e" ] && ok "deployment: every root file copied is read by the desktop, and every one it reads is copied" || ko "deployment: $(echo "$e" | tr '\n' ';')"
t=$(mktemp); sed "s/^COPIES_RACINE='hypr\*\.lua /COPIES_RACINE='*.conf /" "$C" > "$t"; e=$(ecarts "$t"); rm -f "$t"
has "$e" 'assay.conf copied, read by no' && has "$e" 'hyprland.lua read by a placing script, never copied' \
  && ok "deployment both-ways guard seen red on its two sabotages" || ko "deployment both-ways guard BLIND: $e"
exit $rouge
