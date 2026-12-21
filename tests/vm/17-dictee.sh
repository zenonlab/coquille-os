# couvre: coquille/src/dictation coquille/src/pw tests/donnees
# plafond: 40
# --- Route 14: dictation (Super+H): a REAL French sentence (FLEURS, CC BY 4.0: « Pensez à l'itinéraire de
# ski comme à un itinéraire de randonnée similaire. ») played into the VM's virtual microphone (« Micro (VM) »,
# placed by vm_theme.sh) is TYPED in the active terminal; Escape (real key, shortcut placed by dictation) stops and
# the Escape shortcut is REMOVED. Canary model already installed by a first Super+H (download: outside this test) ---
# Escape WITHOUT modifier placed in Hyprland (paragraph of `hyprctl binds`: `modmask: 0` then `key: Escape`).
# 🛑 A STRING, never a function: `attendre` passes it to `sh -c`, a new shell where a function does not exist
# (« command not found », so `! echap_seul` always true: seen GREEN on sabotage on 28/11).
echap_seul="hyprctl binds | awk '/modmask:/ {m = \$2} /key: Escape\$/ && m == 0 {t = 1} END {exit !t}'"
rm -f /tmp/dictee-recue
hyprctl dispatch 'hl.dsp.exec_cmd("foot sh -c \"stty -icanon -echo; cat > /tmp/dictee-recue\"")' >/dev/null
attendre 'hyprctl activewindow | grep -qi "^[[:space:]]*class: foot"'
# Super+H TYPED ON THE KEYBOARD (ydotool: KEY_LEFTMETA = 125, KEY_H = 35), never D-Bus: proves the shortcut of
# hyprland.lua AND the piece. wtype would not trigger the shortcut (measured on 28/11).
super_h="ydotool key 125:1 35:1 35:0 125:0"
$super_h >/dev/null
attendre 'hyprctl layers | grep -q "namespace: coquille-dictee,"' && vert "dictation: Super+H on the keyboard places the pill" || ko "dictation: Super+H on the keyboard does not place the pill"
# 🛑 `pw-play --target micro-vm` is IGNORED: WirePlumber never links a playback to a SOURCE, it goes to the
# speaker (measured on 28/11: microphone recording = silence, RMS 0). Playback not linked, then explicit pw-link.
# 🛑 BOUNDED playback (20 s): not linked to the virtual microphone, pw-play never moves on and `wait` waited forever (bench
# cut at 90 s on 29/11). Virtual microphone missing = named RED, never a wait.
pw-link -i | grep -q '^micro-vm:input_MONO' || ko "dictation: virtual microphone « micro-vm » missing (vm_theme.sh places it)"
timeout 20 pw-play -P '{ node.autoconnect = false, node.name = phrase-dictee }' /tmp/theme/phrase-dictee.wav & lecture=$!
attendre "pw-link -o | grep -q '^phrase-dictee:'"
for o in $(pw-link -o | grep '^phrase-dictee:'); do pw-link "$o" micro-vm:input_MONO; done
wait $lecture
# Wait for the TEXT that proves the chain (6 words and an accent), NEVER for a precise word or for punctuation: Canary
# does not always punctuate (29/11, two runs: whole sentence without a full stop; waiting for the full stop took 15 s and the
# automatic stop, 10 s without speech, cut the stop checks that follow).
pret='[ "$(wc -w < /tmp/dictee-recue)" -ge 6 ] && grep -q "[éèêàùçôœ]" /tmp/dictee-recue'
n=0; until sh -c "$pret" 2>/dev/null || [ $n -ge 150 ]; do sleep 0.1; n=$((n+1)); done
texte=$(cat /tmp/dictee-recue 2>/dev/null)
# ⚠️ STABLE words only: the VM's audio graph (virtual source, software rendering) loses cycles under load
# (pw-top ERR, measured on 28/11: pw-record started AT THE SAME TIME hears « …d'ornement dissimulaire »). Quality is
# judged offline (`real_dictation`, 37 sentences); here we prove the CHAIN: microphone ⇒ model ⇒ accented text typed.
# 🛑 29/11: even the « stable » words no longer are (2 runs, PC at 4 % load: « étincelle de ski… météorite »,
# « ardeur de ski… nécessaire »): the criterion proves the CHAIN, never the words. A French sentence of at least 6 words,
# with an accent (UTF-8 text typed by wtype) MUST reach the terminal; punctuation is NOT required (see above).
mots=$(printf '%s' "$texte" | wc -w)
if [ "$mots" -ge 6 ] && printf '%s' "$texte" | grep -q '[éèêàùçôœ]'; then
  vert "dictation: sentence of $mots words typed in the terminal: « $(printf '%s' "$texte" | cut -c1-70)… »"
else ko "dictation: received « $texte » (expected: 6 words or more and an accent)"; fi
# 🛑 Listening CONTINUES after the 1st typed sentence: wtype's 1st key (evdev code 1) triggered dictation's Escape
# shortcut (dictation cut, 1st letter eaten: « nsuite », measured on 29/11); the coquille removes Escape during wtype.
# READABLE red (30/11, 11:29 pm: « cut the dictation » without saying whether the pill or Escape was missing; cause not
# measurable afterwards): the message names both states and the last dictation lines of the journal.
p_av=$(hyprctl layers | grep -c "namespace: coquille-dictee,")
[ "$p_av" -ge 1 ] && attendre "$echap_seul" && vert "dictation: listening continues after the typed sentence (Escape placed again)" \
  || ko "dictation: listening cut after typing (pill just after the sentence: $p_av; Escape placed now: $({ sh -c "$echap_seul" && echo yes || echo no; } 2>&1 | extrait '' 3); journal: $(journalctl --user -u coquille.service --since -30s -o cat 2>&1 | extrait -i dict 3))"
# 🛑 A « stop » is only proven if listening WAS RUNNING before: otherwise « pill missing » is true by default (seen GREEN on
# 29/11 while Super+H had never placed the pill). Without a pill before, the check is RED, never green.
pastille='hyprctl layers | grep -q "namespace: coquille-dictee,"'
if sh -c "$pastille"; then
  $super_h >/dev/null   # 2nd Super+H = stop (toggle, like Windows+H)
  attendre "! $pastille" && vert "dictation: 2nd Super+H on the keyboard stops" || ko "dictation: 2nd Super+H does not stop"
  attendre "! $echap_seul" && vert "dictation: Escape shortcut removed when stopped by Super+H" || ko "dictation: Escape stays captured after Super+H"
else ko "dictation: no listening in progress, stop by Super+H NOT proven"; fi
$super_h >/dev/null
if attendre "$pastille" && attendre "$echap_seul"; then
  ydotool key 1:1 1:0 >/dev/null   # Escape (KEY_ESC = 1), real key: goes through Hyprland's shortcut
  attendre "! $pastille" && vert "dictation: Escape stops" || ko "dictation: Escape does not stop"
  attendre "! $echap_seul" && vert "dictation: Escape shortcut removed when stopped" || ko "dictation: Escape stays captured by Hyprland"
else ko "dictation: Super+H did not restart listening, stop by Escape NOT proven"; fi
pkill -x foot
# Crash DURING listening: the restarted coquille MUST remove the Escape left placed (otherwise captured in every app).
ouvrir dictee ''; attendre "$echap_seul" || ko "dictation: Escape never placed, crash during listening NOT proven"
# Bench map (tests/banc/carte.sh): the coquille killed on purpose loses its counters ⇒ written BEFORE the crash, then
# those of the restarted coquille (startup included, where Escape is removed); pieces merged by carte.sh.
bus_cq="fr.coquille.Coquille /fr/coquille/Coquille fr.coquille.Coquille"
busctl --user call $bus_cq Couverture s /tmp/couverture/17-dictee+avant.profraw >/dev/null 2>&1
kill -9 "$(pgrep -x coquille)"
attendre 'systemctl --user is-active -q coquille.service && busctl --user call fr.coquille.Coquille /fr/coquille/Coquille fr.coquille.Coquille Pieces'
attendre "! $echap_seul" && vert "dictation: Escape removed at restart after a crash" || ko "dictation: Escape stayed captured after a crash"
busctl --user call $bus_cq Couverture s /tmp/couverture/17-dictee+apres.profraw >/dev/null 2>&1
