#!/bin/sh
# THE KEY OF THE CODE EACH TRIAL OF THE WINDOW PROVES (guard 221): one key per trial, so a change asks for the trial it concerns, never
# for both (28/12/2026: a line of the keyboard made the fake PC's installation be played again, 6 minutes, for a trial without one).
# Usage (any user, no root): sh outils/essai-cle.sh window|real [files]
#   window  outils/essai-faux-pc.ps1 -Fenetre, kept in tests/banc/preuve-fenetre.txt
#   real    outils/essai-vraie-fenetre.ps1, kept in tests/banc/preuve-vraie-fenetre.txt
#   files   the files counted, instead of the key
# 🛑 The files are READ in the code, never a list: from the trial's own script, every script of ours it names, and theirs. A line
#    `if ($Option) { ... }` counts only when the trial opens the window with that option: the condition Windows itself follows.
# 🛑 Read as BYTES, comments and line ends left out, one key in every locale (28/12/2026: `tr` cut letters in two, and grep's
#    message entered the proof).
set -eu
LC_ALL=C; export LC_ALL
cd "$(dirname "$0")"
case ${1:-} in window) essai=essai-fenetre.ps1 ;; real) essai=essai-vraie-fenetre.ps1 ;; *) echo "usage: essai-cle.sh window|real [files]"; exit 2 ;; esac
nu() { sed 's/\r$//; 1s/^\xef\xbb\xbf//' "$1" | grep -av '^[[:space:]]*#'; }
options=" $(nu "$essai" | grep -ao 'essayer-os[.]ps1.*' | grep -ao ' -[A-Z][A-Za-z]*' | tr -d ' ' | tr '\n' ' ')"
nommes() {   # nommes <file>: the scripts it loads or starts under this trial's options, one per line, seen from this folder
  nu "$1" | awk -v options="$options" -v ou="$(dirname "$1")" '
    /^param\(/ { s = $0; while (match(s, /\[switch\][$][A-Za-z]+/)) { option[substr(s, RSTART + 9, RLENGTH - 9)] = 1; s = substr(s, RSTART + RLENGTH) } }
    match($0, /^[[:space:]]*if \([$][A-Za-z]+\) [{]/) {
      x = $0; sub(/^[[:space:]]*if \([$]/, "", x); sub(/\).*/, "", x)
      if ((x in option) && !index(options, " -" x " ")) next
    }
    { s = $0
      while (match(s, /([$]PSScriptRoot|[$]ici|[$]depot\/outils)[\\\/][A-Za-z0-9_.\\\/-]+[.](ps1|sh|cs)/)) {
        f = substr(s, RSTART, RLENGTH); s = substr(s, RSTART + RLENGTH); gsub(/\\/, "/", f)
        if (!sub(/^[$]depot\/outils\//, "", f)) { sub(/^[^\/]*\//, "", f); f = ou "/" f }
        while (sub(/[^\/.]+\/[.][.]\//, "", f)) { }
        sub(/^[.]\//, "", f); print f
      } }'
}
vus=; reste=$essai
while [ -n "$reste" ]; do
  suite=
  for f in $reste; do
    case " $vus " in *" $f "*) continue ;; esac
    [ -f "$f" ] || { echo "MISSING: $f, named by the trial « $1 »"; exit 1; }
    vus="$vus $f"; suite="$suite $(nommes "$f" | tr '\n' ' ')"
  done
  reste=$(echo $suite)
done
vus=$(printf '%s\n' $vus | sort)
[ "${2:-}" != files ] || { printf '%s\n' "$vus"; exit 0; }
for f in $vus; do echo "== $f"; nu "$f"; done | sha256sum | cut -c1-32
