# MEMORY PLATEAU (route 37) judged by `palier_memoire` of tests/vm/commun.sh, REPLAYED HERE outside the VM on the series
# REALLY measured on 02/12/2026: three successive criteria had turned red on noise without a leak (maximum trapped by
# a peak, minimum trapped by a dip of the given-back heap). Any new noise series seen in the VM IS ADDED to BRUIT, never a
# threshold raised. The simulated leaks MUST stay red.
# couvre: tests/vm/commun.sh tests/vm/37-reglages-rendus.sh
# sabotage: median replaced by the minimum ; openings 2-5 by their lower median ; then by the maximum ; route 37 that no longer goes through the judge ;
# confirmation margin raised ; confirmation blind to the second half ;
# live heap judge reading the lowest of openings 6-10 ; its margin raised to 2 KiB ; a block that comes and goes judged a leak
. "$(dirname "$0")/commun.sh"
C="$racine/tests/vm/commun.sh"
BRUIT="3976 4028 4040 4048 4080 4084 4104 4092 4112 4096
4096 4092 4104 4084 4104 4116 4120 4092 4116 4072
4220 4224 4208 4232 4240 4256 4276 4248 4236 4260
4268 4264 4260 4264 4248 4264 4280 4268 4276 4288
3948 3964 4004 4020 3964 4028 4044 4036 4084 4076
3972 4016 4052 4060 4070 4384 4080 4090 4500 4085
5036 5036 4924 4988 5012 4900 5008 5010 4880 5020"
FUITES="4000 4025 4050 4075 4100 4125 4150 4175 4200 4225
4000 4040 4080 4120 4160 4200 4240 4280 4320 4360
4028 6368 6370 6372 6380 6380 6390 6385 6390 6395"
juge() {   # juge <commun.sh>: empty if the judge holds on all the series, otherwise what is wrong
  f=$(mktemp); awk '/^palier_memoire\(\) \{/ {e = 1} e {print} e && /; \}$/ {exit}' "$1" > "$f"
  [ -s "$f" ] || { echo "palier_memoire absent"; rm -f "$f"; return; }
  echo "$BRUIT" | while read -r l; do sh -c ". $f; palier_memoire $l" || echo "noise judged a leak: $l"; done
  echo "$FUITES" | while read -r l; do sh -c ". $f; palier_memoire $l" && echo "leak judged a plateau: $l"; done
  rm -f "$f"
}
d=$(juge "$C")
[ -z "$d" ] && ok "memory plateau: 7 real noise series green, 3 simulated leaks red" || ko "memory plateau: $(echo "$d" | tr '\n' ';')"
# A DOUBT (23/12/2026, pass 1797988340: flat memory, medians of 3 at +72 for 60) is settled by ten more openings.
# CONFIRME_BRUIT: the 40 openings REALLY measured on a copy, in two halves. Leaks: 11, 15 (on that real noise) and
# 25 KiB per opening, and the memory never given back (missing malloc_trim).
DOUTE="3540 3568 3588 3636 3616 3512 3652 3688 3668 3688"
CONFIRME_BRUIT="3388 3588 3588 3556 3544 3540 3568 3572 3652 3580 3572 3600 3588 3572 3684 3576 3584 3672 3596 3640
3668 3700 3716 3604 3604 3592 3636 3576 3592 3580 3560 3576 3696 3700 3584 3584 3588 3700 3580 3704"
pente() { awk -v p="$1" '{for (i = 1; i <= NF; i++) printf "%d ", $i + p * (i - 1); print ""}'; }
plat=$(yes 4000 | head -n 20 | tr '\n' ' ')
CONFIRME_FUITES="$(echo "$plat" | pente 11)
$(echo "$CONFIRME_BRUIT" | pente 15)
$(echo "$plat" | pente 25)
4028 6368 6370 6372 6380 6380 6390 6385 6390 6395 6380 6390 6385 6390 6395 6380 6390 6385 6390 6395"
confirme() {   # confirme <commun.sh>: empty if the doubt is asked again and palier_confirme holds on every series
  f=$(mktemp); awk '/^palier_(memoire|confirme)\(\) \{/ {e = 1} e {print} e && /; \}$/ {e = 0}' "$1" > "$f"
  grep -q '^palier_confirme' "$f" || { echo "palier_confirme absent"; rm -f "$f"; return; }
  sh -c ". $f; palier_memoire $DOUTE" && echo "the doubtful series no longer asks for ten more openings"
  echo "$CONFIRME_BRUIT" | while read -r l; do sh -c ". $f; palier_confirme $l" || echo "noise confirmed as a leak: $l"; done
  echo "$CONFIRME_FUITES" | while read -r l; do sh -c ". $f; palier_confirme $l" && echo "leak confirmed as a plateau: $l"; done
  rm -f "$f"
}
d=$(confirme "$C")
[ -z "$d" ] && ok "doubt: 40 real openings confirmed flat, leaks of 11, 15 and 25 KiB per opening red" || ko "doubt: $(echo "$d" | tr '\n' ';')"
# The route EXECUTED with a fake series: a plateau asks nothing more, a doubt asks openings 11 to 20 and is judged on 20.
route=$(sed -n '/^if palier_memoire \$m; then/,/^fi$/p' "$racine/tests/vm/37-reglages-rendus.sh")
jouee() { sh -c 'vert() { echo "GREEN $asked"; }; ko() { echo "RED $asked"; }; asked=; serie() { asked=$#; m="$m $suite"; }
  palier_memoire() { [ "$*" = "$plateau" ]; }; palier_confirme() { [ $# -eq 20 ] && [ "${11}" = 1 ]; }
  plateau="1 1 1 1 1 1 1 1 1 1"; m=$1; suite=$2; eval "$3"' _ "$1" "$2" "$route"; }
un="1 1 1 1 1 1 1 1 1 1"; deux="2 2 2 2 2 2 2 2 2 2"
r="$(jouee "$un" "$un")|$(jouee "$deux" "$un")|$(jouee "$deux" "$deux")"
[ "$r" = "GREEN |GREEN 10|RED 10" ] && ok "route 37: plateau judged at once, a doubt by ten more openings" || ko "route 37: memory judge miswired ($r)"
t=$(mktemp); a=""
sed '/^palier_memoire()/,/; }$/ s/sed -n 2p/head -1/g' "$C" > "$t"; [ -n "$(juge "$t")" ] || a="$a [minimum]"
sed '/^palier_memoire()/,/; }$/ s/sed -n 2p/tail -1/g' "$C" > "$t"; [ -n "$(juge "$t")" ] || a="$a [maximum]"
sed '/^palier_confirme()/,/; }$/ s/_pc_a + 100/_pc_a + 400/' "$C" > "$t"; [ -n "$(confirme "$t")" ] || a="$a [confirmation margin raised]"
sed '/^palier_confirme()/,/; }$/ s/tail -n 10/head -n 10/' "$C" > "$t"; [ -n "$(confirme "$t")" ] || a="$a [confirmation compares a half with itself]"
rm -f "$t"
[ -z "$a" ] && ok "plateau guard seen red on its sabotages" || ko "plateau guard BLIND:$a"
# LEAK of the live heap (`tas_sans_fuite`, bytes from the coquille's `Memoire`, 15/12/2026). TAS_BRUIT = REAL series
# (pass 1797366913, route 37, no leak: 26 openings on a copy came back to the 3rd's level) + a flat one. TAS_FUITES:
# heaptrack's +2.2 KiB per opening, 200 bytes per opening, 150 bytes per opening hidden in ±100 bytes of noise, 130 bytes per opening.
# 🛑 every real noise series seen in the VM is ADDED here, never TAS_MARGE raised. 3rd: pass 1797436130 (16/12), two
# DIPS in openings 2-5 (memory given back elsewhere), 6-10 flat.
TAS_BRUIT="2517024 2517152 2517168 2517264 2517136 2517168 2517152 2517200 2517184 2517296
2043904 2051000 2051000 2051000 2051000 2051000 2051000 2051000 2051000 2051000
2514896 2510448 2338208 2515328 2515152 2515184 2515264 2515232 2515312 2515136
2576944 2577088 2572384 2572304 2572400 2572352 2577056 2577088 2576976 2577008"
TAS_FUITES="2043904 2046104 2048304 2050504 2052704 2054904 2057104 2059304 2061504 2063704
2051000 2051200 2051400 2051600 2051800 2052000 2052200 2052400 2052600 2052800
2051000 2051250 2051200 2051550 2051500 2051850 2051800 2052150 2052100 2052450
2051000 2051130 2051260 2051390 2051520 2051650 2051780 2051910 2052040 2052170"
tas() {   # tas <commun.sh>: empty if tas_sans_fuite holds on every series
  f=$(mktemp); awk '/^TAS_MARGE=/ {print} /^tas_sans_fuite\(\) \{/ {e = 1} e {print} e && /; \}$/ {exit}' "$1" > "$f"
  grep -q '^tas_sans_fuite' "$f" || { echo "tas_sans_fuite absent"; rm -f "$f"; return; }
  echo "$TAS_BRUIT" | while read -r l; do sh -c ". $f; tas_sans_fuite $l" || echo "noise judged a leak: $l"; done
  echo "$TAS_FUITES" | while read -r l; do sh -c ". $f; tas_sans_fuite $l" && echo "leak judged flat: $l"; done
  rm -f "$f"
}
d=$(tas "$C")
[ -z "$d" ] && ok "live heap: real noise green, leaks of 2.2 KiB, 200, 150 and 130 bytes per opening red" || ko "live heap: $(echo "$d" | tr '\n' ';')"
grep -v '^[[:space:]]*#' "$racine/tests/vm/37-reglages-rendus.sh" | grep -q 'tas_sans_fuite \$v && vert' \
  && ok "route 37 judged by tas_sans_fuite" || ko "route 37: live heap not judged by tas_sans_fuite"
t=$(mktemp); a=""
sed '/^tas_sans_fuite()/,/; }$/ s/"${10}" | sort -n | sed -n 3p/"${10}" | sort -n | head -1/' "$C" > "$t"; [ -n "$(tas "$t")" ] || a="$a [lowest of 6-10]"
sed '/^tas_sans_fuite()/,/; }$/ s/"$5" | sort -n | sed -n 3p/"$5" | sort -n | sed -n 2p/' "$C" > "$t"; [ -n "$(tas "$t")" ] || a="$a [lower median of 2-5]"
sed 's/^TAS_MARGE=512$/TAS_MARGE=2048/' "$C" > "$t"; [ -n "$(tas "$t")" ] || a="$a [margin raised]"
sed 's/ || \[ "$_tf_d" -le .*\]; }$/; }/' "$C" > "$t"; [ -n "$(tas "$t")" ] || a="$a [lowest against lowest removed]"
rm -f "$t"
[ -z "$a" ] && ok "live heap guard seen red on its sabotages" || ko "live heap guard BLIND:$a"
exit $rouge
