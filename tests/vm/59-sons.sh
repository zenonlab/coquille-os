# couvre: coquille/src/sounds.rs coquille/src/switches.rs coquille/src/settings/mod.rs coquille/src/settings/display.rs coquille/src/settings/pages.rs coquille/src/settings/replies.rs coquille/src/settings/actions.rs coquille/src/settings/callbacks.rs coquille/src/settings/switches_piece.rs coquille/src/notifications/mod.rs coquille/src/notifications/images.rs coquille/src/disks/mod.rs coquille/src/bar/mod.rs coquille/src/programs.rs paquets.txt coquille/src/settings/audio coquille/src/settings/common.slint
# plafond: 25
# --- System sounds (OS gap 1/21, doc coquille-sons.md): OFF by default, 0 processes at rest; turned on in
# Settings > Sound, an alert (critical notification) or a mounted USB stick starts ONE pw-play that ends by itself.
# DELIVERED state = off (file missing): set at the start, given back at the end.
conf=$HOME/.config/coquille/sons.conf; f=/usr/share/sounds/freedesktop/stereo
rm -f "$conf"
ouvrir notifications fermer-tout
for s in service-login dialog-warning device-added; do
  [ -f $f/$s.oga ] || ko "sounds: $f/$s.oga missing (package sound-theme-freedesktop)"; done
pw-play $f/dialog-warning.oga && vert "sounds: pw-play plays the freedesktop theme on the VM's sound" || ko "sounds: pw-play refuses $f/dialog-warning.oga"
[ -f "$XDG_RUNTIME_DIR/coquille-connexion-jouee" ] && vert "sounds: login seen once for this session (marker placed)" \
  || ko "sounds: no login marker in $XDG_RUNTIME_DIR"
# Off: the alert shows, NO sound.
journal_repere
notify-send -u critical "Sound test" "off"
attendre 'hyprctl layers | grep -q "namespace: coquille-notif-1,"' || ko "sounds: the critical notification does not appear"
sh -c "$J" | grep -q "coquille: sounds:" && ko "sounds: a sound played while they are off" || vert "sounds: off by default, nothing played"
pgrep -x pw-play >/dev/null && ko "sounds: pw-play alive at rest" || vert "sounds: 0 processes at rest"
ouvrir notifications fermer-tout
# Turned on in Settings > Sound, by the switch's name.
ouvrir reglages son
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "« Sons du système »"' || ko "sounds: switch missing from Settings > Sound"
cliquer_nom coquille-reglages "Sons du système"
attendre "grep -qx 'actif = oui' $conf" && vert "sounds: turned on in Settings, choice written" || ko "sounds: the switch does not write « actif = oui »"
journal_repere
notify-send -u critical "Sound test" "on"
attendre "$J | grep -q 'sounds: dialog-warning played'" && vert "sounds: critical alert ⇒ sound played" || ko "sounds: alert without sound ($(journal_extrait sounds 1))"
attendre '! pgrep -x pw-play >/dev/null' && vert "sounds: the player ended by itself (0 processes)" || ko "sounds: pw-play does not end"
ouvrir notifications fermer-tout
journal_repere
if cle_brancher; then
  attendre "$J | grep -q 'sounds: device-added played'" && vert "sounds: USB stick mounted ⇒ sound played" || ko "sounds: USB stick without sound"
  ouvrir disques ejecter
  attendre '! findmnt -rn /run/media/arch/ESSAI' || ko "sounds: trial stick not ejected"
else ko "sounds: cannot simulate the USB stick"; fi
cle_retirer
ouvrir notifications fermer-tout
# Back to the delivered state: off by the switch, then file removed.
ouvrir reglages son
cliquer_nom coquille-reglages "Sons du système"
attendre "grep -qx 'actif = non' $conf" && vert "sounds: off again by the switch" || ko "sounds: the switch does not turn them off again"
fermer_ouverte coquille-reglages
rm -f "$conf"
