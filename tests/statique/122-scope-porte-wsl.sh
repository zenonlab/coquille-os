# A job started by lancer_par_porte under WSL REALLY lives in the scope <unit>-hote, writes its errors to the journal
# of <unit>, and dies with <unit> (no orphan). Measured once by hand on 08/12/2026 (scope-orphelin, scope-journal),
# replayed here for real: guard 98 reads the TEXT of hote_linux, this one plays it (systemd, wsl.exe, admit.exe).
# Without the scope, what wsl.exe starts lives in /non-systemd: unreadable by admit (VM counted twice) and left
# running when its unit stops. Native Linux: no WSL hop, the job runs under admit's own ceiling (declared, nothing to play).
# Kept in memo: verdict keyed by this file, lieux.sh, systemd's version and the admit.exe bytes (green only).
# couvre: coquille/outils/lieux.sh
# sabotage: hote_linux without its systemd-run --scope (the job must then be seen OUTSIDE any scope) ; scope not bound to its unit (orphan)
. "$(dirname "$0")/commun.sh"
. "$racine/coquille/outils/lieux.sh"
if [ -z "$(hote_linux x)" ]; then
  ok "WSL scope of lancer_par_porte: native Linux, no wsl.exe hop (job under admit's own ceiling): nothing to play"
  exit $rouge
fi
# systemd's version by CONTENT (memo_cle also hashes file NAMES: a temporary file would move the key at every run).
k=$(memo_cle "$racine/coquille/outils/lieux.sh" "$(porte_memoire)")-$(systemctl --version | head -n 1 | sha256sum | cut -c1-16)
if memo_lire 122-scope "$k" > /dev/null; then
  ok "WSL scope of lancer_par_porte: kept verdict (same lieux.sh, systemd, admit.exe)"
  exit $rouge
fi
# jouer <unit> <tag>: starts a job that writes <tag> to stderr then sleeps (a duration unique to this run, so a
# leftover is found by its exact command line), waits until the tag is in <unit>'s journal. Time declared: systemd
# offers no wait on a unit that does not exist yet ⇒ polled, 0.1 s steps, 6 s at most (measured: ~1 s).
jouer() {
  # The job IGNORES SIGHUP, like QEMU (17/12/2026: a job that died of the hang-up of its wsl.exe hid the orphan).
  lancer_par_porte "$1" "guard 122" 64 1 sh -c "trap '' HUP; echo $2 >&2; exec sleep 300.$$" > /dev/null || return 1
  i=0
  until journalctl -u "$1" -o cat --no-pager 2>/dev/null | grep -q "$2"; do
    i=$((i + 1)); if [ $i -gt 60 ]; then return 1; fi; sleep 0.1
  done
}
# finir <unit>: stops it, prints « gone » when its scope went with it within 3 s; leaves nothing behind either way.
finir() {
  systemctl stop "$1" 2>/dev/null
  i=0
  while systemctl is-active -q "$1-hote.scope"; do
    i=$((i + 1)); if [ $i -gt 30 ]; then break; fi; sleep 0.1
  done
  if systemctl is-active -q "$1-hote.scope"; then echo orphan; systemctl stop "$1-hote.scope"; else echo gone; fi
  pkill -x -f "sleep 300.$$" 2>/dev/null
  systemctl reset-failed "$1" "$1-hote.scope" 2>/dev/null
  return 0
}
u=garde122-$$
if ! jouer "$u" "g122-error-$$"; then
  ko "WSL scope: the job never wrote to the journal of its unit $u (errors would be lost): $(journalctl -u "$u" -n 3 -o cat --no-pager 2>&1 | tr '\n' ' ')"
  finir "$u" > /dev/null
  exit $rouge
fi
systemctl is-active -q "$u-hote.scope" || ko "WSL scope: the job runs, but outside the scope $u-hote.scope (admit cannot read it: counted twice)"
[ "$(finir "$u")" = gone ] || ko "WSL scope: $u-hote.scope still alive 3 s after its unit stopped (orphan VM)"
# Sabotage: the hop back into WSL without the scope. The job must start AND be seen outside any scope.
s=garde122s-$$
hote_linux() { echo "C:/Windows/System32/wsl.exe -d $(wslpath -w / | cut -d'\' -f4) -u root --"; }
if jouer "$s" "g122-sabotage-$$" && ! systemctl is-active -q "$s-hote.scope"; then :; else ko "guard 122 BLIND: a job without its scope passed (or never started)"; fi
finir "$s" > /dev/null
# Sabotage: the scope WITHOUT its BindsTo on the unit's service (17/12/2026: essai-vm stopped, QEMU left in its scope).
o=garde122o-$$
hote_linux() { echo "C:/Windows/System32/wsl.exe -d $(wslpath -w / | cut -d'\' -f4) -u root -- systemd-run --quiet --scope --collect --unit=$1-hote --"; }
if jouer "$o" "g122-orphan-$$" && [ "$(finir "$o")" = orphan ]; then :; else ko "guard 122 BLIND: a scope not bound to its unit was not left orphan (or never started)"; finir "$o" > /dev/null; fi
if [ "$rouge" = 0 ]; then
  memo_garder 122-scope "$k" vert
  ok "WSL scope of lancer_par_porte: job in $u-hote.scope, error in the unit journal, scope gone with the unit (BindsTo); two sabotages seen"
fi
exit $rouge
