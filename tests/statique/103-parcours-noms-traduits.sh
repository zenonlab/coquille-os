# A VM route reaches the shell's controls by the name the bench VM SHOWS, and the bench VM runs in French: a route
# that asks for the English source text of a translated control (« VPN password » instead of « Mot de passe du VPN »)
# can never find it. Paid on 05/12/2026 four times in one day (routes 19, 38, 70, 71: red until read by hand). Names
# are taken from `cliquer_nom coquille-…` and from `coquille ordi liste coquille-… | grep -q` in every route, compared
# with the msgid → msgstr pairs of translations/fr.po. A name that is also a French text somewhere (homonym) passes.
# couvre: tests/vm coquille/translations/fr.po
# sabotage: a route clicks a control by its English source name ; a route waits for an English source name in the list
. "$(dirname "$0")/commun.sh"
d=$(mktemp -d)
juger() {   # juger <fr.po> <route>... : one line per route asking for an untranslated source text
  LC_ALL=C awk '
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
        sub(/^cliquer_nom coquille-[a-z-]+ "/, "", m); sub(/"$/, "", m); juge(m)
      }
      l = $0
      while (match(l, /ordi liste coquille-[a-z-]+[^|]*\| *grep -q "[^"$]+"/)) {
        m = substr(l, RSTART, RLENGTH); l = substr(l, RSTART + RLENGTH)
        sub(/^[^|]*\| *grep -q "/, "", m); sub(/"$/, "", m); sub(/^« /, "", m); sub(/ »$/, "", m); juge(m)
      }
    }' "$@"
}
po="$racine/coquille/translations/fr.po"
r=$(juger "$po" "$racine"/tests/vm/[0-9]*.sh)
[ -z "$r" ] && ok "VM routes: every shell control asked for by its French name (the language the bench VM shows)" || ko "VM routes: $(echo "$r" | sed "s|$racine/||" | tr '\n' ';')"
a=""
sab() { [ -n "$(juger "$po" "$d/r.sh")" ] || a="$a [$s]"; }
s="click by English name"; printf 'cliquer_nom coquille-reglages "VPN password"\n' > "$d/r.sh"; sab
s="wait for English name"; printf "attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q \"« VPN password »\"'\n" > "$d/r.sh"; sab
# Control: the French name and a commented line are never accused.
printf 'cliquer_nom coquille-reglages "Mot de passe du VPN"\n# cliquer_nom coquille-reglages "VPN password"\n' > "$d/r.sh"
[ -z "$(juger "$po" "$d/r.sh")" ] || a="$a [French name accused]"
rm -rf "$d"
[ -z "$a" ] && ok "sabotages seen red" || ko "sabotage not seen:$a"
exit $rouge
