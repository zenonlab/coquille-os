#!/bin/sh
# END-TO-END PROOF that the key staged from Windows is enrolled by the REAL MokManager (11/12/2026).
# Usage (root, Arch of WSL; each call < 10 s, replayable):
#   sh outils/prouver-mok.sh preparer [--sabotage]   test key + mok-depuis-windows.ps1 -Sortie (the REAL Windows code, password on the
#                                      pipe) + ESP with the pinned shim + factory Microsoft keys + MokNew/MokAuth, VM started
#   sh outils/prouver-mok.sh pas <n>    screen n (1-6) of MokManager, read on the serial console, answered at the keyboard
#                                      (sendkey); prints the step done, « WAIT » if the screen is not there yet
#   sh outils/prouver-mok.sh tout       the three in one call (bench step `mok`, tests/banc/assay/mok.sh)
#   sh outils/prouver-mok.sh verdict    VM stopped, MokList read in the firmware variables: « MOK PROOF OK » or ROUGE
# Why: the 1st real enrolment (operator, 11/12) must never be the first time this path runs (doc coquille-installateur-shim.md).
# 🛑 Same shim as the PC (url + sha256 READ in poser-shim.sh, never written twice), same Microsoft keys as `essai-disque.sh
#    demarrer ms`, same bytes as the real PC (mok-depuis-windows.ps1: only the cert source and the sink differ).
set -eu
r=$(cd "$(dirname "$0")/.." && pwd)
. "$r/coquille/outils/lieux.sh"
w=/dev/shm/mok-preuve; mdp=preuve   # test password, test key: nothing secret here
refus() { echo "ROUGE: $*"; exit 1; }
. "$r/outils/mok-ecrans.sh"; mok_mdp=$mdp   # the screens and their walk: ONE list, shared with the fake PC
case ${1:-} in
  preparer)
    [ -n "${POWERSHELL:-}" ] || refus "the proof runs the Windows script: Windows (WSL) only"
    url=$(sed -n 's/^url=//p' "$r/outils/poser-shim.sh"); sha=$(sed -n 's/^sha=//p' "$r/outils/poser-shim.sh")
    v=$(basename "$url" | sed 's/^shim-x64-\(.*\)\.x86_64\.rpm$/\1/'); d=/var/cache/shim/usr/lib/efi/shim/$v/EFI/fedora
    if [ ! -f "$d/shimx64.efi" ]; then
      mkdir -p /var/cache/shim; curl -sfL -o "/var/cache/shim/$(basename "$url")" "$url" || refus "shim download ($url)"
      echo "$sha  /var/cache/shim/$(basename "$url")" | sha256sum -c - >/dev/null || refus "unexpected shim sha256"
      (cd /var/cache/shim && bsdtar -xf "$(basename "$url")")
    fi
    [ -f /dev/shm/mok-preuve/qemu.pid ] && kill "$(cat "$w/qemu.pid")" 2>/dev/null || true
    rm -rf "$w"; mkdir -p "$w/m"
    openssl req -new -x509 -newkey rsa:2048 -nodes -days 30 -subj "/CN=MOK proof" -keyout "$w/cle.key" -outform DER -out "$w/cle.der" 2>/dev/null
    printf '%s\n' "$mdp" | "$POWERSHELL" -NoProfile -ExecutionPolicy Bypass -File "$(wslpath -w "$r/outils/mok-depuis-windows.ps1")" \
      -Certificat "$(wslpath -w "$w/cle.der")" -Sortie "$(wslpath -w "$w")" | tr -d '\r'
    [ -s "$w/MokNew.bin" ] && [ -s "$w/MokAuth.bin" ] || refus "mok-depuis-windows.ps1 wrote no MokNew.bin/MokAuth.bin"
    # `preparer --sabotage`: one byte of MokAuth flipped = a wrong password hash; the proof MUST end ROUGE (seen 11/12).
    [ "${2:-}" = --sabotage ] && printf "\\377" | dd of="$w/MokAuth.bin" bs=1 seek=0 conv=notrunc 2>/dev/null
    truncate -s 64M "$w/esp.img"; mkfs.fat -F 32 -n LINUXESP "$w/esp.img" >/dev/null
    mount -o loop "$w/esp.img" "$w/m"; mkdir -p "$w/m/EFI/BOOT"
    cp "$d/shimx64.efi" "$w/m/EFI/BOOT/BOOTX64.EFI"; cp "$d/mmx64.efi" "$w/m/EFI/BOOT/mmx64.efi"; umount "$w/m"
    hex() { od -An -v -tx1 "$1" | tr -d ' \n'; }
    printf '{"version":2,"variables":[{"name":"MokNew","guid":"605dab50-e046-4300-abb6-3dd810dd8b23","attr":7,"data":"%s"},{"name":"MokAuth","guid":"605dab50-e046-4300-abb6-3dd810dd8b23","attr":7,"data":"%s"}]}\n' \
      "$(hex "$w/MokNew.bin")" "$(hex "$w/MokAuth.bin")" > "$w/mok.json"
    [ -x /opt/virt-fw/bin/virt-fw-vars ] || refus "virt-fw-vars missing: sh outils/essai-disque.sh demarrer ms installs it"
    /opt/virt-fw/bin/virt-fw-vars -i /usr/share/edk2/x64/OVMF_VARS.4m.fd -o "$w/vars.fd" \
      --enroll-microsoft --microsoft-db all --microsoft-kek all --sb --set-json "$w/mok.json" >/dev/null 2>&1 || refus "virt-fw-vars refused the variables"
    : > "$w/serie.log"; echo 0 > "$w/lu"; echo 0 > "$w/etape"
    coeurs=2   # ONE number: QEMU's -smp and the cores the door counts
    lancer_par_porte essai-mok "MOK proof VM" 2600 "$coeurs" \
      qemu-system-x86_64 -enable-kvm -m 1024 -smp "$coeurs" -display none \
      -machine q35,smm=on -global driver=cfi.pflash01,property=secure,value=on \
      -drive if=pflash,format=raw,readonly=on,file=/usr/share/edk2/x64/OVMF_CODE.secboot.4m.fd \
      -drive if=pflash,format=raw,file="$w/vars.fd" -drive file="$w/esp.img",format=raw,if=virtio -nic none \
      -serial file:"$w/serie.log" -pidfile "$w/qemu.pid" -monitor unix:"$w/moniteur.sock",server,nowait
    echo "MOK proof VM started: sh outils/prouver-mok.sh pas 1 … pas 6, then verdict" ;;
  pas)
    [ -f "$w/etape" ] || refus "nothing prepared: sh outils/prouver-mok.sh preparer"
    # `pas <n>` names the step it expects to do: a replay never answers a screen twice, a lost step is said by name.
    [ "${2:-}" = $(($(cat "$w/etape") + 1)) ] || refus "pas ${2:-?} asked, next step is $(($(cat "$w/etape") + 1))"
    [ "$2" -le "$MOK_ECRANS" ] || refus "MokManager has $MOK_ECRANS screens"
    mok_repondre "$2" "$w/serie.log" "$w/moniteur.sock" "$w/lu" 8 || {
      echo "WAIT: screen of step $2 not seen yet (replay the same step)"; tail -c 300 "$w/serie.log" | tr -cd '[:print:]\n' | tail -3; exit 3; }
    echo "$2" > "$w/etape"
    [ "$2" = "$MOK_ECRANS" ] && echo "all screens answered: sh outils/prouver-mok.sh verdict" || true ;;
  verdict)
    [ -f "$w/qemu.pid" ] && { mok_moniteur "$w/moniteur.sock" quit 2>/dev/null || true; }
    [ "$(cat "$w/etape" 2>/dev/null)" = "$MOK_ECRANS" ] || refus "MokManager not walked to the end (step $(cat "$w/etape" 2>/dev/null || echo none))"
    /opt/virt-fw/bin/virt-fw-vars -i "$w/vars.fd" --output-json "$w/apres.json" >/dev/null 2>&1 || refus "variables unreadable"
    c=$(od -An -v -tx1 "$w/cle.der" | tr -d ' \n')
    python3 -c "import json,sys;v={x['name']:x['data'] for x in json.load(open('$w/apres.json'))['variables']};sys.exit(0 if '$c' in v.get('MokList','') and 'MokNew' not in v else 1)" \
      && { rm -rf "$w"; echo "MOK PROOF OK: the key staged by mok-depuis-windows.ps1 is in MokList, MokNew consumed (work folder erased)"; } \
      || refus "key NOT in MokList (or MokNew still there): MokManager refused the staged key" ;;
  tout)   # the whole proof in ONE call (the bench: no 10 s limit there); a screen still missing after its wait = ROUGE
    sh "$0" preparer || exit 1
    n=1; while [ "$n" -le "$MOK_ECRANS" ]; do sh "$0" pas $n || { sh "$0" verdict; exit 1; }; n=$((n + 1)); done   # verdict stops the VM and says ROUGE
    sh "$0" verdict ;;
  *) echo "usage: sh $0 preparer [--sabotage]|pas <n>|verdict|tout"; exit 2 ;;
esac
