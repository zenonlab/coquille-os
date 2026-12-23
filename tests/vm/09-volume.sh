# couvre: coquille/src/osd coquille/src/pw
# plafond: 10
# --- Route 7: volume (media keys): +5 then -5 changes PipeWire's sound and places the gauge ---
vol() { wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null | awk '{printf "%d", $2 * 100 + 0.5}'; }
vol_avant=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null | awk '{print $2}')   # delivered volume, given back at the end
wpctl set-volume @DEFAULT_AUDIO_SINK@ 0.5; v0=$(vol)
ouvrir osd volume:+5; attendre '[ "$(wpctl get-volume @DEFAULT_AUDIO_SINK@ | awk "{printf \"%d\", \$2 * 100 + 0.5}")" != '"$v0"' ]'; v1=$(vol)
# The gauge follows PipeWire's event, which can arrive AFTER the volume read by wpctl (cold VM, 30/11: gauge 0).
attendre 'hyprctl layers | grep -q "namespace: coquille-osd,"' && j=1 || j=0
ouvrir osd volume:-5; attendre '[ "$(wpctl get-volume @DEFAULT_AUDIO_SINK@ | awk "{printf \"%d\", \$2 * 100 + 0.5}")" = '"$v0"' ]'; v2=$(vol)
[ "$v1" = $((v0 + 5)) ] && [ "$v2" = "$v0" ] && [ $j = 1 ] && vert "volume: $v0 ⇒ $v1 ⇒ $v2 %, gauge placed" || ko "volume: $v0 ⇒ $v1 ⇒ $v2 %, gauge $j"
m0=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ | grep -c MUTED); ouvrir osd volume:muet
attendre "[ \$(wpctl get-volume @DEFAULT_AUDIO_SINK@ | grep -c MUTED) != $m0 ]" && vert "volume: mute toggled" || ko "volume: mute without effect"
ouvrir osd volume:muet; attendre "[ \$(wpctl get-volume @DEFAULT_AUDIO_SINK@ | grep -c MUTED) = $m0 ]" || ko "volume: mute not given back"
if [ -n "$vol_avant" ]; then wpctl set-volume @DEFAULT_AUDIO_SINK@ "$vol_avant"; fi
