# couvre: coquille/src/settings/boot_health.rs coquille/arret coquille/coquille.install
# plafond: 40
# --- FAILURES SAID (31/12/2026): a real btrfs disk whose file is REALLY damaged, found by the very service the monthly timer
# starts, said once by the health check; a crash report of the kernel said once too; the shutdown's wait shortened. ---
etat=$HOME/.local/state/coquille/sante; img=/tmp/essai-disque.img; m=/mnt/essai-disque; rapport=/var/lib/systemd/pstore/essai-1
# reset-failed also empties systemd's count of starts (5 in 10 s): the 6th check of this route was refused, « start-limit-hit ».
sante() { systemctl --user reset-failed coquille-sante.service 2>/dev/null; systemctl --user start coquille-sante.service; }
rendre() {   # reset-failed reads a PATTERN: the unit's own « \x2d » would be an escape and match nothing
  sudo -n umount "$m" 2>/dev/null; sudo -n rm -rf "$m" "$rapport"; rm -f "$img"
  sudo -n systemctl reset-failed 'btrfs-scrub@mnt-essai*' 2>/dev/null
}
rendre
if [ "$(stat -f -c %T /)" = btrfs ]; then
  systemctl is-enabled -q btrfs-scrub@-.timer && systemctl is-active -q btrfs-scrub@-.timer \
    && vert "monthly check of the files turned on" || ko "monthly check off ($(systemctl status btrfs-scrub@-.timer 2>&1 | extrait '' 4))"
else ko "the VM is not on btrfs: the monthly check is not judged"; fi
systemctl --user daemon-reload
[ "$(systemctl show -p DefaultTimeoutStopUSec --value)" = 45s ] && [ "$(systemctl --user show -p DefaultTimeoutStopUSec --value)" = 45s ] \
  && vert "a program that does not answer is waited for 45 s, system and session" || ko "wait at shutdown wrong ($({ systemctl show -p DefaultTimeoutStopUSec; systemctl --user show -p DefaultTimeoutStopUSec; } 2>&1 | extrait '' 2))"
sante; grep -qx healthy "$etat" || ko "not healthy before the trial ($(extrait_fichier "$etat" '' 3))"
truncate -s 256M "$img"; sudo -n mkfs.btrfs -q "$img" && sudo -n mkdir -p "$m" && sudo -n mount -o loop "$img" "$m" || ko "no trial disk"
yes ESSAI-ABIME | head -c 8M | sudo -n tee "$m/fichier" >/dev/null; sudo -n umount "$m"
o=$(LC_ALL=C grep -abo -m 1 ESSAI-ABIME "$img" | sed -n '1s/:.*//p')
printf 'xxxxxxxxxxx' | dd of="$img" bs=1 seek="${o:-0}" conv=notrunc status=none
sudo -n mount -o loop "$img" "$m"
sudo -n systemctl start --wait btrfs-scrub@mnt-essai\\x2ddisque.service 2>/dev/null
sudo -n systemctl reset-failed 'btrfs-scrub@mnt-essai*' 2>/dev/null
sante
grep -q '^sick: damaged data returned by loop[0-9]* (corruption_errs [1-9]' "$etat" && vert "a damaged file is found by the check, then said" \
  || ko "damaged file not said ($(extrait_fichier "$etat" '' 3) ; $(cat /sys/fs/btrfs/*/devinfo/*/error_stats 2>&1 | extrait '' 10))"
sante
grep -qx healthy "$etat" && grep -q '^known: loop' "$etat" && vert "said once, then only kept in the report" || ko "damaged file said again ($(extrait_fichier "$etat" '' 3))"
systemctl is-enabled -q systemd-pstore.service && vert "the cause of a kernel crash is archived at the next start" || ko "systemd-pstore off"
sudo -n mkdir -p "$rapport"; sante
grep -q '^sick: kernel crash reports: essai-1$' "$etat" && vert "a crash of the kernel is said" || ko "kernel crash not said ($(extrait_fichier "$etat" '' 3))"
rendre; sante
grep -qx healthy "$etat" && ! grep -q '^known:' "$etat" && vert "healthy again once given back" || ko "not healthy after the give-back ($(extrait_fichier "$etat" '' 3))"
