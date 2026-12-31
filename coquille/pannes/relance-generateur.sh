#!/bin/sh
# EVERY SERVICE THAT FALLS COMES BACK, AND NO LIST SAYS WHICH (31/12/2026). systemd gives up after 5 falls in 10 s, and half of
# the services shipped by the packages never ask to come back at all (Bluetooth, disks, passwords, file dialogs): no more
# sound, network or mouse until the next login. macOS (launchd) and Windows (service recovery) start them again.
# A GENERATOR, systemd's own way to compute settings (systemd.generator(7)): run at each start and each reload, for the
# computer and for the session, it asks the unit files themselves. A package installed tomorrow is covered the same day.
# At once, then slower and slower, up to 30 s apart: never a loop that takes a core. Still falling: `coquille sante` says it.
# Left alone: an application (the user reopens it, never the OS), a job started by a timer, a service that runs once, the
# plumbing of start and stop (`DefaultDependencies=no`), and any unit written by the owner in /etc or in their home.
# `Restart=` of the author stays; `00-`: any other setting, a package's or the owner's, wins over this one.
set -u
ou=${1:?folder given by systemd}
sorte=${SYSTEMD_SCOPE:-system}
unites=${COQUILLE_UNITES:-/usr/lib/systemd}/$sorte       # set by the guard alone
applis=${COQUILLE_APPLIS:-/usr/share/applications}
siennes=${COQUILLE_SIENNES:-/etc/systemd}/$sorte
[ "$sorte" = user ] && perso=${XDG_CONFIG_HOME:-${HOME:-/nonexistent}/.config}/systemd/user || perso=/nonexistent
{
  [ "$sorte" != user ] || find "$applis" -maxdepth 1 -name '*.desktop' 2>/dev/null   # an application never runs for the computer
  find "$siennes" "$perso" -maxdepth 1 -name '*.service' 2>/dev/null
  find "$unites" -maxdepth 1 -name '*.timer' 2>/dev/null
  echo ==
  find "$unites" -maxdepth 1 -type f -name '*.service' ! -name '*@*' 2>/dev/null
} | awk -v ou="$ou" '
  function nom(f) { sub(/.*\//, "", f); sub(/[.][a-z]*$/, "", f); return f }
  $0 == "==" { services = 1; next }
  !services { hors[nom($0)] = 1; next }
  {
    n = nom($0); if (n in hors) next
    type = ""; relance = ""; lance = 0; tuyau = 0
    while ((getline l < $0) > 0) {
      if (l ~ /^Type *=/) { sub(/^[^=]*= */, "", l); type = l }
      else if (l ~ /^Restart *=/) { sub(/^[^=]*= */, "", l); relance = l }
      else if (l ~ /^ExecStart *=/) lance = 1
      else if (l ~ /^DefaultDependencies *= *(no|false|0)/) tuyau = 1
    }
    close($0)
    if (!lance || tuyau || type == "oneshot" || relance == "no") next
    d = ou "/" n ".service.d"; dossiers = dossiers " \"" d "\""; faire[++k] = d; de[k] = relance
  }
  END {
    if (!k) exit
    if (system("mkdir -p" dossiers)) exit 1
    for (i = 1; i <= k; i++) {
      f = faire[i] "/00-coquille-relance.conf"
      print "[Unit]\nStartLimitIntervalSec=0\n[Service]" > f
      # `always` also counts the ends that are no fall (the login screen at each session): one pace, never slower.
      if (de[i] == "always") print "RestartSec=1s" > f
      else {
        if (de[i] == "") print "Restart=on-failure" > f
        print "RestartSteps=6\nRestartMaxDelaySec=30s" > f
      }
      close(f)
    }
  }'
