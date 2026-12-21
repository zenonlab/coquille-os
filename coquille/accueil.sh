#!/bin/sh
# Login screen with a TEXT fallback (14/12/2026, doc coquille-ecran-connexion.md): greetd's command (greetd.toml).
# The welcome screen IS a Hyprland: on a card it cannot open (no KMS, driver missing or refused), it dies at once and
# greetd starts it again and again = black screen with no way in. The greeter itself says it was SHOWN
# (share::session_marks::GREETER_SHOWN, written by `coquille accueil` once its window exists): Hyprland ended WITHOUT
# that mark ⇒ the graphical welcome never appeared ⇒ tuigreet (official package, text on the same terminal) instead.
# 🛑 NEVER decide on Hyprland's exit code or on a delay: after a normal login `coquille accueil` quits and Hyprland ends
#    too; only the mark tells « shown, then left » from « never shown ». The path is checked against share.rs by the
#    test `greeter_fallback_reads_the_shown_mark`.
# 🛑 NEVER start tuigreet after a SHOWN welcome: greetd waits for the greeter to exit before starting the session.
marque=/tmp/coquille-greeter-shown
rm -f "$marque"
Hyprland --config /etc/coquille/accueil.lua
code=$?
[ -e "$marque" ] && exit "$code"
echo "coquille accueil: the graphical welcome never appeared (Hyprland code $code): text login" >&2
exec tuigreet --time --remember --remember-session --sessions /usr/share/wayland-sessions
