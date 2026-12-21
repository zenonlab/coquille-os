#!/bin/sh
# Camera off for ALL accounts (Settings > Privacy, 30/11/2026). Run as ROOT by
# `pkexec /usr/lib/coquille/camera.sh …` (polkit action fr.coquille.camera).
#   couper   udev rule that REMOVES the `uaccess` tag from cameras (udev(7): operator `-=`, « Remove the value from a
#            key that holds a list of entries », systemd ≥ 217; 70-uaccess.rules sets it on video4linux), then rights
#            already given removed (`setfacl -b`): an app, through the portal or not, can no longer OPEN the camera. A camera
#            plugged in later is born without rights.
#   rendre   rule removed; the `change` event reruns the uaccess module of 73-seat-late.rules (rights given back to
#            the active session's account).
# 🛑 MEASURED in the VM (vivid virtual camera): before « ok », off « Permission denied », given back « ok ». The rule
#    ALONE does not remove rights already set: the `setfacl -b` is required. An app ALREADY filming keeps its
#    descriptor open (the page shows it: « Who is filming right now »). Code 2 = argument refused.
set -eu
R=/etc/udev/rules.d/71-coquille-camera-coupee.rules
relire() {
  udevadm control --reload
  udevadm trigger --subsystem-match=video4linux --action=change
  udevadm settle
}
case "${1:-}" in
  couper)
    printf '# Camera turned off by Settings > Privacy (coquille). Remove this file to turn it back on.\nSUBSYSTEM=="video4linux", TAG-="uaccess"\n' > "$R"
    relire
    # 🛑 `if`, NEVER `[ -e ] && setfacl`: without /dev/v4l-subdev*, the false test becomes the script's code (1 while
    #    the camera IS off, paid on 30/11; guard tests/statique/39-test-en-fin-de-boucle.sh).
    for d in /dev/video* /dev/v4l-subdev*; do if [ -e "$d" ]; then setfacl -b "$d"; fi; done
    ;;
  rendre)
    rm -f "$R"
    relire ;;
  *) echo "usage: camera.sh couper | rendre" >&2; exit 2 ;;
esac
