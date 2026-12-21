# couvre: coquille/src/settings/fingerprint.rs coquille/src/settings/fingerprint_piece.rs coquille/src/settings/people coquille/src/settings/common.slint
# plafond: 20
# --- Fingerprint (OS gap 14/21, code of 07/12, doc coquille-polices-connexion.md): Settings > Accounts asks fprintd
# (D-Bus system bus, started on demand) for its default reader. The VM has NO reader: the page SAYS so in a sentence
# read by name (InfoText, AT-SPI), and offers no « Ajouter une empreinte » button; never a raw D-Bus error on screen.
# Nothing is changed: the window is closed at the end.
lis() { coquille ordi liste coquille-reglages 2>/dev/null; }
fermer_fenetre coquille-reglages
ouvrir reglages comptes
attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: coquille-reglages"' 50 || ko "fingerprint: Settings > Accounts did not open"
attendre "coquille ordi liste coquille-reglages 2>/dev/null | grep -qF \"Aucun lecteur d'empreintes sur cet ordinateur.\"" 80 \
  && vert "fingerprint: « Aucun lecteur d'empreintes sur cet ordinateur. » read by name (fprintd, no reader in the VM)" \
  || ko "fingerprint: no-reader sentence missing ($(lis 2>&1 | extrait -i 'empreinte\|fprintd' 5))"
lis | grep -qF "Ajouter une empreinte" && ko "fingerprint: « Ajouter une empreinte » offered without a reader" \
  || vert "fingerprint: no enrol button without a reader"
fermer_fenetre coquille-reglages
attendre '! hyprctl clients | grep -qi "^[[:space:]]*class: coquille-reglages"' || ko "fingerprint: Settings window not closed"
exit $rouge
