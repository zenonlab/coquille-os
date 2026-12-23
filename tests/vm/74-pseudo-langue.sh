# couvre: coquille/src/i18n.rs coquille/src/i18n_plural.rs coquille/src/i18n_build.rs coquille/src/slint_tr.rs coquille/translations coquille/src/settings
# plafond: 40
# --- Pseudo-language (qps-ploc, Windows ships the same; catalogue generated at build since 07/12/2026). The coquille
# restarted under LANGUAGE=qps-ploc shows EVERY text accented and bracketed: a text in plain French or English escaped
# the catalogue, a text without its closing bracket was cut. Then the delivered language given back by the same door
# (environment unset, restarted): French again. Exception « pseudo » of guard 24: two stop/start pairs, nothing more.
FR="Son|Écrans|Fond d'écran|Souris et clavier|Cartes graphiques|Périphériques"
EN="Sound|Displays|Wallpaper|Mouse and keyboard|Graphics cards|Devices"
PRET="busctl --user call fr.coquille.Coquille /fr/coquille/Coquille fr.coquille.Coquille Pieces >/dev/null 2>&1"
noms() { coquille ordi liste coquille-reglages 2>/dev/null; }
systemctl --user set-environment LANGUAGE=qps-ploc
systemctl --user stop coquille.service
systemctl --user start coquille.service
attendre "$PRET" 80 || ko "pseudo: the coquille does not answer after its restart under qps-ploc"
ouvrir reglages son
attendre "coquille ordi liste coquille-reglages 2>/dev/null | grep -q '« \\['" 50 || ko "pseudo: Settings show no bracketed text under LANGUAGE=qps-ploc"
l=$(noms)
clair=$(printf '%s\n' "$l" | grep -oE "« ($FR|$EN) »" | tr '\n' ' ')
coupe=$(printf '%s\n' "$l" | grep -oE '« \[[^»]*»' | grep -v '\] »$' | tr '\n' ' ')
n=$(printf '%s\n' "$l" | grep -oE '« \[[^»]*\] »' | wc -l)
[ -z "$clair" ] && [ -z "$coupe" ] && [ "$n" -ge 6 ] \
  && vert "pseudo: $n texts of Settings bracketed, none escaped, none cut" \
  || ko "pseudo: escaped: ${clair:-none}; cut: ${coupe:-none}; bracketed: $n"
fermer_ouverte coquille-reglages
systemctl --user unset-environment LANGUAGE
systemctl --user stop coquille.service
systemctl --user start coquille.service
attendre "$PRET" 80 || ko "pseudo: the coquille does not answer after its restart in the delivered language"
ouvrir reglages son
attendre "coquille ordi liste coquille-reglages 2>/dev/null | grep -q '« Son »'" 50 \
  && vert "pseudo: delivered language given back, Settings French again" \
  || ko "pseudo: Settings not French again after LANGUAGE unset"
fermer_ouverte coquille-reglages
exit $rouge
