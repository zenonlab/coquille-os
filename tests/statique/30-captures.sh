# VM captures: ONE door, vm_capture.sh, which crops to the window and erases the full screen (the operator's
# wallpaper, confidential). Any other capture (screendump at the QEMU monitor) is refused.
# couvre: tout
# sabotage: the key's trial on an image nobody checked ; the window's trial on a real disk ; the owner's pictures in sight of the rehearsal ; a script that asks for a screendump outside the door ; a door that no longer erases the full screen; a crop without scale ; a preparation outside the lock; a capture of Réglages > Fond
. "$(dirname "$0")/commun.sh"
porte="$racine/vm_capture.sh"
hors() {   # hors <root>: files (outside the door) that ask for a screendump, comments excluded
  grep -rlE '^[^#]*screendump' "$1" --include=*.sh --include=*.py --include=*.ps1 2>/dev/null | grep -v '/vm_capture\.sh$' | grep -v '/tests/statique/30-captures\.sh$'
}
efface() { grep -q '^[^#]*trap .rm -f "\$ecran"' "$1" && grep -q '^[^#]*-crop' "$1"; }
# The install key's trial pictures ANOTHER PC: a virtual one started on the image cle-usb.sh made, whose tree is the public
# one (guard 202 plays it: no private file on it), so none of the operator's pictures can be on its screen. Held by a FACT:
# essai.sh refuses any image but that one BEFORE it starts the PC. Without that refusal, essai.py is red like any other.
# The window's session (essayer-session.sh) starts from that same image, and its replication copies no picture (guard 66).
publique() { avant "$1" 'sha256sum --status -c coquille[.]iso[.]sha256' 'lancer_par_porte essai-(cle|session) ' && appelle "$1" '"[$]d/qmp" "[$]photos"'; }
# The window's trial pictures the FAKE PC up to its login screen: no session is opened, so no wallpaper of anyone is drawn.
# Held by two facts: a real disk is refused before anything starts, and the laid service turns the PC off at the login.
factice() { avant "$1" "File Backed Virtual.*exit 2|File Backed Virtual'[)]" 'screendump' && avant "$1" '= Invoke-CoteLinux lay' '= Open-Fenetre' && avant "$2" 'pgrep -u greeter Hyprland' '^systemctl poweroff'; }
h=$(hors "$racine"); publique "$racine/outils/cle-usb/essai.sh" && publique "$racine/outils/essayer-session.sh" && h=$(echo "$h" | grep -v '/outils/cle-usb/essai[.]py$')
factice "$racine/outils/essai-fenetre.ps1" "$racine/outils/essai-fenetre.sh" && h=$(echo "$h" | grep -v '/outils/essai-fenetre[.]ps1$')
t=$(mktemp); grep -v 'File Backed Virtual' "$racine/outils/essai-fenetre.ps1" > "$t"
factice "$t" "$racine/outils/essai-fenetre.sh" && ko "captures guard BLIND: the window's trial on a real disk"; rm -f "$t"
# The rehearsal pictures the OWNER'S desktop: held by two facts, his pictures are taken out of sight before the login screen, and
# the inside stops before the first screen if they are not.
cachee() { appelle "$1" 'Before=greetd[.]service.*ExecStartPre=/bin/sh /run/repetition[.]sh hide' && avant "$2" 'fond-livre[.]jpg [|][|] .*poweroff|= fond-livre[.]jpg .*poweroff' 'photo login'; }
p=$racine/outils/repetition.ps1; q=$racine/outils/repetition-dedans.sh
cachee "$p" "$q" && h=$(echo "$h" | grep -v '/outils/repetition[.]ps1$')
t=$(mktemp); sed 's#^ExecStartPre=.*##; s#ExecStartPre=/bin/sh /run/repetition.sh hide##' "$p" > "$t"; cachee "$t" "$q" && ko "captures guard BLIND: the owner's pictures left in sight"
sed '/= fond-livre[.]jpg/d' "$q" > "$t"; cachee "$p" "$t" && ko "captures guard BLIND: a screen taken without checking"; rm -f "$t"
for x in cle-usb/essai.sh essayer-session.sh; do
  t=$(mktemp); grep -v 'sha256sum --status' "$racine/outils/$x" > "$t"
  publique "$t" && ko "captures guard BLIND: $x on an image nobody checked"; rm -f "$t"
done
[ -z "$h" ] && ok "captures: one single door (vm_capture.sh)" || ko "captures outside vm_capture.sh: $h"
efface "$porte" && ok "captures: full screen cropped then erased" || ko "vm_capture.sh no longer erases the full screen"
t=$(mktemp -d); mkdir -p "$t/tests"; printf 'printf "screendump /tmp/x.png\\n" | nc -U m\n' > "$t/tests/bis.sh"
sed '/^ecran=/s/trap .*//' "$porte" > "$t/vm_capture.sh"
[ -n "$(hors "$t")" ] && ! efface "$t/vm_capture.sh" && ok "captures guard seen red on two sabotages" || ko "captures guard BLIND"
rm -rf "$t"
# Crop × the screen's scale (01/12: at 1.25, a band of the confidential wallpaper entered the capture).
echelle() { grep -q '^[^#]*scale:' "$1" && grep -q '^[^#]*\$1 \* s' "$1"; }
echelle "$porte" && ok "captures: crop at the screen's scale" || ko "vm_capture.sh crops without the screen's scale (confidential wallpaper in the capture)"
t=$(mktemp); sed 's/\$1 \* s/$1/' "$porte" > "$t"; echelle "$t" && ko "scale guard BLIND" || ok "scale guard seen red on its sabotage"; rm -f "$t"
# Preparation UNDER THE LOCK (05/12): prepared by vm_run.sh then captured apart, the background queue took the VM between
# the two and closed the window. `--preparer` MUST play after taking the lock and before the screendump.
sous_verrou() { awk '/^[^#]*flock -w 60 9/ { v = NR } /^[^#]*vm_ssh.sh" "\$\(cat "\$preparer"\)"/ { p = NR } /^[^#]*screendump/ { s = NR }
  END { exit !(v && p && s && v < p && p < s) }' "$1"; }
sous_verrou "$porte" && ok "captures: preparation played under the capture's lock" || ko "vm_capture.sh: --preparer outside the lock or missing"
t=$(mktemp); grep -v 'flock -w 60 9' "$porte" > "$t"; sous_verrou "$t" && ko "preparation guard BLIND" || ok "preparation guard seen red on its sabotage"; rm -f "$t"
# Réglages > Fond (thumbnails of the confidential wallpapers) refused BEFORE any VM (05/12: thumbnail seen in a proof).
fond() { grep -q '^[^#]*"${3:-}" = reglages \] && \[ "${4:-}" = fond \] && {.*exit 2' "$1"; }
fond "$porte" && ok "captures: Réglages > Fond refused (confidential thumbnails)" || ko "vm_capture.sh captures Réglages > Fond (thumbnails of the operator's wallpapers)"
t=$(mktemp); grep -v '= fond \]' "$porte" > "$t"; fond "$t" && ko "wallpaper guard BLIND" || ok "wallpaper guard seen red on its sabotage"; rm -f "$t"
exit $rouge
