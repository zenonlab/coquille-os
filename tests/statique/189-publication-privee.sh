# THE PUBLIC COPY NEVER CARRIES A PRIVATE FILE (21/12/2026): outils/publier-public.sh sends HEAD's tree minus every
# path of publication-privee.txt to the public repository. Two ways a private file would leak: the list names a path
# that moved (the dead line excludes nothing, the renamed file leaves), or the script stops removing what it reads.
# This control runs the script in --arbre mode on HEAD (nothing sent) and checks the tree it builds lacks every
# listed path; then it replays a list with a dead line, which must be refused.
# couvre: outils/publier-public.sh publication-privee.txt noms-prives.txt .gitattributes VERDICTS-WINDOWS.md brief-chatgpt-fond.md fond-ram-rem.png fonds-prompts.md
# sabotage: a dead line in the private list ; a private name present in a public file
. "$(dirname "$0")/commun.sh"
km=$(memo_cle "$racine/outils/publier-public.sh" "$racine/publication-privee.txt" "$racine/noms-prives.txt")-$(git -C "$racine" rev-parse HEAD^{tree})
if memo_lire 189-publication "$km" > /dev/null; then ok "public copy: kept verdict (same script, list and tree)"; exit $rouge; fi
m=$(mktemp); echo "check" > "$m"
sortie=$(sh "$racine/outils/publier-public.sh" "$m" --arbre 2>&1); code=$?
arbre=$(echo "$sortie" | sed -n 's/^public tree: \([0-9a-f]*\) .*/\1/p')
prives=$(sed -e 's/#.*//' -e 's/[[:space:]].*//' "$racine/publication-privee.txt" | grep -v '^$')
fuite=""; for p in $prives; do git -C "$racine" cat-file -e "$arbre:$p" 2>/dev/null && fuite="$fuite $p"; done
[ "$code" = 0 ] && [ -n "$arbre" ] && [ -n "$prives" ] && [ -z "$fuite" ] \
  && ok "public copy: the tree sent lacks every private path ($(echo $prives | wc -w))" \
  || ko "public copy: code $code, tree '${arbre:-none}', leaked:${fuite:- none} ($sortie)"
# The sabotages play the real script on a small repository of three files: the real tree is searched once, above (27/12/2026:
# searched three times, 5 s under the bench's load, static step over its budget).
t=$(mktemp -d); mkdir -p "$t/outils"; cp "$racine/outils/publier-public.sh" "$t/outils/"
echo "a public word" > "$t/public.txt"; echo x > "$t/private.png"; echo hidden > "$t/noms-prives.txt"
printf 'private.png his picture\nnoms-prives.txt the names\n' > "$t/publication-privee.txt"
envoi() { ( unset GIT_CONFIG_COUNT; sh "$t/outils/publier-public.sh" "$m" --arbre 2>&1 ); }
git -C "$t" init -q; git -C "$t" add -A; git -C "$t" -c user.name=t -c user.email=t@t commit -q -m t
s0=$(envoi); c0=$?
echo "renamed-elsewhere.png dead line" >> "$t/publication-privee.txt"; s2=$(envoi); c2=$?; sed -i '$d' "$t/publication-privee.txt"
echo WORD > "$t/noms-prives.txt"; s3=$(envoi); c3=$?; echo public.t > "$t/noms-prives.txt"; s4=$(envoi); c4=$?
[ "$c0" = 0 ] && [ "$c2" = 2 ] && has "$s2" 'dead line' && ok "public copy guard seen red on a dead line of the private list" || ko "public copy guard BLIND: intact $c0 ($s0), a dead line was accepted (code $c2)"
[ "$c3$c4" = 22 ] && has "$s3" 'named in: public.txt' && has "$s4" 'named in: public.txt' && ok "public copy guard seen red on a private name in a public file and in its path" || ko "public copy guard BLIND: a private name was accepted (contents $c3: $s3; path $c4: $s4)"
rm -rf "$t" "$m"
[ "$rouge" = 0 ] && memo_garder 189-publication "$km" vert
exit $rouge
