# couvre: coquille/src/settings/backup.rs coquille/src/settings/backup_piece.rs coquille/sauvegarde.sh coquille/fr.coquille.sauvegarde.policy coquille/src/hour.rs coquille/src/settings/storage coquille/src/settings/common.slint
# plafond: 45
# --- Settings > Backup (feature 8), like a user, BY NAME. External disk = 300 MB file in
# btrfs mounted on /run/media/arch/SAUVE; snapper config `essai` on a SMALL subvolume (1 MB): the 1st send copies
# the WHOLE subvolume (root = 9.6 GB in the VM, measured on 30/11), so the route only backs up `essai`.
# Switch ⇒ password ⇒ snbk config written, timer active, REAL transfer completed on the disk; turned off ⇒
# config removed, timer stopped. 🛑 Full clean-up at the end (a full disk blocks unmounting: D state).
M=/run/media/arch/SAUVE; SV=/var/tmp/essai-sv
menage() {
  sudo -n rm -f /etc/snapper/backup-configs/coquille-essai.json
  sudo -n systemctl disable --now snapper-backup.timer >/dev/null 2>&1
  sudo -n snapper -c essai delete-config >/dev/null 2>&1
  sudo -n btrfs subvolume delete -R "$SV" >/dev/null 2>&1; sudo -n rm -rf "$SV"
  findmnt "$M" >/dev/null 2>&1 && sudo -n umount "$M"
  for l in $(sudo -n losetup -j /var/tmp/sauve.img -O NAME --noheadings 2>/dev/null); do sudo -n losetup -d "$l"; done
  sudo -n rm -f /var/tmp/sauve.img
}
menage
sudo -n truncate -s 300M /var/tmp/sauve.img && L=$(sudo -n losetup -f --show /var/tmp/sauve.img) \
  && sudo -n mkfs.btrfs -q -L SAUVE "$L" >/dev/null && sudo -n mkdir -p "$M" && sudo -n mount "$L" "$M" || ko "backup: trial disk not mounted"
sudo -n btrfs subvolume create "$SV" >/dev/null && sudo -n sh -c "head -c 1000000 /dev/urandom > $SV/donnees.bin" \
  && sudo -n snapper -c essai create-config "$SV" && sudo -n snapper -c essai create -d essai || ko "backup: trial snapper config not created"
journal_repere
fermer_fenetre coquille-reglages
ouvrir reglages sauvegarde
attendre "$J | grep -q 'backup: disks: $M'" 30 \
  && vert "backup: external btrfs disk offered (the system disk excluded)" || ko "backup: disk missing ($(journal_extrait 'backup: disks' 1))"
cliquer_nom coquille-reglages "Sauvegarder : essai"
mdp_admin "sauvegarde"
attendre "$J | grep -q 'backup: activer essai $M (code Some(0))'" 30 \
  && [ -f /etc/snapper/backup-configs/coquille-essai.json ] && [ "$(systemctl is-enabled snapper-backup.timer)" = enabled ] \
  && vert "backup: turned on (snbk config written, hourly timer active)" || ko "backup: activation failed ($(journal_extrait 'sauvegarde' 2))"
attendre "sudo -n test -f $M/sauvegardes/essai/1/snapshot/donnees.bin" 150 \
  && vert "backup: snapshot RECEIVED on the external disk (1 MB, btrfs send/receive)" || ko "backup: nothing received ($(sudo -n ls -R $M/sauvegardes 2>&1 | extrait '' 5); $({ systemctl show snapper-backup.service -p Result --value; } 2>&1 | extrait '' 3))"
attendre "$J | grep -q 'backup: state: inactive success Some'" 100 \
  && vert "backup: end seen by the page (« succeeded »)" || ko "backup: state never read again ($(journal_extrait 'state' 1))"
cliquer_nom coquille-reglages "Sauvegarder : essai"
attendre "$J | grep -q 'backup: desactiver essai (code Some(0))'" 30 \
  && [ ! -f /etc/snapper/backup-configs/coquille-essai.json ] && [ "$(systemctl is-enabled snapper-backup.timer)" != enabled ] \
  && vert "backup: turned off (config removed, timer stopped, without asking for the password again)" || ko "backup: turning off failed ($(journal_extrait 'sauvegarde' 1))"
fermer_ouverte coquille-reglages
menage
exit $rouge
