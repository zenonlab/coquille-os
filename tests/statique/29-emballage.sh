# Packaging of the coquille package (tests/banc/emballage.sh): each file installed by package() and the script
# `install=` are followed by the bench (changed ⇒ package rebuilt), and exist in the repository.
# couvre: coquille/PKGBUILD tests/banc/emballage.sh tests/banc/assay/emballage.sh tests/banc/assay/commun.sh assay.conf vm_emballage.sh coquille/*.conf coquille/*.cpp coquille/*.desktop coquille/*.install coquille/*.js coquille/*.lock coquille/*.lua coquille/*.md coquille/*.policy coquille/*.rules coquille/*.service coquille/*.sh coquille/*.target coquille/*.timer coquille/*.toml coquille/initcpio-* coquille/torrc coquille/grub-signer.path coquille/*.hook
# sabotage: an `install` line added to a copy of the PKGBUILD must enter the list
. "$(dirname "$0")/commun.sh"
k=$(memo_cle "$racine/coquille/PKGBUILD" "$racine/tests/banc/emballage.sh" "$racine/tests/banc/assay/emballage.sh" "$racine/assay.conf" "$racine/vm_emballage.sh" $(find "$racine/coquille" -maxdepth 1 -type f | sort))
if memo_lire 29-emballage "$k" > /dev/null; then ok "emballage: kept verdict (same PKGBUILD and packaging scripts)"; exit $rouge; fi
e="$racine/tests/banc/emballage.sh"
liste=$(sh "$e" "$racine/coquille/PKGBUILD")
manque=""
for f in PKGBUILD coquille.install coquille.service coquille-reglages.desktop 50-coquille-heure.rules fr.coquille.paquets.policy instantanes.sh fr.coquille.sauvegarde.policy sauvegarde.sh fr.coquille.parefeu.policy parefeu.sh coquille-parefeu.service fr.coquille.demarrage.policy demarrage.sh fr.coquille.motdepasse.policy motdepasse.sh fr.coquille.comptes.policy comptes.sh kdeconnect-autostart.conf; do
  echo "$liste" | grep -qx "$f" || manque="$manque $f"
done
[ -z "$manque" ] && ok "coquille: packaging read in the PKGBUILD ($(echo "$liste" | wc -l) files followed by the bench)" || ko "coquille: incomplete packaging:$manque"
absents=""
for f in $liste; do [ -f "$racine/coquille/$f" ] || absents="$absents $f"; done
[ -z "$absents" ] && ok "coquille: each packaging file exists" || ko "coquille: packaging towards missing files:$absents"
E="$racine/tests/banc/assay/emballage.sh"
grep -q 'tests/banc/emballage.sh' "$E" && ! grep -q 'for f in PKGBUILD coquille.service' "$E" \
  && grep -q '^fingerprint sh tests/banc/assay/emballage.sh empreinte$' "$racine/assay.conf" \
  && ok "bench: packaging drawn from emballage.sh (never a list by hand)" || ko "bench: packaging list written by hand (tests/banc/assay/emballage.sh), or assay.conf that does not read it"
# 🛑 Each packaging file (outside PKGBUILD and the install= script) MUST be PLACED by vm_emballage.sh (read by
# `emballage.sh --poses`): an `install` line written otherwise (without -Dm) would be followed but never placed in the VM.
non_poses() { sh "$e" "$1" | grep -vx PKGBUILD | grep -vx "$(sed -n 's/^install=//p' "$1")" | while read -r f; do
  sh "$e" --poses "$1" | awk '{print $2}' | grep -qx "$f" || echo "$f"; done; }
n=$(non_poses "$racine/coquille/PKGBUILD")
[ -z "$n" ] && ok "coquille: each packaging file is placed in the VM without makepkg (vm_emballage.sh)" || ko "coquille: packaging never placed in the VM: $n"
t=$(mktemp)
sed 's|^package() {|package() {\n  install -Dm644 nouveau.conf "$pkgdir/etc/nouveau.conf"|' "$racine/coquille/PKGBUILD" > "$t"
sh "$e" "$t" | grep -qx nouveau.conf && ok "packaging guard seen red on a sabotage" || ko "packaging guard BLIND"
sed 's|^package() {|package() {\n  install -m644 autre.conf "$pkgdir/etc/autre.conf"|' "$racine/coquille/PKGBUILD" > "$t"
[ "$(non_poses "$t")" = autre.conf ] && ok "placements guard seen red on a sabotage (line without -Dm)" || ko "placements guard BLIND"
# 🛑 One destination written in full per line (31/12/2026: a `for u in …` in package() was right in the real package and
# placed `$u.service.d` in the VM, the seven services never received their setting).
variable() { sh "$e" --poses "$1" | grep -F '$'; }
v=$(variable "$racine/coquille/PKGBUILD"); [ -z "$v" ] && ok "coquille: every destination written in full" || ko "coquille: loop or variable in package(), never placed in the VM: $v"
sed 's|^package() {|package() {\n  install -Dm644 a.conf "$pkgdir/etc/$u.conf"|' "$racine/coquille/PKGBUILD" > "$t"
[ -n "$(variable "$t")" ] && ok "destinations guard seen red on a sabotage (variable)" || ko "destinations guard BLIND"
# 🛑 depends= reaches the VM (16/12/2026: greetd-tuigreet missing, text login dead): read by emballage.sh --depends,
# installed by vm_emballage.sh (pacman -T then -S), and the stage replays when the placing scripts change.
d=$(sh "$e" --depends "$racine/coquille/PKGBUILD")
echo "$d" | grep -qx greetd-tuigreet && echo "$d" | grep -qx hyprland \
  && ok "coquille: depends= read in the PKGBUILD ($(echo "$d" | wc -l) packages)" || ko "coquille: depends= not read: $(echo "$d" | tr '\n' ' ')"
grep -q 'emballage.sh" --depends' "$racine/vm_emballage.sh" && grep -q 'pacman -T' "$racine/vm_emballage.sh" && grep -q 'pacman -S --needed' "$racine/vm_emballage.sh" \
  && ok "bench: vm_emballage.sh installs the missing depends= (pacman -T)" || ko "bench: vm_emballage.sh places files but never installs depends="
# The fingerprint EXECUTED on a real small repository: each packaging file changed must change it, the one OUTSIDE coquille/
# included, and nothing else may move it (23/12/2026: `coquille/../outils/x` echoed back with the tree id, packaging placed
# again at every commit); a file missing from the tree is refused.
d2=$(mktemp -d); mkdir -p "$d2/coquille" "$d2/outils" "$d2/tests/banc/assay"
cp "$racine/tests/banc/assay/commun.sh" "$d2/tests/banc/assay/"; cp "$e" "$d2/tests/banc/"
printf 'package() {\n  install -Dm644 a.conf "$pkgdir/etc/a"\n  install -Dm755 ../outils/b.sh "$pkgdir/usr/b"\n}\n' > "$d2/coquille/PKGBUILD"
for f in coquille/a.conf outils/b.sh vm_emballage.sh; do echo 1 > "$d2/$f"; done
(cd "$d2" && git init -q .) 2>/dev/null
empreinte_de() { (unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE; cd "$d2" && git add -A . && ASSAY_TREE=$(git write-tree) sh tests/banc/assay/emballage.sh empreinte) 2>/dev/null; }
sourdes() {   # sourdes <emballage.sh>: the packaging files whose change leaves the fingerprint as it was
  cp "$1" "$d2/tests/banc/assay/emballage.sh"; _a=$(empreinte_de)
  for f in coquille/a.conf outils/b.sh vm_emballage.sh; do
    echo "$f changed" >> "$d2/$f"; _b=$(empreinte_de); [ -n "$_b" ] && [ "$_b" != "$_a" ] || echo "$f"; _a=$_b
  done; }
bouge_seule() {   # bouge_seule <emballage.sh>: true if a file OUTSIDE the packaging moves the fingerprint
  cp "$1" "$d2/tests/banc/assay/emballage.sh"; _a=$(empreinte_de); echo x >> "$d2/README"; [ "$(empreinte_de)" != "$_a" ]; }
s=$(sourdes "$E" | tr '\n' ' ')
bouge_seule "$E" && ko "bench: the packaging fingerprint moves without a packaging change (placed again for nothing)" || ok "bench: the packaging fingerprint moves only with the packaging"
[ -z "$s" ] && ok "bench: the packaging fingerprint follows every file placed, vm_emballage.sh included" || ko "bench: changed without replaying the packaging stage: $s"
rm "$d2/outils/b.sh"; [ -z "$(empreinte_de)" ] && ok "bench: a packaging file missing from the tree is refused" || ko "bench: packaging file missing from the tree, fingerprint given anyway"
echo 1 > "$d2/outils/b.sh"; sed "s/ -e 's|^coquille[^']*'//; s/^    || { echo \"REFUSED.*/    || true/" "$E" > "$t"
bouge_seule "$t" && ok "fingerprint guard seen red (path leaving coquille/ given to git as is)" || ko "fingerprint guard BLIND (path leaving coquille/)"
sed 's/in $l vm_emballage.sh/in $l/' "$E" > "$t"
sourdes "$t" | grep -x vm_emballage.sh > /dev/null && ok "fingerprint guard seen red (vm_emballage.sh left out)" || ko "fingerprint guard BLIND (vm_emballage.sh)"
rm -rf "$d2"
sed "s/^depends=(/depends=('nouveau-paquet>=2' /" "$racine/coquille/PKGBUILD" > "$t"
sh "$e" --depends "$t" | grep -qx nouveau-paquet && ok "depends guard seen red on a sabotage (added dependency, version cut)" || ko "depends guard BLIND"
rm -f "$t"
[ "$rouge" = 0 ] && memo_garder 29-emballage "$k" vert
exit $rouge
