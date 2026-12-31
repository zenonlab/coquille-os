# FAILURES THE USER MUST HEAR ABOUT (31/12/2026): damaged files looked for once a month, a shutdown that does not drag on.
# Judged here: the check is turned on by the first install AND by the update, only on btrfs; the shorter wait reaches the
# system AND the session. Played for real: route 118. A dying disk, a crash of the kernel: Rust tests.
# couvre: coquille/arret coquille/coquille.install coquille/PKGBUILD
# sabotage: the update that forgets the check ; the check turned on whatever the file system ; the wait back to 90 s ; the session forgotten
. "$(dirname "$0")/commun.sh"
fautes() {   # fautes <root>
  c=$1/coquille
  [ "$(grep -c '^ .*verification_fichiers' "$c/coquille.install")" = 2 ] || echo "monthly check not turned on by the first install and by the update"
  for f in btrfs ext4; do
    r=$(F=$f sh -c 'stat() { echo "$F"; }; systemd-detect-virt() { return 1; }; systemctl() { echo "$*"; }; . "$1"; verification_fichiers' x "$c/coquille.install" 2>&1)
    case "$f $r" in
      "btrfs "*"enable btrfs-scrub@-.timer"*"start btrfs-scrub@-.timer"*|"ext4 ") ;;
      *) echo "monthly check on $f: « $r »" ;;
    esac
  done
  s=$(sed -n 's/^DefaultTimeoutStopSec=\([0-9]*\)s$/\1/p' "$c/arret/arret.conf")
  [ "${s:-90}" -le 45 ] || echo "a program that does not answer holds the shutdown for ${s:-90} s"
  for d in system user; do grep -q "arret/arret[.]conf .*/$d[.]conf[.]d/" "$c/PKGBUILD" || echo "shorter wait not laid for: $d"; done
}
v=$(fautes "$racine"); [ -z "$v" ] && ok "failures: files checked monthly, shutdown bounded" || ko "failures: $v"
t=$(mktemp -d); a=
essai() {   # essai <name> <file> <sed expression>
  rm -rf "$t/r"; mkdir -p "$t/r/coquille"; cp -r "$racine/coquille/arret" "$racine/coquille/coquille.install" "$racine/coquille/PKGBUILD" "$t/r/coquille/"
  [ -z "$(fautes "$t/r")" ] || a="$a [intact copy judged wrong]"
  sed -i "$3" "$t/r/$2"; [ -n "$(fautes "$t/r")" ] || a="$a [$1]"
}
essai "update that forgets the check" coquille/coquille.install '/r1105/d'
essai "check whatever the file system" coquille/coquille.install '/stat -f -c/d'
essai "wait back to 90 s" coquille/arret/arret.conf 's/=45s/=90s/'
essai "session forgotten" coquille/PKGBUILD '/user[.]conf[.]d/d'
rm -rf "$t"
[ -z "$a" ] && ok "failures guard seen red on its sabotages" || ko "failures guard BLIND:$a"
exit $rouge
