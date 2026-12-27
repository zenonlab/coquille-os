# THE INSTALL USB KEY (operator, 23/12/2026: « give the OS to other people, and it works on their machine »): what it
# offers, what it carries and what it writes are PLAYED here on throwaway trees and disks (files), never judged by eye.
# The real trial (a brand-new virtual PC without network): outils/cle-usb/essai.sh.
# couvre: outils/cle-usb.sh outils/cle-usb/*.sh outils/cle-usb/*.txt outils/installer.sh outils/clavier-xkb.sh assay.conf tests/banc/assay/cle.sh tests/banc/assay/regles-cle.txt tests/cle/*.pc paquets.txt
# sabotage: keyboard asked through X11 files the key does not have ; a text missing in one language ; history shipped ; a network address left on the key ; key copied to memory then unmounted ; red trial passed over ; no trial played, image named ; commit read at the end ; green trial played again ; installer changed, key kept ; image named before its trials ; Windows gone from the start list ; font asked before the screen is there ; old table refused without a word ; second partition left to sgdisk ; hole accepted without the key ; installation before the agreement ; desktop tried with a disk left writable ; a refused lock passed over ; clock or start order writable ; a package left out that the desktop no longer has ; image started without room ; session right handed down
. "$(dirname "$0")/commun.sh"
u=$racine/outils/cle-usb; f=$racine/outils/cle-usb.sh; i=$racine/outils/installer.sh
km=$(memo_cle "$f" "$u/choix.sh" "$u/assistant.sh" "$u/essayer.sh" "$u/essai.sh" "$u/disque-windows.sh" "$racine/paquets.txt" "$u/textes.en.txt" "$u/textes.fr.txt" "$i" "$racine/outils/clavier-xkb.sh" \
  "$u/a-reinstaller.sh" "$racine/assay.conf" "$racine/tests/banc/assay/cle.sh" "$racine/tests/banc/assay/regles-cle.txt" "$racine"/tests/cle/*.pc "$(command -v assay)" \
  /usr/share/i18n/SUPPORTED /usr/share/zoneinfo/zone1970.tab)-$(xkbcli list 2>/dev/null | sha256sum | cut -c1-16)
[ "$(memo_lire cle-usb "$km")" = vert ] && { ok "install USB key: kept result"; exit $rouge; }
d=$(mktemp -d); a=""; s() { [ -n "$1" ] || a="$a [$2]"; }
# 1. The same texts in every language, each with the same blanks to fill.
textes_manquants() {   # textes_manquants <language file>
  cle_textes() { sed -n 's/^\([a-z0-9_]*\)=\(.*\)/\1 \2/p' "$1" | awk '{ n = gsub(/%s/, ""); print $1, n }' | sort; }
  cle_textes "$u/textes.en.txt" > "$d/en"; cle_textes "$1" | comm -3 "$d/en" - | tr -d "\t"
}
for t in "$u"/textes.*.txt; do v=$(textes_manquants "$t"); [ -z "$v" ] || ko "$(basename "$t") differs from the English texts: $(echo "$v" | tr '\n' ';')"; done
grep -oE '\(t "?[a-z0-9_]+"?\)' "$u/assistant.sh" | tr -d '()"' | cut -d' ' -f2 | grep -v '_$' | sort -u > "$d/lus"
v=$(cut -d' ' -f1 "$d/en" | sort | comm -13 - "$d/lus"); [ -z "$v" ] && ok "key: every text the assistant reads exists, in every language" || ko "assistant.sh reads texts nobody wrote: $v"
grep -v '^fini=' "$u/textes.fr.txt" > "$d/t"; s "$(textes_manquants "$d/t")" "text missing in one language"
# 2. What it offers, asked of the real lists: the most likely first, nothing twice, never empty.
choix() { sh "$u/choix.sh" "$@" 2>&1; }
{ choix langues > "$d/l" & choix claviers FR fr_FR.UTF-8 > "$d/k" & choix claviers DE xx_XX.UTF-8 > "$d/ke" & choix fuseaux US > "$d/z" & wait; }
v="$(head -n 1 "$d/l" | cut -f2) $(head -n 1 "$d/k" | cut -f2)| $(head -n 1 "$d/z" | cut -f2) $(grep -c 'fr_FR.UTF-8$' "$d/l") $({ cut -f1 "$d/l" | sort | uniq -d; cut -f1 "$d/k" | sort | uniq -d; } | wc -l)"
[ "$v" = "en_US.UTF-8 fr | America/New_York 1 0" ] && ok "key: languages, keyboards and zones, the country's own first" || ko "choix.sh: « $v »"
v="$(head -n 1 "$d/k" | cut -f1) $(grep -c "^Fran.ais (AZERTY)" "$d/k") $(head -n 1 "$d/ke" | cut -f1) $(wc -l < "$d/k") $(cut -f1 "$d/k" | LC_ALL=C grep -c "[^[:print:]]*[$(printf '\320')-$(printf '\364')]")"
[ "$v" = "Français 1 German $(wc -l < "$d/ke") 0" ] && ok "key: keyboards named in the chosen language, English without a catalogue" || ko "choix.sh claviers: « $v »"
# On a bare Linux, without X11's locale files (XLOCALEDIR): 23/12/2026, the key gave everybody a US keyboard first.
mot() { XLOCALEDIR=/nowhere sh "$1" choisi $2 2>&1; }
mots() { echo "$(mot "$1" "ch fr") $(mot "$1" fr) $(mot "$1" ru) $(mot "$1" nokeyboard | cut -c1-7)"; }
v=$(mots "$racine/outils/clavier-xkb.sh"); veut="ch/fr//fr_CH fr///fr us,ru//grp:alt_shift_toggle/us REFUSED"
sed "s/ --disable-compose//" "$racine/outils/clavier-xkb.sh" > "$d/s"; [ "$(mots "$d/s")" != "$veut" ] || a="$a [keyboard asked through X11 files]"
[ "$v" = "$veut" ] && ok "key: a chosen keyboard becomes the installer's word" || ko "clavier-xkb.sh choisi: « $v »"
# 3. What it carries: the public tree as ONE commit by nobody; packages only from the key itself.
mkdir -p "$d/r/outils"; g() { git -C "$d/r" -c user.name=Owner -c user.email=owner@home "$@"; }
git init -q "$d/r"; echo private > "$d/r/secret"; echo 1 > "$d/r/x"; g add -A; g commit -qm one; echo 2 > "$d/r/x"; g add -A; g commit -qm two
printf '%s\n' 'i=$(mktemp -u); GIT_INDEX_FILE=$i git read-tree HEAD; GIT_INDEX_FILE=$i git rm -q --cached secret' \
  'echo "public tree: $(GIT_INDEX_FILE=$i git write-tree) (without: secret)"; rm -f "$i"' > "$d/r/outils/publier-public.sh"
arbre() {   # arbre <cle-usb.sh>: commits, author, private file
  { echo 'refus() { echo "refused: $*"; exit 2; }'; echo "depot=$d/r; ici=$d/r/outils"; awk '/^arbre_public\(\) /,/^}/' "$1"; echo "arbre_public $d/o"; } > "$d/a.sh"
  rm -rf "$d/o"; sh -eu "$d/a.sh" 2>&1; echo "$(git -C "$d/o" rev-list --count HEAD) $(git -C "$d/o" log -1 --format=%an) $(ls "$d/o" | tr '\n' ' ')"
}
v=$(arbre "$f"); [ "$v" = "1 coquille x " ] && ok "key: the public tree alone, one commit, no owner" || ko "tree on the key: « $v »"
sed 's|^  mkdir -p "$1"; git .* tar -x -C "$1"$|  git clone -q "$depot" "$1"; return|' "$f" > "$d/s"; [ "$(arbre "$d/s")" != "1 coquille x " ] || a="$a [history shipped]"
porte() {   # porte <cle-usb.sh>: the live's pacman reads the key alone, and the key stays mounted
  { awk '/^conf_cle\(\) /,/^}/' "$1"; echo 'conf_cle /k/paquets /k/depot'; } > "$d/c.sh"; c=$(sh "$d/c.sh")
  echo "$c" | grep -E '^Server' | grep -vq 'file:///k/' && echo "a server outside the key"
  has "$c" "SigLevel = Required" && [ "$(echo "$c" | grep -c '^Server')" = 2 ] || echo "signatures or repositories missing"
  appelle "$1" 'archisosearchuuid.*copytoram=n' || echo "the key may be copied to memory and unmounted with its packages"
  appelle "$1" 'archisosearchuuid.* fbcon=nodefer ' || echo "the assistant would start before the screen: no accents, tiny text on a 4K laptop"
}
v=$(porte "$f"); [ -z "$v" ] && ok "key: packages read from the key alone, signatures required, key kept mounted" || ko "cle-usb.sh: $v"
sed 's|"Server = file://$1" .\[extra\].*|"Server = $MIROIR"|' "$f" > "$d/s"; s "$(MIROIR=https://x porte "$d/s")" "network address"
sed 's/ copytoram=n//' "$f" > "$d/s"; s "$(porte "$d/s")" "key copied to memory"
sed 's/ fbcon=nodefer//' "$f" > "$d/s"; s "$(porte "$d/s")" "font asked before the screen is there"
# 4. What it writes: installer.sh's own lines, PLAYED on disks that are files (sgdisk and blkid read them as disks).
{ echo 'set -eu; modele=m; disque=$1; cle=$2; refus() { echo "refused"; exit 2; }; blockdev() { echo 512; }'
  echo "ici=$d"; } > "$d/tete"
printf '%s\n' 'sgdisk -p "$2" | awk "/^ +[0-9]+ /{print}" | while read -r n b e t u c nom; do printf "%s\t%s\t\n" "$n" "$nom"; done' > "$d/disque-gpt.sh"
disque() {   # disque <empty|mbr|end|between|two> <file>: a disk of 300 GiB, no byte written but its tables
  truncate -s 300G "$2"
  case $1 in
    mbr) printf 'label: dos\n2048,100G\n' ;;
    end) printf 'label: gpt\n2048,100G\n' ;;
    between) printf 'label: gpt\n2048,100G\n298G,1G\n' ;;
    two) printf 'label: gpt\n2048,50G\n175G,1G\n' ;;      # two holes, the first the larger by less than 1 GiB
  esac | { [ "$1" = empty ] || sfdisk -q "$2" >/dev/null 2>&1; }
}
ecrit() {   # ecrit <installer.sh> <disk> <key: 1 or empty>: « refused », or whether Arch follows its ESP in free space
  e=$(mktemp -d "$d/eXXXXXX"); disque "$2" "$e/i"; av=$(head -c 1048576 "$e/i" | sha256sum)
  { cat "$d/tete"; awk '/^table=/ { p = 1 } /^partprobe / { p = 0 } p' "$1"; } > "$e/w.sh"
  if sh "$e/w.sh" "$e/i" "$3" > "$e/log" 2>&1; then
    sgdisk -p "$e/i" | awk '/Linux ESP/ { b1 = $3 } /Arch$/ { b = $2; n = $3 } END { printf "%s ", (b1 && b == b1 + 1 && n > b) ? "written" : "scattered" }'
  elif [ "$av" = "$(head -c 1048576 "$e/i" | sha256sum)" ]; then if tail -n 1 "$e/log" | grep -qx refused; then printf 'refused '; else printf 'unnamed '; fi; else printf 'TOUCHED '; fi
}
# Every disk at once: sgdisk(8) sleeps a second after each write (its DiskSync), 11 s one after the other.
rm -f "$d"/v?; n=0
sed 's/^  \*) refus "$disque has a .*/  *) ;;/' "$i" > "$d/s1"
sed 's/"0:$((debut + gio_s)):$fin"/0:0:0/' "$i" > "$d/s2"
sed 's/^\[ -n "$cle" \] || echo "$avant" | awk.*/:/' "$i" > "$d/s3"
for c in "$i mbr 1" "$i mbr" "$i empty" "$i empty 1" "$i between" "$i between 1" "$i end" "$i two 1" "$d/s1 mbr 1" "$d/s2 two 1" "$d/s3 between"; do
  # shellcheck disable=SC2086 # three words, the last one possibly absent
  n=$((n + 1)); { set -- $c; ecrit "$1" "$2" "${3:-}" > "$d/v$(printf %02d $n)"; } &
done; wait
v=$(cat "$d"/v0[1-8]); veut="refused refused refused written refused written written written "
[ "$v" = "$veut" ] && ok "installer: old table and unknown disk refused untouched, hole and new disk only from the key, both partitions side by side" || ko "installer.sh on eight disks: « $v » ($(cat "$d"/e*/log | tail -n 2 | tr '\n' ' '))"
[ "$(cat "$d/v09")" != "refused " ] || a="$a [old table refused without a word]"
[ "$(cat "$d/v10")" != "written " ] || a="$a [second partition left to sgdisk]"
[ "$(cat "$d/v11")" != "refused " ] || a="$a [hole accepted without the key]"
# 5. Nothing starts before the agreement: one call of the installer, in the function run after the six questions.
accord() { awk '/^installer\(\) \{/ { dedans = 1 } /installer[.]sh" "/ { n++; if (!dedans) mal = 1 } /^}/ { dedans = 0 } /^while \[ "\$n" -le 6/ { w = NR } /^installer$/ { x = NR } END { if (n != 1 || mal || !w || x < w) print "installer reachable before the agreement" }' "$1"; }
v=$(accord "$u/assistant.sh"); [ -z "$v" ] && ok "key: nothing written before « Install »" || ko "assistant.sh: $v"
sed 's/^n=1$/installer\n&/' "$u/assistant.sh" | awk '/^installer$/ && c++ { next } { print }' > "$d/s"; s "$(accord "$d/s")" "installation before the agreement"
# 6. The desktop tried from the key: PLAYED with false disks. Every one of the PC's is closed before the session starts, the
#    key's is not, one that stays writable stops the trial, and all are given back.
mkdir -p "$d/b"
printf '%s\n' '#!/bin/sh' 'printf "/dev/sda disk 0\n/dev/sda1 part 0\n/dev/nvme0n1 disk 0\n/dev/sdk disk 0\n/dev/sr0 rom 0\n"' > "$d/b/lsblk"
printf '%s\n' '#!/bin/sh' 'case $1 in --getro) [ "$2" != "$REBELLE" ] && echo 1 || echo 0 ;; *) echo "$1 $2" >> "$JOUE" ;; esac' > "$d/b/blockdev"
printf '%s\n' '#!/bin/sh' 'echo "mount $*" >> "$JOUE"' > "$d/b/mount"; printf '%s\n' '#!/bin/sh' 'exit 0' > "$d/b/mountpoint"; printf '%s\n' '#!/bin/sh' ':' > "$d/b/findmnt"
chmod +x "$d"/b/*
ferme() {   # ferme <essayer.sh> [<disk that stays writable>]: what was closed, then opened again, one line
  : > "$d/joue"; mkdir -p "$d/etat"; rm -f "$d/etat/disques"
  { echo 'set -eu; compte=demo; efivars=/efi'; echo "E=$d/etat"; awk '/^(proteger|rendre)\(\) /,/^}/' "$1"; echo 'proteger /dev/sdk >/dev/null || { echo stopped; exit; }; rendre'; } > "$d/f.sh"
  o=$(PATH="$d/b:$PATH" JOUE="$d/joue" REBELLE="${2:-}" sh "$d/f.sh" 2>&1); echo "$o$(tr '\n' ',' < "$d/joue")"
}
veut="--setro /dev/sda,--setro /dev/nvme0n1,mount -o remount,ro /efi,--setrw /dev/sda,--setrw /dev/nvme0n1,mount -o remount,rw /efi,"
v="$(ferme "$u/essayer.sh")"; r=$(ferme "$u/essayer.sh" /dev/sda)
[ "$v" = "$veut" ] && [ "$r" = "stopped--setro /dev/sda," ] && ok "key: the desktop is tried with every disk of the PC closed by the kernel" || ko "essayer.sh: « $v » then « $r »"
sed 's/\$2 == "disk" \&\& /$2 == "part" \&\& /' "$u/essayer.sh" > "$d/s"; [ "$(ferme "$d/s")" != "$veut" ] || a="$a [disk left writable]"
sed 's/ && \[ "$(blockdev --getro "$x")" = 1 \]//' "$u/essayer.sh" > "$d/s"; [ "$(ferme "$d/s" /dev/sda)" != "stopped--setro /dev/sda," ] || a="$a [refused lock passed over]"
essai_sur() {   # essai_sur <essayer.sh> <cle-usb.sh>: closed before the session, the clock never set, no package left out by a dead name
  avant "$1" '^  proteger "' 'systemd-run .*essai-session' || echo "the session starts before the disks are closed"
  appelle "$2" 'for u in systemd-timesyncd[.]service .*ln -s /dev/null' || echo "the key may set the PC's clock"
  appelle "$1" 'exec setpriv --inh-caps=-all --ambient-caps=-all start-hyprland' || echo "the session hands a right to every program: the image sandbox refuses to start"
  # systemd refuses the WHOLE `restart A B` for one masked unit: hiding hypridle hid the bar and the dock (24/12).
  ! appelle "$1" '/dev/null .*[.]service' || echo "a masked unit: the session's restart of the coquille is refused with it"
  for p in $(sed -n 's/^SANS_ESSAI="\(.*\)"$/\1/p' "$2"); do grep -qx "$p" "$racine/paquets.txt" || echo "SANS_ESSAI names $p, which the desktop does not have"; done
}
v=$(essai_sur "$u/essayer.sh" "$f"); [ -z "$v" ] && ok "key: disks closed before the session, the PC's clock left alone" || ko "trial from the key: $v"
sed 's/^  proteger "\$cle"$//' "$u/essayer.sh" > "$d/s"; s "$(essai_sur "$d/s" "$f")" "session before the lock"
sed 's/setpriv --inh-caps=-all --ambient-caps=-all //' "$u/essayer.sh" > "$d/s"; s "$(essai_sur "$d/s" "$f")" "session right handed down"
sed 's/for u in systemd-timesyncd.service /for u in /' "$f" > "$d/s"; s "$(essai_sur "$u/essayer.sh" "$d/s")" "clock writable"
sed 's|^ *mkdir -p "$c/systemd/user/hypridle.*|ln -sfn /dev/null "$c/systemd/user/hypridle.service"|' "$u/essayer.sh" > "$d/s"; s "$(essai_sur "$d/s" "$f")" "unit masked"
sed 's/^SANS_ESSAI="/&nopackage /' "$f" > "$d/s"; s "$(essai_sur "$u/essayer.sh" "$d/s")" "dead name left out"
# 7. Memory is measured before anything is made: PLAYED short, then given back by the bench VM's door, by the build zone's, then short for good.
place_dite() {   # place_dite <cle-usb.sh> <MB free> <once the VM gave way> <once the zone did>: what is decided
  mkdir -p "$d/p/tests/banc"; echo "MemAvailable: $(($2 * 1024)) kB" > "$d/mem"
  echo "echo 'MemAvailable: $(($3 * 1024)) kB' > '$d/mem'; echo asked" > "$d/p/tests/banc/vm-idle-stop.sh"
  z="place_hote() { awk -v m=\"\$1\" '{ exit !(\$2 / 1024 < m) }' '$d/mem' || return 0; echo 'MemAvailable: $(($4 * 1024)) kB' > '$d/mem'; echo zone; return 3; }"
  { echo "set -eu; depot=$d/p"; echo "$z"; grep '^refus() ' "$1"; awk '/^TRAVAIL_MO=|^memoire_libre\(\) /; /^assez_de_place\(\) /, /^}/' "$1"; echo 'assez_de_place; echo made'; } > "$d/pl.sh"
  MEMINFO=$d/mem sh "$d/pl.sh" 2>&1 | cut -c1-7 | tr '\n' ' '
}
places() { echo "$(place_dite "$1" 9000 9000 9000)/ $(place_dite "$1" 5000 9000 9000)/ $(place_dite "$1" 5000 6000 9000)/ $(place_dite "$1" 5000 6000 6000)"; }
veut="made / asked made / asked zone made / asked zone REFUSED "
v=$(places "$f"); [ "$v" = "$veut" ] && avant "$f" '^  mkdir -p "[$]w" .*assez_de_place|^assez_de_place$' '^sh .*paquet-frais[.]sh' \
  && ok "key: memory measured before anything is made, the idle bench VM then the idle build zone give way" || ko "cle-usb.sh, memory: « $v »"
sed 's/^  l=\$(memoire_libre); .*//' "$f" > "$d/s"; [ "$(places "$d/s")" != "$veut" ] || a="$a [image started without room]"
sed 's/^  place_hote .*//' "$f" > "$d/s"; [ "$(places "$d/s")" != "$veut" ] || a="$a [idle build zone kept]"
# 8. An image nobody tried never gets the key's name: the door PLAYED, with the bench's own player (tests/banc/assay/cle.sh)
#    on false trials; assay is replaced by a stand-in that plays the trials asked for by name (`--again`).
nomme() {   # nomme <cle-usb.sh> <trial that is red, 0 = none> <steps> [<steps asked next>]: code, named image, trials played, greens beside it, red said
  k=$d/cle q=$d/cr; rm -rf "$k" "$q"; mkdir -p "$k/neuve" "$q/outils/cle-usb" "$q/tests/banc/assay" "$q/bin"; echo old > "$k/coquille.iso"; echo new > "$k/neuve/coquille.iso"; : > "$k/vus"
  : > "$q/outils/cle-usb/guide.txt"; : > "$q/outils/cle-usb/guide.fr.txt"; cp -r "$racine/tests/cle" "$q/tests/"; cp "$racine/tests/banc/assay/cle.sh" "$q/tests/banc/assay/"
  echo "[ -z \"\${CLE_VIEILLE:-}\" ] || echo outils/installer.sh" > "$q/outils/cle-usb/a-reinstaller.sh"
  printf '%s\n' "echo \"\$*\" >> $k/vus; [ \"\$(grep -c . $k/vus)\" != $2 ] || { echo 'KEY-OS RED seen'; exit 1; }; echo 'KEY-OS OK x'" > "$q/outils/cle-usb/essai.sh"
  printf '%s\n' '#!/bin/sh' "[ \"\$4\" = --again ] || exit 0; [ -z \"\${RIEN_JOUE:-}\" ] || exit 0" "sh $q/tests/banc/assay/cle.sh \$(echo \"\$5\" | tr , '\\n' | sed 's/.*://')" > "$q/bin/assay"; chmod +x "$q/bin/assay"
  { echo "set -eu; ici=$q/outils depot=$q PATH=$q/bin:\$PATH"; grep -E '^(refus|sans_vert)\(\) ' "$1"; awk '/^(essais_de|essayer_puis_nommer)\(\) /, /^}/' "$1"
    echo "essayer_puis_nommer $k $3"; [ -z "${4:-}" ] || echo "essayer_puis_nommer $k $4"; } > "$d/n.sh"
  sh "$d/n.sh" > "$k/dit" 2>&1; echo "$? $(cat "$k/coquille.iso") $(grep -c . "$k/vus") $(cat "$k/coquille.iso.essais" 2>/dev/null | grep -c ' green: ') $(grep -c 'RED seen' "$k/dit")"
}
tous=cle,cle-sortie
v="$(nomme "$f" 0 $tous) / $(for o in --avec-windows --sans-chiffrement --sans-secure-boot; do grep -c -e "$o" "$d/cle/vus"; done | tr '\n' ' ')/ $(nomme "$f" 2 $tous)"
veut="0 new 3 3 0 / 2 1 1 / 2 old 3 0 1"
[ "$v" = "$veut" ] && ok "key: named only after every trial is green, two of them on a disk that carries Windows; one red keeps the old key" || ko "cle-usb.sh, trials: « $v »"
sed 's/|| refus "a trial is red .*/|| true/; s/|| refus "no green on .*/|| true/' "$f" > "$d/s"; [ "$(nomme "$d/s" 2 $tous)" != "2 old 3 0 1" ] || a="$a [red trial passed over]"
v=$(RIEN_JOUE=1 nomme "$f" 0 cle); [ "$v" = "2 old 0 0 0" ] || ko "cle-usb.sh names an image whose trial was not played: « $v »"
sed 's/|| refus "no green on .*/|| true/' "$f" > "$d/s"; [ "$(RIEN_JOUE=1 nomme "$d/s" 0 cle)" != "2 old 0 0 0" ] || a="$a [no trial played, image named]"
# A daily key plays its own trial alone; the key given to people then plays ONLY the ones it lacks, on the same bytes.
v="$(nomme "$f" 0 cle) / $(nomme "$f" 0 cle $tous)"; veut="0 new 1 1 0 / 0 new 3 3 0"
[ "$v" = "$veut" ] && ok "key: one trial for a daily key, the missing ones only for a release" || ko "cle-usb.sh, trials by need: « $v »"
sed 's/^\(sans_vert() .*do \)grep -q .* || echo/\1echo/' "$f" > "$d/s"; [ "$(nomme "$d/s" 0 cle $tous)" != "0 new 3 3 0" ] || a="$a [green trial played again]"
# The player: an image older than the tree is UNKNOWN (code 3), nothing played; and every trial of tests/cle is in a step.
v=$(CLE_VIEILLE=1 CLE_DOSSIER=$d/cle sh "$d/cr/tests/banc/assay/cle.sh" daily-windows; echo "code $?")
has "$v" 'assay: daily-windows unknown 0' && has "$v" 'code 3' && ok "key's trial: an image older than the tree is UNKNOWN, never green" || ko "cle.sh judges an old image: « $v »"
for p in "$racine"/tests/cle/*; do case ${p##*/} in daily-*.pc|release-*.pc) ;; *) ko "${p##*/}: no step of assay.conf plays it (daily-*.pc, release-*.pc)" ;; esac; done
# The image carries the name of the commit it was made FROM: read before the first package, whatever is committed meanwhile.
depart() { avant "$1" 'depart=[$][(]git .*rev-parse HEAD' 'depot_frais "[$]w/depot"' && appelle "$1" 'echo "[$]depart" > .*coquille.iso.commit'; }
depart "$f" && ok "key: its commit is read before anything is taken from the repository" || ko "cle-usb.sh names the image by a commit read after its files"
sed 's/^  echo "$depart" > /  git rev-parse HEAD > /' "$f" > "$d/s"; ! depart "$d/s" || a="$a [commit read at the end]"
# 9. Only what the change touches: PLAYED by assay itself on a throwaway repository, one commit per kind of file; the unknown one installs.
g9() { git -C "$d/g" -c user.name=x -c user.email=x@localhost -c core.autocrlf=false "$@"; }
mkdir -p "$d/g/outils/cle-usb" "$d/g/tests/banc/assay"; g9 init -q; cp "$u/a-reinstaller.sh" "$d/g/outils/cle-usb/"; cp "$racine/tests/banc/assay/regles-cle.txt" "$d/g/tests/banc/assay/"; cp -r "$racine/tests/cle" "$d/g/tests/"; cp "$racine/assay.conf" "$d/g/"
g9 add -A; g9 commit -q -m 0
besoin() {   # besoin <changed file>...: what asks for an installation, each file changed by its own commit
  _b=$(g9 rev-parse HEAD); for x; do mkdir -p "$d/g/$(dirname "$x")"; echo x >> "$d/g/$x"; done; g9 add -A; g9 commit -q -m x
  sh "$d/g/outils/cle-usb/a-reinstaller.sh" "$_b" 2>&1 | sort | tr '\n' ' '
}
v="$(besoin outils/claude-demarrage.sh coquille/src/x.rs hyprland.lua tests/vm/x.sh tests/cle/daily-windows.pc outils/cle-usb/essai.sh outils/cle-usb/essai.py)/ $(besoin outils/installer.sh paquets.txt outils/cle-usb/assistant.sh coquille/coquille.install unknown.file)"
veut="/ coquille/coquille.install outils/cle-usb/assistant.sh outils/installer.sh paquets.txt unknown.file "
[ "$v" = "$veut" ] && ok "key: made again only when a file that installs changed, an unknown file included" || ko "a-reinstaller.sh, need of an installation: « $v »"
v=$(printf 'outils/cle-usb/essai.sh\n' | (cd "$d/g" && assay select cle --tree HEAD --each) 2>&1); [ "$v" = daily-windows ] || ko "essai.sh changed: its trial is not played again: « $v »"
sed -i 's/^path outils\/repliquer\*.*/path outils\/* skip/' "$d/g/tests/banc/assay/regles-cle.txt"; [ -z "$(besoin outils/installer.sh)" ] || a="$a [installer changed, key kept]"
v="$(sh "$d/g/outils/cle-usb/a-reinstaller.sh" ""; sh "$d/g/outils/cle-usb/a-reinstaller.sh" 0123456789012345678901234567890123456789)"
[ "$(echo "$v" | grep -c 'no key of a known commit')" = 2 ] || ko "a-reinstaller.sh keeps a key whose commit nobody knows"
rm "$d/g/assay.conf"; has "$(besoin tests/vm/y.sh)" 'assay does not answer' || ko "a-reinstaller.sh keeps the key when assay does not answer"
avant_essais() { awk '/^faire\(\) /,/^}/' "$1" | grep -v '^ *#' | grep -E '"\$sortie/coquille[.]iso'; }
[ -z "$(avant_essais "$f")" ] || ko "cle-usb.sh names the image before its trials"
sed 's|^  mv "$sortie"/neuve/\*.iso .*|  mv "$sortie"/neuve/*.iso "$sortie/coquille.iso"|' "$f" > "$d/s"; s "$(avant_essais "$d/s")" "image named before its trials"
# Windows' start entry: Linux first, Windows still listed. The firmware's list, as virt-fw-vars prints it.
liste() { printf 'name=Boot0003 g\n  boot entry: title="Linux" devpath=x\nname=Boot0000 g\n  boot entry: title="w" devpath=FilePath(\\EFI\\Microsoft\\Boot\\bootmgfw.efi)\nname=BootOrder g\n  boot order: %s\n' "$1" > "$d/liste"; sh "$u/disque-windows.sh" ordre "$d/liste" && echo yes || echo no; }
v="$(liste '0003, 0000') $(liste '0000, 0003')"; [ "$v" = "yes no" ] && ok "key's trial: Linux first, Windows still in the start list" || ko "disque-windows.sh ordre: « $v »"
[ "$(liste 0003)" = no ] || a="$a [Windows gone from the start list]"
rm -rf "$d"
[ -z "$a" ] && ok "install key guard seen red on its sabotages" || ko "install key guard BLIND:$a"
[ "$rouge" = 0 ] && memo_garder cle-usb "$km" vert
exit $rouge
