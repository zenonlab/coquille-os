# THE PUBLIC COPY NEVER CARRIES A PRIVATE FILE (21/12/2026): outils/publier-public.sh sends HEAD's tree minus every
# path of publication-privee.txt to the public repository. Two ways a private file would leak: the list names a path
# that moved (the dead line excludes nothing, the renamed file leaves), or the script stops removing what it reads.
# This control runs the script in --arbre mode on HEAD (nothing sent) and checks the tree it builds lacks every
# listed path; then it replays a list with a dead line, which must be refused.
# couvre: outils/publier-public.sh publication-privee.txt
# sabotage: a dead line in the private list
. "$(dirname "$0")/commun.sh"
km=$(memo_cle "$racine/outils/publier-public.sh" "$racine/publication-privee.txt")-$(git -C "$racine" rev-parse HEAD^{tree})
if memo_lire 189-publication "$km" > /dev/null; then ok "public copy: kept verdict (same script, list and tree)"; exit $rouge; fi
m=$(mktemp); echo "check" > "$m"
sortie=$(sh "$racine/outils/publier-public.sh" "$m" --arbre 2>&1); code=$?
arbre=$(echo "$sortie" | sed -n 's/^public tree: \([0-9a-f]*\) .*/\1/p')
prives=$(sed -e 's/#.*//' -e 's/[[:space:]].*//' "$racine/publication-privee.txt" | grep -v '^$')
fuite=""; for p in $prives; do git -C "$racine" cat-file -e "$arbre:$p" 2>/dev/null && fuite="$fuite $p"; done
[ "$code" = 0 ] && [ -n "$arbre" ] && [ -n "$prives" ] && [ -z "$fuite" ] \
  && ok "public copy: the tree sent lacks every private path ($(echo $prives | wc -w))" \
  || ko "public copy: code $code, tree '${arbre:-none}', leaked:${fuite:- none} ($sortie)"
t=$(mktemp -d); mkdir -p "$t/outils"; cp "$racine/outils/publier-public.sh" "$t/outils/"
{ cat "$racine/publication-privee.txt"; echo "fichier-renomme-ailleurs.png dead line"; } > "$t/publication-privee.txt"
GIT_DIR="$racine/.git" sh "$t/outils/publier-public.sh" "$m" --arbre > /dev/null 2>&1; c2=$?
[ "$c2" = 2 ] && ok "public copy guard seen red on a dead line of the private list" || ko "public copy guard BLIND: a dead line was accepted (code $c2)"
rm -rf "$t" "$m"
[ "$rouge" = 0 ] && memo_garder 189-publication "$km" vert
exit $rouge
