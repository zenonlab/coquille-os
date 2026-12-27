# HAND-OVER Windows -> Linux (outils/passer-a-linux.ps1, 08/12/2026): it reboots the operator's PC, so its order is
# checked by line: nothing is written before the read-only exit; the RunOnce is removed when BootNext is refused (a
# return pointing at a Linux trip that never happened would reopen the conversation for nothing); the restart goes
# through Invoke-Natif (doc coquille-ps1-natif.md) and leaves 60 s to cancel. The admin job updates the Linux copy
# (mettre-a-jour-linux.ps1) BEFORE BootNext, with a prompt free of apostrophes (it travels single-quoted), and the
# Linux half is PLAYED: the file left by passage-linux.sh starts Claude ONCE on its prompt (claude-demarrage.sh),
# also at the very first session (premier-demarrage.sh). Work done under Linux comes BACK (09/12): a Linux copy ahead
# is bundled with code 5 (never refused, never lost) and passer-a-linux.ps1 merges it, aborting on a conflict.
# couvre: outils/passer-a-linux.ps1 outils/mettre-a-jour-linux.ps1 outils/passage-linux.sh outils/claude-demarrage.sh outils/premier-demarrage.sh
# sabotage: RunOnce written before the read-only exit ; RunOnce kept after a refused BootNext ; immediate restart ; Linux copy after BootNext ; apostrophe in the prompt ; hand-over file never erased ; first session without Claude ; Linux work refused instead of bundled
. "$(dirname "$0")/commun.sh"
juge() {   # juge <passer-a-linux.ps1>: defects
  awk '/^[[:space:]]*#/ { next }
    /if \(-not \$Appliquer\)/ { ro = NR }
    /New-ItemProperty .*RunOnce/ { w = NR }
    /Remove-ItemProperty .*RunOnce/ { rm = NR }
    /code=0/ { c = NR }
    /Invoke-Natif shutdown\.exe \/r \/t 60/ { s = NR }
    /mettre-a-jour-linux\.ps1`" -Invite .* -Appliquer/ { u = NR }
    /demarrer-linux-une-fois\.ps1`" -Appliquer/ { bn = NR }
    /^\$versLinux = / { if (index($0, "\047")) q = 1 }
    /linux-copy=5/ { r5 = 1 }
    /merge --abort/ { ab = 1 }
    END {
      if (!r5 || !ab) print "Linux work (code 5) never merged back, or a conflict left half-merged"
      if (!u || !bn || u > bn) print "Linux copy not updated before BootNext in the admin job"
      if (q) print "apostrophe in $versLinux (the admin job single-quotes it)"
      if (!ro || !w || w < ro) print "RunOnce written before (or without) the read-only exit"
      if (!rm || !c || rm < c) print "RunOnce not removed when BootNext is refused"
      if (!s || s < c) print "restart not through Invoke-Natif with 60 s, after BootNext is confirmed"
    }' "$1"
}
f="$racine/outils/passer-a-linux.ps1"
retour() {   # retour <passage-linux.sh>: a Linux copy ahead is bundled back (code 5), never only refused
  awk '/^[[:space:]]*#/ { next } /bundle create/ { b = NR } /exit 5/ { if (b) e = 1 } END { if (!e) print "passage-linux.sh: Linux commits refused instead of bundled back (code 5)" }' "$1"
}
linux() {   # linux <outils folder>: the Linux half played with a stand-in claude in a throwaway home
  h=$(mktemp -d); mkdir -p "$h/.local/bin" "$h/.local/state"
  printf '#!/bin/sh\necho "args=$#:$*"\n' > "$h/.local/bin/claude"; chmod +x "$h/.local/bin/claude"
  nom=$(sed -n 's|.*\$etat/\(claude-[a-z]*\)".*|\1|p' "$1/passage-linux.sh" | head -1)
  [ -n "$nom" ] || echo "passage-linux.sh: hand-over file name unreadable"
  printf 'Reprise\n' > "$h/.local/state/${nom:-x}"
  [ "$(HOME=$h XDG_STATE_HOME= sh "$1/claude-demarrage.sh")" = "args=1:Reprise" ] || echo "claude-demarrage.sh: Claude not started on the hand-over prompt"
  [ -e "$h/.local/state/${nom:-x}" ] && echo "claude-demarrage.sh: hand-over file kept (Claude would restart on the goal at every startup)"
  [ "$(HOME=$h XDG_STATE_HOME= sh "$1/claude-demarrage.sh")" = "args=0:" ] || echo "claude-demarrage.sh: plain start broken after the hand-over"
  rm -rf "$h"
  grep -q "claude-passage\"\$" "$1/premier-demarrage.sh" && tail -3 "$1/premier-demarrage.sh" | grep -qF 'exec sh "$ici/claude-demarrage.sh"' ||
    echo "premier-demarrage.sh: the first session never starts Claude on the hand-over"
}
d=$(juge "$f")$(linux "$racine/outils")$(retour "$racine/outils/passage-linux.sh")
[ -z "$d" ] && ok "hand-over to Linux: read-only first, RunOnce undone on refusal, restart cancellable" || ko "passer-a-linux.ps1: $(echo "$d" | tr '\n' ';')"
t=$(mktemp)
awk '/New-ItemProperty .*RunOnce/ { next } { print } /^param\(/ { print "New-ItemProperty -Path \"HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\RunOnce\" -Name x -Value y" }' "$f" > "$t"; a=$(juge "$t")
grep -v 'Remove-ItemProperty .*RunOnce' "$f" > "$t"; b=$(juge "$t")
sed 's|/r /t 60|/r /t 0|' "$f" > "$t"; e=$(juge "$t")
awk '/mettre-a-jour-linux\.ps1`" -Invite/ { m = $0; next } { print } /demarrer-linux-une-fois\.ps1`" -Appliquer/ { print m }' "$f" > "$t"; u=$(juge "$t")
sed '/bundle create/d' "$racine/outils/passage-linux.sh" > "$t"; w=$(retour "$t")
sed "s|^\\\$versLinux = \"Reprise|\$versLinux = \"l'agent : Reprise|" "$f" > "$t"; q=$(juge "$t"); rm -f "$t"
n=$(mktemp -d); cp "$racine/outils/passage-linux.sh" "$racine/outils/claude-demarrage.sh" "$racine/outils/premier-demarrage.sh" "$n/"; sed -i '/invite=$(cat "$passage"); rm -f "$passage"/s/; rm -f "$passage"//' "$n/claude-demarrage.sh"; r=$(linux "$n")
cp "$racine/outils/premier-demarrage.sh" "$n/"; sed -i '/exec sh "$ici\/claude-demarrage.sh"/d' "$n/premier-demarrage.sh"; cp "$racine/outils/claude-demarrage.sh" "$n/"; p=$(linux "$n"); rm -rf "$n"
[ -n "$a" ] && [ -n "$b" ] && [ -n "$e" ] && [ -n "$u" ] && [ -n "$q" ] && [ -n "$r" ] && [ -n "$p" ] && [ -n "$w" ] && ok "hand-over guard seen red on its eight sabotages" ||
  ko "hand-over guard BLIND (RunOnce:${a:+r}${b:+r} restart:${e:+r} order:${u:+r} quote:${q:+r} erase:${r:+r} first:${p:+r} return:${w:+r})"
exit $rouge
