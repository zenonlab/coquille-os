# MEMORY PLATEAU (route 37) judged by `palier_memoire` of tests/vm/commun.sh, REPLAYED HERE outside the VM on the series
# REALLY measured on 02/12/2026: three successive criteria had turned red on noise without a leak (maximum trapped by
# a peak, minimum trapped by a dip of the given-back heap). Any new noise series seen in the VM IS ADDED to BRUIT, never a
# threshold raised. The simulated leaks MUST stay red.
# couvre: tests/vm/commun.sh tests/vm/37-reglages-rendus.sh
# sabotage: median replaced by the minimum ; openings 2-5 by their lower median ; then by the maximum ; route 37 that no longer goes through the judge ;
# live heap judge reading the lowest of openings 6-10 ; its margin raised to 2 KiB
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
grep -v '^[[:space:]]*#' "$racine/tests/vm/37-reglages-rendus.sh" | grep -q 'palier_memoire \$m && vert' \
  && ok "route 37 judged by palier_memoire" || ko "route 37: criterion written in the route instead of palier_memoire"
t=$(mktemp); a=""
sed '/^palier_memoire()/,/; }$/ s/sed -n 2p/head -1/g' "$C" > "$t"; [ -n "$(juge "$t")" ] || a="$a [minimum]"
sed '/^palier_memoire()/,/; }$/ s/sed -n 2p/tail -1/g' "$C" > "$t"; [ -n "$(juge "$t")" ] || a="$a [maximum]"
rm -f "$t"
[ -z "$a" ] && ok "plateau guard seen red on its sabotages" || ko "plateau guard BLIND:$a"
# LEAK of the live heap (`tas_sans_fuite`, bytes from the coquille's `Memoire`, 15/12/2026). TAS_BRUIT = REAL series
# (pass 1797366913, route 37, no leak: 26 openings on a copy came back to the 3rd's level) + a flat one. TAS_FUITES:
# heaptrack's +2.2 KiB per opening, 200 bytes per opening, 150 bytes per opening hidden in ±100 bytes of noise, 130 bytes per opening.
# 🛑 every real noise series seen in the VM is ADDED here, never TAS_MARGE raised. 3rd: pass 1797436130 (16/12), two
# DIPS in openings 2-5 (memory given back elsewhere), 6-10 flat.
TAS_BRUIT="2517024 2517152 2517168 2517264 2517136 2517168 2517152 2517200 2517184 2517296
2043904 2051000 2051000 2051000 2051000 2051000 2051000 2051000 2051000 2051000
2514896 2510448 2338208 2515328 2515152 2515184 2515264 2515232 2515312 2515136"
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
rm -f "$t"
[ -z "$a" ] && ok "live heap guard seen red on its sabotages" || ko "live heap guard BLIND:$a"
exit $rouge
