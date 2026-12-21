#!/bin/sh
# REPAIR of the probe keys `failed`, `windows`, `sound`, `mic` (assay.conf `repairs-red`, contract C28 of assay). Run by
# `assay between` (never by a route) when a route left a window open or changed the default output/input: the route
# is RED by name (repairs-red) AND the state is put back, so the routes after it never trip on its residue. Paid on
# 15/12/2026: a Thunar window left open made 23 red, the microphone read « never muted » in 45.
# The value to put back is the one the probe read BEFORE the route (`ASSAY_BEFORE`), never a value written here.
# 🛑 The launcher HOLDS the VM lock while it runs: straight through vm_ssh.sh, never vm_run.sh (it would wait for the
# lock its own caller holds). Exit 1 = the state could not be put back, named. Guard: tests/statique/159-sonde-residus.sh.
ici=$(cd "$(dirname "$0")" && pwd)
case ${ASSAY_KEY-} in
  failed|windows|sound|mic) ;;
  *) echo "ROUGE  residue repair: unknown key « ${ASSAY_KEY-} » (failed, windows, sound, mic)"; exit 1 ;;
esac
# Probe values hold no space and no quote (lancer.sh): safe inside single quotes.
sh "$ici/../../vm_ssh.sh" "$(printf "KEY='%s'\nBEFORE='%s'\n" "$ASSAY_KEY" "${ASSAY_BEFORE-}"; cat <<'EOF'
export XDG_RUNTIME_DIR=/run/user/$(id -u)
export HYPRLAND_INSTANCE_SIGNATURE=$(ls -t "$XDG_RUNTIME_DIR/hypr" 2>/dev/null | head -1)
classes() { hyprctl clients 2>/dev/null | grep -o "class: [^ ]*" | cut -c8- | sort -u; }
extra() { for c in $(classes); do printf '%s\n' "$BEFORE" | tr , '\n' | grep -qx "$c" || echo "$c"; done; }
case $KEY in
  failed)
    for u in $(systemctl --failed --plain --no-legend | cut -d" " -f1); do
      printf '%s\n' "$BEFORE" | tr , '\n' | grep -qx "$u" || sudo -n systemctl reset-failed "$u"; done
    for u in $(systemctl --user --failed --plain --no-legend | cut -d" " -f1); do
      printf '%s\n' "$BEFORE" | tr , '\n' | grep -qx "$u" || systemctl --user reset-failed "$u"; done ;;
  windows)
    for c in $(extra); do hyprctl dispatch "hl.dsp.window.close({ window = \"class:$c\" })" >/dev/null; done
    n=0; while [ -n "$(extra)" ] && [ $n -lt 50 ]; do sleep 0.1; n=$((n+1)); done
    [ -z "$(extra)" ] || { echo "ROUGE  residue repair: windows still open after closing: $(extra | tr '\n' ,)"; exit 1; } ;;
  sound|mic)
    [ "$KEY" = sound ] && d=SINK || d=SOURCE
    name=${BEFORE%%Volume:*}; rest=${BEFORE#*Volume:_}; vol=${rest%%_*}
    case $BEFORE in *MUTED*) m=1 ;; *) m=0 ;; esac
    # 🛑 The route is already red by name (repairs-red): this line says WHY the default was gone, read BEFORE the repair
    #    hides it (16/12/2026, pass 1797383221: 19-bluetooth left sound AND mic « (none) », not reproduced on a copy by
    #    starting and stopping btvirt and bluetooth). Guard 159.
    # Read BEFORE the repair, printed LAST (assay shows the last line; 16/12: PipeWire's RTKit warnings came after it).
    cause="residue cause ($KEY): default $(wpctl inspect "@DEFAULT_AUDIO_$d@" 2>&1 | grep -v ' mod\.rt ' | head -1 | tr -s ' '); services $(systemctl --user is-active pipewire wireplumber 2>&1 | tr '\n' ,); wireplumber: $(journalctl --user -u wireplumber -n 3 --no-pager -o cat 2>&1 | cut -c1-120 | tr '\n' '|')"
    if [ -n "$name" ]; then
      id=$(pw-dump 2>/dev/null | awk -v n="\"node.name\": \"$name\"" '/^    "id": /{gsub(",", "", $2); id=$2} index($0, n){print id; exit}')
      [ -n "$id" ] || { echo "ROUGE  residue repair: default $KEY device « $name » no longer exists; $cause"; exit 1; }
      wpctl set-default "$id" 2>/dev/null
    fi
    case $BEFORE in *Volume:_*) wpctl set-volume "@DEFAULT_AUDIO_$d@" "$vol" 2>/dev/null && wpctl set-mute "@DEFAULT_AUDIO_$d@" $m 2>/dev/null \
      || { echo "ROUGE  residue repair: $KEY volume $vol (mute $m) not put back; $cause"; exit 1; } ;; esac
    echo "$cause" ;;
esac
EOF
)"
