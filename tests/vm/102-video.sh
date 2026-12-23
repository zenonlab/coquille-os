# couvre: mpv.conf mpv-osc.conf mimeapps.list
# plafond: 15
# --- A video opened like a user does (23/12/2026): by its DEFAULT application, on a PC without a graphics driver (this VM).
# Seen red with the old mpv.conf: « Video: no video », mpv closed at once, and its two colours refused.
# 🛑 mpv played here ends by itself (`--keep-open=no`, under `timeout`): our mpv.conf keeps the last frame on screen, so a bare
# mpv never returns (route cut at 45 s on 23/12).
film=$(mktemp -d); ffmpeg -nostdin -loglevel error -f lavfi -i testsrc=duration=20:size=640x360:rate=25 "$film/film.mp4" 2> "$film/ffmpeg" \
  || ko "video: the test film could not be made ($(extrait_fichier "$film/ffmpeg" '' 3))"
timeout 5 mpv --vo=null --ao=null --frames=1 --keep-open=no "$film/film.mp4" > "$film/conf" 2>&1
! grep -qiE 'error parsing|setting option' "$film/conf" && vert "video: mpv accepts every line of its settings" \
  || ko "video: mpv refuses a setting ($(extrait_fichier "$film/conf" 'option' 3))"
hyprctl dispatch "hl.dsp.exec_cmd(\"gio open $film/film.mp4\")" >/dev/null
attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: mpv"' 80 && vert "video: opened by its default application, picture shown" \
  || ko "video: no window ($(timeout 5 mpv --frames=1 --keep-open=no "$film/film.mp4" 2>&1 | extrait -i 'video' 3))"
arreter mpv
rm -rf "$film"
