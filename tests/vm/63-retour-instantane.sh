# couvre: coquille/src/settings/updates.rs coquille/src/settings/updates/health.rs coquille/src/settings/updates_piece.rs coquille/src/switches.rs coquille/fr.coquille.revenir.policy outils/revenir.sh coquille/coquille.install coquille/src/settings/system coquille/src/settings/common.slint
# plafond: 40
# --- Back to a snapshot from Settings > Updates (OS gap 5/21, doc coquille-retour-instantane.md).
# OFF by default: no « Revenir » button. On: « Revenir » opens a 10 s countdown (Annuler
# possible), then the password window, then `pkexec revenir.sh <n>` as root.
# 🛑 The VM is mounted FLAT (/ = subvolume 5, no @): revenir.sh REFUSES there with its code 3 without touching anything,
# and Settings says so. The real swap of @ is proven by the installer's trial (outils/essai-preuve.sh, `revenir`).
# The CANCELLED countdown starts nothing: the 2nd request takes ≥ 9 s to ask for the password (a surviving
# timer would double the seconds: ~5 s).
# DELIVERED state = off (file missing): given back at the end.
conf=$HOME/.config/coquille/retour-arriere.conf
rm -f "$conf"
[ -x /usr/lib/coquille/revenir.sh ] && [ -f /usr/share/polkit-1/actions/fr.coquille.revenir.policy ] \
  && vert "snapshot return: script and polkit action placed" || ko "snapshot return: revenir.sh or fr.coquille.revenir.policy missing"
ouvrir reglages mises-a-jour
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "« Retour à un instantané »"' \
  && ! coquille ordi liste coquille-reglages | grep -q "« Revenir : " && vert "snapshot return: off by default, no Revenir button" \
  || ko "snapshot return: off, a Revenir button is shown"
cliquer_nom coquille-reglages "Retour à un instantané"
attendre "grep -qx 'actif = oui' $conf" && attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "« Revenir : "' \
  && vert "snapshot return: on, Revenir buttons shown" || ko "snapshot return: the switch shows no Revenir button"
r=$(coquille ordi liste coquille-reglages | grep -o "« Revenir : [^»]*»" | head -1 | sed 's/^« //; s/ »$//')
journal_repere
cliquer_nom coquille-reglages "$r"
attendre "$J | grep -q 'return to snapshot [0-9]* in 10 s'" || ko "snapshot return: no countdown ($(journal_extrait return 1))"
cliquer_nom coquille-reglages "Annuler le retour"
attendre "$J | grep -q 'return to snapshot [0-9]* cancelled'" && vert "snapshot return: countdown shown then cancelled" \
  || ko "snapshot return: Annuler without effect ($(journal_extrait retour 2))"
debut=$(date +%s)
cliquer_nom coquille-reglages "$r"
# The countdown (10 s) comes before the request: the « password requested » event is awaited BEFORE mdp_admin (5 s only).
attendre "$J | grep -q 'password requested'" 130 || ko "snapshot return: countdown never reached the end"
mdp_admin "back to a snapshot" || true
duree=$(( $(date +%s) - debut ))
[ "$duree" -ge 9 ] && [ "$(sh -c "$J" | grep -c 'password requested')" = 1 ] \
  && vert "snapshot return: password asked at the end of the countdown ($duree s), only once: the cancelled one started nothing" \
  || ko "snapshot return: password asked in $duree s, $(sh -c "$J" | grep -c 'password requested') times"
attendre "$J | grep -q 'return to snapshot [0-9]* (code Some(3))'" \
  && vert "snapshot return: revenir.sh started as root, named refusal of the flat layout, nothing touched" \
  || ko "snapshot return: end expected with code 3 ($(journal_extrait 'return to' 1))"
cliquer_nom coquille-reglages "Retour à un instantané"
attendre "grep -qx 'actif = non' $conf" && attendre '! coquille ordi liste coquille-reglages 2>/dev/null | grep -q "« Revenir : "' \
  && vert "snapshot return: off again, buttons removed" || ko "snapshot return: off, the Revenir buttons stay"
fermer_ouverte coquille-reglages
rm -f "$conf"
