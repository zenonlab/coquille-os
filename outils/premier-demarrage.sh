#!/bin/sh
# FIRST STARTUP of the OS installed by outils/installer.sh: started ONCE by the session startup entry
# (~/.config/autostart/premier-demarrage.desktop), as the user, session open (bus, network, user systemd).
# 1. desktop: poser-bureau.sh (single door, the same as the VM);
# 2. Claude's environment: outils/repliquer.sh --avec-secrets from the Windows home, DISCOVERED (never hard-coded):
#    each NTFS volume is laid READ-ONLY and for good by outils/disques-windows.sh (its big files stay there), and the
#    home that HOLDS this environment is looked for on them: `.claude` beside `Desktop/ctxroute-release` (what
#    repliquer.sh rebuilds). 🛑 None (another person's PC, no Windows) = said,
#    and the first startup ENDS (kept once more only when a PC installed from its Windows shows no Windows disk): refused there, its entry stayed and an error window opened at every session
#    (23/12/2026, read before the OS goes to other people). Guard 200;
# 3. the startup entry erases itself: this script never runs by itself again;
# 4. a hand-over from Windows waiting (~/.local/state/claude-passage) ⇒ Claude starts on it at once.
# 🛑 NO WINDOW on another person's PC: started bare, the script opens ITS terminal (`--fenetre`) only when there is
#    something to show there (environment found, hand-over waiting); otherwise it works unseen, its lines in the
#    journal. Seen 23/12/2026 on a PC whose firmware holds no key: a full-screen terminal asked a stranger for a
#    password, to write our keys in their PC. Guard 200.
# 🛑 Only a PC installed FROM ITS WINDOWS is looked at (its fstab holds $MONTAGE_PAQUETS, written by installer.sh): reading
#    an inner disk takes a password, asked ONCE in that window, never of a stranger. Until 25/12/2026 the disks were read
#    without it: two refusals, both silent (blkid, then udisks' « mount-system »), so no environment was ever found.
# 🛑 Nothing is written on Windows: read-only mounts.
# 🛑 Every word shown comes from premier-demarrage/textes.<language>.txt (English when the language has none): it is the first
#    thing its owner reads (27/12/2026, seen in English on a French PC). Guard 200.
set -eu
ici=$(cd "$(dirname "$0")" && pwd); depot=$(cd "$ici/.." && pwd)
textes=$ici/premier-demarrage/textes.$(echo "${LANG:-}" | sed 's/[_.].*//').txt; [ -s "$textes" ] || textes=$ici/premier-demarrage/textes.en.txt
dit() { _m=$(sed -n "s/^$1=//p" "$textes"); shift; printf "$_m\n" "$@"; }   # dit <name> [value...]
# avance: the copy's own journal told to a person: its stages in their language, the time the stage has taken in grey,
# moving only when the copy says something (the journal's own words are English paths, kept in its file), a failure whole. Without a terminal: as it is.
avance() {
  [ -t 1 ] || { cat; return; }
  TEXTES=$textes awk 'function now() { srand(); return srand() }
    BEGIN { t = now(); while ((getline l < ENVIRON["TEXTES"]) > 0) if (l ~ /^copie_/) { i = index(l, "="); m[substr(l, 7, i - 7)] = substr(l, i + 1) } }
    { sub(/\r$/, ""); sub(/.*\r/, ""); gsub(/\033\[[0-9;?]*[A-Za-z]/, "") }
    match($0, /^[0-9]b?\/6 /) && ((n = substr($0, 1, RLENGTH - 3)) in m) { printf "\r\033[K  \033[36m%s\033[0m\n", m[n]; t = now(); fflush(); next }
    /FAILED|REFUSED|^error/ { printf "\r\033[K  %s\n", $0; fflush(); next }
    { s = now() - t; printf "\r\033[K    \033[90m%d:%02d\033[0m", int(s / 60), s % 60; fflush() }
    END { printf "\r\033[K" }'
}
passage="${XDG_STATE_HOME:-$HOME/.local/state}/claude-passage"
. "$depot/coquille/outils/lieux.sh"
de_windows=; if grep -qs "^[^#].*[[:space:]]$MONTAGE_PAQUETS[[:space:]]" "${FSTAB:-/etc/fstab}"; then de_windows=1; fi
# The try-out window's session: Windows' folders are lent by the host, no disk (lieux.sh, outils/essayer-session.sh).
[ -z "$(dossiers_confies)" ] || de_windows=1
suivi="${XDG_STATE_HOME:-$HOME/.local/state}/premier-demarrage.log"
fenetre=; [ "${1:-}" != --fenetre ] || fenetre=1
# The window closed on its error: nobody could read why (27/12/2026). It stays until Enter, only when it failed.
garde=; trap 's=$?; set +e; [ -z "$garde" ] || kill $garde 2>/dev/null; if [ "$s" != 0 ] && [ -n "$fenetre" ] && [ -t 0 ]; then dit arret "$s" "$suivi"; dit fermer; read -r _; fi; exit $s' EXIT
dit bureau
sh "$depot/poser-bureau.sh" "$depot"

dit environnement
if [ -z "$fenetre" ] && { [ -n "$de_windows" ] || [ -f "$passage" ]; }; then
  exec foot sh "$depot/coquille/terminal-garde.sh" lancer sh "$ici/premier-demarrage.sh" --fenetre
fi
trouve=""; volumes=""; encore=""
if [ -n "$de_windows" ]; then
  dit mot_de_passe
  # A refusal (three wrong passwords) stops here, entry kept: the next session asks again.
  volumes=$(sudo sh "$ici/disques-windows.sh")
  # « Once » is kept: the projects ask for their packages minutes later, when sudo has forgotten. Renewed as long as this
  # script lives, never longer.
  ( while kill -0 $$ 2>/dev/null && sudo -n -v 2>/dev/null; do sleep 60; done ) &   # DECLARED time: sudo's own delay, five minutes
  garde=$!
fi
for v in $volumes; do
  for c in "$v"/Users/*/.claude; do
    if [ -d "$c" ] && [ -d "$(dirname "$c")/Desktop/ctxroute-release" ]; then trouve=$(dirname "$c"); break 2; fi
  done
done
if [ -n "$trouve" ]; then
  nom=$(basename "$trouve")
  dit trouve "$nom"
  # Shown and kept: what stopped it is read afterwards; its code comes through the pipe by its last line.
  mkdir -p "$(dirname "$suivi")"
  # Nobody touches the PC meanwhile: without this the screen locks after ten minutes on the copy's own progress (27/12/2026),
  # and a PC set to sleep would stop it. Held by logind for the copy alone, given back with it (hypridle reads it).
  { systemd-inhibit --what=idle:sleep --who=coquille --why="first startup: environment being copied" \
    sh "$ici/repliquer.sh" --avec-secrets "$trouve" "C:/Users/$nom" "D:/Screenshots=$HOME/Captures" "E:/sauvegardes=$HOME/Sauvegardes" 2>&1 &&
    echo "ENVIRONMENT code 0" || echo "ENVIRONMENT code $?"; } | tee "$suivi" | avance
  if ! tail -n 1 "$suivi" | grep -qx 'ENVIRONMENT code 0'; then
    # Stopped: Claude opens all the same, asked to read the journal and finish (30/12/2026: an empty desktop, and its owner
    # alone in front of an error). The entry stays: the next session plays the copy again.
    [ -t 0 ] && [ -x "$HOME/.local/bin/claude" ] || exit 4
    dit arret "$(tail -n 1 "$suivi" | sed 's/.* //')" "$suivi"
    [ -f "$passage" ] || dit reparer "$suivi" > "$passage"
    kill $garde 2>/dev/null || true
    exec sh "$ici/claude-demarrage.sh"
  fi
elif [ -n "$de_windows" ] && [ -z "$volumes" ]; then
  # Installed from Windows, and no disk of Windows in sight (opened in the try-out window without its photo, disk
  # unplugged): NOT « nothing to bring over ». The entry stays, the next session looks again.
  dit invisible; encore=1
else dit rien; fi

# Secure Boot: our keys + Microsoft's (Windows and graphics cards stay valid).
# Only the operator's PC (environment found) in « Setup Mode » (set once by them in the BIOS): another person's
# firmware is never written, a PC without keys checks nothing and starts as it is. 🛑 NEVER --yolo: sbctl refuses if it sees a
# risk (Option ROM) and says « could brick devices ». Outside Setup Mode: nothing is forced, the steps to follow are shown.
# Default way since 02/12 (operator: never the BIOS): shim signed by Microsoft, our key enrolled by MokManager at the
# 1st startup (outils/poser-shim.sh) ⇒ outside Setup Mode there is NOTHING to do, and nothing sends back to the BIOS.
# Secure Boot OFF (a PC installed from the USB key starts that way): nothing is checked, so nothing to enrol. The
# firmware's own variable says it: 4 bytes of attributes, then 1 = on, 0 = off (UEFI specification, section 3.3).
efivars=${EFIVARS:-/sys/firmware/efi/efivars}
if [ -n "$trouve" ] && sbctl status 2>/dev/null | grep -i 'setup mode' | grep -qi enabled; then sudo sbctl enroll-keys -m
elif [ "$(od -An -tu1 -j4 -N1 "$efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c" 2>/dev/null | tr -d ' ')" = 0 ]; then dit sb_eteint
elif ls "$efivars/" 2>/dev/null | grep -q '^MokListRT-'; then dit sb_pret
else dit sb_a_faire; fi

if [ -n "$encore" ]; then dit encore
else dit fini; rm -f "$HOME/.config/autostart/premier-demarrage.desktop"; fi
# Hand-over from Windows waiting (outils/passage-linux.sh)? Claude starts on the goal NOW, in this window: the
# startup entry placed by repliquer.sh only fires from the next session on.
[ -z "$garde" ] || kill $garde 2>/dev/null || true
garde=
[ -f "$passage" ] && exec sh "$ici/claude-demarrage.sh"
if [ -n "$trouve" ]; then dit pret_claude; else dit pret; fi
