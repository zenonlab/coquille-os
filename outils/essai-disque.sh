#!/bin/sh
# TRIAL of the installer (goal of 01/12, step 5): a FAKE disk in memory, never on the SSD.
# Usage (root, Arch de WSL) : sh outils/essai-disque.sh creer | preuve | banc | demarrer | connecter | detruire
#   (order: creer, installer.sh --essai, preuve, demarrer, read « PREUVE » in /dev/shm/essai-serie.log, detruire)
#   demarrer [ms]: ms = factory Microsoft keys (real PC), otherwise Setup Mode.
#   creer    : SPARSE image of 110 GiB in /dev/shm (only the written blocks cost RAM), GPT with a 1 GiB
#              « Data » partition at the start (Windows' simulated E:, which the installer MUST NOT touch), then the rest
#              FREE at the end; exposed as /dev/loopN. Shows the device.
#   detruire : detaches and erases the image.
# Then: CONFIRMER=essai MOTDEPASSE=x sh outils/installer.sh /dev/loopN alice --essai
set -eu
. "$(cd "$(dirname "$0")" && pwd)/../coquille/outils/lieux.sh"   # lancer_par_porte (the trial VM is a heavy job)
# ESSAI_DISQUE=/dev/sdX: preuve and demarrer on a PLUGGED disk (fake PC of the universal launcher: VHDX exposed by
# `wsl --mount --bare`), instead of the image in memory. creer and detruire refuse a plugged disk.
img=${ESSAI_DISQUE:-/dev/shm/essai-disque.img}
case ${1:-} in creer|detruire) [ -b "$img" ] && { echo "REFUSED: $1 on a plugged disk ($img)"; exit 2; } ;; esac
# « Arch » partition of the trial disk (image in memory or plugged disk).
partition_arch() {
  if [ -b "$img" ]; then dev=$img; else dev=$(losetup -j "$img" -O NAME -n | head -1); fi
  sh "$(cd "$(dirname "$0")" && pwd)/disque-gpt.sh" partitions "$dev" | awk -F'\t' '$2=="Arch"{print $1}'
}
# Transient service placed in @ (preuve, banc). 🛑 Output written ON THE SERIAL PORT itself (TTYPath), never on « the
# console »: a full installation (launcher) does not have console=ttyS0 on the kernel, the 2nd phase was lost (02/12).
# <type>: oneshot (preuve: startup waits for its end) or exec (banc: it WAITS for the graphical session, which starts after
# multi-user.target; as oneshot, greetd would wait for the bench and the bench for the session).
service_serie() {  # <root> <name> <command> <awaited unit> <type>
  printf '%s\n' '[Unit]' "After=network-online.target $4" 'Wants=network-online.target' '[Service]' "Type=$5" \
    "ExecStart=$3" 'StandardOutput=tty' 'StandardError=tty' 'TTYPath=/dev/ttyS0' 'TTYVHangup=no' '[Install]' 'WantedBy=multi-user.target' \
    > "$1/etc/systemd/system/$2.service"
  ln -sf "/etc/systemd/system/$2.service" "$1/etc/systemd/system/multi-user.target.wants/$2.service"
}
case ${1:-} in
  creer)
    [ -e "$img" ] && { echo "REFUSED: $img already exists (sh $0 detruire)"; exit 2; }
    truncate -s 110G "$img"
    sgdisk -n 1:2048:+1G -t 1:0700 -c 1:Data "$img" >/dev/null
    dev=$(losetup -fP --show "$img")
    mkfs.fat -F 32 -n DATA "${dev}p1" >/dev/null
    echo "$dev" ;;
  preuve)
    # Places essai-preuve.sh + its service in @ of the installed image (never in installer.sh: the real system has no bench).
    p=$(partition_arch)
    m=/mnt/essai-preuve; mkdir -p "$m"; mount -o subvol=@ "$p" "$m"
    install -m 755 "$(dirname "$0")/essai-preuve.sh" "$m/usr/local/bin/essai-preuve"
    # 4 versions of a witness package (pacman format: .PKGINFO + files, zstd), for the « kept versions » net.
    mkdir -p "$m/usr/local/share/essai"
    for n in 1 2 3 4; do
      t=$(mktemp -d); mkdir -p "$t/usr/share/essai-version"; echo "$n" > "$t/usr/share/essai-version/version"
      printf 'pkgname = essai-version\npkgbase = essai-version\npkgver = %s-1\npkgdesc = witness\narch = any\nsize = 2\n' "$n" > "$t/.PKGINFO"
      (cd "$t" && bsdtar -cf - .PKGINFO usr | zstd -q > "$m/usr/local/share/essai/essai-version-$n-1-any.pkg.tar.zst")
      rm -rf "$t"
    done
    service_serie "$m" essai-preuve /usr/local/bin/essai-preuve snapperd.service oneshot
    umount "$m"; echo "proof placed" ;;
  banc)
    # OS PARITY (a-faire, 03/12): places essai-banc.sh + its service in @, and the repository (git bundle of HEAD) in the
    # user's folder (@home). Usage: ESSAI_DISQUE=/dev/sdX sh $0 banc <user>, then demarrer.
    u=${2:?utilisateur}; p=$(partition_arch); m=/mnt/essai-preuve; r=$(cd "$(dirname "$0")/.." && pwd); mkdir -p "$m"
    mount -o subvol=@ "$p" "$m"
    # 🛑 FRESH PACKAGE (17/12/2026: chain pass 3 judged r775 while r780 carried its fixes; 16/12: r678 four days
    #    old): the fake PC takes the newest SIGNED package the way the installed PC does. Repository checked against
    #    this tree (stale = refusal), copied into the target's local copy by its single writer (depot-local.sh),
    #    installed by the target's pacman (its hooks remake the initramfs), GRUB's signatures redone (grub-signer.path
    #    never fires in a chroot), version read back. Guard 92.
    sh "$r/outils/depot-paquets.sh" verifier >/dev/null || { umount "$m"; echo "banc: repository refused (sh outils/depot-paquets.sh verifier)"; exit 1; }
    sh "$r/coquille/depot-local.sh" "$DEPOT_PAQUETS" "$m$DEPOT_LOCAL" >/dev/null
    arch-chroot "$m" pacman -Sy --noconfirm --needed coquille zenonlab-outils >/dev/null || { umount "$m"; echo "banc: the target's pacman could not install the newest coquille and tools"; exit 1; }
    arch-chroot "$m" grub-signer >/dev/null || { umount "$m"; echo "banc: GRUB's signer failed in the target"; exit 1; }
    echo "banc: coquille $(arch-chroot "$m" pacman -Q coquille | awk '{print $2}') in the target"
    install -m 755 "$r/outils/essai-banc.sh" "$m/usr/local/bin/essai-banc"
    service_serie "$m" essai-banc "/usr/local/bin/essai-banc $u" "" exec
    # 🛑 TRIAL disk only: the whole journal copied onto the serial console (journald.conf doc: ForwardToConsole,
    #    TTYPath, MaxLevelConsole). The snapshot=on layer keeps nothing after shutdown: without it, a failed startup is
    #    MUTE (paid on 03/12: welcome screen, no line, undecidable cause).
    mkdir -p "$m/etc/systemd/journald.conf.d"
    printf '[Journal]\nForwardToConsole=yes\nTTYPath=/dev/ttyS0\nMaxLevelConsole=info\n' > "$m/etc/systemd/journald.conf.d/essai-serie.conf"
    # The welcome screen's keyboard layout, READ on the installed system (never written here): `connecter` turns each
    # character into the physical key of THAT layout (12/12: QEMU keys are positions, a US "1" typed "&" on AZERTY).
    disposition=$(sed -n 's/^XKBLAYOUT=//p' "$m/etc/vconsole.conf" | cut -d, -f1)   # the file accueil.lua reads (pc.lua)
    [ -n "$disposition" ] || { umount "$m"; echo "banc: no XKBLAYOUT in the target's /etc/vconsole.conf"; exit 1; }
    echo "$disposition" > /dev/shm/essai-clavier
    # 🛑 NEVER a session written here (greetd `initial_session`, a command chosen by the bench): the session is opened
    #    by the REAL welcome screen, which picks it as on the operator's PC, with keys typed by `connecter` (QEMU
    #    monitor). Paid on 12/12: the fake PC wrote `start-hyprland` itself, stayed green, and the real PC died on
    #    the session the welcome screen picked (uwsm, absent). Guard 92.
    umount "$m"; mount -o subvol=@home "$p" "$m"
    git -C "$r" bundle create -q "$m/$u/arch-config.bundle" HEAD
    chown --reference="$m/$u" "$m/$u/arch-config.bundle"; umount "$m"; echo "bench placed (HEAD $(git -C "$r" rev-parse --short HEAD))" ;;
  retour)
    # NEXT-BOOT TRIAL proven on the fake PC (a-faire, 14/12), AFTER `banc`: snapshot 999 of @ carries the bench and the
    # mark `essai-attendu`; then @ alone gets a witness file and the trial `999 0` (as maj-auto.sh arms it, boots
    # exhausted). At `demarrer`, the initramfs hook must swap @ for snapshot 999 before mounting: essai-banc.sh then
    # judges « witness absent + the hook's line in this boot's journal ». The serial layer (snapshot=on) keeps nothing.
    p=$(partition_arch); m=/mnt/essai-preuve; mkdir -p "$m"; mount -o subvolid=5 "$p" "$m"
    [ -d "$m/@snapshots" ] || { umount "$m"; echo "retour: no @snapshots on $p (installer's layout expected)"; exit 1; }
    mkdir -p "$m/@/var/lib/coquille" "$m/@snapshots/999"
    # REPLAYABLE (17/12/2026: a 2nd chain died on « Could not create subvolume: File exists »): the snapshot of an
    # earlier trial is throwaway, deleted before the new one. Guard 92.
    # 🛑 RECURSIVE and FAIL-CLOSED (17/12/2026, measured `btrfs subvolume list -o`: 999/snapshot held a nested `@`): a
    # delete that failed went on, and `snapshot` into the existing folder made the new one INSIDE the old; every later
    # delete then died on « Directory not empty ». `-R` (btrfs-progs 6.12+) takes the nested ones; still there = stop.
    [ -d "$m/@snapshots/999/snapshot" ] && btrfs subvolume delete -R "$m/@snapshots/999/snapshot" >/dev/null
    [ -e "$m/@snapshots/999/snapshot" ] && { umount "$m"; echo "retour: snapshot 999 could not be deleted"; exit 1; }
    # 🛑 An earlier trial that did NOT return left its witness and its `essai` in @ (17/12/2026, pass 4: pass 3 failed,
    #    both went INTO the new snapshot 999, the trial returned and the bench still found a witness: red). Removed first.
    rm -f "$m/@/var/lib/coquille/temoin-apres-maj" "$m/@/var/lib/coquille/essai"
    echo 999 > "$m/@/var/lib/coquille/essai-attendu"
    btrfs subvolume snapshot "$m/@" "$m/@snapshots/999/snapshot" >/dev/null
    rm -f "$m/@/var/lib/coquille/essai-attendu"
    echo "written after the snapshot: must be gone once the trial returned" > "$m/@/var/lib/coquille/temoin-apres-maj"
    echo "999 0" > "$m/@/var/lib/coquille/essai"
    umount "$m"; echo "next-boot trial armed (snapshot 999, 0 boot left)" ;;
  demarrer)
    # UEFI VM (OVMF, like the PC), detached: the serial console goes into /dev/shm/essai-serie.log, read by the host.
    # 🛑 An earlier trial VM is stopped FIRST (17/12/2026, chain pass 5: « essai-vm.service was already loaded », the
    #    whole chain lost). Its scope dies with it (BindsTo). Guard 92.
    systemctl stop essai-vm.service 2>/dev/null || true; systemctl reset-failed essai-vm.service 2>/dev/null || true
    for d in $(losetup -j "$img" -O NAME -n); do losetup -d "$d"; done
    # Firmware WITH Secure Boot (like the PC), empty variables = Setup Mode: the proof enrols then restarts enforced.
    # `demarrer ms` = FACTORY MICROSOFT KEYS, Secure Boot enforced, NO Setup Mode (the operator's PC as it is, 02/12):
    #   variables made by virt-fw-vars (PyPI package virt-firmware, venv /opt/virt-fw), db = all the Microsoft
    #   authorities (measured on the PC: UEFI CA 2011 and 2023). Screen driven at the monitor (/dev/shm/essai-moniteur.sock:
    #   sendkey, screendump), like the operator at the keyboard: it is the proof of the MokManager screen.
    if [ "${2:-}" = ms ]; then
      [ -x /opt/virt-fw/bin/virt-fw-vars ] || { python -m venv /opt/virt-fw && /opt/virt-fw/bin/pip install -q virt-firmware; }
      # `demarrer ms <folder>`: the fake PC's key staged by installer-linux.ps1 as FILES (MokNew.bin, MokAuth.bin, never
      # the host's firmware: guard 142) goes into THIS VM's variables, the way prouver-mok.sh does: MokManager then opens.
      mok=""
      if [ -n "${3:-}" ]; then
        [ -s "$3/MokNew.bin" ] && [ -s "$3/MokAuth.bin" ] || { echo "REFUSED: no MokNew.bin/MokAuth.bin in $3"; exit 2; }
        hex() { od -An -v -tx1 "$1" | tr -d ' \n'; }
        printf '{"version":2,"variables":[{"name":"MokNew","guid":"605dab50-e046-4300-abb6-3dd810dd8b23","attr":7,"data":"%s"},{"name":"MokAuth","guid":"605dab50-e046-4300-abb6-3dd810dd8b23","attr":7,"data":"%s"}]}\n' \
          "$(hex "$3/MokNew.bin")" "$(hex "$3/MokAuth.bin")" > /dev/shm/essai-mok.json
        mok="--set-json /dev/shm/essai-mok.json"
      fi
      # shellcheck disable=SC2086 # $mok = zero or two words, on purpose
      /opt/virt-fw/bin/virt-fw-vars -i /usr/share/edk2/x64/OVMF_VARS.4m.fd -o /dev/shm/essai-vars.fd \
        --enroll-microsoft --microsoft-db all --microsoft-kek all --sb $mok >/dev/null 2>&1 \
        || { echo "REFUSED: virt-fw-vars refused the variables"; exit 2; }
    else cp /usr/share/edk2/x64/OVMF_VARS.4m.fd /dev/shm/essai-vars.fd; fi
    : > /dev/shm/essai-serie.log; rm -f /dev/shm/essai-moniteur.sock
    # 🛑 NEVER `-rtc base=localtime`: the UTC clock read as local time (clock shared with Windows) puts the VM
    #    1 h late, which PROVES that GRUB's GPG signer keeps a wrong clock (defect found this way on 02/12).
    # 🛑 QEMU in ITS OWN unit (systemd scope), never a child of the caller: started from a transient service, it
    #    died with it (seen on 02/12: VM killed at the end of the trial unit, empty serial journal). Same rule as arch-apercu.
    # 🛑 PLUGGED disk (the launcher's fake PC, file on the SSD): the VM's writes go into a layer in MEMORY
    #    (snapshot=on + TMPDIR=/dev/shm, QEMU doc), never onto the SSD (operator, 02/12: write only if unavoidable).
    calque=""; tmp_calque=""; if [ -b "$img" ]; then calque=",snapshot=on"; tmp_calque=TMPDIR=/dev/shm; fi
    # 🛑 Processors = those of the HOST (`nproc`), never a written number: the fake PC judges the bench's time ceilings
    #    like the real PC (03/12: -smp 2 against 8 parallel checks, 90-copies 12.7 s, false red). Zero memory cost.
    # 🛑 MEMORY DOOR (07/12/2026): started by lancer_par_porte (lieux.sh), counted with every build and AI; place =
    #    -m 2048 + QEMU (same as the bench VM). QEMU stays in the FOREGROUND of its unit (never -daemonize: admit would
    #    give the room back at once). TMPDIR passed by `env` (the unit and wsl.exe carry no environment).
    #    The door counts the same processors QEMU gets: both asked of the OS (`nproc`), never a number.
    # It NEEDS the fake PC disk's lease (essai-faux-pc.ps1): never released for this VM (lieux.sh PORTE_BESOIN).
    PORTE_BESOIN="fake PC disk" lancer_par_porte essai-vm "trial VM" 2600 "$(nproc)" env $tmp_calque \
    qemu-system-x86_64 -enable-kvm -m 2048 -smp "$(nproc)" -display none \
      -machine q35,smm=on -global driver=cfi.pflash01,property=secure,value=on \
      -drive if=pflash,format=raw,readonly=on,file=/usr/share/edk2/x64/OVMF_CODE.secboot.4m.fd \
      -drive if=pflash,format=raw,file=/dev/shm/essai-vars.fd \
      -drive file="$img",format=raw,if=virtio$calque -nic user,model=virtio-net-pci \
      -serial file:/dev/shm/essai-serie.log -pidfile /dev/shm/essai-qemu.pid \
      -monitor unix:/dev/shm/essai-moniteur.sock,server,nowait -qmp unix:/dev/shm/essai-qmp.sock,server=on,wait=off
    echo "trial VM started (journal: /dev/shm/essai-serie.log)" ;;
  mok)
    # Walks MokManager of the fake PC right after `demarrer ms <folder>` IN THE SAME CALL CHAIN (its countdown lasts 10 s),
    # password on stdin (the one mok-depuis-windows.ps1 got). Each screen waits 60 s, counted from QEMU alive.
    # 🛑 The state is ASKED to its authority, never guessed by a delay (17/12/2026: a fixed 300 s said « QEMU not alive »
    # while the memory door was only WAITING for the bench's VM to give its room back; the request then started a VM
    # nobody walked). Unit alive without QEMU = the door waits: said ONCE with who holds the memory, then waited for.
    # Unit gone without QEMU = refused with the unit's own last lines. Screens and walk: outils/mok-ecrans.sh only.
    IFS= read -r mok_mdp || true; [ -n "${mok_mdp:-}" ] || { echo "mok: password expected on stdin"; exit 1; }
    . "$(dirname "$0")/mok-ecrans.sh"
    mok_dit=
    until [ -s /dev/shm/essai-qemu.pid ] && kill -0 "$(cat /dev/shm/essai-qemu.pid)" 2>/dev/null; do
      systemctl is-active -q essai-vm.service || { echo "MOK ROUGE: trial VM unit ended without QEMU: $(journalctl -u essai-vm.service -n 4 -o cat --no-pager | tr '\n' ' ')"; exit 1; }
      [ -n "$mok_dit" ] || { echo "mok: the memory door is waiting for room for the trial VM; held now: $("$(porte_memoire)" status 2>&1 | head -4 | tr '\n' ' ')"; mok_dit=1; }
      sleep 0.5; done
    echo 0 > /dev/shm/essai-mok-lu; n=1
    while [ "$n" -le "$MOK_ECRANS" ]; do
      mok_repondre "$n" /dev/shm/essai-serie.log /dev/shm/essai-moniteur.sock /dev/shm/essai-mok-lu 60 || { echo "MOK ROUGE: screen $n « $mok_texte » never shown"; exit 1; }
      n=$((n + 1))
    done
    rm -f /dev/shm/essai-mok-lu; echo "MOK walked: rebooting into Linux" ;;
  connecter)
    # Logs in THROUGH THE REAL WELCOME SCREEN like the operator at the keyboard: waits for essai-banc.sh's line
    # « BANC-OS greeter ready » on the serial console, then types the password read on STANDARD INPUT (never an
    # argument: readable in `ps`) and Enter, as keyboard events (QMP `input-send-event`, QEMU doc). The password field
    # has the focus when the screen opens (FieldPwd `init => { self.focus(); }`). Usage: printf '%s' "$mdp" | sh $0 connecter
    IFS= read -r mdp || [ -n "$mdp" ]
    case $mdp in ''|*[!a-z0-9]*) echo "REFUSED: trial password must be lowercase letters and digits (one key each)"; exit 2 ;; esac
    until grep -aq 'BANC-OS greeter ready\|BANC-OS ROUGE welcome screen' /dev/shm/essai-serie.log 2>/dev/null; do
      [ -S /dev/shm/essai-qmp.sock ] || { echo "connecter: the trial VM is gone (no QMP socket)"; exit 1; }
      sleep 2
    done
    grep -aq 'BANC-OS greeter ready' /dev/shm/essai-serie.log || { echo "connecter: welcome screen never shown"; exit 1; }
    # 🛑 A QEMU key is a POSITION, never a character: each character becomes the key (+ Shift) that types it in the
    #    welcome screen's own layout (/dev/shm/essai-clavier, read on the target by `banc`), asked to libxkbcommon
    #    (`xkbcli how-to-type`, XKB keycode = evdev + 8 = PC set-1 scancode + 8 = QEMU key "number" + 8). 12/12:
    #    digits sent as US keys typed the AZERTY symbols of those keys, AUTH_ERR.
    # 🛑 NEVER a burst of monitor `sendkey`: each key goes through QEMU's DELAYED input queue (hold time), whose
    #    length is capped, keys beyond are dropped (12/12: 12 keys + Enter on one connection = 11 typed, Enter lost).
    #    `input-send-event` delivers its events at once, in order. 🛑 ONE event per command (press, then release),
    #    paced: the guest's PS/2 queue holds 16 bytes and nothing tells when the guest has read it (12/12: 11 keys +
    #    Enter in one command = 6 typed, no Enter).
    clavier=$(cat /dev/shm/essai-clavier 2>/dev/null); [ -n "$clavier" ] || { echo "connecter: no layout (/dev/shm/essai-clavier): run banc first"; exit 1; }
    evenements=$(printf '%s\n' "$mdp" | fold -w1 | while IFS= read -r c; do  # \n: read skips an unterminated last line (12/12: last key never typed)
      xkbcli how-to-type --layout "$clavier" "$c" | awk '/^=== Direct/ { d = 1; next } /^===/ { d = 0 }
        d && $1 ~ /^[0-9]+$/ { m = $0; sub(/.*\[ */, "", m); sub(/ *\].*/, "", m)
          if (m != "" && m != "Shift") next
          k = "{\"type\":\"key\",\"data\":{\"down\":%s,\"key\":{\"type\":\"number\",\"data\":" ($1 - 8) "}}}\n"
          s = "{\"type\":\"key\",\"data\":{\"down\":%s,\"key\":{\"type\":\"qcode\",\"data\":\"shift\"}}}\n"
          if (m == "Shift") printf s k k s, "true", "true", "false", "false"
          else printf k k, "true", "false"
          ok = 1; exit }
        END { if (!ok) print "NONE" }'
    done)
    case $evenements in *NONE*) echo "connecter: a character has no plain or Shift key in layout $clavier"; exit 2 ;; esac
    ret='{"type":"key","data":{"down":%s,"key":{"type":"qcode","data":"ret"}}}\n'
    evenements=$(printf "%s\n$ret$ret" "$evenements" true false)
    n=$(printf '%s\n' "$evenements" | grep -c .)
    r=$({ echo '{"execute":"qmp_capabilities"}'
      printf '%s\n' "$evenements" | while IFS= read -r e; do
        printf '{"execute":"input-send-event","arguments":{"events":[%s]}}\n' "$e"
        sleep 0.05  # DECLARED time: a key is held/released at a typist's pace; the guest's 16-byte PS/2 queue gives no event when read
      done
      echo '{"execute":"query-status"}'; } | timeout 9 nc -NU /dev/shm/essai-qmp.sock | grep -c '"return"')
    [ "$r" -ge $((n + 1)) ] || { echo "connecter: QEMU did not accept the key events (QMP replies: $r of $((n + 1)))"; exit 1; }
    echo "connecter: password typed into the welcome screen (${#mdp} keys in layout $clavier + Enter)" ;;
  detruire)
    [ -f /dev/shm/essai-qemu.pid ] && kill "$(cat /dev/shm/essai-qemu.pid)" 2>/dev/null; rm -f /dev/shm/essai-qemu.pid /dev/shm/essai-vars.fd
    for d in $(losetup -j "$img" -O NAME -n 2>/dev/null); do umount -R /mnt/arch-installation 2>/dev/null || true; losetup -d "$d"; done
    rm -f "$img"; echo "trial destroyed" ;;
  *) echo "usage: sh $0 creer|preuve|banc|demarrer|connecter|detruire"; exit 2 ;;
esac
