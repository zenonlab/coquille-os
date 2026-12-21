# couvre: coquille/src/launcher tests/donnees/faux-ia.py
# plafond: 10
# --- Question to the local AI from the launcher (Raycast's Ask AI): a search without an app ⇒ « Ask the AI »
# last; Enter ⇒ STREAMED OpenAI request (fake server: the VM has no model), answer written in the
# launcher, then Enter copies the answer. AI off ⇒ the coquille SAYS it (journal), never a frozen launcher.
conf=$HOME/.config/coquille/ia.conf; mkdir -p "$HOME/.config/coquille"
# Command in a VARIABLE (never a function): `attendre` runs it in a `sh -c` that does not know the functions.
# Journal since THIS route only: a « reply Finie » of a previous run must never make it green.
journal_repere; J="$J | grep 'launcher: AI'"
printf 'adresse = http://127.0.0.1:8099\n' > "$conf"
timeout 45 python3 -I /tmp/theme/faux-ia.py 8099 & serveur=$!
attendre 'curl -s http://127.0.0.1:8099/v1/models | grep -q faux' \
  || ko "AI: fake server never answered on 8099 (16/12: request never received, reply Error; $({ kill -0 $serveur && echo alive || echo dead; } 2>&1 | extrait '' 1))"
copier_texte avant-ia
ouvrir lanceur applications
chercher_lanceur 'zzqx capitale' && wtype -k Return
attendre "$J | grep -q 'reply Finished'" 60 && vert "AI: answer received as a stream ($(sh -c "$J" | tail -1 | sed 's/.*(//; s/)$//'))" || ko "AI: no finished answer ($(journal_extrait '' 4))"
grep -q '"stream":true' /tmp/faux-ia-requete.json && grep -q 'zzqx capitale' /tmp/faux-ia-requete.json \
  && vert "AI: streamed OpenAI request, the question travelled" || ko "AI: request received « $({ head -c 200 /tmp/faux-ia-requete.json; } 2>&1 | extrait '' 3) »"
hyprctl activewindow | grep -qi "^[[:space:]]*class: coquille-lanceur" && vert "AI: the launcher stays open on the answer" || ko "AI: launcher closed before the answer"
wtype -k Return
attendre '[ "$(wl-paste)" = "Local answer: zzqx capitale" ]' && vert "AI: Enter copies the answer" || ko "AI: clipboard « $({ wl-paste; } 2>&1 | extrait '' 3) »"
# AI off: nothing listens ⇒ the coquille says so.
kill $serveur 2>/dev/null; printf 'adresse = http://127.0.0.1:8098\n' > "$conf"
ouvrir lanceur ia
attendre 'hyprctl activewindow | grep -qi "^[[:space:]]*class: coquille-lanceur"' && { wtype 'zzqx deux'; wtype -k Return; } # mode ia: Enter sends the field, no search to wait for
attendre "$J | tail -1 | grep -q 'reply Error'" && vert "AI off: the coquille says so" || ko "AI off: $(journal_extrait '' 1)"
echap_si coquille-lanceur
rm -f "$conf" /tmp/faux-ia-requete.json
