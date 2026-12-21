#!/bin/sh
# `after` of assay's vm step: output of the routes played on the input ⇒ coverage map (tests/banc/carte.sh: lines
# executed by each GREEN route), so that a change of the socle replays only the routes concerned.
# 🛑 Only if the programme placed is the one of THIS tree (mark of the programme step): otherwise the map would lie.
. tests/banc/assay/commun.sh
cat > /tmp/banc-parcours.txt
[ "$(cat "$ASSAY_STATE/programme" 2>/dev/null)" = "$(g rev-parse "$ASSAY_TREE:coquille")" ] || exit 0
sh tests/banc/carte.sh enregistrer "$PWD" "$ASSAY_TREE" /tmp/banc-parcours.txt
