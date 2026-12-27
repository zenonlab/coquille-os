# HEAVY WORK SAYS WHAT MAKES IT START AGAIN, AND A TRIAL IS ALWAYS A STEP OF THE BENCH. Paid on 27/12/2026: the bench plays
# only what a change touches, but the install key had a script of its own, which made the packages, the image and three
# installs again for one changed startup script: 31 minutes (operator: « make it impossible »). So a script may only MAKE a
# product; whatever TRIES something is a step of assay.conf (too long for every bench: `on-request`, assay C39). Every script
# that starts heavy work (lancer_par_porte) carries one line, of a CLOSED list:
#   # remade-when: bench                             a step of assay.conf plays it: assay chooses it by what changed
#   # remade-when: by <script>                       started by this script alone, which ends at a step of the bench
#   # remade-when: product <file> stale <function>   makes <file> and gives it its name (mv); the function is asked BEFORE
#   # remade-when: product <file> asked <option>     the same; a product already there is refused without the option
#   # remade-when: load <script>                     a stand-in load, started AND stopped by this script; it judges nothing
# A trial that says « product » has no file to name; a maker that plays a trial itself is not the step that may start it.
# Known, not judged here: whether the function answers right (guard 202 plays the key's), and the .ps1 scripts' own starts.
# couvre: *.sh outils/essai-faux-pc.ps1 assay.conf *.ps1
# sabotage: a new heavy script without its line ; the function asked after the work ; the option never refused ; a caller that does not call ; callers in a circle ; a step assay does not know ; a type outside the list ; a trial deciding by itself ; a maker playing the trial itself ; a product never named ; a load never stopped
. "$(dirname "$0")/commun.sh"
suit() {   # suit <root> <script>: what does not hold on the way from this script to what decides
  _p=$2; _n=0
  while [ "$_n" -lt 8 ]; do
    _n=$((_n + 1)); _f=$1/$_p
    _t=$(sed -n 's/^# remade-when: *//p' "$_f" | tr -d '\r' | sed -n 1p); _x=${_t##* }
    case $_t in
      'product '*' stale '*|'product '*' asked '*)
        [ "$_n" = 1 ] || { echo "$2: started by $_p, which makes a product: a trial is a step of assay.conf"; return; }
        _q=${_t#product }; _q=${_q%% *}
        appelle "$_f" "mv .*$_q" || echo "$_p: never gives $_q its name: not a product, so a trial (a step of assay.conf)"
        case $_t in
          *' asked '*) avant "$_f" "refus .*$_x" 'lancer_par_porte ' || echo "$_p: $_q already made is not refused without $_x" ;;
          *) avant "$_f" "(if |[(])$_x " 'lancer_par_porte ' || echo "$_p: $_x is not asked before the work" ;;
        esac; return ;;
      bench) appelle "$1/assay.conf" "^run .*$_p" || echo "$_p: no step of assay.conf plays it"; return ;;
      'by '*)
        [ -f "$1/$_x" ] && appelle "$1/$_x" "${_p##*/}" || { echo "$_p: $_x does not start it"; return; }
        _p=$_x ;;
      'load '*)
        [ -f "$1/$_x" ] && appelle "$1/$_x" "${_p##*/}\"? demarrer" && appelle "$1/$_x" "${_p##*/}\"? arreter" || echo "$_p: $_x does not start it then stop it"
        return ;;
      '') echo "$_p: starts heavy work without saying what makes it start again (# remade-when:, guard 224)"; return ;;
      *) echo "$_p: « $_t » is not of the list"; return ;;
    esac
  done
  echo "$2: its callers never reach what decides"
}
lourds() {   # lourds <root>: the scripts that start heavy work, the door itself left out
  (cd "$1" && grep -rlE '^[^#]*lancer_par_porte ' --include='*.sh' --exclude-dir=.git --exclude-dir=statique . | sed 's|^\./||' \
    | while read -r f; do grep -q '^lancer_par_porte()' "$f" || echo "$f"; done)
}
autres() {   # autres <root>: a trial started by another script than the one its line names (« usage: sh … » is a text, not a start)
  (cd "$1" && grep -rE '^# remade-when: (bench|by )' --include='*.sh' --exclude-dir=.git --exclude-dir=statique . | tr -d '\r' | sed 's|^\./||; s|:# remade-when: | |' \
    | while read -r p t x; do
        grep -rnE "(^ *|[^:] +|[;&|(])sh \"?([^ \"]*/)?${p##*/}" --include='*.sh' --include='*.ps1' --exclude-dir=.git --exclude-dir=statique . | sed 's|^\./||' \
          | grep -vE '^[^:]*:[0-9]+:[[:space:]]*#' | cut -d: -f1 | sort -u | grep -vxF -e "$p" -e "${x:-$t}" | sed "s|\$| starts $p itself: only ${x:-its step of assay.conf} may|"
      done)
}
juge() { lourds "$1" | while read -r f; do suit "$1" "$f"; done; autres "$1"; }
n=$(lourds "$racine" | wc -l)
[ "$n" -ge 5 ] || ko "only $n heavy scripts found: the guard no longer sees them"
v=$(juge "$racine")
[ -z "$v" ] && ok "$n scripts start heavy work, each says what makes it start again" || ko "heavy work undeclared: $(echo "$v" | tr '\n' ';')"
d=$(mktemp -d); a=""
neuf() {   # neuf: an untouched copy of what the guard reads
  rm -rf "$d/r"; mkdir "$d/r"
  (cd "$racine" && cp --parents $(grep -rl '^# remade-when: ' --include='*.sh' --include='*.ps1' --exclude-dir=.git --exclude-dir=statique . ) assay.conf tests/banc/tout-verifier.sh "$d/r/")
}
sab() {   # sab "<name>" <file> <sed>: the copy changed, really changed, and seen red
  neuf; sed "$3" "$racine/$2" > "$d/r/$2"
  [ "$(sha256sum < "$racine/$2")" != "$(sha256sum < "$d/r/$2")" ] && [ -n "$(juge "$d/r")" ] || a="$a [$1]"
}
neuf; [ -z "$(juge "$d/r")" ] || ko "the untouched copy is judged wrong: $(juge "$d/r" | tr '\n' ';')"
printf '%s\n' '#!/bin/sh' 'lancer_par_porte neuf "new work" 4000 4 true' > "$d/r/outils/neuf.sh"; [ -n "$(juge "$d/r")" ] || a="$a [new script]"
sab "asked after the work" outils/cle-usb.sh 's/^  change=\$(a_reinstaller .*/  change=all/'
sab "option never refused" outils/essayer-session.sh 's/: --refaire replaces it//'
sab "caller that does not call" outils/cle-usb/essai.sh 's/^# remade-when: .*/# remade-when: by outils\/prouver-mok.sh/'
sab "circle" outils/essai-disque.sh 's/^# remade-when: .*/# remade-when: by outils\/essai-disque.sh/'
sab "unknown step" assay.conf '/mok[.]sh/d'
sab "type outside the list" outils/prouver-mok.sh 's/^# remade-when: .*/# remade-when: always/'
sab "trial deciding by itself" outils/prouver-mok.sh 's/^# remade-when: .*/# remade-when: product proof.txt stale etat/'
sab "maker playing the trial itself" outils/cle-usb.sh '$a sh "$ici/cle-usb/essai.sh" "$sortie/coquille.iso"'
sab "trial started by the maker" outils/cle-usb/essai.sh 's/^# remade-when: .*/# remade-when: by outils\/cle-usb.sh/'
sab "product never named" outils/essayer-session.sh '/mv .*disque[.]qcow2/d'
sab "load never stopped" tests/banc/tout-verifier.sh '/charge-sonde[.]sh arreter/d'
rm -rf "$d"
[ -z "$a" ] && ok "heavy work guard seen red on its twelve sabotages" || ko "heavy work guard BLIND:$a"
# Who may be stopped for STARVATION (sous_plafond_porte; how it is stopped is played live by guard 114).
surveilles=$(cd "$racine" && grep -l '^PLAFOND_SURVEILLE=1' coquille/outils/*.sh outils/*.sh | tr '\n' ' ')
[ "$surveilles" = "coquille/outils/compiler.sh coquille/outils/paquet.sh " ] && ok "only builds are watched for starvation, never the install" || ko "watched for starvation: « $surveilles », only the two builds may be (a stopped install = a half installed PC)"
exit $rouge
