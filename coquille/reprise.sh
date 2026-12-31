# RETURN AFTER A CRASH: the ONLY place of its settings, of its files and of « is Hyprland dead? » (31/12/2026).
# Read by hyprland-lancer.sh (the desktop comes back; hands the REPRISE_CARTE settings to the plugin that keeps it alive
# through a restart of the graphics card, hyprland-gpu-survival.cpp) and terminal-garde.sh (the terminals come back). 🛑 Another piece
# that must survive a crash reads THIS file: never a second marker, a second limit or a second way to call Hyprland dead.
# Defaults here; one's own values in ~/.config/coquille/reprise.conf (same lines, `NAME=value`).
REPRISE_CHUTES_MAX=3          # crashes within the window below before the safe mode (our config may then be the cause)
REPRISE_FENETRE_S=120
REPRISE_TERMINAUX=1           # 1: what runs in a terminal outlives a crash; 0: a plain terminal
REPRISE_APPLIS=1              # 1: the applications open before a crash are opened again (never a game); 0: only the terminals
REPRISE_CARTE=1               # 1: Hyprland stays when the graphics card restarts; 0: it falls and comes back
REPRISE_CARTE_ATTENTE_S=10    # longest wait for the card before Hyprland falls and comes back
REPRISE_FIGE_S=60             # seconds without an answer before a frozen Hyprland is ended and comes back; 0: never
BUREAU_PRIORITE=1             # 1: the desktop passes before every application when the cores are all busy; 0: equal share
_reprise_conf=${XDG_CONFIG_HOME:-${HOME:-}/.config}/coquille/reprise.conf
if [ -r "$_reprise_conf" ]; then
  # READ, never executed: known names and digits only.
  while IFS='=' read -r _n _v; do
    case "$_v" in ''|*[!0-9]*) continue ;; esac
    case "$_n" in
      REPRISE_CHUTES_MAX) REPRISE_CHUTES_MAX=$_v ;;
      REPRISE_FENETRE_S) REPRISE_FENETRE_S=$_v ;;
      REPRISE_TERMINAUX) REPRISE_TERMINAUX=$_v ;;
      REPRISE_APPLIS) REPRISE_APPLIS=$_v ;;
      REPRISE_CARTE) REPRISE_CARTE=$_v ;;
      REPRISE_CARTE_ATTENTE_S) REPRISE_CARTE_ATTENTE_S=$_v ;;
      REPRISE_FIGE_S) REPRISE_FIGE_S=$_v ;;   # read by the shell (src/core_frozen.rs)
      BUREAU_PRIORITE) BUREAU_PRIORITE=$_v ;;
    esac
  done < "$_reprise_conf"
fi
REPRISE_CHUTES=${XDG_RUNTIME_DIR:-}/coquille-hyprland-crashes    # one line per crash, seconds since the PC started
REPRISE_REVENU=${XDG_RUNTIME_DIR:-}/coquille-hyprland-revenu     # there from a crash until the terminals are back
REPRISE_ANNONCE=${XDG_RUNTIME_DIR:-}/coquille-hyprland-annonce  # there from a crash until the user is told (`coquille sante`)
REPRISE_OUVERTES=${XDG_RUNTIME_DIR:-}/coquille-hyprland-ouvertes  # windows open now and their place, one per line (the dock writes it, in memory)
REPRISE_ROUVRIR=${XDG_RUNTIME_DIR:-}/coquille-hyprland-rouvrir    # there from a crash until the dock has opened them again

# Is the compositor of this session alive? Asked to the kernel: /proc/<pid>/exe is unreadable from the moment a process
# gives back its memory, which comes BEFORE its sockets close, so before any window can notice. 🛑 Never `kill -0`: true
# for a process that died and is not reaped yet.
hyprland_vivant() {
  _p=$(sed -n 1p "${XDG_RUNTIME_DIR:-}/hypr/${HYPRLAND_INSTANCE_SIGNATURE:-none}/hyprland.lock" 2>/dev/null)
  [ -n "$_p" ] && readlink "/proc/$_p/exe" >/dev/null 2>&1
}
