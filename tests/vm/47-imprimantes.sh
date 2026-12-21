# couvre: coquille/src/settings/printers.rs coquille/src/settings/printers_piece.rs coquille/src/hour.rs coquille/src/settings/people coquille/src/settings/common.slint
# plafond: 45
# --- Settings > Printers and scanners (feature 11), like a user, BY NAME. Printer = REAL simulated
# IPP Everywhere printer (`ippeveprinter` of the cups package, announced on the network by avahi): « Chercher »
# finds it, « Ajouter » creates the queue without a driver, « Page de test » reaches the printer (file received), « Retirer »
# removes it. Scanner = SANE's `test` device (enabled for the trial): « Numériser » writes a PNG in Images.
# Full clean-up at the end (queue, simulated printer, test backend, trial scans).
R=/tmp/ipp-essai; DLL=/etc/sane.d/dll.d/essai-coquille
menage() {
  lpadmin -x Imprimante_Essai >/dev/null 2>&1
  # By the programme's NAME: a cut trial (ceiling) leaves a simulated printer without an up-to-date pid file.
  pkill -x ippeveprinter 2>/dev/null; rm -rf "$R" /tmp/ipp-essai.pid
  sudo -n rm -f "$DLL"; rm -f "$HOME"/Images/Numérisation\ *.png
}
menage
sudo -n systemctl start avahi-daemon cups.socket
echo test | sudo -n tee "$DLL" >/dev/null
mkdir -p "$R"; ippeveprinter -d "$R" -p 8631 -k "Imprimante Essai" >/dev/null 2>&1 & echo $! > /tmp/ipp-essai.pid
fermer_fenetre coquille-reglages
ouvrir reglages imprimantes
# 150: `scanimage -L` queries the network (airscan waits 5 s), 8.4 s measured in the VM on 01/12.
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "Numériser : "' 150 \
  && vert "printers: test scanner listed" || ko "printers: no scanner ($(scanimage -L 2>&1 | extrait '' 2))"
# The page counts the scanners found, like Windows « Printers & scanners » lists them (people/ui.slint, plural @tr).
coquille ordi liste coquille-reglages 2>/dev/null | grep -Eq '[1-9][0-9]* scanners? trouvés?' \
  && vert "printers: scanner count shown" || ko "printers: scanner count missing ($(coquille ordi liste coquille-reglages 2>&1 | extrait -i scanner 2))"
cliquer_nom coquille-reglages "Chercher des imprimantes"
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "Ajouter : Imprimante Essai"' 100 \
  && vert "printers: network printer found (IPP Everywhere, avahi)" || ko "printers: nothing found ($(lpstat -e 2>&1 | extrait '' 3))"
cliquer_nom coquille-reglages "Ajouter : Imprimante Essai"
# `lpstat -v` = ADDED queues only (`lpstat -e` also sees the printer only discovered: measured on 30/11).
attendre 'lpstat -v 2>/dev/null | grep -q "Imprimante_Essai"' 100 \
  && vert "printers: queue added without a driver or a password" || ko "printers: queue missing ($(journalctl --user -u coquille -o cat -n 20 --no-pager 2>&1 | extrait printers 2))"
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "Page de test : Imprimante_Essai"' \
  || ko "printers: queue not shown by the page"
cliquer_nom coquille-reglages "Page de test : Imprimante_Essai"
attendre "find $R -type f -name '*.*' | grep -q ." 150 \
  && vert "printers: test page RECEIVED by the printer" || ko "printers: nothing received ($(lpstat -o 2>&1 | extrait '' 2); $({ lpstat -p Imprimante_Essai 2>&1 | tail -1; } 2>&1 | extrait '' 3))"
cliquer_nom coquille-reglages "Numériser : $(scanimage -L 2>/dev/null | sed -n "s/^device \`test:0' is a //p")"
attendre 'ls "$HOME"/Images/Numérisation\ *.png >/dev/null 2>&1' 100 \
  && file "$HOME"/Images/Numérisation\ *.png | grep -q "PNG image" \
  && vert "printers: scan saved as PNG in Images" || ko "printers: no scan"
cliquer_nom coquille-reglages "Retirer : Imprimante_Essai"
attendre '! lpstat -v 2>/dev/null | grep -q "Imprimante_Essai"' 50 && vert "printers: queue removed" || ko "printers: queue left"
menage
fermer_ouverte coquille-reglages
exit $rouge
