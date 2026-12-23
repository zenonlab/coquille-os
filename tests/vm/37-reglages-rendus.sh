# couvre: coquille/src/settings coquille/src/bridge coquille/src/piece.rs coquille/src/memory.rs coquille/src/main.rs coquille/src/core.rs coquille/src/core_app.rs coquille/src/core_engine.rs
# plafond: 15
# --- Settings: window CREATED on opening, DESTROYED on closing, memory GIVEN BACK (29/11: kept hidden for life,
# 130 KiB at rest; then destroyed without malloc_trim: 4,028 ⇒ 6,368 KiB after the 2nd closing). Measure = KiB WRITTEN
# by the coquille (Private_Dirty excluding the programme file), the only measure that does not depend on other programmes.
sale() { _p=$(pgrep -x coquille); _e=$(readlink /proc/$_p/exe); awk -v exe="$_e" '/^[0-9a-f]+-[0-9a-f]+ / {f = $6} /^Private_Dirty:/ && f != exe {s += $2} END {print s}' /proc/$_p/smaps; }
fenetres() { hyprctl clients | grep -ci "^[[:space:]]*class: coquille-reglages"; }
# The allocator runs WITHOUT glibc's per-thread cache (src/memory.rs, 15/12/2026: ~750 KiB kept after Settings
# closed with it). /proc/<pid>/environ = the environment the running program was executed with.
tr '\0' '\n' < /proc/$(pgrep -x coquille)/environ | grep -q '^GLIBC_TUNABLES=\(.*:\)\{0,1\}glibc.malloc.tcache_count=0\(:.*\)\{0,1\}$' \
  || ko "allocator: the running coquille still has glibc's per-thread cache: $(tr '\0' '\n' < /proc/$(pgrep -x coquille)/environ 2>&1 | extrait GLIBC 3)"
m=""; v=""
# 10 openings (MEASURED on 02/12: warm-up bounded at ~7 openings, then plateau). Criterion = `palier_memoire` of
# commun.sh, pure judge replayed outside the VM on the real series (guard 85): never a criterion written here.
serie() { for n in "$@"; do   # serie <opening number…>: opens and closes Settings, adds to m (KiB written) and v (live heap)
  ouvrir reglages peripheriques
  attendre '[ "$(hyprctl clients | grep -ci "^[[:space:]]*class: coquille-reglages")" -eq 1 ]' || ko "settings: window missing at opening $n"
  hyprctl dispatch focuswindow class:coquille-reglages >/dev/null; wtype -k Escape
  attendre '[ "$(hyprctl clients | grep -ci "^[[:space:]]*class: coquille-reglages")" -eq 0 ]' || ko "settings: window left after Escape ($n)"
  m="$m $(sale)"
  v="$v $(busctl --user call fr.coquille.Coquille /fr/coquille/Coquille fr.coquille.Coquille Memoire | awk '$1 == "t" {print $2}')"
done; }
serie 1 2 3 4 5 6 7 8 9 10
# LEAK = live heap (bytes the coquille still HOLDS, its allocator's count) still growing once warm: judged apart from the
# pages kept above, by `tas_sans_fuite` of commun.sh (guard 85).
nv=$(echo $v | wc -w)
[ "$nv" -eq 10 ] || ko "leak: live heap not answered by Memoire at every opening ($nv of 10:$v)"
tas_sans_fuite $v && vert "settings: no leak, live heap flat once warm (after 1 to 10:$v bytes)" \
  || ko "settings: LEAK, the live heap still grows once warm (after 1 to 10:$v bytes; required: median of 6-10 ≤ median of 2-5 + $TAS_MARGE bytes)"
# A doubt is settled by ten more openings, never by a replay: noise stays flat, a leak has doubled (`palier_confirme`).
if palier_memoire $m; then vert "settings: memory given back at each closing, plateau (after 1 to 10:$m KiB)"
else
  serie 11 12 13 14 15 16 17 18 19 20
  palier_confirme $m && vert "settings: memory given back at each closing, plateau confirmed over 20 openings (after 1 to 20:$m KiB)" \
    || ko "settings: memory goes up at each opening (after 1 to 20:$m KiB; required: 4th ≤ 1st + 200, median 11th-20th ≤ median 1st-10th + 100)"
fi
