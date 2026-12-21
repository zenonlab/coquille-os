# ORPHAN LOOP (02/12/2026): the zone image deleted while a loop holds it = space lost on R:
# (NTFS, 6 GB twice) until detaching. chantier.sh detaches any loop NOT mounted on a file of the image's
# folder before mounting and in `neuve` (before rm). Judged on FAKE losetup/findmnt (no root, no real disk).
# couvre: coquille/outils/chantier.sh
# sabotage: mounted loop detached ; orphan loop kept ; neuve without freeing ; ghost zone kept
. "$(dirname "$0")/commun.sh"
C="$racine/coquille/outils/chantier.sh"
d=$(mktemp -d)
mkdir "$d/bin"
cat > "$d/bin/losetup" <<'F'
case "$1" in
-l) printf '%s\n' "/dev/loop0 /mnt/r/chantier-coquille.ext4" "/dev/loop1 /mnt/r/vieille.ext4 (deleted)" "/dev/loop5 /autre/x.img (deleted)" ;;
-d) echo "$2" >> "$JOURNAL" ;;
esac
F
printf '%s\n' '[ "$3" = /dev/loop0 ]' > "$d/bin/findmnt"
chmod +x "$d/bin/losetup" "$d/bin/findmnt"
juge() {   # juge <chantier.sh>: empty if compliant
  awk '/^liberer_boucles\(\)/,/^}/' "$1" > "$d/f.sh"
  : > "$d/j"
  ( export PATH="$d/bin:$PATH" JOURNAL="$d/j"; ZONE_IMAGE=/mnt/r/chantier-coquille.ext4; . "$d/f.sh"; liberer_boucles )
  [ "$(cat "$d/j")" = /dev/loop1 ] || echo "detached: [$(tr '\n' ' ' < "$d/j")] instead of [/dev/loop1]"
  grep -q 'neuve() { liberer_boucles; rm -f "$ZONE_IMAGE"' "$1" || echo "neuve deletes the image without freeing its loops"
  grep -q 'mkdir -p "$Z"; liberer_boucles$' "$1" || echo "monter no longer frees the orphan loops"
  grep -qF 'mountpoint -q "$Z" && ! [ -f "$ZONE_IMAGE" ]; then' "$1" && grep -qF 'umount -l "$Z"; liberer_boucles' "$1" || echo "ghost zone (image gone from R:) no longer dropped before mounting"
}
r=$(juge "$C")
[ -z "$r" ] && ok "zone: orphan loops detached before mounting and recreation (R: space given back)" || ko "zone: $r"
t="$d/c.sh"; a=""
sed 's/findmnt -n -S "\$_b" > \/dev\/null || //' "$C" > "$t"; [ -n "$(juge "$t")" ] || a="$a [mounted detached]"
sed 's/|| losetup -d "\$_b"/|| true/' "$C" > "$t"; [ -n "$(juge "$t")" ] || a="$a [orphan kept]"
sed 's/neuve() { liberer_boucles; /neuve() { /' "$C" > "$t"; [ -n "$(juge "$t")" ] || a="$a [neuve without freeing]"
sed 's/umount -l "$Z"; liberer_boucles/true/' "$C" > "$t"; [ -n "$(juge "$t")" ] || a="$a [ghost zone kept]"
rm -rf "$d"
[ -z "$a" ] && ok "orphan loops guard seen red on its sabotages" || ko "orphan loops guard BLIND:$a"
exit $rouge
