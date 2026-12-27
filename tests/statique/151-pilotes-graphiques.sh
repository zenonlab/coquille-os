#!/bin/sh
# GRAPHICS DRIVERS CHOSEN BY THE KERNEL (14/12/2026, doc coquille-pilotes-graphiques.md): the installer reads the cards
# on Windows (cartes-modalias.ps1, WSL sees none), outils/pilotes-graphiques.sh asks the TARGET's `linux` kernel which
# module takes each card, installs a table line's packages, asks AGAIN and removes them when the new module refuses the
# card (nvidia-utils blacklists the in-kernel module: kept, they would leave the card with no driver, black screen).
# This check EXECUTES pilotes-graphiques.sh on a fake target with a fake modprobe and arch-chroot, and refuses:
# - packages kept for a card the new module does not take; packages removed that another card uses;
# - a call to pacman for a card whose in-kernel module has no table line; the linux-lts kernel asked instead of linux;
# - an installer chain that no longer carries the cards (ps1 ⇒ installer-trouver.sh ⇒ installer.sh ⇒ the script);
# - a Windows id converted to anything but the kernel's modalias form (pci-sysfs.c), run in Windows' PowerShell.
# couvre: outils/pilotes-graphiques.sh outils/pilotes-graphiques.txt outils/cartes-modalias.ps1 outils/installer.sh outils/installer-trouver.sh outils/installer-linux.ps1 coquille/outils/lieux.sh outils/profil-compositeur-tas-video.json
# sabotage: Vulkan and video decoding left out ; network used from the install key ; profile file not laid ; second answer skipped ; removal despite another card ; lts kernel asked ; installer without the call ; subsystem ids swapped
. "$(dirname "$0")/commun.sh"
. "$racine/coquille/outils/lieux.sh"
km=$(memo_cle "$racine/outils/pilotes-graphiques.sh" "$racine/outils/pilotes-graphiques.txt" "$racine/outils/cartes-modalias.ps1" \
  "$racine/outils/installer.sh" "$racine/outils/installer-trouver.sh" "$racine/outils/installer-linux.ps1" "$0")
if memo_lire pilotes-graphiques "$km" > /dev/null; then ok "graphics drivers chosen by the kernel (kept verdict)"; exit 0; fi
d=$(mktemp -d)
mkdir -p "$d/r/usr/lib/modules/9.0-lts" "$d/r/usr/lib/modules/9.1"
echo linux-lts > "$d/r/usr/lib/modules/9.0-lts/pkgbase"; echo linux > "$d/r/usr/lib/modules/9.1/pkgbase"
# Fake kernel: card `neuve` is taken by `nvidia` once the packages are in, `vieille` never, `autre` has its own module.
# Asked about another kernel than 9.1 (linux), it answers nothing: the script must refuse that silence, never guess.
cat > "$d/modprobe" <<EOF
#!/bin/sh
[ "\$4" = 9.1 ] || exit 1
case "\$6" in
  neuve) [ -e "$d/installe" ] && echo nvidia || echo nouveau ;;
  vieille) echo nouveau ;;
  autre) echo autre_module ;;
  accompagnee) echo module_accompagne ;;
esac
EOF
cat > "$d/chroot" <<EOF
#!/bin/sh
echo "\$*" >> "$d/journal"
case "\$3 \$*" in *vulkan*|*compagnon*) ;; -S*) touch "$d/installe" ;; -Rns*) rm -f "$d/installe" ;; esac
EOF
printf '#!/bin/sh\necho "$*" > "%s/cle"; touch "%s/installe"\n' "$d" "$d" > "$d/pacstrap"
chmod +x "$d/modprobe" "$d/chroot" "$d/pacstrap"
cp "$racine/outils/pilotes-graphiques.txt" "$racine/outils/profil-compositeur-tas-video.json" "$d/"
echo 'avec module_accompagne paquet-compagnon' >> "$d/pilotes-graphiques.txt"
profil="$d/r/etc/nvidia/nvidia-application-profiles-rc.d/50-limit-free-buffer-pool-in-wayland-compositors.json"
juger() {   # juger <script> : faults of the 4 cases, one per line
  cp "$1" "$d/pg.sh"
  essai() { rm -f "$d/installe" "$d/journal" "$profil"; o=$(MODPROBE="$d/modprobe" CHROOT="$d/chroot" sh "$d/pg.sh" "$d/r" "$@" 2>&1); }
  essai neuve
  { [ -e "$d/installe" ] && echo "$o" | grep -q "nvidia installed"; } || echo "modern card: driver not kept ($o)"
  [ "$({ sha256sum < "$profil"; } 2>/dev/null)" = "$(sha256sum < "$d/profil-compositeur-tas-video.json")" ] || echo "modern card kept: the compositor profile of the table not laid ($o)"
  # From the install key (CONF_PACMAN): pacstrap with that config, the target's own pacman never asked to download.
  rm -f "$d/cle"; export CONF_PACMAN=/key.conf PACSTRAP="$d/pacstrap"; essai neuve; unset CONF_PACMAN PACSTRAP
  { [ "$(cut -d' ' -f1-4 "$d/cle" 2>/dev/null)" = "-C /key.conf -c $d/r" ] && [ ! -e "$d/journal" ]; } || echo "from the key: the driver is not taken from its packages ($o)"
  essai vieille
  [ -e "$d/installe" ] && echo "old card: packages KEPT although the new module refuses it (black screen)"
  [ -e "$profil" ] && echo "old card: the profile of a module it refuses laid"
  grep -q -- "-Rns" "$d/journal" 2>/dev/null || [ ! -e "$d/installe" ] || echo "old card: never removed"
  essai autre
  [ -e "$d/journal" ] && echo "card with its own in-kernel module: pacman called ($(cat "$d/journal"))"
  echo "$o" | grep -q "in-kernel driver kept (autre_module" || echo "card with its own module: not said ($o)"
  essai accompagnee
  has "$(cat "$d/journal" 2>/dev/null)" 'pacman -S --needed --noconfirm paquet-compagnon' || echo "a card's companions (Vulkan, video) not installed ($o)"
  essai vieille
  has "$(tail -n 1 "$d/journal" 2>/dev/null)" 'vulkan-nouveau' || echo "old card: the companions are not those of the module kept in the end ($o)"
  essai neuve vieille
  { [ -e "$d/installe" ] && echo "$o" | grep -q "WITHOUT DRIVER"; } || echo "modern + old: the modern card's driver removed or the old one not said ($o)"
}
f=$(juger "$racine/outils/pilotes-graphiques.sh")
[ -z "$f" ] && ok "kernel asked twice: kept when it takes the card, removed when not, shared packages kept" || ko "pilotes-graphiques.sh: $(echo "$f" | tr '\n' ';')"
# Sabotages, each must be seen red.
s="$d/sab.sh"
sed 's/^  avec=.*/  avec=/' "$racine/outils/pilotes-graphiques.sh" > "$s"
[ -n "$(juger "$s")" ] && ok "seen red: Vulkan and video decoding left out" || ko "guard BLIND: companions left out"
# Every family the kernel can bind has its Vulkan: a card without one finds neither games nor local AI.
for f in amdgpu i915 xe nouveau; do
  grep -q "^avec $f .*vulkan" "$racine/outils/pilotes-graphiques.txt" || ko "pilotes-graphiques.txt: no Vulkan beside $f"
done
sed "/^       grep -E \"^fichier/,/^       done ;;/c\\       ;;" "$racine/outils/pilotes-graphiques.sh" > "$s"
[ -n "$(juger "$s")" ] && ok "seen red: profile file of the kept module not laid" || ko "guard BLIND: profile file not laid"
sed 's/^  case " $(prend "$carte") " in$/  case " $apres " in/' "$racine/outils/pilotes-graphiques.sh" > "$s"
[ -n "$(juger "$s")" ] && ok "seen red: second answer of the kernel skipped" || ko "guard BLIND: second answer skipped"
sed 's/^         \*" $apres "\*) echo "graphics $carte: WITHOUT DRIVER/         *" __never__ "*) echo "graphics $carte: WITHOUT DRIVER/' "$racine/outils/pilotes-graphiques.sh" > "$s"
[ -n "$(juger "$s")" ] && ok "seen red: packages removed although another card uses them" || ko "guard BLIND: removal despite another card"
sed 's/= linux \]/= linux-lts ]/' "$racine/outils/pilotes-graphiques.sh" > "$s"
[ -n "$(juger "$s")" ] && ok "seen red: the linux-lts kernel asked" || ko "guard BLIND: lts kernel asked"
sed 's/if \[ -n "${CONF_PACMAN:-}" \]/if false/' "$racine/outils/pilotes-graphiques.sh" > "$s"
[ -n "$(juger "$s")" ] && ok "seen red: network used from the install key" || ko "guard BLIND: network used from the install key"
# The chain carries the cards.
chaine() {   # chaine <installer.sh> <installer-trouver.sh> <installer-linux.ps1>
  appelle "$1" 'pilotes-graphiques[.]sh.*CARTES_MODALIAS' || echo "installer.sh does not call pilotes-graphiques.sh"
  awk '/^pacstrap /{p=NR} /^sh "\$ici\/pilotes-graphiques.sh"/{c=NR} END{exit !(p && c > p)}' "$1" || echo "pilotes-graphiques.sh not after pacstrap"
  grep -q 'CARTES_MODALIAS="${cartes#-}"' "$2" && grep -q 'cartes=${6:-}' "$2" || echo "installer-trouver.sh does not pass its 6th argument"
  grep -q '"$wwifi" "$cartes"' "$3" && appelle "$3" '[$]cartes *= *Get-CartesModalias' || echo "installer-linux.ps1 does not read or pass the cards"
}
c=$(chaine "$racine/outils/installer.sh" "$racine/outils/installer-trouver.sh" "$racine/outils/installer-linux.ps1")
[ -z "$c" ] && ok "cards carried from Windows to the target's kernel" || ko "chain: $(echo "$c" | tr '\n' ';')"
grep -v 'pilotes-graphiques.sh' "$racine/outils/installer.sh" > "$s"
[ -n "$(chaine "$s" "$racine/outils/installer-trouver.sh" "$racine/outils/installer-linux.ps1")" ] && ok "seen red: installer without the call" || ko "guard BLIND: installer without the call"
# Windows ids ⇒ the kernel's modalias, run in Windows' PowerShell. The code goes as ONE -EncodedCommand (UTF-16LE
# base64, PowerShell's documented form): no path to translate, and never `-Command -` (stdin is read line by line,
# a multi-line function never completes: empty output, exit 0, measured 14/12).
conv() {   # conv <ps1>: the conversion of a neutral card
  e=$({ cat "$1"; echo "ConvertTo-Modalias @('PCI\\VEN_1234&DEV_5678&SUBSYS_9ABC1234&REV_01') @('PCI\\VEN_1234&DEV_5678&REV_01','PCI\\CC_030000')"; } \
    | iconv -f UTF-8 -t UTF-16LE | base64 -w0)
  "$POWERSHELL" -NoProfile -NonInteractive -EncodedCommand "$e" 2>&1 | tr -d '\r' | grep '^pci:'
}
attendu='pci:v00001234d00005678sv00001234sd00009ABCbc03sc00i00'
# On the OS itself (ATELIER=natif) there is no PowerShell, and installer-linux.ps1 never runs there: said, not judged.
if [ -z "$POWERSHELL" ]; then ok "cartes-modalias.ps1 NOT RUN here (no Windows: unknown on this system)"; rm -rf "$d"; exit $rouge; fi
v=$(conv "$racine/outils/cartes-modalias.ps1")
[ "$v" = "$attendu" ] && ok "Windows ids converted to the kernel's modalias form" || ko "cartes-modalias.ps1 gave « $v », expected $attendu"
sed 's/\$sd = \$Matches\[3\]; \$sv = \$Matches\[4\]/$sd = $Matches[4]; $sv = $Matches[3]/' "$racine/outils/cartes-modalias.ps1" > "$d/sab.ps1"
[ "$(conv "$d/sab.ps1")" != "$attendu" ] && ok "seen red: subsystem ids swapped" || ko "guard BLIND: subsystem ids swapped"
rm -rf "$d"
[ "$rouge" = 0 ] && memo_garder pilotes-graphiques "$km" vert
exit $rouge
