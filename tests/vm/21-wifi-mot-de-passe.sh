# couvre: coquille/src/settings/wifi.rs coquille/src/settings/mod.rs coquille/src/settings/display.rs coquille/src/settings/pages.rs coquille/src/settings/replies.rs coquille/src/settings/actions.rs coquille/src/settings/callbacks.rs coquille/src/settings/radios_piece.rs coquille/src/settings/view.rs tests/vm_materiel.sh coquille/src/settings/wifi coquille/src/settings/common.slint
# plafond: 45
# --- Wi-Fi 2/2: password REFUSED by the access point (old password typed, the access point changed its own), simulated radio of
# commun.sh. NetworkManager asks the coquille's secret agent again (REQUEST_NEW), the coquille SAYS it in
# the interface language; a wrong password is refused in turn, the right one connects. All with mouse and keyboard, like 18.
# ⚠️ Never « connected then access point changed »: on a network already joined, NetworkManager itself replays the old
# password ~40 s before asking again (measured on 29/11: route at 66 s for a ceiling of 60). This delay is its own; the
# coquille receives the same request (REQUEST_NEW) in both cases.
# ⚠️ Never a connection activated by nmcli over SSH: refused by polkit outside an active session, and activated by root,
# NetworkManager asks root for the secrets, never the coquille (measured on 29/11: no new request).
if wifi_essai; then
  ap_essai nouveau-mot-de-passe
  wifi_reglages
  # Agent's trace in the journal (the screen cannot be read by a script; the sentence is seen on the capture). ⚡ Journal
  # FOLLOWED once (-f) then read in a file: reading the whole journal again at each turn cost ~1 s in the VM.
  jalon "journalctl --user"
  journalctl --user -u coquille.service -f -n 0 -o cat > /tmp/wifi-journal 2>/dev/null & suivi=$!; echo $suivi > /tmp/wifi-suivi.pid
  journal_mdp="grep -c 'Wi-Fi password requested.*refusé par le réseau' /tmp/wifi-journal"
  # 🛑 Each check waits for a NEW request, counted since the typing (`n`): otherwise an earlier request passes
  # the check by default and the next password leaves while NetworkManager is still trying the previous one.
  cliquer_nom coquille-reglages "Essai-Coquille"; cliquer_nom coquille-reglages "Mot de passe"; wtype 'bon-mot-de-passe'; cliquer_nom coquille-reglages "Se connecter"
  attendre "[ \$($journal_mdp) -ge 1 ]" 200 && vert "Wi-Fi: password refused ⇒ asked again by the coquille's agent, with its sentence" || ko "Wi-Fi: refused password never asked again ($({ $etat_wlan; } 2>&1 | extrait '' 3))"
  jalon "n=(sh -c"
  n=$(sh -c "$journal_mdp"); cliquer_nom coquille-reglages "Mot de passe"; wtype 'faux-mot-de-passe'; wtype -k Return
  attendre "[ \$($journal_mdp) -gt $n ]" 200 && vert "Wi-Fi: wrong password refused, asked again with the sentence" || ko "Wi-Fi: wrong password not asked again"
  jalon "sleep 0.5; cliquer (regl 54"
  cliquer_nom coquille-reglages "Mot de passe"; wtype 'nouveau-mot-de-passe'; wtype -k Return
  attendre "$etat_wlan | grep -q '^100'" 150 && vert "Wi-Fi: connected with the new password" || ko "Wi-Fi: not connected ($({ $etat_wlan; } 2>&1 | extrait '' 3))"
  jalon "kill suivi"
  kill $suivi 2>/dev/null; rm -f /tmp/wifi-suivi.pid
else ko "simulated Wi-Fi: tools missing (run tests/vm_materiel.sh in the VM)"; fi
wifi_fin
