# couvre: coquille/src/dictation coquille/src/pw coquille/src/switches.rs coquille/src/settings/access_piece.rs coquille/src/settings/input coquille/src/settings/keys.rs tests/donnees
# plafond: 60
# --- LIVE CAPTIONS (OS gap 20/21, doc coquille-sous-titres.md): off by default; turned on BY NAME in Settings >
# Accessibility (« Sous-titres en direct ») ⇒ the caption bar `coquille-sous-titres` appears and the dictation engine
# listens to the SOUND OUTPUT (monitor of the default sink); the FLEURS sentence (CC BY 4.0, « Pensez à l'itinéraire de
# ski comme à un itinéraire de randonnée similaire. ») played to the VM's speakers « Haut-parleurs (VM) » (placed by
# vm_theme.sh) shows on the bar, read BY NAME (AT-SPI label). Turned off ⇒ bar gone, computation thread gone (0 at
# rest). Model already installed (route 17's first Super+H: download outside this test).
# ⚠️ The words judged are the stable ones of route 17 (« ski » survived every measured run); the CHAIN is what is proven.
coquille reglage live-captions off >/dev/null
journal_repere
fermer_fenetre coquille-reglages
ouvrir reglages accessibilite
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "« Sous-titres en direct »"' || ko "captions: switch « Sous-titres en direct » missing in Settings > Accessibility"
cliquer_nom coquille-reglages "Sous-titres en direct"
attendre 'hyprctl layers | grep -q "namespace: coquille-sous-titres,"' 50 && attendre "$J | grep -q 'live captions listening to the sound output'" 50 \
  && vert "captions: turned on by name, caption bar shown, listening to the sound output" \
  || ko "captions: not listening after the click ($(journal_extrait -i 'caption\|dictation' 3))"
attendre "$J | grep -q 'model ready'" 80 || ko "captions: the model never got ready ($(journal_extrait -i 'dictation' 2))"
# Played to the DEFAULT output (the speakers sink): what any application does. Bounded (20 s): never an endless wait.
timeout 20 pw-play /tmp/theme/phrase-dictee.wav
lu='coquille ordi liste coquille-sous-titres 2>/dev/null | grep -qiE "ski|itin|randonn"'
attendre "$lu" 150 \
  && vert "captions: the played sentence is shown, read by name: $(coquille ordi liste coquille-sous-titres 2>/dev/null | head -1 | cut -c1-90)" \
  || ko "captions: sentence not shown (bar: $(coquille ordi liste coquille-sous-titres 2>&1 | extrait '' 1); journal: $(journal_extrait -i 'captions' 2))"
cliquer_nom coquille-reglages "Sous-titres en direct"
attendre '! hyprctl layers | grep -q "namespace: coquille-sous-titres,"' 50 \
  && attendre '! grep -qx coquille-dictee /proc/$(pgrep -x coquille)/task/*/comm' 80 \
  && vert "captions: turned off, bar gone, computation thread gone" \
  || ko "captions: still running after off (journal: $(journal_extrait -i 'caption' 2))"
# Delivered state: switch off.
[ "$(coquille reglage live-captions off)" = off ] || ko "captions: key live-captions off refused"
fermer_ouverte coquille-reglages
exit $rouge
