# Video player (23/12/2026): mpv.conf is a file mpv ACCEPTS. A bare # starts a comment, so `osd-color=#c0caf5` arrived empty
# and was refused, unseen since 28/11 ; and without an output list a PC without a graphics driver plays nothing. What the
# player really does is judged in the VM by route 102.
# couvre: mpv.conf tests/vm
# sabotage: a colour without quotes ; the output drawn by the processor left out ; a route that waits for a bare mpv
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
# keep-open=yes keeps the last picture: a route that waits for mpv waits for ever (102 cut at 45 s, 23/12). mpv played by a
# route ends by itself AND is bounded.
sans_fin() { grep -HnE '(^|[^[:alnum:]_-])mpv --' "$@" | grep -vE '^[^:]*:[0-9]+:[[:space:]]*#' | grep -vE 'timeout [0-9]+ mpv [^|;]*--keep-open=no'; }
f=$(sans_fin "$racine"/tests/vm/[0-9]*-*.sh)
[ -z "$f" ] && ok "video player: every mpv a route waits for ends by itself" || ko "video player: a route waits for ever for mpv (timeout N mpv --keep-open=no): $f"
printf '%s\n' 'mpv --vo=null --frames=1 x' 'timeout 5 mpv --frames=1 x' 'timeout 5 mpv --vo=null --keep-open=no x' '# mpv --x' > "$t"
[ "$(sans_fin "$t" /dev/null | wc -l)" = 2 ] && ok "video player guard seen red (endless mpv)" || ko "video player guard BLIND (endless mpv)"
rm -f "$t"
exit $rouge
