# couvre: coquille/src/settings/date.rs coquille/src/settings/keys.rs coquille/src/settings/input coquille/src/settings/common.slint
# plafond: 30
# --- Regional format (code of 07/12, doc coquille-date-langue.md): Settings > Date and language « Next regional
# format » + « Apply the format » (administrator's password, locale1 SetLocale) writes LC_TIME and LC_NUMERIC with
# LANG kept; the key `regional-format` does the same; a format equal to the language is written equal to LANG, which
# locale1 removes (SetLocale MERGES: an omitted variable would stay), so NO variable is left (delivered
# state: none). locale1 set-locale is auth_admin_keep: after the first password the key calls ask nothing (route 72).
loc() { localectl status | tr ' ' '\n' | sed -n "s/^$1=//p" | head -1; }
etat() { localectl status | tr -s ' ' | tr '\n' ' '; }
l0=$(loc LANG)
[ -z "$(loc LC_TIME)$(loc LC_NUMERIC)" ] || ko "format: delivered state already holds a format ($({ etat; } 2>&1 | extrait '' 3))"
ouvrir reglages date-langue
attendre "coquille ordi liste coquille-reglages 2>/dev/null | grep -q '« Format régional suivant »'" 50 || ko "format: « Format régional suivant » missing from Settings > Date and language"
cliquer_nom coquille-reglages "Format régional suivant"
cliquer_nom coquille-reglages "Appliquer le format"
mdp_admin "format"
attendre "localectl status | grep -q 'LC_TIME='" 50 || ko "format: no LC_TIME after « Appliquer le format » ($({ etat; } 2>&1 | extrait '' 3))"
t1=$(loc LC_TIME)
[ -n "$t1" ] && [ "$t1" = "$(loc LC_NUMERIC)" ] && [ "$(loc LANG)" = "$l0" ] \
  && vert "format: Settings applied $t1 to LC_TIME and LC_NUMERIC, LANG $l0 kept" || ko "format: after Settings ($({ etat; } 2>&1 | extrait '' 3))"
fermer_ouverte coquille-reglages
# By the key: back to the language (no variable), the Settings' format again (both written), then delivered state.
[ "$(coquille reglage regional-format "$l0")" = "$l0" ] && attendre "! localectl status | grep -q 'LC_TIME=\|LC_NUMERIC='" 50 \
  && vert "format: key regional-format $l0 = the language, no format variable left" || ko "format: key back to $l0 ($({ etat; } 2>&1 | extrait '' 3))"
[ "$(coquille reglage regional-format "$t1")" = "$t1" ] && attendre "localectl status | grep -q 'LC_NUMERIC=$t1'" 50 \
  && [ "$(loc LC_TIME)" = "$t1" ] && [ "$(loc LANG)" = "$l0" ] \
  && vert "format: key regional-format $t1 writes LC_TIME and LC_NUMERIC, LANG kept" || ko "format: key $t1 ($({ etat; } 2>&1 | extrait '' 3))"
[ "$(coquille reglage regional-format "$l0")" = "$l0" ] && attendre "! localectl status | grep -q 'LC_TIME=\|LC_NUMERIC='" 50 \
  || ko "format: delivered state not given back ($({ etat; } 2>&1 | extrait '' 3))"
exit $rouge
