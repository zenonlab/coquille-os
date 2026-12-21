# couvre: coquille/src/settings/privacy.rs coquille/src/settings/privacy_piece.rs coquille/src/pw/mixer.rs coquille/camera.sh coquille/fr.coquille.camera.policy coquille/src/settings/people coquille/src/settings/common.slint
# plafond: 30
# --- Settings > Privacy (feature 9), like a user, BY NAME. A trial app LISTENS to the microphone
# (pw-record): the page shows it, « Couper » mutes it (state confirmed by PipeWire, never optimistic); the microphone
# muted for all apps; a « Caméra » permission placed in the portals' store appears (`Changed`
# signal), « Retirer » erases it from the store. Full clean-up at the end.
S=org.freedesktop.impl.portal.PermissionStore; P=/org/freedesktop/impl/portal/PermissionStore
elements() { coquille ordi liste coquille-reglages 2>/dev/null; }
menage() {
  pkill -x pw-record
  busctl --user call $S $P $S DeletePermission sss devices camera org.essai.Appli >/dev/null 2>&1
  wpctl set-mute @DEFAULT_AUDIO_SOURCE@ 0
}
menage
journal_repere
pw-record -P '{ application.name = "Enregistreur essai" }' /dev/null >/dev/null 2>&1 &
fermer_fenetre coquille-reglages
# 🛑 WirePlumber REMEMBERS the mute by app name (restore-stream): an interrupted run leaves « Enregistreur
# essai » muted for the next one (paid on 01/12: stream born muted). Trial stream restored WITHOUT condition, outside the interface.
noeud="pw-cli ls Node | awk '/^\tid /{i=\$2} /application.name = \"Enregistreur essai\"/{sub(\",\",\"\",i); print i; exit}'"
attendre "[ -n \"\$($noeud)\" ]" && wpctl set-mute "$(sh -c "$noeud")" 0
ouvrir reglages confidentialite
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "Couper : Enregistreur essai"' 50 \
  && vert "privacy: the app listening to the microphone is shown" || ko "privacy: listening invisible ($(elements | grep -c .) elements)"
cliquer_nom coquille-reglages "Couper : Enregistreur essai"
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "Rétablir : Enregistreur essai"' \
  && vert "privacy: app muted (mute confirmed by PipeWire)" || ko "privacy: mute not confirmed"
cliquer_nom coquille-reglages "Rétablir : Enregistreur essai"
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "Couper : Enregistreur essai"' \
  && vert "privacy: app restored (the next run is not born muted)" || ko "privacy: app left muted"
cliquer_nom coquille-reglages "Micro accessible"
attendre 'wpctl get-volume @DEFAULT_AUDIO_SOURCE@ | grep -q MUTED' \
  && vert "privacy: microphone muted for all apps" || ko "privacy: microphone never muted ($({ wpctl get-volume @DEFAULT_AUDIO_SOURCE@; } 2>&1 | extrait '' 3))"
cliquer_nom coquille-reglages "Micro accessible"
attendre '! wpctl get-volume @DEFAULT_AUDIO_SOURCE@ | grep -q MUTED' && vert "privacy: microphone restored" || ko "privacy: microphone left muted"
busctl --user call $S $P $S SetPermission sbssas devices true camera org.essai.Appli 1 yes >/dev/null \
  || ko "privacy: portals' store missing (xdg-permission-store)"
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "Retirer : org.essai.Appli Caméra"' \
  && vert "privacy: « Caméra » permission shown as soon as it is given" || ko "privacy: permission invisible"
cliquer_nom coquille-reglages "Retirer : org.essai.Appli Caméra"
attendre "! busctl --user call $S $P $S Lookup ss devices camera | grep -q org.essai.Appli" \
  && vert "privacy: permission removed from the store" || ko "privacy: permission still there"
attendre '! coquille ordi liste coquille-reglages 2>/dev/null | grep -q "Retirer : org.essai.Appli"' \
  && vert "privacy: list read again after the removal" || ko "privacy: row left after the removal"
# Camera off for ALL apps (camera.sh, udev rule): real simulated camera (vivid, the kernel's test driver),
# turned off by its name ⇒ opening REFUSED by the kernel (Permission denied); given back ⇒ opening allowed.
sudo -n modprobe vivid n_devs=1 node_types=0x1 && sudo -n udevadm settle
V=$(ls /dev/video* 2>/dev/null | head -1)
ouvre() { LC_ALL=C dd if="$V" of=/dev/null bs=1 count=0 2>&1; }
[ -n "$V" ] && ouvre | grep -qv denied || ko "camera: simulated camera missing or already closed ($V: $({ ouvre; } 2>&1 | extrait '' 3))"
cliquer_nom coquille-reglages "Caméra accessible"
mdp_admin "camera (turn off)"
attendre "LC_ALL=C dd if=$V of=/dev/null bs=1 count=0 2>&1 | grep -q 'Permission denied'" 100 \
  && vert "camera: off for all apps (opening refused by the kernel)" || ko "camera: still openable ($({ ouvre; } 2>&1 | extrait '' 3))"
attendre '! hyprctl clients | grep -qi "^[[:space:]]*class: coquille-motdepasse"'
cliquer_nom coquille-reglages "Caméra accessible"
mdp_admin "camera (give back)"
attendre "! LC_ALL=C dd if=$V of=/dev/null bs=1 count=0 2>&1 | grep -q 'Permission denied'" 100 && [ ! -e /etc/udev/rules.d/71-coquille-camera-coupee.rules ] \
  && vert "camera: given back (rule removed, opening allowed)" || ko "camera: not given back ($({ ouvre; } 2>&1 | extrait '' 3))"
sudo -n rm -f /etc/udev/rules.d/71-coquille-camera-coupee.rules; sudo -n modprobe -r vivid
menage
fermer_ouverte coquille-reglages
exit $rouge
