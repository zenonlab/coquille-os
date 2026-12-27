# The EVIDENCE of a VM route's red goes through ONE door: `extrait` / `journal_extrait` / `extrait_fichier` of
# tests/vm/commun.sh, which never returns empty (nothing matched ⇒ it says so, with the size and last line of the
# source; missing file ⇒ named). Paid on 10/12/2026: route 93 red twice, its extract `$(grep '^(error:…)' journal |
# tail -4)` came back EMPTY and the cause stayed invisible; that pipe had been copied ~80 times across 27 routes.
# Refused in a `ko "…"` message: `$(sh -c "$J" | grep|tail …)` and `$([sudo -n] grep … <file>)` (a count `grep -c`
# never comes back empty: allowed). Since 12/12 also any `| grep` fed by a pipe (with or without tail) and a `$(cat F)`
# whose first pipe is not the door (28 extracts moved to the door that day). Since 13/12 also a `| head` and an input
# redirection `$(tr … < F)` (79 and 80 printed nothing on an empty list or a missing file).
# Since 13/12 an ALLOW-LIST (tests/outils/porte-ko.py): every top-level $( ) of a ko message ends in the door or
# is a count; 253 other substitutions wrapped that day. The door itself is EXECUTED here.
# couvre: tests/vm tests/outils/porte-ko.py
# sabotage: a red with a hand-filtered journal extract ; a red with a hand-filtered file extract ; the door returns empty when nothing matches ; the door returns empty on a missing file
. "$(dirname "$0")/commun.sh"
d=$(mktemp -d)
juger() {   # juger <route>... : one line per evidence of a red that does not end in the door (allow-list)
  python3 "$racine/tests/outils/porte-ko.py" check "$@" | sed 's/$/ (evidence outside the extrait door)/'
}
r=$(juger "$racine"/tests/vm/[0-9]*.sh)
[ -z "$r" ] && ok "VM routes: every red extract goes through the extrait door" || ko "VM routes: $(echo "$r" | sed "s|$racine/||" | tr '\n' ';' | cut -c1-600)"
# The door, executed (its definitions read from commun.sh, nothing else of it runs).
porte="$d/porte.sh"
sed -n '/^extrait() {/,/^}/p; /^journal_extrait()/p; /^extrait_fichier()/p' "$racine/tests/vm/commun.sh" > "$porte"
essai() { sh -c ". '$1'; $2"; }
v1=$(essai "$porte" "printf 'a 1\nb 2\na 3\n' | extrait a 1")
v2=$(essai "$porte" "printf 'x\ny\n' | extrait -i 'ERROR' 3")
v3=$(essai "$porte" "extrait_fichier '$d/absent' error 2")
v4=$(essai "$porte" "printf '%s\n' '-- coquille:k' valeur | extrait -A1 -x -- '-- coquille:k' 1")
[ "$v1" = "a 3" ] && [ "$v2" = "nothing matches « ERROR » (2 lines; last: y)" ] && [ "$v3" = "file $d/absent missing or unreadable" ] && [ "$v4" = valeur ] \
  && ok "extrait door: last match, nothing-matched said, missing file named, pattern after --" \
  || ko "extrait door: [$v1] [$v2] [$v3] [$v4]"
a=""
sab() { [ -n "$(juger "$d/r.sh")" ] || a="$a [$s]"; }
s="hand-filtered journal"; printf 'attendre x || ko "dictation ($(sh -c "$J" | grep dictation | tail -2))"\n' > "$d/r.sh"; sab
s="hand-filtered file"; printf 'f || ko "health ($(grep -iE %s "$d/journal" | tail -6))"\n' "'error|fail'" > "$d/r.sh"; sab
s="bare cat"; printf 'f || ko "code ($(cat /tmp/pk-code 2>/dev/null))"\n' > "$d/r.sh"; sab
s="cat into tr"; printf 'f || ko "state ($(cat "$X" 2>&1 | tr x y))"\n' > "$d/r.sh"; sab
s="piped grep without tail"; printf 'f || ko "list ($(coquille ordi liste x 2>&1 | grep -i scanner | head -2))"\n' > "$d/r.sh"; sab
s="plain command"; printf 'f || ko "zoom ($(gsettings get x y)) ($(pgrep -x z))"\n' > "$d/r.sh"; sab
s="door not at the end"; printf 'f || ko "x ($(journal_extrait a 2 | tr x y))"\n' > "$d/r.sh"; sab
s="pipe into head"; printf 'f || ko "h ($(cliphist list | head -2 | tr x y))"\n' > "$d/r.sh"; sab
s="redirection from a file"; printf 'f || ko "h ($(tr x y < "$f"))"\n' > "$d/r.sh"; sab
s="sudo grep fed by a pipe"; printf 'f || ko "log ($(echo arch | sudo -S grep -ai notif /tmp/log))"\n' > "$d/r.sh"; sab
# Door sabotages: the same door with its fallbacks removed must give an empty extract.
sed 's/^  else printf .nothing matches.*$/  fi/' "$porte" > "$d/p1.sh"
grep -q 'nothing matches' "$d/p1.sh" && a="$a [door sabotage 1 not applied]"
[ -z "$(essai "$d/p1.sh" "printf 'x\n' | extrait ERROR 3")" ] || a="$a [door without its nothing-matched line still talks]"
sed "s/else printf 'file %s missing or unreadable' \"\$1\"; //" "$porte" > "$d/p2.sh"
grep -q 'missing or unreadable' "$d/p2.sh" && a="$a [door sabotage 2 not applied]"
[ -z "$(essai "$d/p2.sh" "extrait_fichier '$d/absent' error 2" 2>/dev/null)" ] || a="$a [door without its missing-file line still talks]"
# Controls: a count, a commented line and the door itself are never accused.
printf 'f || ko "n=$(sh -c "$J" | grep -c x) $(wc -l < $o)"\n# f || ko "($(grep x file))"\nf || ko "($(journal_extrait x 2))"\n' > "$d/r.sh"
printf 'f || ko "($(cat F 2>&1 | extrait %s 3)) ($(sudo -n cat F 2>&1 | extrait -E a 3)) ($(cat "/proc/$(pgrep x)/c" 2>&1 | extrait %s 1))"\n' "''" "''" >> "$d/r.sh"
[ -z "$(juger "$d/r.sh")" ] || a="$a [count, comment or door accused]"
rm -rf "$d"
[ -z "$a" ] && ok "sabotages seen red" || ko "sabotage not seen:$a"
exit $rouge
