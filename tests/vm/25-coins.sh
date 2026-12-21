# couvre: coquille/src/corners coquille/src/bus/monitors.rs hyprland.lua
# plafond: 10
# --- Hot corners. VM: Virtual-1 (1280x800) left of Virtual-2 (1920x1080): the touching corners (top-right
# and bottom-right of 1, top-left of 2) are INACTIVE, 5 corners remain. The mouse PUSHED into a corner (ydotool, relative,
# held at the edge: a single entry) triggers its gesture: top-left = window view, bottom-right = Super+D.
coin() { hyprctl dispatch "hl.dsp.cursor.move({ x = $1, y = $2 })" >/dev/null; sleep 0.1; ydotool mousemove -x "$3" -y "$4" >/dev/null; }   # DECLARED time: warp by hyprctl IPC, push by uinput (ydotoold, after loin's own uinput move): no event says the uinput queue is drained
loin() { hyprctl dispatch 'hl.dsp.cursor.move({ x = 640, y = 400 })' >/dev/null; ydotool mousemove -x 1 -y 1 >/dev/null; }
n=$(hyprctl layers | grep -c "namespace: coquille-coin,")
[ "$n" = 5 ] && vert "corners: 5 outer corners placed, the corners between the two screens inactive" || ko "corners: $n surfaces instead of 5"
loin; coin 6 6 -40 -40
attendre 'hyprctl activewindow | grep -qi "^[[:space:]]*class: coquille-lanceur"' && vert "top-left corner: window view opened" || ko "top-left corner: nothing opens"
echap_si coquille-lanceur
attendre '! hyprctl clients | grep -qi "^[[:space:]]*class: coquille-lanceur"'
# Bottom-right of Virtual-2: this screen's workspace empties (windows to the special workspace), then comes back on the 2nd pass.
pkill -x foot; coin 3000 900 0 0
hyprctl dispatch 'hl.dsp.exec_cmd("foot -T coin-essai sh -c \"sleep 60\"")' >/dev/null
attendre 'hyprctl activewindow | grep -q "title: coin-essai"'
coin 3190 1070 40 40
attendre 'hyprctl clients | awk -v RS= "/title: coin-essai/" | grep -q "workspace: .*special:bureau-cache"' \
  && vert "bottom-right corner: desktop shown (window put away, like Super+D)" || ko "bottom-right corner: the window is not put away"
coin 3000 900 0 0; coin 3190 1070 40 40
attendre '! hyprctl clients | awk -v RS= "/title: coin-essai/" | grep -q "special:bureau-cache"' \
  && vert "bottom-right corner: 2nd pass, the window comes back" || ko "bottom-right corner: the window does not come back"
pkill -x foot; loin
