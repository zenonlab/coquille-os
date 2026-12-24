#!/bin/sh
# IS THIS PC SUPPORTED? Answered BEFORE anything is installed (24/12/2026, guard 216, doc coquille-pilotes-du-pc.md).
# Usage: pilotes-du-pc.sh table <folder of the packages> <table>     made with the key, from the packages it installs
#        pilotes-du-pc.sh manquants <table> [<sys>]                  on the PC: « kind<TAB>name » per part without driver
#        pilotes-du-pc.sh couverture <table> [<public> <known>]      the table against the public's hardware (made with the key):
#                 percent driven per kind; REFUSED (code 1) when a model that had its driver has lost it
#        pilotes-du-pc.sh sans-micrologiciel <wanted> <shipped>      the network modules' firmware rule alone (guard 216)
# The INSTALLED kernel is asked (modprobe -R on its own tables), never the one the key runs: they are two kernels.
# A module that takes a card is not enough: a network module whose firmware is ALL missing leaves the card dead.
# 🛑 NEVER name a maker, a model or a module here (guard 150): the kernel and the packages know, this file asks.
# 🛑 Firmware is judged for network cards ONLY: elsewhere a module may name a firmware it can do without (false alarm).
# 🛑 « Taken » is not « works »: say « has a driver » to the user, never « works ».
# Known, not judged: a USB part (its class does not say what it is), the right firmware VERSION for one given card.
# Test seam (guard 216 only): MODPROBE replaces modprobe.
set -eu
sans_micro() {   # sans_micro <« module file » lines> <files shipped>: modules none of whose firmware is shipped
  awk 'NR == FNR { la[$1] = 1; next }
    { vu[$1] = 1; f = $2; if (f in la) { bon[$1] = 1; next }
      if (f ~ /[*]/ && !($1 in bon)) { sub(/[*].*/, "", f); for (x in la) if (index(x, f) == 1) { bon[$1] = 1; break } } }
    END { for (m in vu) if (!(m in bon)) { gsub(/-/, "_", m); print m } }' "$2" "$1" | sort -u
}
faire_table() {   # faire_table <packages> <table>
  t=$(mktemp -d /dev/shm/pilotes-XXXXXX); trap 's=$?; set +e; rm -rf "$t"; exit $s' EXIT
  noyau=$(ls "$1"/linux-[0-9]*.pkg.tar.zst 2>/dev/null | sort -V | tail -n 1)
  [ -n "$noyau" ] || { echo "REFUSED: no package linux in $1"; exit 2; }
  bsdtar -xf "$noyau" -C "$t" usr/lib/modules
  v=$(ls "$t/usr/lib/modules"); depmod -b "$t/usr" "$v"
  # One file per process: four writers on one pipe would cut each other's lines.
  mkdir "$t/v"; find "$t/usr/lib/modules/$v" -name '*.ko*' | xargs -P 4 -n 60 sh -c 'd=$1; shift; for m; do n=${m##*/}; n=${n%%.ko*}; modinfo -F firmware "$m" | sed "s/^/$n /"; done > "$d/$$"' _ "$t/v"
  cat "$t"/v/* > "$t/veut"
  for p in "$1"/*firmware*.pkg.tar.zst; do bsdtar -tf "$p"; done | sed -n 's|^usr/lib/firmware/||; s/\.\(zst\|xz\)$//; /[^/]$/p' | sort -u > "$t/livre"
  [ -s "$t/veut" ] && [ -s "$t/livre" ] || { echo "REFUSED: firmware lists unreadable (blind reading)"; exit 2; }
  rm -rf "$2"; mkdir -p "$2/lib/modules/$v"
  cp "$t/usr/lib/modules/$v"/modules.* "$2/lib/modules/$v/"
  sans_micro "$t/veut" "$t/livre" > "$2/sans-micrologiciel"
  echo "drivers table: kernel $v, $(grep -c . "$2/sans-micrologiciel") modules without firmware"
}
manquants() {   # manquants <table> [<sys>]
  table=$1; sys=${2:-/sys}; noyau=$(ls "$table/lib/modules" | head -n 1)
  [ -n "$noyau" ] || { echo "REFUSED: no drivers table in $table"; exit 2; }
  prend() { "${MODPROBE:-modprobe}" -d "$table" -S "$noyau" -R "$1" 2>/dev/null || true; }
  utile() {   # utile <modalias> <kind>: 0 = a module takes it, with its firmware when it is a network card
    for mod in $(prend "$1"); do
      case $2 in wifi | reseau) grep -qx "$(echo "$mod" | tr - _)" "$table/sans-micrologiciel" || return 0 ;; *) return 0 ;; esac
    done
    return 1
  }
  for p in "$sys"/bus/pci/devices/*; do
    [ -r "$p/modalias" ] || continue
    case $(cat "$p/class") in   # PCI classes (PCI Code and ID Assignment), the same for every maker
      0x0280*) genre=wifi ;; 0x02*) genre=reseau ;; 0x03*) genre=carte ;; 0x01*) genre=disques ;;
      0x0401* | 0x0403*) genre=son ;; 0x0c03*) genre=usb ;; *) continue ;;
    esac
    a=$(cat "$p/modalias"); bon=1; utile "$a" "$genre" || bon=0
    # The second function of a card whose first one has its driver is no part of its own.
    if [ "$bon" = 0 ]; then for q in "${p%.*}".*; do
      [ "$q" != "$p" ] && [ "$(cut -c1-4 "$q/class")" = "$(cut -c1-4 "$p/class")" ] && utile "$(cat "$q/modalias")" "$genre" && bon=1
    done; fi
    # A card that is a bus of its own: its radio (core 812 of both buses) is asked, not the bridge that carries it.
    for c in "$p"/bcma*/modalias "$p"/ssb*/modalias; do
      [ -r "$c" ] || continue
      case $(cat "$c") in *id0812*) utile "$(cat "$c")" wifi || bon=0 ;; esac
    done
    [ "$bon" = 0 ] || continue
    nom=$(systemd-hwdb query "$a" 2>/dev/null | sed -n 's/^ID_VENDOR_FROM_DATABASE=//p; s/^ID_MODEL_FROM_DATABASE=//p' | tr '\n' ' ')
    printf '%s\t%s\n' "$genre" "${nom:-$(cut -c3- "$p/vendor"):$(cut -c3- "$p/device")}"
  done
}
couverture() {   # couverture <table> [<public> <known>]: known = the models already without driver, one per line
  ici=$(cd "$(dirname "$0")" && pwd); public=${2:-$ici/materiel-public.txt}; connu=${3:-$ici/materiel-sans-pilote.txt}
  t=$(mktemp -d); trap 's=$?; set +e; rm -rf "$t"; exit $s' EXIT
  for m in "$1"/lib/modules/*; do
    grep '^alias ' "$m/modules.alias" || true
    tr '\0' '\n' < "$m/modules.builtin.modinfo" | sed -n 's/^\([^.]*\)[.]alias=\(.*\)/alias \2 \1/p'
  done > "$t/alias"
  [ -s "$t/alias" ] && [ -s "$public" ] && [ -f "$connu" ] || { echo "REFUSED: nothing to compare (blind reading)"; exit 2; }
  LC_ALL=C awk -f "$ici/couverture-materiel.awk" etape=1 "$1/sans-micrologiciel" etape=2 "$t/alias" etape=3 "$public" > "$t/dit"
  sed -n 's/^\([a-z]*\) [0-9]* [0-9]* \([0-9.]*\)$/hardware of the public: \1 \2 % with a driver/p' "$t/dit"
  sed -n 's/^- //p' "$t/dit" | sort > "$t/sans"; grep -v '^#' "$connu" | sort > "$t/connu" || true
  comm -23 "$t/sans" "$t/connu" > "$t/perdus"
  [ -s "$t/perdus" ] || return 0
  echo "REFUSED: these models of the public lost their driver (kind maker model copies):"; cat "$t/perdus"; exit 1
}
case ${1:-} in
  table) faire_table "$2" "$3" ;;
  manquants) shift; manquants "$@" ;;
  couverture) shift; couverture "$@" ;;
  sans-micrologiciel) sans_micro "$2" "$3" ;;
  *) echo "REFUSED: table, manquants, couverture or sans-micrologiciel"; exit 2 ;;
esac
