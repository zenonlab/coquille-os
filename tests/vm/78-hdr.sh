# couvre: coquille/src/settings/screens.rs coquille/src/settings/screens_piece.rs coquille/src/settings/display coquille/src/settings/common.slint coquille/src/settings_hypr.rs
# plafond: 30
# --- HDR in Settings > Displays (OS gap 21/21, code of 07/12, doc coquille-ecrans-hyprland.md): off by default,
# offered as a 15 s TRIAL like every screen change (route 36). « Next HDR » + « Appliquer » puts the screen on trial,
# « Rétablir » restores it and keeps NOTHING: the kept block of the screen is the same as before (never cm = "hdr").
# The real HDR image is proven on the real machine only (no HDR output in the VM).
f="$HOME/.config/coquille/hyprland.lua"
journal_repere
ouvrir reglages ecrans
e=$(hyprctl monitors | awk '/^Monitor/ {print $2; exit}')
deplier_avance "$e"
attendre "coquille ordi liste coquille-reglages 2>/dev/null | grep -q 'HDR de $e: Désactivée'" 50 || ko "hdr: the Choice's value « HDR de $e: Désactivée » is not readable by name (task 39, guard 129)"
garde=$(grep -A1 "^-- coquille:ecran:$e" "$f" 2>/dev/null)
case "$garde" in *'cm = "hdr"'*) ko "hdr: delivered state already kept in HDR ($garde)" ;; esac
cliquer_nom coquille "HDR suivant de $e" || true
cliquer_nom coquille "Appliquer" || true
attendre "$J | grep -q 'screen $e on trial'" || ko "hdr: no trial after Appliquer ($(journal_extrait '' 2))"
cliquer_nom coquille "Rétablir" || true
attendre "$J | grep -q 'screen $e restored'" && [ "$(grep -A1 "^-- coquille:ecran:$e" "$f" 2>/dev/null)" = "$garde" ] \
  && vert "hdr: tried on $e then Rétablir, nothing kept" \
  || ko "hdr: after Rétablir (kept: $(extrait_fichier "$f" -A1 "^-- coquille:ecran:$e" 1); journal: $(journal_extrait '' 2))"
config_hypr_ok || ko "hdr: desktop config in error after the HDR trial"
fermer_ouverte coquille-reglages
exit $rouge
