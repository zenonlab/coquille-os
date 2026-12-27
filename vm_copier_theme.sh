#!/bin/sh
# Copies the files of the arch-config repository (without the images) to /tmp/theme in the preview VM.
# ⚠️ One sshpass per command: a single sshpass in front of « ssh && scp » only answers the first password.
ici=$(cd "$(dirname "$0")" && pwd); . "$ici/coquille/outils/lieux.sh"; src=$ici
# 🛑 SINGLE SOURCE of what goes into the VM (02/12/2026): tests/banc.sh derives the « bureau » fingerprint from it
#    (`sh vm_copier_theme.sh empreinte <tree>`). A copied file changes ⇒ desktop placed again; a file NOT copied
#    (vm_coquille.sh, publier.sh...) no longer places it again (5.3 s for nothing on 02/12). Every copy goes through these lists,
#    never a path written in an scp (guard 17).
# 🛑 Each pattern names files the desktop READS, never a whole extension (23/12/2026: `*.conf` and `*.txt` had swallowed
#    assay.conf, forge.conf, stack.conf and publication-privee.txt, added later: a bench setting touched = the desktop
#    installed again, 6.2 s, bench RED). Guard 17 judges both ways: copied and read by nobody, read and not copied = RED.
COPIES_RACINE='hypr*.lua hypr*.conf mpv*.conf qt6ct*.conf *.ini *.css paquets.txt emojis-*.txt *.list *.xml *.svg gtk3.sh poser-bureau.sh fond.sh fond-livre.jpg'
COPIES_AUTRES='tests/donnees/fond-anime.gif tests/donnees/phrase-dictee.wav tests/donnees/faux-ia.py tests/donnees/paquets-essai.txt coquille/outils/lieux.sh coquille/depot-local.sh outils/coquille-depot.asc tests/vm/initcpio-si-change.sh'
# Never copied, but they decide what is placed (this script, the installer played in the VM, the pacman block).
COPIES_LOGIQUE='vm_copier_theme.sh vm_theme.sh outils/depot-paquets.sh'
set -f
if [ "${1:-}" = empreinte ]; then   # empreinte <tree>: md5 of the files above as in the git tree
  g() { git -C "$ici" -c safe.directory='*' "$@"; }
  { g ls-tree "$2" | while read -r _m _t _h _n; do
      [ "$_t" = blob ] || continue
      for _p in $COPIES_RACINE; do case "$_n" in $_p) echo "$_h $_n"; break;; esac; done
    done
    g ls-tree -r "$2" -- $COPIES_AUTRES $COPIES_LOGIQUE; } | md5sum | cut -c1-32
  exit 0
fi
set +f
o="-F $VM_SSH_CONF"
# Coquille: the SIGNED REPOSITORY (D:, outils/depot-paquets.sh publier), checked here BEFORE the copy, installed by vm_theme.sh
# as on the installed system. REAL files only (`tar -h` follows a link like scp did; repo-add's links are remade by
# depot-local.sh); pacman block written by `depot-paquets.sh conf` (only writer), lieux.sh (COPIES_AUTRES) for the same
# paths as the installed system. 🛑 EVERY package, as on D: (27/12/2026: `coquille-*` alone; the tools published by
# themselves changed the database and brought no package the VM could see: copy never refreshed, route 58 red). Guard 83.
# 🛑 `verifier signatures`: the bench VM runs the TREE's program and packaging, never the package's code; freshness is
#    the real installation's (depot-paquets.sh verifier, guard 74). A refusal is a `ROUGE: ` line (detacher.sh etat
#    relays it: 17/12, an « ERROR: » line left the bureau step red without a cause).
v=$(sh "$ici/outils/depot-paquets.sh" verifier signatures) || { echo "ROUGE: coquille repository: $(echo "$v" | tail -1)"; exit 1; }
c=$(mktemp -d); sh "$ici/outils/depot-paquets.sh" conf > "$c/depot.conf"
# ⚡ ONE SSH connection (06/12/2026): ssh + 3 scp = 4 password handshakes, 2.4 s of the « bureau » step (5.7 s for a
# 5 s budget). Three tar archives in ONE stream, read by `tar -i` (zero blocks between archives ignored): the desktop
# files flat in /tmp/theme (as scp put them), the repository in depot/, the pacman block as depot.conf. A local
# tar that fails is NAMED (mark file), never hidden behind the remote tar's code.
{ (cd "$src" && tar -chf - --transform 's,.*/,,' $COPIES_RACINE $COPIES_AUTRES) || : > "$c/ko"
  (cd "$DEPOT_PAQUETS" && tar -chf - --transform 's,^,depot/,' coquille.db.tar.zst* coquille.files.tar.zst* ./*.pkg.tar.zst*) || : > "$c/ko"
  tar -chf - -C "$c" depot.conf; } \
  | sshpass -p arch ssh $o arch-apercu 'rm -rf /tmp/theme && mkdir -p /tmp/theme && tar -xif - -C /tmp/theme'
e=$?; [ -e "$c/ko" ] && e=9; rm -rf "$c"
[ "$e" = 0 ] || { echo "ERROR: copy to the VM (code $e; 9 = a local file or the repository unreadable, 255 = SSH)"; exit 1; }
echo "copy: 0"
echo "repository: $(echo "$v" | sed -n 1p)"
