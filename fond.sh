#!/bin/sh
# Sets the wallpaper: SINGLE SOURCE, called at startup by hyprland.lua (without an argument: the kept wallpaper
# ~/.config/hypr/fond.png) and by the coquille's Settings > Wallpaper (argument: the chosen image).
# - Still image (PNG, JPEG) = swaybg: the NEW one is started BEFORE stopping the old ones (no black screen), stopped by
#   EXACT name (`pkill -x` reads /proc/<pid>/comm), never by pattern. Then `awww kill` if it was running: its memory given back.
# - ANIMATED image (GIF, WEBP), opt-in: awww (official extra repository, drawn by the PROCESSOR, frames compressed in lz4:
#   awww's README read on 29/11/2026). The daemon only exists while an animated wallpaper is set.
# - VIDEO (MP4, WEBM, MKV, MOV, M4V, AVI): converted ONCE by ffmpeg (official repository) to GIF, then set as an
#   animated wallpaper. mpvpaper (the video way of the Hyprland wiki, read on 29/11/2026) only exists in the AUR: forbidden.
#   Bounds (RAM of the awww daemon, which keeps ALL the frames): first 10 seconds, 24 frames/s, 1920 px wide.
#   Space: ONE single conversion kept (~/.cache/coquille/fond-video.gif), redone if the video or its date changes.
# 🛑 DECLARED time (`undecidable`): awww-daemon does not say when it is ready (neither « init » nor a wait in its README;
#    measured: socket present before accepting, then `query` answering before the screens are valid). So it is
#    `awww img` itself that is retried every 50 ms, 5 s at most, then code 3. No other authority knows it.
# - LOCK SCREEN = the desktop wallpaper (07/12/2026): hyprlock.conf reads ONE still PNG, `fond-verrou.png` beside
#   fond.png (path drift-tested by background.rs `lock_screen_reads_what_fond_sh_writes`). Still PNG = a link to it;
#   JPEG, GIF, video = its FIRST frame written by ffmpeg (hyprlock draws no animation). Space: ONE file, replaced.
#   A failed frame keeps the previous lock image and says why on stderr (never a black lock screen by our hand).
f=${1:-$HOME/.config/hypr/fond.png}
verrou=$HOME/.config/hypr/fond-verrou.png
[ -e "$f" ] || { echo "fond: $f not found" >&2; exit 2; }
cible=$(readlink -f "$f")
case "$cible" in
  *.mp4 | *.MP4 | *.webm | *.WEBM | *.mkv | *.MKV | *.mov | *.MOV | *.m4v | *.M4V | *.avi | *.AVI)
    cache=${XDG_CACHE_HOME:-$HOME/.cache}/coquille
    gif=$cache/fond-video.gif
    source="$cible $(stat -c %Y "$cible")"
    if [ "$(cat "$gif.source" 2>/dev/null)" != "$source" ] || [ ! -s "$gif" ]; then
      mkdir -p "$cache"
      # Shown texts = the coquille's catalogue, in the session's language: a shell literal is never translated.
      textes=$(coquille textes-fond)
      appli=$(printf '%s\n' "$textes" | sed -n 1p); titre=$(printf '%s\n' "$textes" | sed -n 2p)
      notify-send -a "$appli" "$titre" "$(printf '%s\n' "$textes" | sed -n 3p)"
      ffmpeg -nostdin -v error -y -t 10 -i "$cible" -filter_complex \
        "fps=24,scale='min(1920,iw)':-2:flags=lanczos,split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=sierra2_4a" \
        -f gif "$gif.part" \
        || { rm -f "$gif.part"; notify-send -a "$appli" "$titre" "$(printf '%s\n' "$textes" | sed -n 4p)"; exit 4; }
      mv "$gif.part" "$gif"
      printf '%s\n' "$source" >"$gif.source"
    fi
    sh "$0" "$gif"
    exit $?
    ;;
  *.gif | *.GIF | *.webp | *.WEBP)
    pgrep -x awww-daemon >/dev/null || { awww-daemon >/dev/null 2>&1 & }
    i=0
    # 🛑 The outputs are NAMED (-o), read from the daemon's own `awww query` (never a name written here): measured on
    # 10/12/2026 in the VM, awww 0.12.1, two screens: `awww img` without -o = 1,603 to 2,076 ms whatever the image
    # (still PNG too), the same two outputs named = 27 ms. Not documented upstream; measured cause, kept by guard 04.
    # `awww query` line: `<namespace>: <output>: <size>, scale: …` (namespace empty by default).
    until sorties=$(awww query 2>/dev/null | sed -n 's/^[^:]*: \([^:]*\): .*/\1/p' | tr '\n' , | sed 's/,$//') \
      && [ -n "$sorties" ] && awww img -o "$sorties" "$cible" 2>/dev/null; do
      i=$((i + 1)); [ $i -gt 100 ] && { echo "animated wallpaper: awww-daemon does not show $cible" >&2; exit 3; }
      sleep 0.05
    done
    pkill -x swaybg
    ffmpeg -nostdin -v error -y -i "$cible" -frames:v 1 -c:v png -f image2 -update 1 "$verrou.part" && mv "$verrou.part" "$verrou" \
      || { rm -f "$verrou.part"; echo "lock screen: no still frame from $cible, previous lock image kept" >&2; }
    ;;
  *)
    vieux=$(pgrep -x swaybg)
    # Its words go to the journal (`journalctl -t coquille-wallpaper`): an image it cannot open leaves the screen BLACK and
    # swaybg alive; silent, that took four probes to find (24/12/2026).
    systemd-cat -t coquille-wallpaper swaybg -i "$cible" -m fill &
    [ -n "$vieux" ] && kill $vieux
    # Daemon no longer answering (« Broken pipe »): stopped by its EXACT name, never left in memory.
    pgrep -x awww-daemon >/dev/null && { awww kill 2>/dev/null || pkill -x awww-daemon; }
    case "$cible" in
      *.png | *.PNG) ln -sf "$cible" "$verrou" ;;
      *) ffmpeg -nostdin -v error -y -i "$cible" -frames:v 1 -c:v png -f image2 -update 1 "$verrou.part" && mv "$verrou.part" "$verrou" \
           || { rm -f "$verrou.part"; echo "lock screen: $cible not converted, previous lock image kept" >&2; } ;;
    esac
    ;;
esac
exit 0
