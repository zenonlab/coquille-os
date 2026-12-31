#!/bin/sh
# ONE DOOR LOCKS THE SCREEN, AND THE LOCK SCREEN COMES BACK (31/12/2026). A lock screen that dies leaves the session
# locked with nothing to type the password in: Hyprland then asks for commands in a console. coquille/verrou.sh is RUN
# here with a fake hyprlock and a fake hyprctl; nobody else starts hyprlock.
# couvre: coquille/verrou.sh hyprland.lua hypridle.conf coquille/src/launcher/state.rs coquille/src/settings/power.rs coquille/PKGBUILD
# sabotage: lock screen never started again ; started again for ever ; two lock screens at once ; Hyprland refuses the second one ; hyprlock started by another door
. "$(dirname "$0")/commun.sh"
t=$(mktemp -d); mkdir -p "$t/bin" "$t/run/hypr/essai"
# The fake dies as many times as the file `dies` says, then opens (0).
cat > "$t/bin/hyprlock" <<'FAUX'
#!/bin/sh
echo x >> "$T/starts"
# Locked a second time while it shows (once).
if [ -e "$T/again" ]; then rm -f "$T/again"; sh "$DOOR"; fi
[ "$(wc -l < "$T/starts")" -gt "$(cat "$T/dies")" ]
FAUX
printf '#!/bin/sh\ncat "$T/locked"\n' > "$t/bin/hyprctl"; printf '#!/bin/sh\n[ "$1" != -t ] || shift 2\nexec "$@"\n' > "$t/bin/systemd-cat"; chmod +x "$t/bin/"*
joue() {   # joue <door> <times it dies> <locked after a death>: how many lock screens were started
  : > "$t/starts"; echo "$2" > "$t/dies"; echo "$3" > "$t/locked"
  DOOR=$1 T=$t PATH="$t/bin:$PATH" XDG_RUNTIME_DIR="$t/run" HYPRLAND_INSTANCE_SIGNATURE=essai sh "$1" 2>/dev/null
  wc -l < "$t/starts" | tr -d ' '
}
defauts() {   # defauts <door>: one fault per line, empty = compliant
  [ "$(joue "$1" 0 true)" = 1 ] || echo "opened by its user, yet locked again"
  [ "$(joue "$1" 2 true)" = 3 ] || echo "a lock screen that dies does not come back"
  [ "$(joue "$1" 1 false)" = 1 ] || echo "started again on an open session"
  [ "$(joue "$1" 99 true)" = 20 ] || echo "a lock screen that cannot start is tried for ever"
  : > "$t/again"; [ "$(joue "$1" 0 true)" = 1 ] || echo "two lock screens at once"
}
portes() {   # portes <hyprland.lua> <hypridle.conf> <state.rs> <power.rs>
  has "$(grep -v '^ *--' "$1")" 'allow_session_lock_restore = true' || echo "Hyprland refuses the lock screen that comes back"
  # A program started by its name: "hyprlock" in quotes, or a lock_cmd that names it.
  grep -nE '^[^#]*("hyprlock"|lock_cmd *=.*hyprlock)' "$@" | sed 's/.*/hyprlock started by another door/' | sort -u
  for f in "$@"; do has "$(cat "$f")" /usr/lib/coquille/verrou.sh || echo "${f##*/} does not lock through verrou.sh"; done
}
p=$racine/coquille/verrou.sh; h=$racine/hyprland.lua; i=$racine/hypridle.conf; s=$racine/coquille/src/launcher/state.rs; w=$racine/coquille/src/settings/power.rs
d=$(defauts "$p"; portes "$h" "$i" "$s" "$w"; has "$(cat "$racine/coquille/PKGBUILD")" '$pkgdir/usr/lib/coquille/verrou.sh' || echo "the package does not ship verrou.sh")
[ -z "$d" ] && ok "lock screen: one door, back by itself when it dies" || ko "lock screen: $(printf '%s' "$d" | tr '\n' ';')"
rouge_vu() { has "$2" "$3" && ok "lock door: $1 seen red" || ko "lock door guard BLIND: $1"; }
sed 's/^until hyprlock; do/for _ in 1; do hyprlock/' "$p" > "$t/s1"; rouge_vu "never started again" "$(defauts "$t/s1")" 'does not come back'
sed 's/-lt 20/-lt 40/' "$p" > "$t/s2"; rouge_vu "started again for ever" "$(defauts "$t/s2")" 'tried for ever'
sed 's/flock -n 9 || exit 0/:/' "$p" > "$t/s3"; rouge_vu "two at once" "$(defauts "$t/s3")" 'two lock screens'
grep -v allow_session_lock_restore "$h" > "$t/s4"; rouge_vu "second one refused" "$(portes "$t/s4" "$i" "$s" "$w")" 'refuses the lock screen'
sed 's/lock_cmd = .*/lock_cmd = pidof hyprlock || hyprlock/' "$i" > "$t/s5"; rouge_vu "another door" "$(portes "$h" "$t/s5" "$s" "$w")" 'another door'
rm -rf "$t"
exit $rouge
