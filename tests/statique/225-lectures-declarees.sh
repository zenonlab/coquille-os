# A CHECK NEVER READS A FILE ITS `# couvre:` DOES NOT NAME. Paid on 27/12/2026: guard 142 judged a file it did not name; that
# file changed, the check stayed « kept » green, and a real red was hidden. 46 of the 224 checks did the same: nothing
# could see it, the text of a check does not say what the scripts it plays open. verifier.sh now asks the KERNEL
# (`assay reads`) and refuses. Judged here on a small repository, verifier.sh and couvre-cle.awk PLAYED: a check that names
# what it reads is green then kept; one that reads more, through another script, or that keeps its own memo, is RED, named
# with its file, and red again the next time; an assay that cannot observe stops everything (root), never a silence.
# couvre: tests/verifier.sh tests/banc/couvre-cle.awk
# sabotage: a runner that starts the checks without the observer ; a verdict that ignores what was read ; checks with their own memo left out ; an observer that fails, passed over
. "$(dirname "$0")/commun.sh"
[ "$(id -u)" = 0 ] || { ok "reads of the checks: not judged here (the kernel answers root alone; the bench is root)"; exit $rouge; }
mot=memo_; mot=${mot}cle   # never written whole here: verifier.sh would take this check for one with its own memo (163)
d=$(mktemp -d); trap 'rm -rf "$d"' EXIT
depot() {   # depot <verifier.sh> <PATH folder first, or nothing>: what two runs of a small repository say, on one line
  f=$(mktemp -d -p "$d"); mkdir -p "$f/r/tests/statique" "$f/r/tests/banc" "$f/memo"
  cp "$1" "$f/r/tests/verifier.sh"; cp "$racine/tests/banc/couvre-cle.awk" "$f/r/tests/banc/"
  : > "$f/r/tests/statique/commun.sh"; echo a > "$f/r/a.txt"; echo b > "$f/r/b.txt"; echo 'cat "$1/a.txt" "$1/b.txt"' > "$f/r/play.sh"
  r='r=$(dirname "$0")/../..'
  printf '# couvre: a.txt\n. "$(dirname "$0")/commun.sh"\n%s; cat "$r/a.txt"\n' "$r" > "$f/r/tests/statique/01-names.sh"
  printf '# couvre: a.txt play.sh\n%s; sh "$r/play.sh" "$r"\n' "$r" > "$f/r/tests/statique/02-silent.sh"
  printf '# couvre: a.txt\n%s; cat "$r/b.txt" # %s\n' "$r" "$mot" > "$f/r/tests/statique/03-memo.sh"
  ( cd "$f/r" && git init -q && git add -A && git -c user.name=t -c user.email=t@t commit -qm a ) 2> /dev/null
  for _t in 1 2; do PATH="${2:+$2:}$PATH" MEMO="$f/memo" sh "$f/r/tests/verifier.sh" 2>&1 | awk '
    /^ROUGE  0[0-9]-/ { sub(/:.*/, "", $2); print $2 "!" $NF } /\(kept\)/ { sub(/:.*/, "", $2); print $2 "=kept" } /^TOUT VERT/ { print "green" } /cannot observe/ { print "stopped" }' | tr '\n' ' '; echo '/'; done | tr '\n' ' '
}
veut='02-silent!b.txt 03-memo!b.txt / 01-names=kept 02-silent!b.txt 03-memo!b.txt / '
v="$racine/tests/verifier.sh"; stop='stopped / stopped / '
mkdir "$d/faux"; printf '#!/bin/sh\necho "usage: an older assay"; exit 2\n' > "$d/faux/assay"; chmod +x "$d/faux/assay"
# The six repositories are played SIDE BY SIDE (one after the other: 3.5 s, the longest check of the step).
sab() {   # sab <n> <sed script> [PATH folder]: the runner changed that way, played; « not applied » when nothing changed
  sed "$2" "$v" > "$d/sab$1.sh"
  if [ "$(sha256sum < "$d/sab$1.sh")" = "$(sha256sum < "$v")" ]; then echo "not applied" > "$d/dit$1"; else depot "$d/sab$1.sh" "${3:-}" > "$d/dit$1"; fi
}
depot "$v" > "$d/dit-v" & depot "$v" "$d/faux" > "$d/dit-f" &
sab 1 's/\${3:+"\$3" reads "\$4" "\$2\/@\.lus" --}//' &
sab 2 's/if (nh) { r = 1;/if (0) { r = 1;/; s/ \&\& !nh \&\&/ \&\&/' &
sab 3 "s/  grep -H '^# couvre: ' \"\\\$ici\"\/\[0-9\]\*\.sh | sed/  grep -L $mot \"\$ici\"\/[0-9]*.sh | xargs grep -H '^# couvre: ' | sed/; s/if ((getline l < f) > 0) {/if (!(c in own) \&\& (getline l < f) > 0) {/; s/while ((getline l < (t \"\/fichiers\")) > 0)/while ((getline l < (t \"\/propres\")) > 0) own[l] = 1; &/" &
sab 4 's/rm -rf "\$t"; exit 1; }$/}/' "$d/faux" &
wait
x=$(cat "$d/dit-v"); [ "$x" = "$veut" ] && ok "reads of the checks: one that reads what it does not name is red and never kept (played, seen by the kernel)" \
  || ko "reads of the checks: « $x » instead of « $veut »"
x=$(cat "$d/dit-f"); [ "$x" = "$stop" ] && ok "reads of the checks: an assay that cannot observe is a red, never a silence" || ko "an assay that cannot observe is passed over: « $x »"
a=""   # a sabotage that still says what is expected, that changed nothing or that said nothing: the guard is blind
for n in "1 no observer" "2 verdict ignored" "3 own memo left out" "4 blind observer"; do
  x=$(cat "$d/dit${n%% *}"); case "$x" in "$veut"|"$stop"|"not applied"|"") a="$a [${n#* }: $x]" ;; esac
done
[ -z "$a" ] && ok "reads guard seen red on its four sabotages" || ko "reads guard BLIND:$a"
exit $rouge
