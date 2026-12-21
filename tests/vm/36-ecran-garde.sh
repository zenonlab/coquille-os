# couvre: coquille/src/settings coquille/src/settings_hypr.rs coquille/src/piece.rs hyprland.lua
# plafond: 40
# --- Settings > Screens: every change is a TRIAL (01/12, Windows: « Keep these display settings? »).
# « Conserver » MUST keep the screen (`-- coquille:ecran:<name>` block read again by the desktop config); « Rétablir » AND the
# automatic revert (15 s without an answer) MUST put back the old setting WITHOUT keeping anything (PC off during
# the trial = restarts on the old one). Original defect seen on 29/11: applied by hyprctl eval, never written.
f="$HOME/.config/coquille/hyprland.lua"
journal_repere
[ -f "$f" ] && sed -i '/^-- coquille:ecran:/,+1d' "$f"
ouvrir reglages ecrans
e=$(hyprctl monitors | awk '/^Monitor/ {print $2; exit}')
s0=$(ecran_champ "$e" scale)
# 1. Next scale, Appliquer, Conserver ⇒ kept.
cliquer_nom coquille "Échelle suivante de $e" || true
cliquer_nom coquille "Appliquer" || true
cliquer_nom coquille "Conserver" || true
attendre "$J | grep -q 'screen .* kept'" && grep -q "^-- coquille:ecran:" "$f" && grep -q "hl.monitor({ output = " "$f" \
  && vert "screens: Conserver keeps the screen ($(grep '^-- coquille:ecran:' "$f" | head -1 | cut -c13-))" \
  || ko "screens: nothing kept after Conserver ($(journal_extrait '' 2))"
config_hypr_ok \
  && vert "screens: the desktop config reads the kept screen again without error" || ko "screens: desktop config in error with the kept screen"
# 2. « previous » RIGHT after (29/11: went to 2, index read too early), Appliquer, Conserver ⇒ starting scale.
cliquer_nom coquille "Échelle précédente de $e" || true
cliquer_nom coquille "Appliquer" || true
cliquer_nom coquille "Conserver" || true
attendre "[ \"\$(hyprctl monitors | awk -v e=$e '\$1 == \"Monitor\" {m = (\$2 == e)} m && \$1 == \"scale:\" {print \$2; exit}')\" = \"$s0\" ]" && vert "screens: scale of $e put back to $s0 (read at its real change)" || ko "screens: scale of $e at $({ ecran_champ "$e" scale; } 2>&1 | extrait '' 3) instead of $s0 (read too early?)"
garde=$(grep -A1 "^-- coquille:ecran:$e" "$f")
tourne="hyprctl monitors | awk -v e=$e '\$1 == \"Monitor\" {m = (\$2 == e)} m && \$1 == \"transform:\" {print \$2; exit}' | grep -qx"
# 3. Portrait rotation, Appliquer ⇒ rotated; Rétablir ⇒ landscape, nothing kept.
deplier_avance "$e"
cliquer_nom coquille "Rotation suivante de $e" || true
cliquer_nom coquille "Appliquer" || true
attendre "$tourne 1" && vert "screens: rotation trial applied without waiting" || ko "screens: rotation not applied (transform $({ ecran_champ "$e" transform; } 2>&1 | extrait '' 3))"
cliquer_nom coquille "Rétablir" || true
attendre "$tourne 0" && [ "$(grep -A1 "^-- coquille:ecran:$e" "$f")" = "$garde" ] \
  && vert "screens: Rétablir puts back the old setting, nothing kept" || ko "screens: Rétablir (transform $({ ecran_champ "$e" transform; } 2>&1 | extrait '' 3), kept: $(extrait_fichier "$f" -A1 "^-- coquille:ecran:$e" 1))"
# 4. Same trial WITHOUT an answer ⇒ automatic revert after 15 s, nothing kept.
cliquer_nom coquille "Rotation suivante de $e" || true
cliquer_nom coquille "Appliquer" || true
attendre "$tourne 1" && attendre "$tourne 0" 200 && attendre "$J | grep -q 'screen $e restored'" && [ "$(grep -A1 "^-- coquille:ecran:$e" "$f")" = "$garde" ] \
  && vert "screens: automatic revert without an answer, nothing kept" || ko "screens: no automatic revert (transform $({ ecran_champ "$e" transform; } 2>&1 | extrait '' 3))"
fermer_ouverte coquille-reglages
