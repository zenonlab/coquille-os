#!/bin/sh
# In the bench VM: the dictation model is INSTALLED BY THE COQUILLE, as at a user's first Super+H (its own addresses
# and fingerprints, coquille/src/dictation/model.rs: never a copy here). Routes 17 and 87 expect it in place: they
# judge dictation, not a 400 MB download. Rerunnable: a model already there only loads. Bound 10 min (the download).
export XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus
HYPRLAND_INSTANCE_SIGNATURE=$(ls -t "$XDG_RUNTIME_DIR/hypr" | head -1); export HYPRLAND_INSTANCE_SIGNATURE
bascule() { busctl --user call fr.coquille.Coquille /fr/coquille/Coquille fr.coquille.Coquille Ouvrir ss dictee '' > /dev/null; }
dit() { journalctl --user -u coquille.service --after-cursor "$repere" -o cat --no-pager; }
finie() { dit | grep -q 'model ready\|installation: step'; }
pastille() { hyprctl layers | grep -q 'namespace: coquille-dictee,'; }
repere=$(journalctl --user -n 1 --show-cursor --no-pager | sed -n 's/^-- cursor: //p')
[ -n "$repere" ] || { echo "ROUGE: no journal cursor: the model's installation could not be followed"; exit 1; }
bascule || { echo "ROUGE: the coquille refused to open dictation"; exit 1; }
n=0; until finie || [ "$n" -ge 1200 ]; do sleep 0.5; n=$((n + 1)); done
dit | grep -q 'model ready' || { echo "ROUGE: dictation model not installed ($((n / 2)) s); the coquille's journal:"; dit | tail -n 15; exit 1; }
# Listening is switched off again (toggle), unless its own silence stop came first.
if pastille; then bascule; fi
n=0; until ! pastille || [ "$n" -ge 50 ]; do sleep 0.1; n=$((n + 1)); done
[ "$n" -lt 50 ] || { echo "ROUGE: dictation still listening 5 s after its stop"; exit 1; }
echo "dictation: $(dit | grep 'model ready' | tail -n 1)"
