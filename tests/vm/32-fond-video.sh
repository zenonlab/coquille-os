# couvre: fond.sh coquille/src/settings/background.rs coquille/src/settings/mod.rs coquille/src/settings/display.rs coquille/src/settings/pages.rs coquille/src/settings/replies.rs coquille/src/settings/actions.rs coquille/src/settings/callbacks.rs coquille/src/settings/background_piece.rs coquille/src/programs.rs
# plafond: 10
# --- VIDEO wallpaper: a video dropped in ~/Images/fonds has its thumbnail (1st frame by ffmpegthumbnailer, no
# file written); chosen in Settings, fond.sh converts it ONCE (ffmpeg) then awww places it as an animated wallpaper.
# NEUTRAL trial video made on the spot (ffmpeg's testsrc2 pattern, 0.5 s at 320x180 since 10/12 (10.8 s seen for a 10 s ceiling): `awww img` costs ~1.5 s per second of video in the VM, measured on 01/12), never an image of the operator.
d=$HOME/Images/fonds; retenu=$HOME/.config/hypr/fond.png; cache=$HOME/.cache/coquille/fond-video.gif
fond_garde
mkdir -p "$d"; rm -f "$cache" "$cache.source"
ffmpeg -nostdin -v error -y -f lavfi -i testsrc2=size=320x180:rate=24 -t 0.5 -pix_fmt yuv420p "$d/aaa-video.mp4" \
  || ko "video wallpaper: trial video not made"
journal_repere
ouvrir reglages fond
cliquer_nom coquille-reglages "$d/aaa-video.mp4"
attendre 'awww query 2>/dev/null | grep fond-video.gif >/dev/null' && vert "video wallpaper: MP4 chosen in Settings, converted then placed by awww" \
  || ko "video wallpaper: awww does not show the video ($(awww query 2>&1 | extrait '' 1); $(journal_extrait '' 3))"
sh -c "$J" | grep -q "video without a thumbnail" && ko "video wallpaper: thumbnail missing ($(journal_extrait thumbnail 1))" \
  || vert "video wallpaper: thumbnail taken from the 1st frame"
[ "$(readlink -f "$retenu")" = "$d/aaa-video.mp4" ] && vert "video wallpaper: kept for startup" || ko "video wallpaper: fond.png -> $({ readlink "$retenu"; } 2>&1 | extrait '' 3)"
pss=$(awww_pss)
fermer_ouverte coquille-reglages
# Startup: the kept conversion is taken back as is (no second conversion).
date_gif=$(stat -c %Y "$cache" 2>/dev/null)
awww_arret
sh "$HOME/.config/hypr/fond.sh" && [ "$(stat -c %Y "$cache")" = "$date_gif" ] && awww query 2>/dev/null | grep fond-video.gif >/dev/null \
  && vert "video wallpaper: placed again at startup without converting again ($pss KiB PSS for the daemon)" || ko "video wallpaper: startup (gif $date_gif -> $({ stat -c %Y "$cache" 2>&1; } 2>&1 | extrait '' 3))"
sh "$HOME/.config/hypr/fond.sh" /usr/share/pixmaps/archlinux-logo.png
attendre '! pgrep -x awww-daemon >/dev/null' && vert "video wallpaper: still image back, awww daemon stopped" || ko "video wallpaper: awww still there"
fond_rendu; rm -f "$d/aaa-video.mp4" "$cache" "$cache.source"
