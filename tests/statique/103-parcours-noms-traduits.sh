# A VM route reaches the shell's controls by the name the bench VM SHOWS, and the bench VM runs in French: a route
# that asks for the English source text of a translated control (« VPN password » instead of « Mot de passe du VPN »)
# can never find it. Paid on 05/12/2026 four times in one day (routes 19, 38, 70, 71: red until read by hand). Names
# are taken from `cliquer_nom coquille-…` and from `coquille ordi liste coquille-… | grep -q` in every route, compared
# with the msgid → msgstr pairs of translations/fr.po. A name that is also a French text somewhere (homonym) passes.
# A TAB of the launcher is announced « Mode: <title> », never by its title alone: « Aide » is a French text, so it passed
# here and no control bore it (28/12/2026, route 05 red after 5 s, the product was right). Titles are read in name_mode.
# couvre: tests/vm coquille/translations/fr.po coquille/src/launcher/state.rs
# sabotage: a route clicks a control by its English source name ; a route waits for an English source name in the list ; a tab of the launcher is clicked by its title alone
. "$(dirname "$0")/commun.sh"
d=$(mktemp -d)
juger() {   # juger <fr.po> <route>... : one line per route asking for an untranslated source text
  LC_ALL=C awk -v titres="$titres" '
    BEGIN { nt = split(titres, t, "|"); for (i = 1; i <= nt; i++) onglet[t[i]] = 1 }
    FNR == NR {
      if ($0 ~ /^msgid "/) id = substr($0, 8, length($0) - 8)
      else if ($0 ~ /^msgstr "/) { s = substr($0, 9, length($0) - 9); if (s != "") fr[s] = 1; if (id != "" && s != "" && s != id) tr[id] = s; id = "" }
      next
    }
    /^[ \t]*#/ { next }
    function juge(nom) { if ((nom in tr) && !(nom in fr)) print FILENAME ":" FNR ": « " nom " » is the English source, the French VM shows « " tr[nom] " »" }
    {
      l = $0
      while (match(l, /cliquer_nom coquille-[a-z-]+ "[^"$]+"/)) {
        m = substr(l, RSTART, RLENGTH); l = substr(l, RSTART + RLENGTH)
        lanceur = (m ~ /^cliquer_nom coquille-lanceur /)
        sub(/^cliquer_nom coquille-[a-z-]+ "/, "", m); sub(/"$/, "", m); juge(m)
        for (o in onglet) if (lanceur && m == ((o in tr) ? tr[o] : o)) print FILENAME ":" FNR ": « " m " » is the title of a tab, the launcher announces « Mode : " m " »"
      }
      l = $0
      while (match(l, /ordi liste coquille-[a-z-]+[^|]*\| *grep -q "[^"$]+"/)) {
        m = substr(l, RSTART, RLENGTH); l = substr(l, RSTART + RLENGTH)
        sub(/^[^|]*\| *grep -q "/, "", m); sub(/"$/, "", m); sub(/^« /, "", m); sub(/ »$/, "", m); juge(m)
      }
    }' "$@"
}
po="$racine/coquille/translations/fr.po"
titres=$(awk '/^pub fn name_mode/ { d = 1 } d && /tr!/ { split($0, q, "\""); printf "%s|", q[2] } d && /^}/ { exit }' "$racine/coquille/src/launcher/state.rs")
has "$titres" '|Help|' && ok "launcher: the titles of its tabs are read in name_mode" || ko "launcher: titles of the tabs unread in state.rs (name_mode): « $titres »"
r=$(juger "$po" "$racine"/tests/vm/[0-9]*.sh)
[ -z "$r" ] && ok "VM routes: every shell control asked for by its French name (the language the bench VM shows)" || ko "VM routes: $(echo "$r" | sed "s|$racine/||" | tr '\n' ';')"
a=""
sab() { [ -n "$(juger "$po" "$d/r.sh")" ] || a="$a [$s]"; }
s="click by English name"; printf 'cliquer_nom coquille-reglages "VPN password"\n' > "$d/r.sh"; sab
s="wait for English name"; printf "attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q \"« VPN password »\"'\n" > "$d/r.sh"; sab
s="launcher tab by its title"; printf 'cliquer_nom coquille-lanceur "Aide"\n' > "$d/r.sh"; sab
# Control: the French name and a commented line are never accused.
printf 'cliquer_nom coquille-reglages "Mot de passe du VPN"\ncliquer_nom coquille-lanceur "Mode : Aide"\n# cliquer_nom coquille-reglages "VPN password"\n' > "$d/r.sh"
[ -z "$(juger "$po" "$d/r.sh")" ] || a="$a [French name accused]"
rm -rf "$d"
[ -z "$a" ] && ok "sabotages seen red" || ko "sabotage not seen:$a"
exit $rouge
