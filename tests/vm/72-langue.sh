# couvre: coquille/src/i18n.rs coquille/src/i18n_plural.rs coquille/src/i18n_build.rs coquille/src/slint_tr.rs coquille/src/bridge/mod.rs coquille/src/bridge/drawing.rs coquille/translations hyprland.lua coquille/src/settings/date.rs coquille/src/piece.rs
# plafond: 30
# --- Interface language (goal of 05/12/2026, step 3; LIVE since 07/12/2026), read by name (AT-SPI) like a user. The
# delivered VM session is French (the operator's machine): Settings wholly in French, no English label left. The
# SYSTEM language changed in Settings > Date and language (administrator's password, polkit) ⇒ the coquille follows AT
# ONCE, never restarted (same process): Settings in English, the source language, no French label left (only French
# is shipped: any other system language shows English). Then the delivered language given back by the SAME door, and
# the coquille French again, still the same process. Windows and macOS ask to sign out.
FR="Son|Écrans|Fond d'écran|Souris et clavier|Cartes graphiques|Périphériques"
EN="Sound|Displays|Wallpaper|Mouse and keyboard|Graphics cards|Devices"
noms() { coquille ordi liste coquille-reglages 2>/dev/null; }
manquants() {   # manquants <a|b|c> : the labels of the list NOT shown by name, space separated
  _m_l=$(noms); _m_r=""; _m_ifs=$IFS; IFS='|'
  for _m_n in $1; do printf '%s\n' "$_m_l" | grep -qF "« $_m_n »" || _m_r="$_m_r [$_m_n]"; done
  IFS=$_m_ifs; echo "$_m_r"
}
restes() { noms | grep -oE "« ($1) »" | tr '\n' ' '; }   # restes <a|b|c> : labels of the OTHER language still shown
lang() { localectl status | sed -n 's/.*LANG=\([^ ]*\).*/\1/p' | head -1; }
l0=$(lang); pid=$(pgrep -x coquille)
ouvrir reglages son
attendre "coquille ordi liste coquille-reglages 2>/dev/null | grep -q '« Son »'" 50 || ko "language: Settings absent or not French (system: ${l0:-no language})"
m=$(manquants "$FR"); e=$(restes "$EN")
[ -z "$m" ] && [ -z "$e" ] && vert "language: French session, Settings wholly in French" \
  || ko "language: French session, missing:${m:- none}; English left: ${e:-none}"
# appliquer <« next language »> <« apply »> <system language before> <ask|kept>: next language chosen, applied with
# the password (ask: the first time). `kept`: no password asked, polkit keeps the authorisation (locale1 set-locale is
# auth_admin_keep, measured 07/12: the 2nd Apply changed the language 1 s later with no request).
appliquer() {
  cliquer_nom coquille-reglages "$1"
  cliquer_nom coquille-reglages "$2"
  [ "$4" = kept ] || mdp_admin "language"
  attendre "[ \"\$(localectl status | sed -n 's/.*LANG=\([^ ]*\).*/\1/p' | head -1)\" != '$3' ]" 50 || ko "language: system language still $3 after Apply"
}
ouvrir reglages date-langue
attendre "coquille ordi liste coquille-reglages 2>/dev/null | grep -q '« Langue suivante »'" 50 || ko "language: « Langue suivante » missing from Settings > Date and language"
appliquer "Langue suivante" "Appliquer la langue" "$l0" ask
l1=$(lang)
ouvrir reglages son
attendre "coquille ordi liste coquille-reglages 2>/dev/null | grep -q '« Sound »'" 50 || ko "language: system language $l1, Settings not English live"
m=$(manquants "$EN"); f=$(restes "$FR")
[ -z "$m" ] && [ -z "$f" ] && [ "$(pgrep -x coquille)" = "$pid" ] \
  && vert "language: system language $l1 applied, Settings in English LIVE, coquille not restarted" \
  || ko "language: $l1 applied, missing:${m:- none}; French left: ${f:-none}; coquille $pid ⇒ $({ pgrep -x coquille; } 2>&1 | extrait '' 3)"
# Delivered state: the next languages applied in turn (English labels now) until the system is back on $l0.
ouvrir reglages date-langue
n=0
while [ "$(lang)" != "$l0" ] && [ $n -lt 4 ]; do
  attendre "coquille ordi liste coquille-reglages 2>/dev/null | grep -q '« Next language »'" 50 || ko "language: « Next language » missing (system $({ lang; } 2>&1 | extrait '' 3))"
  appliquer "Next language" "Apply the language" "$(lang)" kept; n=$((n + 1))
done
[ "$(lang)" = "$l0" ] || ko "language: the delivered language not given back ($l0, system $({ lang; } 2>&1 | extrait '' 3))"
ouvrir reglages son
attendre "coquille ordi liste coquille-reglages 2>/dev/null | grep -q '« Son »'" 50 && [ "$(pgrep -x coquille)" = "$pid" ] \
  && vert "language: $l0 given back by the same door, Settings French again live" \
  || ko "language: $l0 given back, Settings not French again (coquille $pid ⇒ $({ pgrep -x coquille; } 2>&1 | extrait '' 3))"
fermer_ouverte coquille-reglages
exit $rouge
