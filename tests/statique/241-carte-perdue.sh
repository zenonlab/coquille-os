#!/bin/sh
# THE DESKTOP STAYS WHEN THE GRAPHICS CARD RESTARTS (31/12/2026): the plugin always fits the Hyprland of this PC, or is
# absent, never in between; one setting (reprise.sh) decides; a plugin that would make Hyprland fall is dropped by itself.
# The builder and the launcher are RUN here with fake compilers, a fake pacman and a fake Hyprland. Picture: route 115.
# couvre: coquille/hyprland-gpu-survival.cpp coquille/hyprland-gpu-survival.sh coquille/hyprland-gpu-survival.hook coquille/hyprland-lancer.sh coquille/reprise.sh coquille/coquille.install coquille/PKGBUILD hyprland.lua
# sabotage: a plugin of the old Hyprland left in place ; built at every update for nothing ; a library of the version forgotten by the hook ; plugin kept after repeated crashes ; setting ignored ; plugin loaded beside the setting
. "$(dirname "$0")/commun.sh"
c=$racine/coquille; t=$(mktemp -d); mkdir -p "$t/bin" "$t/run" "$t/conf/coquille" "$t/d"
printf '#!/bin/sh\necho "$FAUX_VERSION"\n' > "$t/bin/pacman"
printf '#!/bin/sh\nexit 0\n' > "$t/bin/pkg-config"
cat > "$t/bin/g++" <<'FIN'
#!/bin/sh
echo built >> "$FAUX_TRACE"
[ -z "${FAUX_ECHEC:-}" ] || exit 1
while [ $# -gt 0 ]; do [ "$1" != -o ] || echo "$FAUX_VERSION" > "$2"; shift; done
FIN
printf '#!/bin/sh\nprintf %%s "$REPRISE_CARTE/$REPRISE_CARTE_ATTENTE_S"\n' > "$t/bin/Hyprland"
chmod +x "$t/bin/"*
construire() { PATH="$t/bin:$PATH" FAUX_TRACE="$t/trace" FAUX_VERSION="$1" FAUX_ECHEC="${2:-}" sh "$t/d/hyprland-gpu-survival.sh" 2>/dev/null || echo "the builder stops a transaction"; }
constructeur() {   # constructeur <script>: one fault per line, empty = compliant
  rm -rf "$t/d" "$t/trace"; mkdir "$t/d"; cp "$1" "$t/d/hyprland-gpu-survival.sh"; cp "$c/hyprland-gpu-survival.cpp" "$t/d/"
  so=$t/d/hyprland-gpu-survival.so
  construire v1; [ "$(cat "$so" 2>/dev/null)" = v1 ] || echo "not built at the first install"
  construire v1; [ "$(grep -c built "$t/trace")" = 1 ] || echo "built again although nothing changed"
  construire v2; [ "$(cat "$so" 2>/dev/null)" = v2 ] || echo "not built again for a new Hyprland"
  construire v3 echec; [ ! -e "$so" ] || echo "the plugin of another Hyprland stays when the build fails"
}
lance() { PATH="$t/bin:$PATH" XDG_RUNTIME_DIR="$t/run" XDG_CONFIG_HOME="$t/conf" sh "$1" ${2:-} 2>/dev/null; }
lanceur() {   # lanceur <hyprland-lancer.sh beside reprise.sh>
  rm -f "$t/run/"* "$t/conf/coquille/reprise.conf"
  [ "$(lance "$1")" = 1/10 ] || echo "the plugin is off at a normal start"
  [ "$(lance "$1" --safe-mode)" = 1/10 ] || echo "one crash is enough to lose the plugin"
  [ "$(lance "$1" --safe-mode)" = 0/10 ] || echo "a plugin that makes Hyprland fall again and again is kept"
  printf 'REPRISE_CARTE=0\nREPRISE_CARTE_ATTENTE_S=4\n' > "$t/conf/coquille/reprise.conf"
  [ "$(lance "$1")" = 0/4 ] || echo "the user's setting is ignored"
}
crochet() {   # crochet <hook> <script>: every library the plugin must match starts a new build
  for p in $(sed -n 's/.*pacman -Q \([a-z ]*\) 2>.*/\1/p' "$2"); do grep -qx "Target = $p" "$1" || echo "an update of $p does not build the plugin again"; done
  [ "$(grep -c '^Target = ' "$1")" -ge 6 ] || echo "hook unreadable"
}
charge() {   # charge <hyprland.lua>: loaded by the setting alone, from where the package builds it
  has "$(cat "$1")" 'local f = "/usr/lib/coquille/hyprland-gpu-survival.so"' || echo "hyprland.lua loads the plugin from elsewhere"
  has "$(cat "$1")" 'os.getenv("REPRISE_CARTE") == "1" and io.open(f)' || echo "hyprland.lua loads the plugin whatever the setting says"
  [ "$(grep -c '^[^-]*hl[.]plugin[.]load(' "$1")" = 1 ] || echo "a plugin loaded beside this one"
}
livre() {
  for f in lib/coquille/hyprland-gpu-survival.cpp lib/coquille/hyprland-gpu-survival.sh share/libalpm/hooks/coquille-gpu-survival.hook; do
    has "$(cat "$c/PKGBUILD")" "\$pkgdir/usr/$f" || echo "the package no longer ships $f"
  done
  [ "$(grep -c '^  /usr/lib/coquille/hyprland-gpu-survival[.]sh$' "$c/coquille.install")" = 2 ] || echo "not built at the install and at each update of the package"
}
d=$(constructeur "$c/hyprland-gpu-survival.sh"; lanceur "$c/hyprland-lancer.sh"; crochet "$c/hyprland-gpu-survival.hook" "$c/hyprland-gpu-survival.sh"; charge "$racine/hyprland.lua"; livre)
[ -z "$d" ] && ok "the desktop stays when the graphics card restarts, plugin always fitted" || ko "card lost: $(printf '%s' "$d" | tr '\n' ';')"
rouge_vu() { has "$2" "$3" && ok "$1 seen red" || ko "guard BLIND: $1"; }   # rouge_vu <what> <faults> <expected fault>
s=$c/hyprland-gpu-survival.sh; cp "$c/reprise.sh" "$t/reprise.sh"
sed '/^rm -f "$so" "$so.for"/d' "$s" > "$t/s1"; rouge_vu "plugin of the old Hyprland left" "$(constructeur "$t/s1")" 'stays when the build fails'
sed 's/&& exit 0$/\&\& :/' "$s" > "$t/s2"; rouge_vu "built for nothing" "$(constructeur "$t/s2")" 'although nothing changed'
grep -v '^Target = hyprutils' "$c/hyprland-gpu-survival.hook" > "$t/s3"; rouge_vu "library forgotten by the hook" "$(crochet "$t/s3" "$s")" 'hyprutils'
grep -v 'REPRISE_CARTE=0' "$c/hyprland-lancer.sh" > "$t/s4"; rouge_vu "plugin kept after repeated crashes" "$(lanceur "$t/s4")" 'again and again'
grep -v 'REPRISE_CARTE) ' "$c/reprise.sh" > "$t/reprise.sh"; cp "$c/hyprland-lancer.sh" "$t/s5"; rouge_vu "setting ignored" "$(lanceur "$t/s5")" 'setting is ignored'
sed 's/os.getenv("REPRISE_CARTE") == "1" and //' "$racine/hyprland.lua" > "$t/s6"; rouge_vu "loaded beside the setting" "$(charge "$t/s6")" 'whatever the setting'
rm -rf "$t"
exit $rouge
