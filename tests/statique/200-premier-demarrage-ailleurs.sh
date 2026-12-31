# FIRST STARTUP ON SOMEBODY ELSE'S PC (operator, 23/12/2026: « I want to hand the OS to certain people, and it must work
# on their machine »): outils/premier-demarrage.sh is PLAYED in a throwaway home, with stand-ins for the desktop door,
# the disks and the replication. A PC without the operator's environment (no Windows, or a Windows home that has
# Claude alone) ends green, replicates nothing and never comes back; the PC that holds it still replicates it.
# No window there and nothing written in its firmware, even one without any key; the operator's PC gets both.
# Every word it shows is in the PC's language, the same names in every language, the copy told by its stages.
# couvre: outils/premier-demarrage.sh outils/premier-demarrage outils/installer.sh outils/cle-usb/essai.sh coquille/outils/lieux.sh
# sabotage: Secure Boot off sent to a key enrolment ; a missing Windows home refused again ; any home with Claude replicated ; environment never replicated ; a window for everybody ; a stranger's firmware written ; no window for the operator ; environment forgotten while Windows is out of sight ; folder lent by the host ignored ; the PC locks or sleeps during the copy; failed replication taken for done ; a text missing in a language ; a sentence written in the script ; a line of the copy's journal shown ; sudo's lecture shown ; the key trial waiting for other words than the ones said
. "$(dirname "$0")/commun.sh"
joue() {   # joue <premier-demarrage.sh> <none|claude|whole|hidden|lent|failed>: one line « code entry replicated window keys »
  h=$(mktemp -d); mkdir -p "$h/d/outils" "$h/bin" "$h/.config/autostart" "$h/w/Users/x"
  cp "$1" "$h/d/outils/premier-demarrage.sh"; cp -r "$racine/outils/premier-demarrage" "$h/d/outils/"; : > "$h/.config/autostart/premier-demarrage.desktop"
  : > "$h/d/poser-bureau.sh"; echo '[ -n "${AWAKE:-}" ] && echo yes > "$HOME/replicated" || echo asleep > "$HOME/replicated"' > "$h/d/outils/repliquer.sh"
  printf '#!/bin/sh\ncase $1 in --what=*idle*sleep*) AWAKE=1; export AWAKE;; esac\nwhile case $1 in --*) true;; *) false;; esac; do shift; done\nexec "$@"\n' > "$h/bin/systemd-inhibit"
  if [ "$2" = failed ]; then echo 'exit 3' >> "$h/d/outils/repliquer.sh"; fi
  mkdir -p "$h/k/v"; if [ "$2" = lent ]; then printf 'windows-c\0' > "$h/k/v/mount_tag"; fi   # the window's session (lieux.sh)
  mkdir -p "$h/d/coquille/outils"; cp "$racine/coquille/outils/lieux.sh" "$h/d/coquille/outils/"
  # Installed from its Windows: the table holds the packages' disk (installer.sh). A stranger's PC, from the key: not.
  echo 'UUID=x / btrfs rw 0 0' > "$h/fstab"; case $2 in none|claude|lent) false;; esac && echo "PARTUUID=y /mnt/disque-paquets ntfs3 ro 0 0" >> "$h/fstab"
  [ "$2" = hidden ] && rm -rf "$h/w"   # its Windows disks out of sight: the entry stays for the next session
  case $2 in none|hidden) ;; *) mkdir -p "$h/w/Users/x/.claude";; esac
  case $2 in whole|lent|failed) true;; *) false;; esac && mkdir -p "$h/w/Users/x/Desktop/ctxroute-release"
  # A firmware without keys (Setup Mode); `sudo` is the only way to it. `foot` = the window: the command given to the terminal's door is run.
  printf '#!/bin/sh\necho "Setup Mode: Enabled"\n' > "$h/bin/sbctl"; printf '#!/bin/sh\ncase $* in *disques-windows.sh) ls -d "%s/w" || :;; "-n -v") exit 1;; *) : > "%s/keys";; esac\n' "$h" "$h" > "$h/bin/sudo"
  printf '#!/bin/sh\n: > "%s/window"\nwhile [ "$1" != lancer ]; do shift; done; shift; exec "$@"\n' "$h" > "$h/bin/foot"; chmod +x "$h/bin/"*
  HOME=$h CONFIES=$h/k FSTAB=$h/fstab XDG_STATE_HOME= PATH="$h/bin:$PATH" sh "$h/d/outils/premier-demarrage.sh" >/dev/null 2>&1 </dev/null; c=$?
  e=gone; [ -e "$h/.config/autostart/premier-demarrage.desktop" ] && e=kept
  r=no; [ ! -e "$h/replicated" ] || r=$(cat "$h/replicated")   # « asleep »: the PC may lock or sleep during the copy
  w=no; [ -e "$h/window" ] && w=yes; k=no; [ -e "$h/keys" ] && k=yes
  rm -rf "$h"; echo "$c $e $r $w $k"
}
f="$racine/outils/premier-demarrage.sh"
v="$(joue "$f" none) / $(joue "$f" claude) / $(joue "$f" whole) / $(joue "$f" hidden) / $(joue "$f" lent) / $(joue "$f" failed)"
[ "$v" = "0 gone no no no / 0 gone no no no / 0 gone yes yes yes / 0 kept no yes no / 0 gone yes yes yes / 4 kept yes yes no" ] && ok "first startup ends on a PC without the operator's environment, replicates it where it is; window and keys there only" ||
  ko "first startup on another PC (code, startup entry, replicated, window, keys; no Windows / Claude alone / whole / Windows out of sight / folder lent by the host / replication failed): $v"
# Secure Boot OFF (a PC installed from the USB key): nothing to enrol, said; the steps of the blue screen never shown.
securise() {   # securise <premier-demarrage.sh> <0|1>: its line on Secure Boot
  h=$(mktemp -d); mkdir -p "$h/bin" "$h/v"; printf '\6\0\0\0'"\\$2" > "$h/v/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c"
  printf '#!/bin/sh\nexit 0\n' > "$h/bin/sbctl"; chmod +x "$h/bin/sbctl"
  { echo 'set -eu; trouve=; dit() { echo "$1"; }'; awk '/^efivars=/ { p = 1 } p { print } p && /^else / { exit }' "$1"; } > "$h/s"
  EFIVARS=$h/v PATH="$h/bin:$PATH" sh "$h/s" 2>&1; rm -rf "$h"
}
v="$(securise "$f" 0 | grep -c sb_a_faire) $(securise "$f" 1 | grep -c sb_a_faire)"
[ "$v" = "0 1" ] && ok "first startup: Secure Boot off = nothing to enrol, on = the steps" || ko "first startup and Secure Boot (off, on): « $v »"
t=$(mktemp); sed 's/| tr -d . .)" = 0 \]/)" = never ]/' "$f" > "$t"; sb=$(securise "$t" 0 | grep -c sb_a_faire); rm -f "$t"
[ "$sb" = 1 ] || ko "first startup guard BLIND: Secure Boot off"
t=$(mktemp)
awk '/^if \[ -n "\$trouve" \]; then$/ && !d { print "[ -n \"$trouve\" ] || exit 2"; d = 1 } { print }' "$f" > "$t"; a=$(joue "$t" none)
sed 's/ && \[ -d "$(dirname "$c")\/Desktop\/ctxroute-release" \]//; s/de_windows=; if/de_windows=1; if/' "$f" > "$t"; b=$(joue "$t" claude)
sed 's/sh "$ici\/repliquer\.sh" --avec-secrets/true/' "$f" > "$t"; d=$(joue "$t" whole)
sed 's/ && { \[ -n "$de_windows" \] || \[ -f "$passage" \]; }; then/; then/' "$f" > "$t"; w=$(joue "$t" none)
sed 's/^if \[ -n "$trouve" \] && sbctl/if sbctl/' "$f" > "$t"; k=$(joue "$t" none)
sed '/^  exec foot sh/d' "$f" > "$t"; o=$(joue "$t" whole)
sed 's/; encore=1$//' "$f" > "$t"; n=$(joue "$t" hidden)
sed '/dossiers_confies/d' "$f" > "$t"; l=$(joue "$t" lent)
sed "s/^  if ! tail .*ENVIRONMENT code 0.*/  if false; then/" "$f" > "$t"; m=$(joue "$t" failed)
sed 's/--what=idle:sleep/--what=shutdown/' "$f" > "$t"; z=$(joue "$t" whole); rm -f "$t"
[ "$a" = "2 kept no no no" ] && [ "$b" = "0 gone yes yes yes" ] && [ "$d" = "0 gone no yes yes" ] && [ "$w" = "0 gone no yes no" ] &&
  [ "$k" = "0 gone no no yes" ] && [ "$o" != "0 gone yes yes yes" ] && [ "$n" = "0 gone no yes no" ] && [ "$l" = "0 gone no no no" ] && [ "$m" = "0 gone yes yes yes" ] && [ "$z" = "0 gone asleep yes yes" ] && ok "first startup guard seen red on its ten sabotages" ||
  ko "first startup guard BLIND (refused: $a; Claude alone: $b; never replicated: $d; window: $w; keys: $k; no window: $o; forgotten: $n; lent: $l; failed: $m; asleep: $z)"
# Its words (27/12/2026: the first thing a French owner read was English).
mots() {   # mots <script> <folder of the texts>: what is not told in every language
  grep -n 'echo "[^"]* [^"]*"' "$1" | grep -v 'ENVIRONMENT code' | sed 's/^/sentence in the script, line /'
  _n=$(grep -o '\bdit [a-z_]*' "$1" | cut -d' ' -f2 | sort -u); for l in "$2"/textes.*.txt; do
    for n in $_n $(sed -n 's/^\(copie_[^=]*\)=.*/\1/p' "$2/textes.en.txt"); do grep -q "^$n=." "$l" || echo "$n missing in ${l##*/}"; done; done
}
u="$racine/outils/premier-demarrage"; v=$(mots "$f" "$u")
[ -z "$v" ] && ok "first startup: every word in the PC's language" || ko "first startup's words: $(echo "$v" | tr '\n' ';')"
t=$(mktemp -d); cp "$u"/textes.*.txt "$t/"; sed '/^fini=/d' "$u/textes.fr.txt" > "$t/textes.fr.txt"; a=$(mots "$f" "$t")
sed 's/^dit bureau$/echo "1\/3 the desktop"/' "$f" > "$t/s"; b=$(mots "$t/s" "$u")
[ -n "$a" ] && [ -n "$b" ] || ko "first startup guard BLIND on its words (missing text: $a; sentence: $b)"
# The copy's journal on a real terminal: its stage in French, a failure whole, its other lines never (English paths).
copie_dite() {   # copie_dite <first startup's script>: what the terminal shows
{ echo "ici=$racine/outils; textes=$u/textes.fr.txt"; sed -n '/^avance() {/,/^}/p' "$1"; echo "printf '1/6 copy (x)\nsome line\nREFUSED: why\n' | avance"; } > "$t/s"
script -qec "sh $t/s" /dev/null < /dev/null
}
muet() { ! has "$1" 'some line' && has "$1" '0:00'; }
v=$(copie_dite "$f"); sed 's/int(s \/ 60), s % 60/0, 0; printf "%s", $0/' "$f" > "$t/f"; a=$(copie_dite "$t/f"); rm -rf "$t"
muet "$v" && ok "first startup: the journal's own words stay in its file" || ko "first startup: a line of the copy's journal is shown: $v"
! muet "$a" || ko "first startup guard BLIND: a line of the copy's journal shown"
sans_sermon() { appelle "$1" 'Defaults lecture=never.*sudoers[.]d/10-wheel'; }
t=$(mktemp); sed "s/ 'Defaults lecture=never'//" "$racine/outils/installer.sh" > "$t"
if ! sans_sermon "$racine/outils/installer.sh"; then ko "installer.sh: sudo's lecture shows in the first startup's window"
elif sans_sermon "$t"; then ko "first startup guard BLIND: sudo's lecture"; else ok "first startup: no lecture from sudo"; fi; rm -f "$t"
has "$v" "$(sed -n 's/^copie_1=//p' "$u/textes.fr.txt")" && has "$v" 'REFUSED: why' && ! has "$v" '1/6 copy' && ok "first startup: the copy told by its stages" || ko "first startup: the copy's stages are not told: $v"
# The startup entry the installer writes starts the script bare: a terminal there would show for everybody.
# The key's trial knows the end by the words the script says: played on what it writes, then on the words of 27/12/2026
# (« 3/3 done », copied in the trial: a sound system judged red once the words had a language).
t=$(mktemp -d); sed -n 's/^fini=//p' "$u/textes.fr.txt" > "$t/said"; echo "3/3 done: this step will not run again" > "$t/other"
{ echo "ici=$racine/outils/cle-usb; j=\"cat \$1\"; juge() { eval \"\$2\"; }"; grep -E '^fini=|^juge "first startup over' "$racine/outils/cle-usb/essai.sh"; } > "$t/s"
if ! sh "$t/s" "$t/said"; then ko "key trial: the end of the first startup, as said in French, is not recognised"
elif sh "$t/s" "$t/other"; then ko "first startup guard BLIND: the key trial takes other words for its end"; else ok "key trial: the first startup's end read in its own words"; fi; rm -rf "$t"
entree() { appelle "$1" 'Exec=sh /home/.*premier-demarrage[.]sh'; }
t=$(mktemp); sed 's/Exec=sh \/home/Exec=foot sh \/home/' "$racine/outils/installer.sh" > "$t"
if ! entree "$racine/outils/installer.sh"; then ko "installer.sh: the first startup's entry opens a window for everybody"
elif entree "$t"; then ko "first startup guard BLIND: the entry's own terminal"; else ok "first startup's entry starts it bare"; fi; rm -f "$t"
exit $rouge
