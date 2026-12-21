# The coquille's journal is ENGLISH whatever the session's language (porte `echec`, labels logged by their msgid):
# a VM route that waits for a FRENCH text in it (« demande … pour », « Trouvé, non associé », « Cache des paquets »)
# waits for a line that no longer exists and goes red after its whole timeout. Paid on 05/12/2026 six times (routes
# 28, 50, 40, then 31, 43, 48 found by a sweep). Patterns are taken from `grep` on the coquille's journal (`$J`,
# `journalctl … -u coquille`) in every route; one is RED if it holds a French translation (msgstr of fr.po that
# differs from its msgid, 6 characters at least) or a French accented letter.
# A pattern a route WAITS for (`grep -q`, on the coquille's own journal: never coquille-tor or another unit) is
# RED too when one of its words (4 letters or more) is written nowhere in coquille/src nor elsewhere in the route
# (its own file names, packages): a renamed name (« reply Finie », « reply Erreur », « EtatParefeu » after the 05/12
# English names) waits for a line the coquille never writes (06/12: 27 and 46 red in the background queue).
# Shell variables inside a pattern ($_apres) are not words. Since 07/12 a DIAGNOSTIC grep (the excerpt a `ko` prints)
# is judged too (42 « logiciel », 39 « alimentation »: a red printed an empty excerpt), a word's prefix allowed;
# each grep is judged on its own `$(…)` segment (31 greps kdeconnectd's journal on the same line: never accused).
# couvre: tests/vm coquille/translations/fr.po coquille/src
# sabotage: a route waits for a French label in the journal ; a route waits for an accented word in the journal ; a route waits for a name the coquille no longer writes ; a ko prints a journal excerpt grepped on a French word
. "$(dirname "$0")/commun.sh"
d=$(mktemp -d)
# Every word of 4 letters or more written in the coquille's sources, one per line (the journal can only hold these).
grep -rhoE '[A-Za-z]{4,}' "$racine/coquille/src" | sort -u > "$d/mots"
# Every word of the texts the coquille LOGS (journal lines, messages through the `failure` door).
grep -rhoE '(eprintln!|n_!|println!)\("[^"]*"' "$racine/coquille/src" | grep -oE '[A-Za-z]{4,}' | sort -u > "$d/ecrits"
juger() {   # juger <fr.po> <route>... : one line per French pattern read from the coquille's journal
  LC_ALL=C.UTF-8 awk -v mots="$d/mots" -v ecrits="$d/ecrits" '
    BEGIN { while ((getline w < mots) > 0) src[w] = 1; while ((getline w < ecrits) > 0) ecrit = ecrit " " w; ecrit_min = tolower(ecrit) }
    FNR == NR {
      if ($0 ~ /^msgid "/) id = substr($0, 8, length($0) - 8)
      else if ($0 ~ /^msgstr "/) { s = substr($0, 9, length($0) - 9); if (s != "" && s != id && length(s) >= 6 && s !~ /[{]/) fr[s] = 1; id = "" }
      next
    }
    /^[ \t]*#/ { next }
    FILENAME != cur { cur = FILENAME; delete own; while ((getline x < FILENAME) > 0) if (x !~ /\$J|journalctl|^[ \t]*#/) { while (match(x, /[A-Za-z]{4,}/)) { own[substr(x, RSTART, RLENGTH)] = 1; x = substr(x, RSTART + RLENGTH) } } close(FILENAME) }
    !/\$J|journalctl[^|]*-u coquille([^-a-z]|$)/ { next }
    function juge(p,   s) {
      if (p ~ /[àâçéèêëîïôûùü]/) { print FILENAME ":" FNR ": « " p " » has a French letter, the journal is English"; return }
      for (s in fr) if (index(p, s)) { print FILENAME ":" FNR ": « " p " » holds the French « " s " », the journal is English"; return }
      q = p; gsub(/\$[_A-Za-z0-9]+/, "", q)
      if (attend) {
        while (match(q, /[A-Za-z]{4,}/)) {
          w = substr(q, RSTART, RLENGTH); q = substr(q, RSTART + RLENGTH)
          if (!(w in src) && !(w in own)) { print FILENAME ":" FNR ": « " p " » waits for « " w " », written nowhere in coquille/src"; return }
        }
        return
      }
      # DIAGNOSTIC grep (the excerpt a `ko` prints): blind when NONE of its words is in a text the coquille LOGS
      # (eprintln!/n_! literals, never comments: « logiciel » sits in French comments) nor in the route itself.
      # A prefix counts (« accessibilit » ⊂ « accessibility »), case folded under -i.
      aveugle = ""
      while (match(q, /[A-Za-z]{4,}/)) {
        w = substr(q, RSTART, RLENGTH); q = substr(q, RSTART + RLENGTH)
        if (w in own || index(casse ? ecrit_min : ecrit, casse ? tolower(w) : w)) return
        if (aveugle == "") aveugle = w
      }
      if (aveugle != "") print FILENAME ":" FNR ": « " p " » reads « " aveugle " », a word the coquille never logs: the red would print nothing"
    }
    # Does THIS grep read the coquille journal? Its own `$(…)` segment (text since the last `$(` before it) must
    # name it: a line can also grep another journal (31: kdeconnectd) or a file, never accused.
    function du_journal(debut,   pre) {
      pre = substr($0, 1, debut - 1)
      while (match(pre, /\$\(/)) pre = substr(pre, RSTART + 2)
      return pre ~ /\$J|journalctl[^|]*-u coquille([^-a-z]|$)/
    }
    {
      for (g = 1; g <= 2; g++) {
        l = $0; o = 0
        motif = (g == 1) ? "grep +(-[a-zA-Z]+ +)*\047[^\047]*\047" : "grep +(-[a-zA-Z]+ +)*\"[^\"]*\""
        while (match(l, motif)) {
          m = substr(l, RSTART, RLENGTH); p0 = o + RSTART; o += RSTART + RLENGTH - 1; l = substr(l, RSTART + RLENGTH)
          if (!du_journal(p0)) continue
          attend = (m ~ /^grep +-[a-zA-Z]*q/); casse = (m ~ /^grep +-[a-zA-Z]*i/)
          sub(/^[^\047"]*[\047"]/, "", m); sub(/[\047"]$/, "", m); juge(m)
        }
      }
    }' "$@"
}
po="$racine/coquille/translations/fr.po"
r=$(juger "$po" "$racine"/tests/vm/[0-9]*.sh)
[ -z "$r" ] && ok "VM routes: every text read from the coquille's journal is English" || ko "VM routes: $(echo "$r" | sed "s|$racine/||" | tr '\n' ';')"
a=""
sab() { [ -n "$(juger "$po" "$d/r.sh")" ] || a="$a [$s]"; }
s="French label"; printf "attendre \"\$J | grep -q 'cleaned: Cache des paquets'\"\n" > "$d/r.sh"; sab
s="accented word"; printf "journalctl --user -u coquille -o cat | grep -q \"demande pour l'écran\"\n" > "$d/r.sh"; sab
s="renamed name"; printf "attendre \"\$J | grep -q 'EtatParefeu (code Some(0))'\"\n" > "$d/r.sh"; sab
s="blind diagnostic"; printf "x || ko \"not installed (\$(sh -c \"\$J\" | grep 'logiciel' | tail -1))\"\n" > "$d/r.sh"; sab
# Control: the English text, a commented line and a French name read OUTSIDE the journal are never accused.
printf "attendre \"\$J | grep -q 'cleaned: Package cache'\"\n# attendre \"\$J | grep -q 'Cache des paquets'\"\ncoquille ordi liste coquille-reglages | grep -q 'Cache des paquets'\nx || ko \"(\$(sh -c \"\$J\" | grep -i 'accessibilit' | tail -1); \$(journalctl _COMM=kdeconnectd | grep 'discover'))\"\n" > "$d/r.sh"
[ -z "$(juger "$po" "$d/r.sh")" ] || a="$a [English text accused]"
rm -rf "$d"
[ -z "$a" ] && ok "sabotages seen red" || ko "sabotage not seen:$a"
exit $rouge
