#!/bin/sh
# assay's steps `cle` and `cle-sortie` (27/12/2026): the install key's trials, one virtual PC per tests/cle/<name>.pc, its
# `# pc:` line = the options of outils/cle-usb/essai.sh. assay chooses WHICH trial has to be played; this script plays them.
#   sh tests/banc/assay/cle.sh <trial>...    last line per trial: « assay: <trial> green|red|unknown <ms> »
# 🛑 Nothing is MADE here (outils/cle-usb.sh does): no image, or an image older than the tree judged, is UNKNOWN by name,
#    never green on yesterday's bytes. A green is written beside the image it was seen on (coquille.iso.essais), where
#    outils/cle-usb.sh reads it before the image takes its name. Guard 202.
# CLE_DOSSIER: the key's folder (outils/cle-usb.sh gives its own).
# remade-when: bench
set -u
r=$(cd "$(dirname "$0")/../../.." && pwd); s=${CLE_DOSSIER:-/var/lib/coquille-cle}
k=$s/neuve; [ -s "$k/coquille.iso" ] || k=$s
inconnus() { m=$1; shift; for t; do echo "assay: $t unknown 0"; done; echo "key trial not played: $m"; exit 3; }
[ -s "$k/coquille.iso" ] || inconnus "no image in $s: sh outils/cle-usb.sh" "$@"
v=$(sh "$r/outils/cle-usb/a-reinstaller.sh" "$(cat "$k/coquille.iso.commit" 2>/dev/null)" "${ASSAY_TREE:-HEAD}")
[ -z "$v" ] || inconnus "the image is older than $(echo "$v" | sed -n 1,3p | tr '\n' ' ')(sh outils/cle-usb.sh, from committed files)" "$@"
code=0; touch "$k/coquille.iso.essais"
for t; do
  f=$r/tests/cle/$t.pc; j=$s/essai-$t.log
  [ -f "$f" ] || { echo "assay: $t unknown 0"; [ "$code" = 1 ] || code=3; continue; }
  options=$(sed -n 's/^# pc: *//p' "$f" | tr -d '\r'); sed -i "/^$t green: /d" "$k/coquille.iso.essais"; t0=$(date +%s%3N)
  # shellcheck disable=SC2086 # several options
  sh "$r/outils/cle-usb/essai.sh" $options "$k/coquille.iso" "/dev/shm/essai-cle-photos-$t" > "$j" 2>&1 < /dev/null; c=$?
  ms=$(($(date +%s%3N) - t0))
  if [ "$c" = 0 ]; then
    echo "$t green: ${options:-new disk, encrypted, Secure Boot on} ($(grep -ac 'KEY-OS OK' "$j") checks)" | tee -a "$k/coquille.iso.essais"
    echo "assay: $t green $ms"
  elif grep -aq '^REFUSED' "$j"; then
    echo "$t not played: $(grep -am1 '^REFUSED' "$j")"; echo "assay: $t unknown $ms"; [ "$code" = 1 ] || code=3
  else
    echo "$t: $({ grep -a RED "$j" || tail -n 2 "$j"; } | sed -n 1p) ($j)"; echo "assay: $t red $ms"; code=1
  fi
done
exit $code
