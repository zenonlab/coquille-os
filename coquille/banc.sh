#!/bin/sh
# Bench of the home-made coquille (to run INSIDE the VM's Hyprland session, user uid 1000):
#   sh banc.sh <prototype binary> [name]
#   sh banc.sh --pids "<pid> <pid>..." <name>   (REFERENCE: measures processes already started, same
#                                               method, without starting or stopping them; no first image)
# Starts the prototype, waits 5 s, then measures:
#   1. PSS RAM (smaps_rollup: the whole process, children included if any);
#   2. ZERO graphics memory: no descriptor on /dev/dri/* in /proc/<pid>/fd,
#      no EGL / GL / Vulkan / GBM / Mesa driver library mapped in /proc/<pid>/maps;
#   3. time to the first image (PREMIERE_IMAGE_NS marker written by the prototype when
#      the bar AND the dock have handed their first image to the compositor);
#   4. wake-ups at rest over 10 s: context switches (status) and runs on the processor
#      (schedstat, 3rd field), summed over all the threads of the process;
# then stops the prototype (SIGTERM).
# Output: « key=value » lines + verdict. Code: 0 = card not used (no /dev/dri open); 1 = card
# touched; 2 = bench impossible (no session, prototype dead, marker missing).
# 🔑 Decision of 28/11: the criterion that DECIDES is `aucun_dev_dri`; `aucune_lib_graphique` is information
# (libgtk-4.so links libEGL/libvulkan: mapped even with cairo, and already counted in the PSS).
# ⚠️ The waits (5 s, 10 s) are the DURATION of the measure, not polling: nothing is read again in a loop.

existant=""
if [ "$1" = "--pids" ]; then
  existant=1; pids=$2; nom=${3:-reference}
  [ -n "$pids" ] || { echo "usage: sh banc.sh --pids \"<pid>...\" <name>"; exit 2; }
  for p in $pids; do [ -d "/proc/$p" ] || { echo "ERROR: process $p missing"; exit 2; }; done
else
  bin=$1
  nom=${2:-$(basename "${1:-?}")}
  [ -x "$bin" ] || { echo "usage: sh banc.sh <binary> [name] (executable binary not found: '$bin')"; exit 2; }
fi

# Hyprland session: same variables as the repository's vm_* scripts, deduced if the bench arrives through SSH.
export XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}
[ -n "$HYPRLAND_INSTANCE_SIGNATURE" ] || HYPRLAND_INSTANCE_SIGNATURE=$(ls -t "$XDG_RUNTIME_DIR/hypr" 2>/dev/null | head -1)
export HYPRLAND_INSTANCE_SIGNATURE
if [ -z "$WAYLAND_DISPLAY" ]; then
  for s in "$XDG_RUNTIME_DIR"/wayland-*; do
    case "$s" in *.lock) continue ;; esac
    [ -S "$s" ] && { WAYLAND_DISPLAY=$(basename "$s"); break; }
  done
fi
export WAYLAND_DISPLAY
[ -n "$HYPRLAND_INSTANCE_SIGNATURE" ] && [ -S "$XDG_RUNTIME_DIR/$WAYLAND_DISPLAY" ] \
  || { echo "ERROR: no Hyprland/Wayland session in $XDG_RUNTIME_DIR"; exit 2; }
# GTK prototype: processor rendering imposed by the bench too (the prototype sets it itself as well).
export GSK_RENDERER=cairo GDK_DISABLE=gl,vulkan

journal=$(mktemp "${TMPDIR:-/tmp}/banc-coquille.XXXXXX")
trap 'rm -f "$journal"' EXIT

if [ -z "$existant" ]; then
  t0=$(date +%s%N)
  "$bin" >"$journal" 2>&1 &
  pid=$!
  sleep 5   # DECLARED time: the benchmark protocol measures PSS 5 s after launch
  if ! kill -0 "$pid" 2>/dev/null; then
    echo "ERROR: $nom died before the measurement. Journal:"; cat "$journal"; exit 2
  fi
  # Measured processes: the prototype and its possible direct children.
  pids="$pid $(pgrep -P "$pid" | tr '\n' ' ')"
else
  pid=${pids%% *}
  # Direct children of the reference processes, counted as for a prototype.
  for p in $pids; do pids="$pids $(pgrep -P "$p" | tr '\n' ' ')"; done
fi

# 1. RAM PSS (kio)
pss=0; rss=0
for p in $pids; do
  v=$(awk '/^Pss:/{print $2}' "/proc/$p/smaps_rollup"); pss=$((pss + ${v:-0}))
  v=$(awk '/^Rss:/{print $2}' "/proc/$p/smaps_rollup"); rss=$((rss + ${v:-0}))
done

# 2. Zero graphics memory
dri=0; libs=""
for p in $pids; do
  n=$(ls -l "/proc/$p/fd" 2>/dev/null | grep -c '/dev/dri/'); dri=$((dri + n))
  l=$(awk '{print $6}' "/proc/$p/maps" | grep -E '/(libEGL|libGLESv[12]|libGL\.|libGLX|libOpenGL|libvulkan|libgbm|libdrm_amdgpu|libgallium|[a-z0-9_]+_dri\.so)' | sort -u | tr '\n' ' ')
  libs="$libs$l"
done

# 3. First image
ns=$(sed -n 's/^PREMIERE_IMAGE_NS=//p' "$journal" | head -1)
if [ -n "$existant" ]; then premiere_ms="sans_objet"
elif [ -n "$ns" ]; then premiere_ms=$(( (ns - t0) / 1000000 )); else premiere_ms="absente"; fi

# 4. Wake-ups at rest over 10 s (sum over all the threads of all the measured processes)
# Counters PER THREAD (tid cs rc): a thread that dies during the 10 s takes its counters with it, a global sum
# would become NEGATIVE (measured 28/11: -15 on GTK). So we only subtract thread by thread; a thread born during the
# measure counts in full; a dead thread is counted apart (its wake-ups after the 1st read are lost).
compter() {
  for p in $pids; do
    for t in /proc/"$p"/task/*; do
      c=$(awk '/^(voluntary|nonvoluntary)_ctxt_switches:/{s+=$2} END{print s+0}' "$t/status" 2>/dev/null)
      r=$(awk '{print $3}' "$t/schedstat" 2>/dev/null)
      [ -n "$c" ] && echo "${t##*/} $c ${r:-0}"
    done
  done
}
avant=$(mktemp "${TMPDIR:-/tmp}/banc-avant.XXXXXX"); apres=$(mktemp "${TMPDIR:-/tmp}/banc-apres.XXXXXX")
trap 'rm -f "$journal" "$avant" "$apres"' EXIT
compter >"$avant"
fils=$(wc -l <"$avant")
sleep 10   # DECLARED time: the 10 s window in which idle wakeups are counted
compter >"$apres"
set -- $(awk 'NR==FNR{c[$1]=$2; r[$1]=$3; next} {dc+=$2-c[$1]; dr+=$3-r[$1]; vu[$1]=1}
  END{for (t in c) if (!(t in vu)) m++; printf "%d %d %d\n", dc, dr, m}' "$avant" "$apres")
cs=$1; rc=$2; morts=$3

if [ -z "$existant" ]; then
  kill -TERM $pids 2>/dev/null
  wait "$pid" 2>/dev/null
fi

echo "prototype=$nom"
echo "ram_pss_kio=$pss"
echo "ram_rss_kio=$rss"
echo "fils_d_execution=$fils"
echo "premiere_image_ms=$premiere_ms"
echo "changements_de_contexte_10s=$cs"
echo "passages_processeur_10s=$rc"
echo "fils_morts_pendant_la_mesure=$morts"
echo "descripteurs_dev_dri=$dri"
echo "libs_graphiques_mappees=${libs:-none}"
grep -v '^PREMIERE_IMAGE_NS=' "$journal" | head -5 | sed 's/^/journal: /'
# Two criteria given SEPARATELY: libgtk-4.so links libEGL/libvulkan/libgbm as direct dependencies
# (readelf, 28/11), so they are mapped even with cairo rendering; only an open /dev/dri proves a use of the card.
[ "$dri" -eq 0 ] && echo "VERDICT aucun_dev_dri=VERT" || echo "VERDICT aucun_dev_dri=ROUGE"
[ -z "$libs" ] && echo "VERDICT aucune_lib_graphique=VERT" || echo "VERDICT aucune_lib_graphique=ROUGE"
if [ "$dri" -eq 0 ]; then
  echo "VERDICT carte_non_utilisee=VERT"
else
  echo "VERDICT carte_non_utilisee=ROUGE"; exit 1
fi
[ -n "$existant" ] || [ -n "$ns" ] || { echo "ERROR: first-frame marker missing"; exit 2; }
exit 0
