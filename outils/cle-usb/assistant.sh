#!/bin/sh
# THE INSTALL KEY'S SCREEN (goal of 23/12/2026: the OS given to other people, on any PC). Started alone on the key's
# console (outils/cle-usb.sh), as root, WITHOUT Windows nor network. It ASKS (language, keyboard, time zone, account,
# password, disk), says what will happen, then hands over to outils/installer.sh, the one installer (CLE_USB=1).
# 🛑 Nothing is written before « Install »: every question only reads (choix.sh). Every safety rule stays installer.sh's.
# 🛑 The keyboard is loaded on this console BEFORE the name and the password are typed: a password typed on another
#    layout than the login screen's would lock its owner out (same word for both: clavier-xkb.sh).
# 🛑 The password travels by the environment, never on a command line nor in the journal.
# Texts: textes.<language>.txt (English when the language has none). Screen: gum (package of Arch's extra).
set -u
ici=$(cd "$(dirname "$0")" && pwd); outils=$(cd "$ici/.." && pwd)
journal=/run/installation.log; essai=/run/essai.log
tab=$(printf '\t')
# The desktop's colours on the bare console (Tokyo Night, same accent): console_codes(4), ESC ] P <index> <rrggbb>.
if [ "$(tty)" = /dev/tty1 ]; then
  # The graphics driver replaces the firmware's screen while the PC starts: once it is there, colours and font hold.
  udevadm settle -t 20 2>/dev/null
  for c in 01a1b26 1f7768e 29ece6a 3e0af68 47aa2f7 5bb9af7 67dcfff 7c0caf5 8878fb4 9f7768e a9ece6a be0af68 c7aa2f7 dbb9af7 e7dcfff fc0caf5; do printf '\033]P%s' "$c"; done
  # A font with accents, twice as large on a big screen (a 4K laptop shows 480 columns of unreadable text otherwise).
  # 🛑 Both need the screen to be THERE: the kernel starts on a dummy console of 80 columns that takes no font, and
  #    leaves it only after the first word written, too late (23/12/2026). Hence `fbcon=nodefer` (cle-usb.sh).
  if [ "$(stty size | cut -d' ' -f2)" -gt 200 ]; then setfont -d eurlatgr; else setfont eurlatgr; fi 2>/run/console-font.log
fi
export GUM_FILTER_PADDING="1 4" GUM_CHOOSE_PADDING="1 4" GUM_INPUT_PADDING="1 4" GUM_CONFIRM_PADDING="1 4"
export GUM_FILTER_HEADER_FOREGROUND=7 GUM_CHOOSE_HEADER_FOREGROUND=7 GUM_INPUT_HEADER_FOREGROUND=7
export GUM_FILTER_INDICATOR=">" GUM_FILTER_INDICATOR_FOREGROUND=14 GUM_FILTER_MATCH_FOREGROUND=14 GUM_FILTER_CURSOR_TEXT_FOREGROUND=14
export GUM_CHOOSE_CURSOR_FOREGROUND=14 GUM_CHOOSE_SELECTED_FOREGROUND=14 GUM_INPUT_CURSOR_FOREGROUND=14 GUM_INPUT_PROMPT_FOREGROUND=14
export GUM_CONFIRM_SELECTED_BACKGROUND=6 GUM_CONFIRM_SELECTED_FOREGROUND=0 GUM_CONFIRM_UNSELECTED_BACKGROUND=0 GUM_CONFIRM_UNSELECTED_FOREGROUND=7
# A list takes the screen it has (title and question above it), never a fixed dozen of lines.
hauteur=$(($(stty size 2>/dev/null | cut -d' ' -f1) - 8)); [ "$hauteur" -ge 10 ] || hauteur=16
textes="$ici/textes.en.txt"
t() { sed -n "s/^$1=//p" "$textes" | head -n 1; }   # t <name>: the text
ecran() {   # ecran [<step>]: a clean screen under the title
  clear; printf '\n    \033[1;36mcoquille\033[0m  \033[37m%s\033[0m' "$(t titre)"
  [ -z "${1:-}" ] || printf '  \033[36m%s/6\033[0m' "$1"; printf '\n'
}
ligne() { printf '    %s\n' "$*"; }
# liste <header>: asks one line of standard input (« shown<TAB>value »), prints its value; not 0 = Esc.
liste() {
  _f=$(mktemp); cat > "$_f"
  _c=$(cut -f1 "$_f" | gum filter --no-fuzzy --height "$hauteur" --no-show-help --placeholder "" --header "$1
$(t aide_liste)
") && [ -n "$_c" ] && LIGNE=$_c awk -F'\t' '$1 == ENVIRON["LIGNE"] { sub(/^[^\t]*\t/, ""); print; exit }' "$_f"
  _r=$?; rm -f "$_f"; return $_r
}
# dit <value> <choix.sh words...>: what the list showed for that value (the summary speaks like the questions did).
dit() { _v=$1; shift; sh "$ici/choix.sh" "$@" | V=$_v awk -F'\t' '$2 == ENVIRON["V"] { print $1; exit }'; }
saisir() { gum input --no-show-help --placeholder "" --prompt "> " --header "$@"; }
# The key itself, never offered: the disk that carries the running system.
cle_dev() { s=$(findmnt -no SOURCE /run/archiso/bootmnt 2>/dev/null) && p=$(lsblk -no PKNAME "$s" | head -n 1) && echo "/dev/${p:-${s#/dev/}}"; }
q_langue() {
  ecran 1
  langue=$(sh "$ici/choix.sh" langues | liste "Language / Langue / Sprache / Idioma") || return 1
  pays=${langue#*_}; pays=${pays%.*}
  textes="$ici/textes.${langue%%_*}.txt"; [ -f "$textes" ] || textes="$ici/textes.en.txt"
}
q_clavier() {
  avis=""
  while :; do
    ecran 2; [ -z "$avis" ] || { echo; ligne "$avis"; }
    choix=$(sh "$ici/choix.sh" claviers "$pays" "$langue" | liste "$(t clavier)") || return 1
    # 🛑 A keyboard that does not load here is SAID, never passed over: the password would be typed on another one.
    # shellcheck disable=SC2086 # layout and variant, two words
    clavier=$(sh "$outils/clavier-xkb.sh" choisi $choix) && loadkeys -q "${clavier##*/}" 2>/dev/null && return 0
    avis=$(t clavier_refus)
  done
}
# Try the desktop or install: asked as often as the owner comes back from the desktop. Esc = the keyboard again.
q_essai() {
  avis=""
  while :; do
    ecran
    r=$(gum choose --no-show-help --header "$(t essai)
$(t essai_rien)
${avis:+
$avis
}" "$(t essai_ouvrir)" "$(t oui)") || return 1
    [ "$r" != "$(t oui)" ] || return 0
    ecran; echo; ligne "$(t essai_attente)"
    ESSAI_INSTALLER="$(t essai_icone)" ESSAI_MOT="$(t essai_mot)" sh "$ici/essayer.sh" ouvrir "$langue" "$clavier" "$(cle_dev)" > "$essai" 2>&1
    case $? in 0) return 0 ;; 3) avis="" ;; *) avis=$(t essai_refus) ;; esac
  done
}
q_fuseau() {
  while q_essai; do
    ecran 3; fuseau=$(sh "$ici/choix.sh" fuseaux "$pays" | liste "$(t fuseau)") && return 0
  done
  return 1
}
q_compte() {
  avis=""
  while :; do
    ecran 4; [ -z "$avis" ] || { echo; ligne "$avis"; }
    nom=$(saisir "$(t nom)" --value "${nom:-}") || return 1
    if printf '%s' "$nom" | grep -qE '^[a-z_][a-z0-9_-]{0,31}$' && [ "$(id -u "$nom" 2>/dev/null || echo 1000)" -ge 1000 ]; then break; fi
    avis=$(t nom_refus)
  done
  avis=""
  while :; do
    ecran 4; [ -z "$avis" ] || { echo; ligne "$avis"; }
    mdp=$(saisir "$(t mdp)" --password) || return 1
    mdp2=$(saisir "$(t mdp2)" --password) || return 1
    [ -n "$mdp" ] && [ "$mdp" = "$mdp2" ] && { mdp2=""; return 0; }
    avis=$(t mdp_refus)
  done
}
# Encrypt the disk? The phrase is judged where it will be used (disque-chiffre.sh): one that GRUB's keyboard cannot type is
# said here, never found out at the first start. Esc = the disks again.
q_chiffre() {
  avis=""; phrase=""; choisi=non
  ecran 5
  r=$(gum choose --no-show-help --header "$(t chiffre)
$(t chiffre1)
" "$(t chiffre_oui)" "$(t chiffre_non)") || return 1
  [ "$r" = "$(t chiffre_oui)" ] || return 0
  choisi=oui
  while :; do
    ecran 5; [ -z "$avis" ] || { echo; ligne "$avis"; }
    phrase=$(saisir "$(t phrase)
$(t phrase1)" --password) || return 1
    p2=$(saisir "$(t phrase2)" --password) || return 1
    if [ "$phrase" != "$p2" ]; then avis=$(t phrase_refus)
    elif printf '%s\n' "$phrase" | sh "$outils/disque-chiffre.sh" juger "$clavier" 2>/dev/null; then p2=""; return 0
    else avis=$(t phrase_signes); fi
  done
}
q_disque() {
  while :; do
    ecran 5
    d=$(sh "$ici/choix.sh" disques "$(cle_dev)")
    # « model|GB|free<TAB>state<TAB>path<TAB>model » ⇒ the sentence of its state; only `ok` disks can be chosen.
    bons=$(printf '%s\n' "$d" | while IFS="$tab" read -r fait etat chemin modele; do
      [ "${etat:-}" = ok ] || continue
      # shellcheck disable=SC2059 # the text of the language file IS the format
      printf "$(t disque_ok) (%s)\t%s\t%s\n" "${fait%%|*}" "$(echo "$fait" | cut -d'|' -f2)" "${fait##*|}" "$chemin" "$chemin" "$modele"
    done)
    if [ -n "$bons" ]; then
      v=$(printf '%s\n' "$bons" | liste "$(t disque)") || return 1
      disque=${v%%"$tab"*}; modele=${v#*"$tab"}
      q_chiffre || continue
      return 0
    fi
    echo; ligne "$(t place)"; echo
    printf '%s\n' "$d" | while IFS="$tab" read -r fait etat chemin modele; do
      [ -n "${etat:-}" ] || continue
      # shellcheck disable=SC2059
      printf "    - $(t "disque_$etat")\n" "${fait%%|*}" "$(echo "$fait" | cut -d'|' -f2)" "${fait##*|}"
    done
    echo; for i in 1 2 3 4; do ligne "$(t place$i)"; done
    r=$(gum choose --no-show-help "$(t relire)" "$(t eteindre)" "$(t retour)") || return 1
    [ "$r" = "$(t eteindre)" ] && { systemctl poweroff; exit 0; }
    [ "$r" = "$(t relire)" ] || return 1
  done
}
q_accord() {
  ecran 6; echo; ligne "$(t resume)"; echo
  for l in langue:"$(dit "$langue" langues)" clavier:"$(dit "$choix" claviers "$pays" "$langue")" fuseau:"$fuseau" nom:"$nom" disque:"$modele ($disque)" chiffre:"$(t "chiffre_$choisi")"; do
    # Column 18 named to the console: `%-12s` counts bytes, an accent shifted its line.
    printf '    %s\033[18G\033[36m%s\033[0m\n' "$(t "r_${l%%:*}")" "${l#*:}"
  done
  # The PC's own parts, asked of the kernel that will be INSTALLED (pilotes-du-pc.sh): said before, never found out after.
  echo
  if ! m=$(sh "$outils/pilotes-du-pc.sh" manquants /var/lib/coquille/pilotes 2>/dev/null); then ligne "$(t mat_inconnu)"
  elif [ -z "$m" ]; then ligne "$(t mat_bon)"
  else
    printf '    \033[33m%s\033[0m\n' "$(t mat_manque)"
    printf '%s\n' "$m" | while IFS="$tab" read -r genre piece; do ligne "  - $(t "mat_$genre") : $piece" | cut -c1-110; done
    ligne "$(t mat_suite)"
  fi
  echo; ligne "$(t garde)"
  gum confirm --no-show-help --default=false --affirmative "$(t oui)" --negative "$(t non)" ""
}
installer() {
  ecran; echo; ligne "$(t cours)"; echo; ligne "      $(t prepare)"
  : > "$journal"
  # Arch's keys, made on THIS PC (never shipped: a private key in every copy of the key would be no key at all).
  [ -e /run/cles-arch ] || { pacman-key --init && pacman-key --populate archlinux && : > /run/cles-arch; } >> "$journal" 2>&1
  cartes=$(cat /sys/bus/pci/devices/*/modalias 2>/dev/null | grep 'bc03sc' | tr '\n' ' ')
  CLE_USB=1 LANGUE="$langue" FUSEAU="$fuseau" CLAVIER="$clavier" CARTES_MODALIAS="$cartes" CONFIRMER="$modele" MOTDEPASSE="$mdp" CHIFFRER="$phrase" \
    sh "$outils/installer.sh" "$disque" "$nom" >> "$journal" 2>&1 &
  pid=$!; mdp=""; chiffre=${phrase:+1}; phrase=""; dit=0; total=$(ls /run/archiso/bootmnt/paquets/*.pkg.tar.zst 2>/dev/null | wc -l)
  while :; do
    vivant=1; kill -0 "$pid" 2>/dev/null || vivant=0
    fait=$(sed -n 's/^\([1-8]\)\/8 .*/\1/p' "$journal" | tail -n 1); fait=${fait:-0}
    while [ "$dit" -lt "$fait" ]; do dit=$((dit + 1)); printf '\n    \033[36m%s/8\033[0m   %s' "$dit" "$(t "e$dit")"; done
    if [ "$dit" = 3 ] && [ "$total" -gt 0 ]; then
      i=$(ls /mnt/arch-installation/var/lib/pacman/local 2>/dev/null | wc -l); [ "$i" -le "$total" ] || i=$total
      printf '\r    \033[36m3/8\033[0m   %s  %3d %%' "$(t e3)" $((i * 100 / total))
    fi
    [ "$vivant" = 1 ] || break
    timeout 1 tail --pid="$pid" -f /dev/null   # one second between two refreshes, or the installer's end, whichever first
  done
  wait "$pid"; code=$?; printf '\n'
  if [ "$code" = 0 ]; then
    ecran; echo; ligne "$(t fini)"; echo; ligne "$(t fini1)"
    # shellcheck disable=SC2059
    if grep -q '^NOTE: the PC refused the new boot entry' "$journal"; then ligne "$(printf "$(t fini3)" "$modele")"; else ligne "$(t fini2)"; fi
    [ -z "$chiffre" ] || { echo; ligne "$(t fini4)"; ligne "$(t fini5)"; }
    # Secure Boot on: the PC asks for a code ONCE, on a screen that speaks English only: its words are shown as they are.
    code=$(sed -n 's/^NOTE: startup code //p' "$journal")
    if [ -n "$code" ]; then
      echo; ligne "$(t code)"; printf '\n          \033[1;36m%s\033[0m\n\n' "$code"; ligne "$(t code1)"; echo
      ligne "  Enroll MOK  >  Continue  >  Yes  >  $(t code2)  >  Reboot"
    elif grep -q '^NOTE: the PC refused the startup key' "$journal"; then echo; ligne "$(t code3)"; fi
    read -r _; systemctl reboot; exit 0
  fi
  ecran; echo; ligne "$(t echec)"; echo
  # shellcheck disable=SC2059
  ligne "$(printf "$(t echec1)" "$journal")"; echo; tail -n 12 "$journal" | cut -c1-150 | sed 's/^/      /'
  echo; ligne "$(t recommence)"; read -r _
}
n=1
while [ "$n" -le 6 ]; do
  # A question answered = the next one; Esc = the one before.
  if case $n in 1) q_langue ;; 2) q_clavier ;; 3) q_fuseau ;; 4) q_compte ;; 5) q_disque ;; 6) q_accord ;; esac; then n=$((n + 1))
  elif [ "$n" -gt 1 ]; then n=$((n - 1)); fi
done
installer
