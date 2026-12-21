#!/bin/sh
# LOGIN SCREEN NEVER BLACK (14/12/2026, doc coquille-ecran-connexion.md): greetd starts coquille/accueil.sh, which runs
# the graphical welcome (a Hyprland) and falls back to tuigreet ONLY when that welcome never appeared (no mark
# written by `coquille accueil`: card it cannot open). This check EXECUTES accueil.sh with a fake Hyprland and a fake
# tuigreet and refuses:
# - a welcome that died before showing itself NOT followed by the text login (black screen loop);
# - a SHOWN welcome followed by the text login (greetd would wait for it: the user's session never starts);
# - a stale mark of a previous welcome trusted (it must be removed before Hyprland starts).
# couvre: coquille/accueil.sh coquille/greetd.toml
# sabotage: no fallback ; fallback after a shown welcome ; stale mark kept
. "$(dirname "$0")/commun.sh"
km=$(memo_cle "$racine/coquille/accueil.sh" "$0")
if memo_lire accueil-repli "$km" > /dev/null; then ok "greeter falls back to the text login only when never shown (kept verdict)"; exit 0; fi
d=$(mktemp -d)
mkdir -p "$d/bin"
# Fake Hyprland: MODE=shown writes the mark then ends 0; MODE=dead ends 1 at once (card it cannot open).
cat > "$d/bin/Hyprland" <<EOF
#!/bin/sh
[ "\$MODE" = shown ] && : > "$d/marque" && exit 0
exit 1
EOF
printf '#!/bin/sh\necho tuigreet >> "%s/journal"\n' "$d" > "$d/bin/tuigreet"
chmod +x "$d/bin/Hyprland" "$d/bin/tuigreet"
juger() {   # juger <accueil.sh>: faults, one per line
  sed "s|^marque=.*|marque=$d/marque|" "$1" > "$d/a.sh"
  rm -f "$d/journal" "$d/marque"; MODE=dead PATH="$d/bin:$PATH" sh "$d/a.sh" 2>/dev/null
  [ -e "$d/journal" ] || echo "welcome dead before showing itself: no text login (black screen loop)"
  rm -f "$d/journal" "$d/marque"; MODE=shown PATH="$d/bin:$PATH" sh "$d/a.sh" 2>/dev/null
  [ -e "$d/journal" ] && echo "welcome shown then left: text login started anyway (greetd never starts the session)"
  rm -f "$d/journal"; : > "$d/marque"; MODE=dead PATH="$d/bin:$PATH" sh "$d/a.sh" 2>/dev/null
  [ -e "$d/journal" ] || echo "stale mark of a previous welcome trusted: dead welcome without text login"
}
f=$(juger "$racine/coquille/accueil.sh")
[ -z "$f" ] && ok "greeter: text login exactly when the graphical welcome never appeared" || ko "accueil.sh: $(echo "$f" | tr '\n' ';')"
s="$d/sab.sh"
grep -v '^exec tuigreet' "$racine/coquille/accueil.sh" > "$s"
[ -n "$(juger "$s")" ] && ok "seen red: no fallback" || ko "guard BLIND: no fallback"
grep -v '^\[ -e "$marque" \] && exit' "$racine/coquille/accueil.sh" > "$s"
[ -n "$(juger "$s")" ] && ok "seen red: fallback after a shown welcome" || ko "guard BLIND: fallback after a shown welcome"
grep -v '^rm -f "$marque"$' "$racine/coquille/accueil.sh" > "$s"
[ -n "$(juger "$s")" ] && ok "seen red: stale mark kept" || ko "guard BLIND: stale mark kept"
rm -rf "$d"
[ "$rouge" = 0 ] && memo_garder accueil-repli "$km" vert
exit $rouge
