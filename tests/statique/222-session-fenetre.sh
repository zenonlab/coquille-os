# THE OWNER'S SESSION PREPARED FOR THE TRY-OUT WINDOW (operator, 27/12/2026): outils/essayer-session.sh makes a disk with the
# owner's environment. What must never happen: Windows written by that PC, an installed system of the window lost without
# being asked, a disk half made taking the name of the good one, a login that renews itself left on it (two PCs renewing the
# same login throw each other out). session-suite.sh is PLAYED in a throwaway home; the rest is an order of calls.
# couvre: outils/essayer-session.sh outils/cle-usb/session-suite.sh outils/cle-usb/session.py outils/cle-usb/essai.py outils/premier-demarrage.sh
# sabotage: Windows lent writable ; installed system replaced unasked ; name taken before the disk is checked ; login kept ; failure told as success ; the six questions written twice ; a blocked copy waited for to the end ; a silent copy that writes cut ; the blocked program unnamed
. "$(dirname "$0")/commun.sh"
s=$racine/outils/essayer-session.sh; q=$racine/outils/cle-usb/session-suite.sh; p=$racine/outils/cle-usb/session.py
ordre() {   # ordre <essayer-session.sh>: defects, one per line
  appelle "$1" '[-]virtfs .local,path=[$]pret,.*readonly=on' || echo "Windows' folder lent writable"
  avant "$1" '[-]n .[$]refaire. .*disque[.]qcow2.*refus' 'lancer_par_porte essai-session' || echo "an installed system is not asked about first"
  avant "$1" '^python3|MOTDEPASSE=[$]MOTDEPASSE python3' '^qemu-img check' && avant "$1" '^qemu-img check .*exit 1' '^rm -f .[$]la/disque' || echo "the name is taken before the disk is judged"
}
joue() {   # joue <session-suite.sh> <0|4>: « last word, logins left » after a first startup that ended with this code
  h=$(mktemp -d); mkdir -p "$h/e" "$h/bin" "$h/u/.claude" "$h/u/.codex" "$h/u/.local/state" "$h/u/.config/autostart"
  cp "$1" "$h/e/suite.sh"; : > "$h/u/.claude/.credentials.json"; : > "$h/u/.codex/auth.json"
  echo "ENVIRONMENT code $2" > "$h/u/.local/state/premier-demarrage.log"
  case $2 in 0) : > "$h/u/.config/autostart/claude-code.desktop";; *) : > "$h/u/.config/autostart/premier-demarrage.desktop";; esac
  # The first startup: alive while it failed (its window waits), over when it went through.
  printf '#!/bin/sh\ncase $* in *disques-windows*) exit 0;; esac\nexit %s\n' "$([ "$2" = 0 ] && echo 1 || echo 0)" > "$h/bin/pgrep"
  printf '#!/bin/sh\necho "x:x:1:1::%s/u:/bin/sh"\n' "$h" > "$h/bin/getent"
  for c in journalctl systemctl sync; do printf '#!/bin/sh\nexit 0\n' > "$h/bin/$c"; done; chmod +x "$h/bin/"*
  PATH="$h/bin:$PATH" timeout 8 sh "$h/e/suite.sh" x > /dev/null 2>&1 || echo "code $?"
  echo "$(tr '\n' ' ' < "$h/e/etat")$(find "$h/u" -name '*.json' | wc -l)"; rm -rf "$h"
}
# attente <session.py> <bytes the PC writes each second>: how the wait ends, and when, on a clock that only the wait moves.
attente() {
  h=$(mktemp -d); ln -s "$racine/outils/cle-usb/essai.py" "$h/essai.py"; cp "$1" "$h/session.py"; mkdir "$h/e"
  echo 'copying' > "$h/e/suivi.log"; echo '42 7000 rsync-stuck' > "$h/e/vivants"
  cat > "$h/joue.py" <<'FIN'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("session", sys.argv[1] + "/session.py")
m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
class Clock:
    t = 0
    def monotonic(self): return self.t
    def sleep(self, s): self.t += s
class Pc:
    def picture(self, name): pass
    def ask(self, command): return [{"stats": {"wr_bytes": int(clock.t * int(sys.argv[2]))}}]
clock = m.time = Clock()
try:
    m.wait_told(Pc(), sys.argv[1] + "/e", ("DONE",), m.LIMIT, "environment")
except SystemExit as e:
    print("early" if clock.t < m.LIMIT else "limit", "named" if "rsync-stuck" in str(e) and "copying" in str(e) else "mute")
FIN
  timeout 8 python3 -I "$h/joue.py" "$h" "$2" 2>&1 | tail -n 1; rm -rf "$h"
}
une_fois() { ! grep -q 'question("' "$1" && appelle "$1" 'essai[.]answer[(]' && appelle "$1" 'essai[.]log_in[(]'; }
v=$(ordre "$s"); [ -z "$v" ] && ok "window's session: Windows lent read-only, nothing replaced unasked, the name last" || ko "essayer-session.sh: $(echo "$v" | tr '\n' ';')"
v="$(joue "$q" 0) / $(joue "$q" 4)"; [ "$v" = "PASSWORD DONE 0 / PASSWORD FAILED 0" ] && ok "window's session: its end told as it is, no login that renews itself left on the disk" || ko "session-suite.sh (went through / failed; words, logins left): $v"
une_fois "$p" && ok "window's session: the key's questions asked by the key's own trial" || ko "session.py plays the six questions by itself (second copy)"
v="$(attente "$p" 100) / $(attente "$p" 1000000)"; [ "$v" = "early named / limit named" ] && ok "window's session: a wait where nothing is said nor written ends early and names the program; a silent copy that writes goes on" || ko "session.py (blocked / silent but writing): $v"
a=; t=$(mktemp)
sed 's/,readonly=on,multidevs/,multidevs/' "$s" > "$t"; [ -n "$(ordre "$t")" ] || a="$a [lent writable]"
sed '/a system is already installed/d' "$s" > "$t"; [ -n "$(ordre "$t")" ] || a="$a [replaced unasked]"
sed '/^qemu-img check/d' "$s" > "$t"; [ -n "$(ordre "$t")" ] || a="$a [name before the check]"
sed '/[.]credentials[.]json/d' "$q" > "$t"; [ "$(joue "$t" 0)" != "PASSWORD DONE 0" ] || a="$a [login kept]"
sed 's/finir FAILED ;;/;;/; s/else finir FAILED/else finir DONE/; s/^while vit/while false/' "$q" > "$t"; [ "$(joue "$t" 4)" != "PASSWORD FAILED 0" ] || a="$a [failure told as success]"
sed 's/essai[.]answer(.*/pc.question("language", None)/' "$p" > "$t"; ! une_fois "$t" || a="$a [questions twice]"
sed 's/> SILENCE:/> LIMIT:/' "$p" > "$t"; [ "$(attente "$t" 100)" != "early named" ] || a="$a [blocked waited for]"
sed 's/ or w - wrote >= MOVED//' "$p" > "$t"; [ "$(attente "$t" 1000000)" != "limit named" ] || a="$a [writing copy cut]"
sed 's/"suivi.log", "vivants"/"suivi.log", "nothing"/' "$p" > "$t"; [ "$(attente "$t" 100)" != "early named" ] || a="$a [blocked unnamed]"
rm -f "$t"
[ -z "$a" ] && ok "window's session guard seen red on its nine sabotages" || ko "window's session guard BLIND:$a"
exit $rouge
