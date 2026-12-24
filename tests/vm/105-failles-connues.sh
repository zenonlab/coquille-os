# couvre: coquille/src/settings/updates/flaws.rs coquille/src/settings/updates_piece.rs coquille/src/settings/system/ui.slint paquets.txt
# plafond: 30
# --- Settings > Updates > SECURITY (24/12/2026), like a user, BY NAME: the REAL arch-audit reads the REAL packages of this PC
# against a list of our own (no network, guard 149): one flaw without correction, one corrected by a newer version, one never
# confirmed, one already corrected here, one in a package this PC does not have. Only the first two are said.
# Then a list that cannot be read: said, never « no flaw ».
L=/usr/local/bin/arch-audit
sudo -n tee /tmp/failles.json >/dev/null <<'JSON'
[
 {"name":"AVG-9001","packages":["thunar"],"status":"Vulnerable","severity":"High","type":"arbitrary code execution","affected":"1.0-1","fixed":null,"ticket":null,"issues":["CVE-2099-0001"],"advisories":[]},
 {"name":"AVG-9002","packages":["ffmpegthumbnailer"],"status":"Fixed","severity":"Medium","type":"denial of service","affected":"1.0-1","fixed":"99.0-1","ticket":null,"issues":["CVE-2099-0002"],"advisories":[]},
 {"name":"AVG-9003","packages":["loupe"],"status":"Unknown","severity":"High","type":"information disclosure","affected":"1.0-1","fixed":null,"ticket":null,"issues":["CVE-2099-0003"],"advisories":[]},
 {"name":"AVG-9004","packages":["bash"],"status":"Fixed","severity":"Critical","type":"arbitrary code execution","affected":"1.0-1","fixed":"1.1-1","ticket":null,"issues":["CVE-2099-0004"],"advisories":[]},
 {"name":"AVG-9005","packages":["package-nobody-has"],"status":"Vulnerable","severity":"Critical","type":"arbitrary code execution","affected":"1.0-1","fixed":null,"ticket":null,"issues":["CVE-2099-0005"],"advisories":[]}
]
JSON
printf '%s\n' '#!/bin/sh' 'exec /usr/bin/arch-audit --source /tmp/failles.json "$@"' | sudo -n tee $L >/dev/null; sudo -n chmod 755 $L
vu() { coquille ordi liste coquille-reglages 2>/dev/null; }
journal_repere
fermer_fenetre coquille-reglages
ouvrir reglages mises-a-jour
attendre "$J | grep -q '2 package(s) with a known flaw: thunar ffmpegthumbnailer$'" 10 \
  && vert "known flaws: the two real ones alone, the most serious first" || ko "known flaws: wrong list ($(journal_extrait 'known flaw\|arch-audit' 2))"
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "2 paquets installés ont une faille de sécurité connue"' \
  && vert "known flaws: said in Settings" || ko "known flaws: not said on the page ($(vu 2>&1 | extrait 'faille' 2))"
fermer_ouverte coquille-reglages
echo '{' | sudo -n tee /tmp/failles.json >/dev/null
journal_repere
ouvrir reglages mises-a-jour
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "La liste des failles connues n.a pas pu être lue"' \
  && vert "known flaws: an unreadable list is said, never « no flaw »" || ko "known flaws: unreadable list not said ($(vu 2>&1 | extrait 'faille' 2); $(journal_extrait 'arch-audit' 1))"
fermer_ouverte coquille-reglages
sudo -n rm -f $L /tmp/failles.json
exit $rouge
