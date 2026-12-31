#!/bin/sh
# HYPRLAND COMES BACK BY ITSELF AFTER A CRASH (31/12/2026, real PC: the graphics card restarted, Hyprland stopped on
# purpose, and its official launcher brought it back in safe mode, with a box of questions and without our config).
# Our launcher is RUN here with a fake Hyprland that prints its arguments: usual desktop after a crash, a locked session
# still locked, safe mode only when crashes repeat. The session the welcome screen and the automatic login open is ours.
# couvre: coquille/reprise.sh coquille/hyprland-lancer.sh coquille/hyprland-coquille.desktop coquille/comptes.sh coquille/PKGBUILD vm_session.sh
# sabotage: applications forgotten after a crash ; an application that crashes the desktop opened again each time ; applications of an earlier session opened ; safe mode let through after one crash ; safe mode never kept ; locked session dropped ; session without our launcher ; automatic login on the plain session
. "$(dirname "$0")/commun.sh"
t=$(mktemp -d); mkdir -p "$t/bin" "$t/run" "$t/conf/coquille"; cp "$racine/coquille/reprise.sh" "$t/"
cat > "$t/bin/Hyprland" <<'FIN'
#!/bin/sh
for a in "$@"; do printf '[%s]' "$a"; done
FIN
chmod +x "$t/bin/Hyprland"
relance() { PATH="$t/bin:$PATH" XDG_RUNTIME_DIR="$t/run" XDG_CONFIG_HOME="$t/conf" sh "$@" 2>/dev/null; }
defauts() {   # defauts <launcher>: one fault per line, empty = compliant
  rm -f "$t/run/coquille-hyprland-crashes" "$t/conf/coquille/reprise.conf"
  [ "$(relance "$1" --watchdog-fd 7 -c 'a b')" = '[--watchdog-fd][7][-c][a b]' ] || echo "a normal start is changed"
  [ "$(relance "$1" --watchdog-fd 7 --safe-mode --locked)" = '[--watchdog-fd][7][--locked-cmd][/usr/lib/coquille/verrou.sh]' ] \
    || echo "after a crash: questions of the safe mode, or a locked session that comes back open or without its lock screen"
  for _ in 1 2 3; do dernier=$(relance "$1" --safe-mode); done
  [ "$dernier" = '[--safe-mode]' ] || echo "crashes that repeat never reach the safe mode"
  printf '1\n1\n1\n1\n' > "$t/run/coquille-hyprland-crashes"
  o=$t/run/coquille-hyprland-ouvertes; r=$t/run/coquille-hyprland-rouvrir
  rm -f "$t/run/coquille-hyprland-crashes"; echo firefox > "$o"; relance "$1" --safe-mode >/dev/null
  [ -s "$r" ] && [ ! -e "$o" ] || echo "applications lost by a crash"
  echo firefox > "$o"; relance "$1" --safe-mode >/dev/null; [ ! -e "$r" ] || echo "applications opened again although the desktop keeps falling"
  echo firefox > "$o"; echo firefox > "$r"; relance "$1" >/dev/null; [ ! -e "$o" ] && [ ! -e "$r" ] || echo "a normal login opens the applications of an earlier session"
  rm -f "$t/run/coquille-hyprland-crashes"; echo firefox > "$o"; echo REPRISE_APPLIS=0 > "$t/conf/coquille/reprise.conf"
  relance "$1" --safe-mode >/dev/null; [ ! -e "$r" ] || echo "applications opened again although switched off"
  printf '1\n1\n1\n1\n' > "$t/run/coquille-hyprland-crashes"
  echo REPRISE_FENETRE_S=0 > "$t/conf/coquille/reprise.conf"
  [ -z "$(relance "$1" --safe-mode)" ] || echo "old crashes still count"
}
session() {   # session <.desktop> <comptes.sh> <PKGBUILD>
  grep -q '^Exec=/usr/bin/start-hyprland --path /usr/lib/coquille/hyprland-lancer[.]sh' "$1" || echo "the session no longer starts Hyprland through our launcher"
  has "$(cat "$2")" '/usr/share/wayland-sessions/hyprland-coquille.desktop' || echo "the automatic login opens another session than the welcome screen"
  for f in usr/lib/coquille/reprise.sh usr/lib/coquille/hyprland-lancer.sh usr/share/wayland-sessions/hyprland-coquille.desktop; do
    has "$(cat "$3")" "\$pkgdir/$f" || echo "the package no longer ships $f"
  done
}
c=$racine/coquille; l=$c/hyprland-lancer.sh
d=$(defauts "$l"; session "$c/hyprland-coquille.desktop" "$c/comptes.sh" "$c/PKGBUILD")
appelle "$racine/vm_session.sh" 'start-hyprland --path' || d="$d
the preview VM starts Hyprland another way than the real session"
[ -z "$d" ] && ok "Hyprland back by itself after a crash, without a question" || ko "return after a crash: $(printf '%s' "$d" | tr '\n' ';')"
rouge_vu() {   # rouge_vu <what> <text of the faults> <expected fault>
  has "$2" "$3" && ok "$1 seen red" || ko "guard BLIND: $1"
}
sed 's/\[ "$a" = --safe-mode \] ||/false ||/' "$l" > "$t/s1"; rouge_vu "safe mode let through" "$(defauts "$t/s1")" 'after a crash'
sed 's/-le "$REPRISE_CHUTES_MAX"/-ge 0/' "$l" > "$t/s2"; rouge_vu "safe mode never kept" "$(defauts "$t/s2")" 'never reach the safe mode'
sed 's/\[ "$a" = --safe-mode \] ||/[ "$a" = --safe-mode ] || [ "$a" = --locked ] ||/' "$l" > "$t/s3"; rouge_vu "locked session dropped" "$(defauts "$t/s3")" 'after a crash'
sed 's/then mv -f .*/then :/' "$l" > "$t/s5"; rouge_vu "applications forgotten" "$(defauts "$t/s5")" 'applications lost'
sed 's/; REPRISE_APPLIS=0; }/; }/' "$l" > "$t/s6"; rouge_vu "an application that crashes the desktop each time" "$(defauts "$t/s6")" 'keeps falling'
sed 's/  else rm -f .*; fi /  fi /' "$l" > "$t/s7"; rouge_vu "applications of an earlier session" "$(defauts "$t/s7")" 'earlier session'
sed 's/ --path .*//' "$c/hyprland-coquille.desktop" > "$t/s4"; rouge_vu "session without our launcher" "$(session "$t/s4" "$c/comptes.sh" "$c/PKGBUILD")" 'no longer starts Hyprland'
sed 's/hyprland-coquille[.]desktop/hyprland.desktop/' "$c/comptes.sh" > "$t/s5"; rouge_vu "automatic login on the plain session" "$(session "$c/hyprland-coquille.desktop" "$t/s5" "$c/PKGBUILD")" 'automatic login'
rm -rf "$t"
exit $rouge
