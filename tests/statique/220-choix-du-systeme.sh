#!/bin/sh
# WHICH SYSTEM STARTS, EXECUTED (25/12/2026, doc coquille-demarrage-choix.md): coquille/demarrage.sh runs here with the
# REAL efibootmgr on the firmware variables of a PC that has Windows and Linux. Found by the key's trial beside Windows:
# the script looked for « File(\EFI\… » where efibootmgr 18 writes « /\EFI\… »; no entry was ever found, so « Restart into
# Windows », the default system and the installer's « Linux starts by itself » failed on every real PC, without a check.
# Judged: Linux first, Windows kept; Windows first again; Windows ONCE (BootNext, order untouched); no Windows = code 3.
# couvre: coquille/demarrage.sh tests/outils/efivars-essai.py
# sabotage: the old output format looked for ; the loader of another partition taken for ours
. "$(dirname "$0")/commun.sh"
s=$racine/coquille/demarrage.sh; d=$(mktemp -d); mkdir "$d/bin"
printf '#!/bin/sh\necho 0C3A9732-7C1D-48E9-821E-F262BAEA1647\n' > "$d/bin/findmnt"   # the partition mounted at /efi
printf '#!/bin/sh\necho restart\n' > "$d/bin/systemctl"
chmod +x "$d/bin/findmnt" "$d/bin/systemctl"
joue() {   # joue <script> <words…>: « <code> <order> <next or -> »
  p=$1; shift; PATH="$d/bin:$PATH" EFIVARFS_PATH="$d/v/" sh "$p" "$@" > "$d/dit" 2>&1; c=$?
  EFIVARFS_PATH="$d/v/" efibootmgr | awk -v c="$c" '/^BootOrder: / { o = $2 } /^BootNext: / { n = $2 } END { print c, o, (n == "" ? "-" : n) }'
}
neuf() { rm -rf "$d/v"; python3 -I "$racine/tests/outils/efivars-essai.py" "$d/v"; }
juger() {   # juger <script>: names every case that differs
  neuf; r=$(joue "$1" defaut linux); [ "$r" = "0 0005,0000,0001 -" ] || echo "Linux by default: $r"
  r=$(joue "$1" defaut windows); [ "$r" = "0 0000,0005,0001 -" ] || echo "Windows by default again: $r"
  neuf; r=$(joue "$1" windows); [ "$r" = "0 0000,0001 0000" ] || echo "Windows once: $r"
  neuf; rm -f "$d"/v/Boot0000-*; r=$(joue "$1" windows); [ "$r" = "3 0000,0001 -" ] || echo "no Windows: $r"
}
f=$(juger "$s"); [ -z "$f" ] && ok "choice of the system: default, once, and none, played with the real efibootmgr" || ko "demarrage.sh: $f ($(tail -n 1 "$d/dit"))"
sed 's/"\\\\efi\\\\/"file(\\\\efi\\\\/g' "$s" > "$d/a.sh"; sed 's/index(tolower($0), p) && //' "$s" > "$d/b.sh"
a=""; [ -n "$(juger "$d/a.sh")" ] || a="$a [old format]"; [ -n "$(juger "$d/b.sh")" ] || a="$a [another partition]"
[ -z "$a" ] && ok "seen red: the old format, the loader of another partition" || ko "guard BLIND:$a"
rm -rf "$d"
exit $rouge
