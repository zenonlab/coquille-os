# couvre: coquille/src/launcher/index.rs coquille/src/launcher/search.rs coquille/src/launcher/recent.rs coquille/src/launcher/state.rs coquille/src/launcher/mod.rs
# plafond: 25
# --- Spotlight-like file search (feature 14), like a user: a file NEVER opened (not among the
# recent ones) placed in Documents; launcher opened ⇒ index built on demand (updatedb, personal index); its name
# typed ⇒ found by plocate; Tab ⇒ quick preview of THIS file. A file of a hidden folder is never offered.
# Nothing at rest: no active plocate timer, no updatedb running afterwards.
d=$HOME/Documents/recherche-essai; I=$HOME/.cache/coquille/fichiers.db
journal_repere
rm -rf "$d" "$I" "$HOME/.config/zzcache-essai"; mkdir -p "$d" "$HOME/.config/zzcache-essai"
printf 'Devis de printemps\n' > "$d/zebrure-printemps.txt"
printf 'caché\n' > "$HOME/.config/zzcache-essai/zebrure-cachee.txt"
pkill -USR1 hyprlock
fermer_fenetre coquille-apercu
# FIRST index ever, text typed WHILE it is built (23/12: never searched, 66 red on a fresh disk): the build is HELD
# (SIGSTOP as soon as it exists) until the launcher says the search waits for it, then released.
timeout 10 sh -c 'until pkill -STOP -x updatedb; do :; done' & gel=$!
ouvrir lanceur applications
wait "$gel" || ko "search: index build never seen, nothing held ($($J 2>&1 | extrait -i index 2))"
{ attendre "$J | grep -q 'the search waits for the file index'" && [ ! -e "$I" ] && echo typed-before-index; pkill -CONT -x updatedb; } > /tmp/index-attendu & suite=$!
chercher_lanceur 'zebrure' || ko "search: never finished or keyboard lost ($(hyprctl activewindow 2>&1 | extrait class: 5))"
wait "$suite"
grep -qx typed-before-index /tmp/index-attendu && vert "search: text typed before the first index is searched once it is ready" \
  || ko "search: the text was not typed before the index ($($J 2>&1 | extrait -E 'index|search' 4))"
rm -f /tmp/index-attendu
attendre "[ -s '$I' ] && ! pgrep -x updatedb >/dev/null" 80 && vert "search: name index built on opening ($(du -k "$I" | cut -f1) KiB)" \
  || ko "search: no index ($($J 2>&1 | extrait -i index 1))"
attendre "$J | grep -q 'search: [1-9][0-9]* file'" || ko "search: plocate returned nothing ($($J 2>&1 | extrait search 1))"
wtype -k Tab
attendre "hyprctl activewindow | grep -qi '^[[:space:]]*class: coquille-apercu' && $J | grep -q 'zebrure-printemps.txt (text)'" \
  && vert "search: file never opened found by its name, Tab = preview" || ko "search: file not found ($($J 2>&1 | extrait -E 'preview|search' 2))"
plocate -d "$I" -i -b zebrure | grep -q zzcache-essai && ! $J | grep -q 'zebrure-cachee' \
  && vert "search: file of a hidden folder indexed but never shown" || ko "search: hidden folder case not proven"
echap_si coquille-apercu
! systemctl is-enabled -q plocate-updatedb.timer 2>/dev/null && ! systemctl is-active -q plocate-updatedb.timer && ! pgrep -x updatedb >/dev/null \
  && vert "search: nothing at rest (no timer, no updatedb)" || ko "search: an index runs at rest"
rm -rf "$d" "$HOME/.config/zzcache-essai"
exit $rouge
