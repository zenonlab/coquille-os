# couvre: coquille/firefox-coquille.js mimeapps.list
# plafond: 25
# --- First start of the browser (23/12/2026): nothing is sent to Mozilla by default, so no « Privacy notice » tab opens in
# front of the user. Judged on a NEW profile, on what Firefox itself writes: it dates the notice when it shows it
# (seen red without coquille/firefox-coquille.js: dataSubmissionPolicyNotifiedTime written).
prof=$(mktemp -d)
hyprctl dispatch "hl.dsp.exec_cmd(\"firefox --profile $prof --new-instance\")" >/dev/null
attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: firefox"' 150 && vert "browser: its window opens" || ko "browser: no window ($(ls "$prof" 2>&1 | extrait '' 3))"
attendre "grep -q 'reportingpolicy.firstRun' $prof/prefs.js" 150 || ko "browser: first start never finished ($(extrait_fichier "$prof/prefs.js" telemetry 3))"
! grep -q 'dataSubmissionPolicyNotifiedTime' "$prof/prefs.js" && vert "browser: no privacy notice tab, nothing sent by default" \
  || ko "browser: the notice tab was opened ($(extrait_fichier "$prof/prefs.js" dataSubmission 3))"
arreter firefox
rm -rf "$prof"
