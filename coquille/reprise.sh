# RETURN AFTER A CRASH: the ONLY place of its settings, of its files and of « is Hyprland dead? » (31/12/2026).
# Read by hyprland-lancer.sh (the desktop comes back) and terminal-garde.sh (the terminals come back). 🛑 Another piece
# that must survive a crash reads THIS file: never a second marker, a second limit or a second way to call Hyprland dead.
# Defaults here; one's own values in ~/.config/coquille/reprise.conf (same lines, `NAME=value`).
REPRISE_CHUTES_MAX=3          # crashes within the window below before the safe mode (our config may then be the cause)
REPRISE_FENETRE_S=120
REPRISE_TERMINAUX=1           # 1: what runs in a terminal outlives a crash; 0: a plain terminal
_reprise_conf=${XDG_CONFIG_HOME:-${HOME:-}/.config}/coquille/reprise.conf
if [ -r "$_reprise_conf" ]; then
  # READ, never executed: known names and digits only.
  while IFS='=' read -r _n _v; do
    case "$_v" in ''|*[!0-9]*) continue ;; esac
    case "$_n" in
      REPRISE_CHUTES_MAX) REPRISE_CHUTES_MAX=$_v ;;
      REPRISE_FENETRE_S) REPRISE_FENETRE_S=$_v ;;
      REPRISE_TERMINAUX) REPRISE_TERMINAUX=$_v ;;
    esac
  done < "$_reprise_conf"
fi
REPRISE_CHUTES=${XDG_RUNTIME_DIR:-}/coquille-hyprland-crashes    # one line per crash, seconds since the PC started
REPRISE_REVENU=${XDG_RUNTIME_DIR:-}/coquille-hyprland-revenu     # there from a crash until the terminals are back
REPRISE_ANNONCE=${XDG_RUNTIME_DIR:-}/coquille-hyprland-annonce  # there from a crash until the user is told (`coquille sante`)

# Is the compositor of this session alive? Asked to the kernel: /proc/<pid>/exe is unreadable from the moment a process
# gives back its memory, which comes BEFORE its sockets close, so before any window can notice. 🛑 Never `kill -0`: true
# for a process that died and is not reaped yet.
hyprland_vivant() {
  _p=$(sed -n 1p "${XDG_RUNTIME_DIR:-}/hypr/${HYPRLAND_INSTANCE_SIGNATURE:-none}/hyprland.lock" 2>/dev/null)
  [ -n "$_p" ] && readlink "/proc/$_p/exe" >/dev/null 2>&1
}
