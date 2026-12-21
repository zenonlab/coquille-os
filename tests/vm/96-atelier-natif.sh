# couvre: coquille/outils/lieux.sh vm_copier_theme.sh
# plafond: 10
# --- THE OS MODIFIES ITSELF (a-faire « native Linux workshop », operator 01/12/2026): lieux.sh is the ONE module that
# knows which system the workshop runs on (ATELIER, guard 133). Here it is LOADED ON A REAL NATIVE ARCH KERNEL (this
# VM, no WSL, no Windows), the copy vm_copier_theme.sh places in /tmp/theme: it MUST take the native branch, the one
# the installed OS builds with: plain tmpfs zone (empty ZONE_IMAGE), no PowerShell relay, Linux forge door, the NATIVE
# admit (never an .exe), no wsl.exe host prefix, chemin_windows refused by name, the same ZONE as under Windows.
# NOT proven here, measured below and printed as a milestone: whether this VM could run outils/compiler.sh itself
# (cargo, mold, GNU time, a C compiler, forge, the source tree, room for the zone). Known gap: the preview VM has 2 GB
# for a 6144 MiB zone ceiling (chantier.json) and no copy of coquille/: the build proof of a-faire line 58 needs its
# own VM (or the fake PC), never this 60 s route.
. /tmp/theme/lieux.sh
[ "$ATELIER" = natif ] && vert "native workshop: lieux.sh takes the OS branch on a native kernel (ATELIER=natif)" \
  || ko "native workshop: lieux.sh says « $ATELIER » on the VM's native kernel (expected natif)"
[ -z "$ZONE_IMAGE" ] && [ "$ZONE" = /run/chantier-coquille ] && vert "native workshop: build zone = plain tmpfs at $ZONE (no image file)" \
  || ko "native workshop: zone « $ZONE » image « $ZONE_IMAGE » (expected /run/chantier-coquille, no image)"
[ -z "$POWERSHELL" ] && [ "$PORTE_FORGE" = linux ] && [ -z "$(hote_linux u)" ] && [ -z "$(unite_porte u)" ] \
  && vert "native workshop: no Windows relay (forge door linux, no host prefix, no WSL unit)" \
  || ko "native workshop: Windows relay on the OS (POWERSHELL « $POWERSHELL », door $PORTE_FORGE, host « $({ hote_linux u; } 2>&1 | extrait '' 3) »)"
p=$(porte_memoire)
case $p in *.exe) ko "native workshop: memory door is a Windows program on the OS ($p)" ;;
  *) vert "native workshop: memory door is the Linux admit (${p:-not installed in this VM})" ;; esac
chemin_windows /x > /dev/null 2>&1 && ko "native workshop: chemin_windows answered on the OS (a WSL-only path would run)" \
  || vert "native workshop: chemin_windows refused by name on the OS"
# What this VM lacks to run outils/compiler.sh itself (information for a-faire line 58, never a verdict).
o=; for c in cargo mold cc forge admit; do command -v "$c" > /dev/null 2>&1 && o="$o $c=yes" || o="$o $c=no"; done
[ -x /usr/bin/time ] && o="$o time=yes" || o="$o time=no"
jalon "toolchain in the VM:$o; RAM $(awk '/^MemTotal:/ { print int($2 / 1024) }' /proc/meminfo) MiB; source tree: none copied"
