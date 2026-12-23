# Video player (23/12/2026): mpv.conf is a file mpv ACCEPTS. A bare # starts a comment, so `osd-color=#c0caf5` arrived empty
# and was refused, unseen since 28/11 ; and without an output list a PC without a graphics driver plays nothing. What the
# player really does is judged in the VM by route 102.
# couvre: mpv.conf
# sabotage: a colour without quotes ; the output drawn by the processor left out
. "$(dirname "$0")/commun.sh"
fautes() {   # fautes <mpv.conf>: values cut by a comment, output list without its processor fallback
  awk '/^[[:space:]]*(#|$)/ { next }
    { v = $0; sub(/^[^=]*=/, "", v); if (v ~ /^[^"\047]*#/) print "bare # in " $0
      if ($0 ~ /^vo=/) { vu = 1; if (("," v ",") !~ /,wlshm,/) print "no processor output: " $0 } }
    END { if (!vu) print "no output list (vo=)" }' "$1"; }
f=$(fautes "$racine/mpv.conf")
[ -z "$f" ] && ok "video player: every value reaches mpv, an output that needs no graphics card is listed" || ko "video player: $f"
t=$(mktemp)
sed 's/^osd-color=.*/osd-color=#c0caf5/' "$racine/mpv.conf" > "$t"; case "$(fautes "$t")" in "bare #"*) ok "video player guard seen red (colour without quotes)" ;; *) ko "video player guard BLIND (colour)" ;; esac
sed 's/,wlshm//' "$racine/mpv.conf" > "$t"; case "$(fautes "$t")" in "no processor"*) ok "video player guard seen red (no processor output)" ;; *) ko "video player guard BLIND (output)" ;; esac
rm -f "$t"
exit $rouge
