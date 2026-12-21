# couvre: coquille/src/settings/privacy.rs coquille/src/settings/people coquille/src/settings/common.slint
# plafond: 20
# --- Settings > Privacy « Clear history » (OS gap, code of 07/12): `cliphist wipe` empties the clipboard history
# (Super+V) on request, the result said under the card (InfoText, read by name). Nothing at rest.
mot="essai-historique-$$"
copier_texte "$mot"
attendre "cliphist list | grep -q '$mot'" 50 || ko "history: the copied text never reached cliphist ($(cliphist list 2>&1 | extrait '' 2))"
ouvrir reglages confidentialite
cliquer_nom coquille-reglages "Effacer l'historique du presse-papiers"
attendre '[ -z "$(cliphist list)" ]' 50 || ko "history: cliphist not empty after « Effacer » ($(cliphist list 2>&1 | extrait '' 2))"
attendre "coquille ordi liste coquille-reglages 2>/dev/null | grep -qF '« Historique du presse-papiers effacé. »'" 50 \
  && vert "history: Clear history empties cliphist and says it" || ko "history: message missing ($(coquille ordi liste coquille-reglages 2>/dev/null 2>&1 | extrait -i presse 5))"
fermer_ouverte coquille-reglages
exit $rouge
