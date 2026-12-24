# SCREEN 2 LOOP = THE cause of the « cold VM » (measured on 01/12/2026): a Hyprland that has just STARTED (software
# rendering) misses the image copy to Virtual-2 (2nd virtual card) and retries it ~94 times per second ⇒ 157 % of
# processor, 116 KiB/s of journal, routes ×1.44 (×2 to ×4 on the interface). Screen 2 turned off then on ⇒ 0 tries.
# VM only. ONE copy of the remedy, loaded before preparer.sh AND before every route by lancer.sh:
#   - preparer.sh runs it on the session it finds;
#   - lancer.sh runs it after a route that left a NEW Hyprland (pid changed: 54-session-relancee restarts the
#     session). Paid on 10/12/2026: after 54, 4,618 tries in the new Hyprland's journal, the 9 following routes ×2
#     (foreground 96.8 s for 87.1), until a screen route of the background queue happened to cycle Virtual-2.
# Guard: tests/statique/60-vm-ecran2.sh.
# ecran2_rode : 0 = no loop, or loop stopped by the cycle (said); 1 = the loop survives the cycle.
ecran2_rode() {
  export HYPRLAND_INSTANCE_SIGNATURE="$(ls -t "$XDG_RUNTIME_DIR/hypr" | head -1)"
  _e2l="$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/hyprland.log"
  [ -r "$_e2l" ] || return 0
  _e2_boucle || return 0
  # Screen setting applied DEFERRED (01/12: loop measured right after the two calls ⇒ false red): we wait for the
  # event, screen gone then back in `hyprctl monitors`, before measuring.
  hyprctl eval 'hl.monitor({ output = "Virtual-2", mode = "preferred", position = "auto", disabled = true })' >/dev/null
  _e2_attendre '! hyprctl monitors | grep -q "^Monitor Virtual-2"'
  hyprctl eval 'hl.monitor({ output = "Virtual-2", mode = "preferred", position = "auto", scale = 1, disabled = false })' >/dev/null
  _e2_attendre 'hyprctl monitors | grep -q "^Monitor Virtual-2"'
  _e2_boucle && _e2_boucle && return 1
  echo "copy loop to screen 2 stopped (screen turned off then on)"
}
# A try is written ~94 times per second while it loops: half a second of journal says it.
_e2_boucle() { _e2a=$(grep -c 'No renderer attached' "$_e2l"); sleep 0.5; [ "$(grep -c 'No renderer attached' "$_e2l")" -gt "$_e2a" ]; }   # DECLARED time: the measuring window of a rate, no event
# _e2_attendre <command> [tries of 0.1 s, 50]: the ONE wait of the preparation (preparer.sh's `attendre` is this one). Like
# commun.sh's: a success is never replayed, and the ceiling is a TIME (24/12/2026: a command of 1 s made « 5 s » last 56). Guard 47.
_e2_attendre() { _e2n=0; _e2m=${2:-50}; _e2fin=$((SECONDS + _e2m / 5 + 1))
  while :; do sh -c "$1" >/dev/null 2>&1 && return 0; { [ $_e2n -ge "$_e2m" ] || [ "$SECONDS" -ge "$_e2fin" ]; } && return 1; sleep 0.1; _e2n=$((_e2n + 1)); done; }
