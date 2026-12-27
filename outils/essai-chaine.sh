#!/bin/sh
# THE FAKE PC TRIAL CHAIN, inside WSL (root), started by `essai-faux-pc.ps1 -Chaine` under the memory door with the
# disk plugged bare: banc (bench placed in the installed system), retour (next-boot trial armed), demarrer with the
# Microsoft keys and the project's MOK request, MokManager walked, login through the REAL welcome screen, then the
# bench's verdicts read on the serial console until « BANC-OS FIN <code> ». Exit code = that FIN code (0 = all green).
# Inputs, given by Windows through WSLENV, never written here: ESSAI_PTUUID (GPT GUID of the fake PC disk = lsblk
# PTUUID) and ESSAI_COFFRE (the -Bureau folder of the install: MokNew.bin, MokAuth.bin, linux-mot-de-passe*.txt).
# 🛑 The password is the last word of the NEWEST linux-mot-de-passe*.txt, piped, never an argument nor printed.
# remade-when: by outils/essai-faux-pc.ps1
# The one test of assay's step `faux-pc` (assay.conf, on request), played by tests/banc/faux-pc-porte.sh; what it proves:
# couvre: outils/essai-chaine.sh outils/essai-disque.sh outils/essai-banc.sh outils/essai-demarrage.sh outils/essai-faux-pc.ps1 outils/essai-fenetre.ps1 outils/essai-fenetre.sh outils/installer.sh outils/installer-linux.ps1 outils/installer-pret.sh outils/installer-trouver.sh outils/mok-ecrans.sh outils/disque-wsl.ps1 outils/disque-gpt.sh outils/essayer-os.ps1 outils/essayer-os paquets.txt
# plafond: 3000
set -u
cd "$(dirname "$0")/.." || exit 1
d=$(sh outils/disque-gpt.sh "${ESSAI_PTUUID:?ESSAI_PTUUID missing}" 2>&1) || { echo "chain: fake PC disk not plugged into WSL: $d"; exit 1; }
export ESSAI_DISQUE=$d; echo "chain: fake PC disk $d"
b=${ESSAI_COFFRE:?ESSAI_COFFRE missing}
f=$(ls -t "$b"/linux-mot-de-passe*.txt 2>/dev/null | head -1)
[ -n "$f" ] || { echo "chain: no linux-mot-de-passe*.txt in $b"; exit 1; }
mdp=$(tr -d '\r\357\273\277' < "$f" | awk '{w = $NF} END {print w}')
# The account installer-linux.ps1 created is the one this Windows named (« Linux: user <name>, password <word> »).
u=$(tr -d '\r' < "$f" | sed -n 's/.*user \([a-z0-9_-]*\), password .*/\1/p')
[ -n "$u" ] || { echo "chain: no user name in $f"; exit 1; }
sh outils/essai-disque.sh banc "$u" || { echo "chain: banc failed"; exit 2; }
sh outils/essai-disque.sh retour || { echo "chain: retour failed"; exit 3; }
# MokManager counts down 10 s: demarrer and mok in the SAME unit, back to back (doc coquille-faux-pc-cle.md).
sh outils/essai-disque.sh demarrer ms "$b" && printf '%s\n' "$mdp" | sh outils/essai-disque.sh mok || { echo "chain: start or MOK failed"; exit 4; }
printf '%s' "$mdp" | sh outils/essai-disque.sh connecter || { echo "chain: login failed"; exit 5; }
# The bench inside the VM ends on « BANC-OS FIN <code> », ASKED of its serial log (no event crosses the VM's
# boundary), bounded at 15 min. 🛑 The trial VM is then STOPPED (17/12/2026: kept « for a measure », it held 2.6 GB on a
# disk -Chaine unplugs right after, and made the next chain fail « already loaded »). Guard 168.
# 🛑 A serial log that says nothing more for 240 s is a STUCK PC (26/12/2026: a trial watched by nobody for 10 min): the wait
#    ends there, its last lines printed. The whole journal goes to that log, a living system always writes in it.
i=0; muet=0; lu=0
until grep -aq 'BANC-OS FIN' /dev/shm/essai-serie.log || [ "$i" -ge 900 ] || [ "$muet" -ge 240 ]; do
  sleep 1; i=$((i + 1)); n=$(wc -c < /dev/shm/essai-serie.log)
  if [ "$n" = "$lu" ]; then muet=$((muet + 1)); else muet=0; lu=$n; fi
done
[ "$muet" -lt 240 ] || { echo "chain: STUCK, not a word from the trial PC for 240 s, last lines:"; tail -n 5 /dev/shm/essai-serie.log | cut -c1-200; }
systemctl stop essai-vm.service 2>/dev/null
grep -a 'BANC-OS' /dev/shm/essai-serie.log
fin=$(grep -a 'BANC-OS FIN' /dev/shm/essai-serie.log | awk '{print $3; exit}')
[ -n "$fin" ] || { echo "chain: no BANC-OS FIN after $i s"; exit 6; }
exit "$fin"
