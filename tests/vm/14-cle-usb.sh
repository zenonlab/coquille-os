# couvre: coquille/src/disks
# plafond: 10
# --- Route 11: USB stick (disques piece, replaces udiskie): a REAL USB stick simulated by the kernel (helper
# `cle_brancher` of commun.sh) is hot-plugged; the coquille MUST mount it alone, place the notification, then
# eject it (`Ouvrir disques ejecter` = Eject button): unmounted, power cut, and the message NAMES the stick
# (23/12: « Clé « clé » éjectée », its name was asked once UDisks had already removed the volume).
pt=/run/media/arch/ESSAI
ouvrir notifications fermer-tout
annonces=$(mktemp)
systemd-run --user --quiet --collect --unit=essai-annonces sh -c "exec busctl --user --json=short --match=\"member='Notify'\" monitor > $annonces 2>&1"
if cle_brancher; then
  attendre "findmnt -rn $pt" && vert "USB stick: mounted alone ($pt)" || ko "USB stick: not mounted by the coquille"
  attendre 'hyprctl layers | grep -q "namespace: coquille-notif-1,"' && vert "USB stick: « mounted » notification placed" || ko "USB stick: no notification"
  attendre "grep -qF 'Clé « ESSAI » montée' $annonces" || ko "USB stick: « mounted » without its name ($(extrait_fichier "$annonces" -o 'Cl[^,]*,' 5))"
  ouvrir disques ejecter
  attendre "! findmnt -rn $pt" && vert "USB stick: ejected (unmounted)" || ko "USB stick: still mounted after Eject"
  attendre "! lsblk -rno LABEL | grep -qx ESSAI" && vert "USB stick: power cut, disk removed" || ko "USB stick: disk still present after Eject"
  attendre "grep -qF 'Clé « ESSAI » éjectée' $annonces" && vert "USB stick: the « ejected » message names it" || ko "USB stick: ejected without its name ($(extrait_fichier "$annonces" -o 'Cl[^,]*,' 5))"
else ko "USB stick: cannot simulate the stick (dummy_hcd / g_mass_storage)"; fi
systemctl --user stop essai-annonces.service; rm -f "$annonces"
ouvrir notifications fermer-tout
cle_retirer
