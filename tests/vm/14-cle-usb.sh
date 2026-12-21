# couvre: coquille/src/disks
# plafond: 10
# --- Route 11: USB stick (disques piece, replaces udiskie): a REAL USB stick simulated by the kernel (helper
# `cle_brancher` of commun.sh) is hot-plugged; the coquille MUST mount it alone, place the notification, then
# eject it (`Ouvrir disques ejecter` = Eject button): unmounted, power cut.
pt=/run/media/arch/ESSAI
ouvrir notifications fermer-tout
if cle_brancher; then
  attendre "findmnt -rn $pt" && vert "USB stick: mounted alone ($pt)" || ko "USB stick: not mounted by the coquille"
  attendre 'hyprctl layers | grep -q "namespace: coquille-notif-1,"' && vert "USB stick: « mounted » notification placed" || ko "USB stick: no notification"
  ouvrir disques ejecter
  attendre "! findmnt -rn $pt" && vert "USB stick: ejected (unmounted)" || ko "USB stick: still mounted after Eject"
  attendre "! lsblk -rno LABEL | grep -qx ESSAI" && vert "USB stick: power cut, disk removed" || ko "USB stick: disk still present after Eject"
else ko "USB stick: cannot simulate the stick (dummy_hcd / g_mass_storage)"; fi
ouvrir notifications fermer-tout
cle_retirer
