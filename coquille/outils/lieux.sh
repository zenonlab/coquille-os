# PLACES OF THE WORKSHOP according to the system: the ONLY file that knows whether we run under Windows (WSL's Arch) or on the OS
# (native Linux). CLAUDE.md rule « OS knowledge in ONE module »; operator, 01/12/2026: « everything must work the same ».
# To be read by `. <path>/coquille/outils/lieux.sh`; defines:
#   PAQUETS  folder of the coquille's packages (3 kept by paquet.sh)
#            Windows: R: (RAM disk of the PC, /mnt/r); OS: ~/.cache/coquille/paquets (pacman also keeps the
#            installed packages in /var/cache/pacman/pkg: rollback does not depend on this folder).
# The repository root is NOT here: each script measures it from ITS place (`$0` of a file read by `.` is the one of
# the caller: measured on 01/12, a caller outside the repository gave the home folder).
# 🛑 Guard tests/statique/64-atelier-natif.sh: no /mnt/c, /mnt/r nor wslpath outside this file and the Windows relays.
#   DEPOT_PAQUETS  signed pacman repository of the coquille (outils/depot-paquets.sh), READ by the installed system: DURABLE
#            folder, never R: (emptied at shutdown: no more updates). Windows: D:\coquille-depot (durable
#            disk of the coquille, like compiler.ps1 -Bibliotheques); OS: the LOCAL COPY ($DEPOT_LOCAL, wheel group)
#            that pacman reads, refreshed from D: (read-only) only if D: is MORE RECENT (depot-local.sh):
#            a publication made under Linux never writes on the Windows disk.
#   cle_depot  (function, called only by depot-paquets.sh: under Windows it starts cmd.exe, ~0.1 s, never at
#            loading) folder of the repository's SECRET key = folder of the user's secrets, machine by machine.
#   ZONE_IMAGE  ext4 disk file carrying the workshop zone (outils/chantier.sh); EMPTY = tmpfs zone, on EVERY system.
#            🛑 NEVER on R: (operator, 06/12/2026: the PC crashed twice in 30 min, no swap): R: (RamDyn) never
#            gives back the RAM of a freed block, the image churned it up to 11.1 GB committed for 1.4 GB of
#            files, OUTSIDE any hard ceiling. A tmpfs inside WSL lives under .wslconfig `memory=` (hard ceiling
#            enforced by Hyper-V: at worst Linux kills the build, never the PC) and gives freed RAM back. Guard 12.
#   MONTAGE_PAQUETS  point where the INSTALLED system mounts D: read-only (installer.sh, fstab); DEPOT_NOM = name of the
#            repository folder on that disk. Same values everywhere: the bench VM mounts its copy at the same point.
#   ZONE  mount point of the workshop zone (chantier.sh, compiler.sh, vm_coquille.sh, carte.sh), SAME value
#            everywhere. 🛑 UNDER /run, NEVER /mnt (measured on 02/12/2026): under WSL, a `wsl -u root` shell and the systemd
#            units (bench) live in TWO mount namespaces; / is « private » there, /run « shared » in the same group.
#            Zone under /mnt = mounted ONCE PER NAMESPACE: the same ext4 mounted twice (loop0 systemd side, loop1
#            shell side, seen together) = certain corruption. Under /run: one mount, seen from both sides. Guard 84.
ZONE=/run/chantier-coquille
MONTAGE_PAQUETS=/mnt/disque-paquets
: "${DISQUES_WINDOWS:=/mnt/disques-windows}"   # Windows' volumes, read-only, by UUID (outils/disques-windows.sh)
# dossiers_confies: the folders of Windows that the PC running this virtual one lends it (outils/essayer-session.sh), by the
# name each one carries (windows-<x>); a real PC has none, and says nothing. Read in the kernel, never guessed.
: "${CONFIES:=/sys/bus/virtio/drivers/9pnet_virtio}"
dossiers_confies() { cat "$CONFIES"/*/mount_tag 2>/dev/null | tr '\0' '\n' | grep '^windows-[a-z0-9]*$' || true; }
DEPOT_NOM=coquille-depot
# DEPOT_LOCAL: copy of the repository on the Linux disk, READ by pacman (coquille/depot-local.sh: D: absent never blocks
# the updates).
DEPOT_LOCAL=/var/lib/coquille/depot
# DEPOT_EN_LIGNE: the same signed repository on GitHub, files only (outils/depot-en-ligne.sh): no server of ours.
DEPOT_EN_LIGNE=https://github.com/zenonlab/coquille-os/releases/latest/download
# OUTILS_RUST: Rust tools of the guards (slint-tr-extractor, at the Slint version of coquille/Cargo.lock), installed by
# tests/outils/installer.sh. 🛑 LINUX disk, never /mnt/c (measured on 02/12/2026: a tool started from drvfs 5.1 s).
OUTILS_RUST=/var/lib/arch-config/outils-rust
# BENCH VM SSH = a UNIX SOCKET, NEVER a TCP port (08/12/2026, doc vm-port-ssh-pris.md, guard 121).
# Paid: WSL in MIRRORED networking shares its TCP ports with Windows; an outgoing connection of claude.exe got 2222 as
# its SOURCE port, QEMU refused its forward, bench UNKNOWN. Picking a « free » port first is still a race (free when
# probed, taken when QEMU binds). A socket file shares no namespace with Windows: no collision, no race, nothing to
# choose. QEMU 11 `hostfwd=unix:<path>-:22` (man qemu); ssh reaches it through `nc -U` (openbsd-netcat, WSL host).
# 🛑 Every ssh/scp to the VM: `-F "$VM_SSH_CONF" arch-apercu`, never an address nor a port (guard 121 RED).
VM_SSH_SOCKET=/run/arch-apercu.ssh
# `:=`: a throw-away copy of the frozen VM has its own config (vm_instantane.sh cloner), passed in the environment.
: "${VM_SSH_CONF:=/run/arch-apercu.ssh_config}"
# The VM says it answers SSH on a virtio port (vm-pret.service): QEMU passes the line to the FIFO $VM_PRET.out (guard 127).
VM_PRET=/run/arch-apercu.pret
# QEMU's human monitor and pid file of the bench VM (vm_demarrer.sh, vm_arreter.sh, vm_capture.sh, vm_instantane.sh).
VM_MONITEUR=/run/arch-apercu.moniteur
VM_PID=/run/arch-apercu.pid
VM_DISQUE=/var/lib/arch-apercu/disque.qcow2
# The bench VM's size: ONE number each, QEMU's -m/-smp AND what the memory door counts (lancer_par_porte), for the VM,
# its copies and the trial VM alike (a copy MUST have the frozen VM's exact machine, or QEMU refuses its state).
VM_PLACE_MB=2600
# The guest's own memory, in MB (QEMU's -m). A hardware profile (tests/vm/profils.txt) replaces it, VM_COEURS and
# VM_PLACE_MB for ONE boot, through machine_profil ONLY: the bench VM and its copies never change.
VM_GUEST_MB=2048
# 4 vCPUs, ONE copy (16/12/2026, measured): copies at once x VM_COEURS stay within the physical cores minus 2 for the
# host (guard 162 rule 7). 3 x 4 ran routes 2.4-3.4 times slower (15/12); 2 x 2 ran 24, 27, 54 about twice their
# estimate (pass 1797441298) and 32-fond-video 10,069 ms against 4,305 on one copy of 4: no throughput won, reds lost.
VM_COEURS=4
# FROZEN VM (vm_instantane.sh, 15/12/2026, operator: « make this whole class of slowness impossible »): the prepared
# VM's memory (~0.9 GB, RAM only, evicted with the VM by vm-idle-stop.sh), the probe read on it, and the coverage
# counters fetched from each throw-away copy (read by tests/banc/carte.sh). Copies playing at once: `lanes` of the vm step in assay.conf (ASSAY_LANES).
: "${VM_ETAT:=/dev/shm/arch-apercu.etat}"
VM_COUVERTURE=/dev/shm/banc-couverture
# BENCH FACTS shared by several scripts: written HERE only (10/12/2026: the lock path was written in 8 files, guard 138).
# VERROU_VM = ONE VM, ONE player (lancer.sh, vm_run.sh, vm_coquille.sh, vm_emballage.sh, vm_capture.sh, vm-idle-stop.sh,
# vm-occupee.sh); VM_ARRETS = who stopped the VM (vm_arreter.sh, vm-idle-stop.sh); BANC_VM_DEMARRE = InvocationID of the bench
# whose demarrer step ran (demarrer.sh writes it FIRST, vm-idle-stop.sh reads it).
: "${VERROU_VM:=/tmp/banc-vm.lock}"   # := keeps a value given by the environment (guards pass a fake)
# 🛑 TRINITY rule 3 (operator, 2026-12-20): EVERY lock wait of a script ENDS: `flock -w "$ATTENTE_MAX_S" …
#    || abandon_verrou <what>` (named give-up, code 3 = UNKNOWN), NEVER a bare `flock N`: vm_coquille.sh,
#    vm_emballage.sh and lancer.sh waited for ever behind a stuck holder. Same bound as admit's `wait-limit-s`
#    default (DESIGN § 12). Guard 183 refuses any unbounded flock in any script of the repository.
: "${ATTENTE_MAX_S:=600}"
abandon_verrou() { echo "UNKNOWN: $1 lock held $ATTENTE_MAX_S s by another holder: gave up (code 3)"; exit 3; }
: "${VM_ARRETS:=/tmp/vm-arrets.log}"
: "${PROGRAMME_GARDE:=/dev/shm/coquille-programme}"   # the bench's programme set aside (garder_programme), until it is placed
: "${BANC_VM_DEMARRE:=/tmp/banc-vm-demarre}"
# ARBRE_COMPILE = the ONE folder a frozen copy compiles from (compiler.sh, 19/12/2026: each copy had its own folder,
# so the zone dropped our crates at every pass, 53 crates in 43 s, rust step red at 85 s for 60).
: "${ARBRE_COMPILE:=/dev/shm/arch-config-compile}"
# vm_ssh_conf: writes the ONE ssh client config, called by vm_demarrer.sh at each cold start (/run dies with WSL,
# like QEMU: the config never outlives the socket it points to).
# `vm_ssh_conf <socket> <config>`: the same for a throw-away copy (its own socket, its own file).
vm_ssh_conf() {
  printf 'Host arch-apercu\n  User arch\n  ProxyCommand nc -U %s\n  StrictHostKeyChecking no\n  UserKnownHostsFile /dev/null\n  LogLevel ERROR\n  ConnectTimeout 5\n' "${1:-$VM_SSH_SOCKET}" > "${2:-$VM_SSH_CONF}"
}
# machine_profil <guest MB> <cores>: the PC a hardware profile boots (23/12/2026, operator: « on nearly every kind of
# configuration »). Empty = the bench's own. 🛑 The door counts what the guest may TOUCH, never what it is told it has:
# a page nobody touched costs nothing (free page reporting gives the others back), so a guest told 16 GB is counted
# PROFIL_TOUCHE_MB plus QEMU's own part. A profile that takes more is RED (profil.sh reads the kernel's peak, pic_porte).
: "${PROFIL_TOUCHE_MB:=3072}"   # a trial that compiles in the guest says how much more it touches
machine_profil() {
  _mp=$((VM_PLACE_MB - VM_GUEST_MB)); VM_GUEST_MB=${1:-$VM_GUEST_MB}; VM_COEURS=${2:-$VM_COEURS}
  if [ "$VM_GUEST_MB" -gt "$PROFIL_TOUCHE_MB" ]; then VM_PLACE_MB=$((PROFIL_TOUCHE_MB + _mp)); else VM_PLACE_MB=$((VM_GUEST_MB + _mp)); fi
}
# vm_qemu <unit> <ssh socket> <monitor> <ready fifo> <-drive options> [more QEMU arguments]: THE one QEMU command of the
# bench VM, for the VM itself (vm_demarrer.sh) and for every copy of its frozen state (vm_instantane.sh). 🛑 ONE copy:
# a copy started with another machine, memory, processor count or device list is REFUSED by QEMU when it loads the
# state (« Unknown savevm section »). Hardware profile (VM_PROFIL): VM_ECRANS and VM_NIC replace the bench's.
# 🛑 `reserve=off`: the guest's memory is a promise, never set aside. Without it Linux refuses at once a guest told more
# than this machine has (2026-12-23: a 16 GB PC under a 12 GB WSL, « cannot set up guest memory »); what it touches is
# what the door counts (machine_profil).
vm_qemu() {
  _q_u=$1 _q_s=$2 _q_m=$3 _q_p=$4 _q_d=$5; shift 5
  # shellcheck disable=SC2086 # VM_ECRANS is a QEMU word list on purpose
  lancer_par_porte "$_q_u" "bench VM" $VM_PLACE_MB $VM_COEURS \
    qemu-system-x86_64 -name "$_q_u" -machine q35,accel=kvm,memory-backend=ram -cpu host -smp $VM_COEURS -m ${VM_GUEST_MB}M \
    -object "memory-backend-ram,id=ram,size=${VM_GUEST_MB}M,reserve=off" \
    -device virtio-balloon-pci,free-page-reporting=on \
    -drive "$_q_d" \
    -nic "user,model=virtio-net-pci${VM_NIC:-},hostfwd=unix:$_q_s-:22" \
    ${VM_ECRANS:--device virtio-vga,xres=1280,yres=800 -device virtio-gpu-pci,xres=1920,yres=1080} -display none \
    -monitor "unix:$_q_m,server,nowait" \
    -device virtio-serial-pci -chardev "pipe,id=pret,path=$_q_p" -device virtserialport,chardev=pret,name=fr.coquille.pret \
    "$@"
}
# moniteur <socket> <command>: one command to a QEMU monitor, its answer without QEMU's echo. `nc -N` closes on the
# answer (3 ms measured on 15/12), never a sleep.
moniteur() { printf '%s\n' "$2" | timeout 5 nc -N -U "$1" 2>/dev/null | tr -d '\r' | grep -av '^QEMU \|(qemu)\|^$'; }
# 🛑 DEAD R: MOUNT (measured 2026-12-05): R: removed then put back on Windows (disque-ram retirer/remettre) leaves WSL
# with a dead drvfs mount ("No such device"): `[ -d /mnt/r ]` turned false and this file SILENTLY picked the installed
# OS branch (package repo looked for in /var/lib/coquille/depot, bench red far away). Still listed in /proc/mounts but
# unreadable ⇒ mounted again here, the only correct action (idempotent). Guard 64.
if grep -qi microsoft /proc/version 2>/dev/null && grep -q ' /mnt/r ' /proc/mounts && ! [ -d /mnt/r ]; then
  umount -l /mnt/r 2>/dev/null; mount -t drvfs R: /mnt/r 2>/dev/null || echo "lieux.sh: R: mount dead and not remountable (mount -t drvfs R: /mnt/r)" >&2
fi
if grep -qi microsoft /proc/version 2>/dev/null && [ -d /mnt/r ]; then
  # ATELIER: WHICH system this workshop runs on, decided HERE ONLY: `wsl` = WSL's Arch under Windows, `natif` = the OS
  # itself (operator, 01/12/2026: « the OS modifies itself »). 🛑 Every other script asks THIS variable (or a function
  # of this file), NEVER /proc/version, /mnt/<drive>, wslpath, wsl.exe, cmd.exe nor powershell.exe by itself: two
  # detections diverge (one says WSL, the other the OS) and the workshop breaks on the system nobody tried.
  # Guard tests/statique/133-atelier-natif.sh (typed exceptions only), its proof in the VM: tests/vm/96-atelier-natif.sh.
  ATELIER=wsl
  # chemin_windows <linux path>: the same file as Windows names it (compiler.ps1 started by the bench). WSL only.
  chemin_windows() { wslpath -w "$1"; }
  PAQUETS=/mnt/r/paquets
  DEPOT_PAQUETS=/mnt/d/$DEPOT_NOM
  # Copies of the build zone (libraries, hot copy): the durable disk. ONLY source (07/12/2026: set by compiler.ps1
  # alone, a forge build run without it rebuilt everything, 1 min 15). Guard 12.
  BIBLIOTHEQUES_MACHINE=/mnt/d/coquille-bibliotheques
  cle_depot() { echo "$(wslpath -u "$(cd "$SYSTEM32" && ./cmd.exe /c 'echo %USERPROFILE%' 2>/dev/null | tr -d '\r')")/.claude/secrets/coquille-depot"; }
  ZONE_IMAGE=
  # image_creuse <file>: empty file flagged SPARSE by Windows, before it gets its size (chantier.sh `creux`): R: is a
  # RAM disk that commits every allocated byte, and drvfs `truncate` allocates the whole size (measured 06/12/2026).
  # 🛑 Windows tools by ABSOLUTE path (measured 2026-12-06): a `systemd-run` unit has no Windows PATH, a bare
  #    `fsutil.exe` was « command not found » there and the zone image was wiped then refused. Guard 12.
  SYSTEM32=/mnt/c/Windows/System32
  image_creuse() { : > "$1" && "$SYSTEM32/fsutil.exe" sparse setflag "$(wslpath -w "$1")" > /dev/null; }
  # programme_windows <name.exe>: its Linux path. 🛑 A Windows program is NEVER called by its bare name here: a
  #    systemd unit (bench, background queue) has no Windows PATH (measured 2026-12-08: `git.exe` missing there, so
  #    arbre_travail fell back to Linux git across drvfs, 4 019 ms instead of 180, the bench's static step red).
  #    Windows' own `where` answers in ~110 ms from any unit (cmd.exe by absolute path, from a Windows folder: a UNC
  #    working folder makes cmd answer with the folder). Guard 126.
  programme_windows() {
    command -v "$1" 2>/dev/null && return
    _pw=$(cd "$SYSTEM32" && ./cmd.exe /c "where $1" 2>/dev/null | tr -d '\r' | head -n 1)
    [ -n "$_pw" ] && wslpath -u "$_pw"
  }
  # Memory handed back to the HOST (Windows): page cache dropped, free pages compacted (free page reporting only
  # returns whole free blocks; measured 2026-12-06: vmmemWSL 4,964 => 2,591 MB). Root only.
  rendre_memoire_hote() { sync; echo 1 > /proc/sys/vm/drop_caches && echo 1 > /proc/sys/vm/compact_memory; }
  # Which forge is this machine's build door (outils/poser-forge.sh): Windows' forge.exe holds the PC's mutex.
  PORTE_FORGE=windows
  # Windows PowerShell, read from WSL (compiler.sh).
  POWERSHELL=$SYSTEM32/WindowsPowerShell/v1.0/powershell.exe
  # The PC's memory door (admit, zenonlab/admit): WINDOWS' admit.exe, because what WSL holds lives in vmmemWSL and
  # only the Windows ledger adds it to the builds. Functions, not variables: cmd.exe and wslpath run only when a
  # heavy job asks. 🛑 Windows paths after `--` (admit.exe does not read /mnt/c paths; a systemd unit has no Windows
  # PATH, measured 2026-12-07); the distro is read from `wslpath -w /` (a unit has no WSL_DISTRO_NAME, measured).
  porte_memoire() { echo "$(dossier_windows USERPROFILE)/.cargo/bin/admit.exe"; }
  # dossier_windows <VARIABLE>: a folder of the Windows user (USERPROFILE, LOCALAPPDATA), as a Linux path, asked of
  # Windows' own cmd.exe (a systemd unit has no Windows environment). Native: refused by name (no Windows).
  dossier_windows() { wslpath -u "$("$SYSTEM32/cmd.exe" /c "echo %$1%" 2>/dev/null | tr -d '\r')"; }
  # canal_windows: does a systemd UNIT still reach Windows' programs? A unit has no terminal of its own: it goes through
  # init's channel (/run/WSL/1_interop), which dies ALONE while every terminal still works (23/12/2026: the Windows
  # programs all fell, init's channel stayed dead, the bench went red with no cause named). Asked of the channel
  # itself: 30 to 55 ms when it lives; a dead one never answers, hence the bound (undecidable: silent or slow).
  canal_windows() { (cd "$SYSTEM32" && WSL_INTEROP=/run/WSL/1_interop timeout 3 ./cmd.exe /c exit 0) > /dev/null 2>&1 < /dev/null; }
  # relancer_distribution: only a fresh start of this distribution brings init's channel back. 🛑 Called by
  # detacher.sh reparer-canal ONLY, which first gives the build zone back and refuses while anything runs.
  relancer_distribution() { "$SYSTEM32/wsl.exe" --terminate "$(wslpath -w / | cut -d'\' -f4)"; }
  # git_windows: Windows' own git (hard links on NTFS, a clone the admin door can read: faux-pc-porte.sh).
  git_windows() { programme_windows git.exe; }
  # hote_linux <unit>: the command back in WSL, INSIDE the scope <unit>-hote. 🛑 What wsl.exe starts lives outside every
  # systemd unit (cgroup /non-systemd, measured 08/12/2026: QEMU 1.3 GB there, its service 2 MB): the scope gives it a
  # cgroup admit can read (unite_porte) and stopping the unit's admit no longer leaves it uncounted.
  # 🛑 BindsTo + After the unit's service: stopping the unit STOPS its scope (17/12/2026: `systemctl stop essai-vm`
  #    left QEMU alive in essai-vm-hote.scope, 2 GB and 12 cores held by nothing; the Windows admit and its wsl.exe
  #    outlive the service). Measured the same day: a transient scope with -p BindsTo= goes inactive with its service.
  hote_linux() { echo "C:/Windows/System32/wsl.exe -d $(wslpath -w / | cut -d'\' -f4) -u root -- systemd-run --quiet --scope --collect --unit=$1-hote -p BindsTo=$1.service -p After=$1.service --"; }
  # 🛑 The job's real memory lives in its scope inside WSL (vmmemWSL, already out of « memory left »): admit reads that
  #    scope's cgroup instead of wsl.exe's few MB, or it counts the VM twice (08/12: 7842 MB left refused a build that
  #    fitted, the VM « may still take 2592 MB » while it already sat in vmmemWSL). admit with --wsl-unit, guard 98.
  unite_porte() { echo "--wsl-unit $(wslpath -w / | cut -d'\' -f4)/$1-hote.scope"; }
  # porte_passee <unit> <monitor>: the door let the QEMU of this unit start. Here its scope appears (hote_linux).
  # 🛑 The scope exists under WSL ONLY: every other script asks THIS function, never `-hote.scope` (guard 162 rule 13).
  porte_passee() { systemctl is-active --quiet "$1-hote.scope"; }
  # pic_porte <unit>: the most memory this unit's job ever held, in MB, read from the kernel: the high-water mark of each
  # process of its scope. 🛑 Never the cgroup's `memory.peak`: the kernel of WSL (5.15) does not have it, and the peak
  # was never read once (23/12/2026: « took unknown MB of the host »). Nothing read = no number, said by its caller.
  pic_porte() { sed 's#.*#/proc/&/status#' "/sys/fs/cgroup$(systemctl show -p ControlGroup --value "$1-hote.scope")/cgroup.procs" | xargs -r awk '/^VmHWM:/ { k += $2 } END { if (k) printf "%d\n", k / 1024 }'; }
  # vers_linux: a command run BY WINDOWS' admit back in this distro, as root (a lease's release, bail_porte). `-e`:
  # no shell reparses the words (`--` would hand them to the default shell, doc wsl.exe).
  vers_linux() { echo "C:/Windows/System32/wsl.exe -d $(wslpath -w / | cut -d'\' -f4) -u root -e"; }
  # 🛑 A repository on the Windows disk is read by WINDOWS git (measured 2026-12-05: `add -A` + `write-tree` 0.39 s
  #    against 1.0 to 4.9 s for Linux git across drvfs, SAME tree hash). Temporary index beside the real one (Windows
  #    must see it) copied WITH its date (`cp -p`: git's racy-git rule compares each file's date with the index
  #    file's; a newer copy would take a file changed in the index's second for unchanged), CR of git.exe removed, autocrlf OFF (a CRLF file stays CRLF, as Linux git stores it). Anything else (no git.exe, repository outside /mnt) = Linux git.
  arbre_travail() {
    case $1 in /mnt/*) ;; *) arbre_linux "$1"; return ;; esac
    _g=$(programme_windows git.exe) || { arbre_linux "$1"; return; }
    _i="$(git -C "$1" rev-parse --absolute-git-dir)/index.arbre.$$"; cp -p "$(git -C "$1" rev-parse --absolute-git-dir)/index" "$_i" 2>/dev/null
    (cd "$1" && export WSLENV=GIT_INDEX_FILE GIT_INDEX_FILE="$(wslpath -w "$_i")" && "$_g" -c core.autocrlf=false -c core.safecrlf=false add -A && "$_g" write-tree) | tr -d '\r'
    rm -f "$_i"
  }
  # chemin_vers_windows VAR: export the path variable VAR to the Windows programs launched from here (WSLENV `/p`
  # translates it), e.g. ADMIT_WAIT_REPORT for Windows' admit under compiler.ps1. The ONE place that writes WSLENV so.
  chemin_vers_windows() { export "$1"; export WSLENV="${WSLENV:+$WSLENV:}$1/p"; }
  # valeur_vers_windows VAR: the same for a plain value (no path to translate), e.g. FORGE_PRIORITY under compiler.ps1.
  valeur_vers_windows() { export "$1"; export WSLENV="${WSLENV:+$WSLENV:}$1"; }
else
  # 🛑 NEVER a bare `$HOME`: a systemd service has no HOME, and under `set -u` the script dies (paid on 03/12: bench
  #    of the fake PC, « HOME: unbound variable »). The home folder is READ from the accounts database. Guard 93.
  _maison=${HOME:-$(getent passwd "$(id -u)" | cut -d: -f6)}
  ATELIER=natif   # see the WSL branch: the ONE decision of the system
  # Native OS: no Windows to name a file for. A caller that asks is a WSL-only path reached on the OS: named refusal.
  chemin_windows() { echo "lieux.sh: no Windows on the native OS (chemin_windows $1)" >&2; return 1; }
  PAQUETS=${XDG_CACHE_HOME:-$_maison/.cache}/coquille/paquets
  DEPOT_PAQUETS=$DEPOT_LOCAL
  BIBLIOTHEQUES_MACHINE=   # the zone is tmpfs on the OS; no durable copy (known, not measured on the OS)
  cle_depot() { echo "$_maison/.claude/secrets/coquille-depot"; }
  ZONE_IMAGE=
  image_creuse() { : > "$1"; }
  # Native OS: no host to hand memory back to (the kernel already owns all of it).
  rendre_memoire_hote() { :; }
  PORTE_FORGE=linux
  canal_windows() { :; }   # no Windows here: nothing to reach
  relancer_distribution() { echo "relancer_distribution: WSL only" >&2; return 1; }
  POWERSHELL=
  # Native Linux: the door is the Linux admit (its ledger in /dev/shm), the command runs here directly.
  porte_memoire() { command -v admit; }
  hote_linux() { :; }
  unite_porte() { :; }   # native: the job runs under admit's own ceiling, its use is measured directly
  # Native: no scope, admit starts QEMU itself: its monitor answers. Paid on 22/12/2026 (GitHub run 51091289309): the
  # WSL scope waited for on native Linux, a copy never started, the first route silent until the run was cancelled.
  porte_passee() { [ -n "$(moniteur "$2" 'info status')" ]; }
  # Native: the job lives under admit's own scope, whose kernel ceiling IS the door's count: over it, QEMU is ended.
  pic_porte() { echo 0; }
  # Native: admit's ceiling is the KERNEL's on QEMU itself, and a copy writes its disk overlay to /dev/shm, charged to
  # it: 1000 MB counted for it (declared; what a route really wrote is printed by lancer.sh, « overlay N MB »).
  VM_PLACE_MB=$((VM_PLACE_MB + 1000))
  vers_linux() { :; }    # native: admit runs the release here directly
  arbre_travail() { arbre_linux "$1"; }
  programme_windows() { command -v "$1"; }   # native: no Windows; same name on both systems
  dossier_windows() { echo "lieux.sh: no Windows on the native OS (dossier_windows $1)" >&2; return 1; }
  git_windows() { echo "lieux.sh: no Windows on the native OS (git_windows)" >&2; return 1; }
  chemin_vers_windows() { export "$1"; }   # native: the programs are Linux ones, the variable is enough
  valeur_vers_windows() { export "$1"; }
fi
# lancer_par_porte <unit> <name> <max MB> <cores> <command...>: THE ONE way a heavy job of this repository (a VM, anything
# that holds GBs) starts, on both systems (07/12/2026, operator: everything heavy through the door, centralised).
# 🛑 Never a second copy: guard 98 turns red on any qemu-system outside a call to it.
#  - admit (porte_memoire) adds the job to every build and AI of the PC (one ledger); rank 0. 🛑 It WAITS for the
#    room (never `--no-wait`, guard 98): a build of the door or a program outside it gives the room back, the job
#    starts then (13/12/2026: the bench VM refused while a mutation proof compiled, a whole hunk left INCONNU).
#    Refused only when waiting cannot help (the job bigger than the machine), named in `journalctl -u <unit>`;
#    never a job started into a room the machine does not have.
#  - its OWN systemd unit, never a child of the caller (30/11: a VM died with the queue's control group; 02/12: the
#    trial VM died with the trial unit). The unit lives as long as the command: the command MUST stay in the
#    foreground (never -daemonize: admit would hand the room back while the VM still runs).
#  - the command gets NO environment from here (WSL: it runs through wsl.exe): pass it with `env VAR=x command`.
#  - root: WSL's clean cache goes back to Windows first when it is BIG (alleger_memoire_hote).
#  - PORTE_BESOIN=<ledger name>: a job of the door this one NEEDS (the trial VM needs « fake PC disk », a lease that
#    would otherwise be released as idle the moment the VM waits for room: admit DESIGN.md section 12).
#  - <cores> = the processors the job keeps busy (a VM's -smp: the caller writes ONE variable in both places). The
#    same door counts them (admit DESIGN.md section 10, `--cores`): rank 0 waits while jobs as important hold them.
#    🛑 Required, a whole number (guard 98). 0 = it keeps NO core busy (a declaration, a request for memory alone):
#    the door is then asked no core. 23/12/2026: the declaration « fake PC user » held 1 core of 12 for the life of
#    the chain whose trial VM asks all 12: the two could never fit, 600 s waited, chain RED before its first check.
#  - PORTE_RANG = the job's rank at the door (admit `--priority`): 0 background (default: the background queue, a
#    trial VM by hand), 2 = what is AWAITED (the foreground bench: detacher.sh `corps` sets it for its whole pass).
#    18/12/2026: a copy of the foreground bench, rank 0, waited 2 899 ms behind rank-1 fleet builds (09-volume 5 319
#    ms for 3 088, bench RED too slow); at rank 2 the door makes a rank-1 build give way (it starts again itself).
#    🛑 Only 0, 1 or 2 (guard 98): any other value refused by name, never a job started at a guessed rank.
# porte_ms <report>: the ms a job WAITED at the memory door, read from the report admit writes when ADMIT_WAIT_REPORT
# names a file (`wait|done <id> <unix ms>`, FROZEN format, admit_decide::wait_line): closed waits added up, open ones
# up to now. THE ONE copy (tout-verifier.sh's timed builds, vm_instantane.sh's copies; guard 179 executes it).
porte_ms() { awk -v now="$(date +%s%3N)" '$1=="wait"{o[$2]=$3} $1=="done"&&($2 in o){t+=$3-o[$2]; delete o[$2]} END{for(i in o)t+=now-o[i]; print t+0}' "$1" 2>/dev/null || echo 0; }
# porte_relayer <own report> <since, unix ms>: a job that keeps its OWN report (PORTE_RAPPORT) hands admit's closed
# waits on to the bench step's (ADMIT_WAIT_REPORT), only their part after <since>: before it nobody waited for this
# job (a copy started ahead). 🛑 25/12/2026 (pass 1798226319, all green, RED « too slow »): 19.2 s waited by a copy
# stayed in its own report and were judged as the routes' time. Admit's lines only, never one invented. Guard 179.
porte_relayer() { [ -z "${ADMIT_WAIT_REPORT:-}" ] || awk -v s="$2" '$1=="wait"{o[$2]=($3+0<s+0)?s:$3} $1=="done"&&($2 in o){if($3+0>o[$2]+0)print "wait",$2,o[$2] "\ndone",$2,$3; delete o[$2]}' "$1" >> "$ADMIT_WAIT_REPORT"; }
# place_porte: « <MB> <cores> » the memory door has to spare NOW, read from `admit status`: memory left, minus the floor,
# minus what each job may still take; usable cores minus the cores held. Unreadable = code 1, never a number. For a
# job that is only a head start (vm_instantane.sh avancer): it asks FIRST and does without, so it never waits at the door
# nor makes a running job give way. Guard 208 plays it.
place_porte() {
  "$(porte_memoire)" status 2>/dev/null | tr -d '\r' | awk '/^memory left [0-9]+ MB, floor [0-9]+ MB/ { m = $3 - $6; ok++ }
    / may still take [0-9]+ MB$/ { m -= $(NF - 1) } /^cores: [0-9]+ usable/ { c = $2; ok++ } /^  .*\) cores [0-9]+$/ { c -= $NF }
    END { if (ok < 2) exit 1; print m, c }'
}
# garder_programme <zone>: the programme just built (and cargo's input list) copied OUT of the build zone, dates kept.
# 🛑 Called by compiler.sh (COQUILLE_GARDER) while it HOLDS the zone. 23/12/2026 (pass 1797981653): the VM's start asked
# for room, the door had the zone given back, and the programme built 15 s earlier was gone before its placement:
# bench RED. The list is written LAST: it says the copy is whole. A failed copy is dropped and said, never a red (the
# zone may still hold the programme). Dropped once placed (programme.sh) and at the end of the pass. Guard 196.
garder_programme() {
  rm -rf "$PROGRAMME_GARDE"; mkdir -p "$PROGRAMME_GARDE"
  if cp -p "$1/debug/coquille" "$PROGRAMME_GARDE/" && cp -p "$1/debug/coquille.d" "$PROGRAMME_GARDE/"; then echo "programme set aside until its placement"
  else rm -rf "$PROGRAMME_GARDE"; echo "programme not set aside (copy failed): only the build zone holds it"; fi
}
# garder_programme_chaud <zone> <folder on D:>: the programme and cargo's input list beside the zone's hot copy, compressed.
# 🛑 Called by `chantier.sh rendre` ONLY, with the copy it belongs to. 25/12/2026: the programme left with every give-back,
# so a bench with NOTHING changed read the 4 GB zone back just to own its programme again, then the VM's copies asked
# for that room and the zone was written out beside the routes (12 s, 1.2 GB on the SSD, routes called slow): each pass
# prepared the next one's slowness. 36 MB. Date kept (vm_coquille.sh judges it by cargo's rule); the list is dropped
# FIRST and written LAST: it says the copy is whole. A failed copy is said, never a failed give-back. Guard 196.
garder_programme_chaud() {
  rm -f "$2/programme.zst.d"
  [ -x "$1/debug/coquille" ] && [ -r "$1/debug/coquille.d" ] || return 0
  if zstd -q -1 -T0 -c "$1/debug/coquille" > "$2/programme.zst.tmp" && touch -r "$1/debug/coquille" "$2/programme.zst.tmp" \
     && mv -f "$2/programme.zst.tmp" "$2/programme.zst" && cp "$1/debug/coquille.d" "$2/programme.zst.d"; then
    chmod 755 "$2/programme.zst" 2>/dev/null || true
    echo "programme kept beside the hot copy"
  else rm -f "$2/programme.zst.tmp" "$2/programme.zst.d"; echo "programme not kept beside the hot copy (copy failed)"; fi
}
# programme_de_cote <zone>: the programme of this tree in $PROGRAMME_GARDE, from whichever place holds it, in the order
# vm_coquille.sh judges them: the zone, a copy already aside, the one kept compressed beside the hot copy. Code 1 = none.
# 🛑 27/12/2026 (passes 1798397528, 1798397624): nothing changed, zone given back, programme fresh in programme.zst, yet the
# profile step only knew the first two and started a copy of the frozen VM to read it back: 4,484 ms, step over 20 s. Guard 153.
programme_de_cote() {
  if [ -x "$1/debug/coquille" ]; then garder_programme "$1"
  elif [ ! -r "$PROGRAMME_GARDE/coquille.d" ] && [ -r "${BIBLIOTHEQUES_MACHINE:-/nowhere}/programme.zst.d" ]; then
    rm -rf "$PROGRAMME_GARDE"; mkdir -p "$PROGRAMME_GARDE"
    zstd -dqc "$BIBLIOTHEQUES_MACHINE/programme.zst" > "$PROGRAMME_GARDE/coquille" && chmod 755 "$PROGRAMME_GARDE/coquille" \
      && touch -r "$BIBLIOTHEQUES_MACHINE/programme.zst" "$PROGRAMME_GARDE/coquille" \
      && cp "$BIBLIOTHEQUES_MACHINE/programme.zst.d" "$PROGRAMME_GARDE/coquille.d" || rm -rf "$PROGRAMME_GARDE"
  fi
  [ -r "$PROGRAMME_GARDE/coquille.d" ]
}
# arreter_unites <unit...>: THE ONE way a script stops several units (guard 195). 🛑 ONE `systemctl stop` per unit, never
# one for all: a single name systemd does not know makes it refuse the WHOLE call (« Unit X not loaded », code 5) and
# every other unit keeps running. Paid on 23/12/2026 (GitHub run 51194709014): on native Linux a copy has no
# `-hote.scope`, so no copy was ever stopped, and 89 routes of 90 could not start (« unit was already loaded »).
# Each call returns once its unit has ended; a unit unknown to systemd is already stopped. A unit still alive after
# its stop is named, code 1.
arreter_unites() {
  _au_reste=
  for _au in "$@"; do
    systemctl stop "$_au" 2>/dev/null || ! systemctl is-active --quiet "$_au" || _au_reste="$_au_reste $_au"
  done
  [ -z "$_au_reste" ] || { echo "ROUGE: still running after its stop:$_au_reste"; return 1; }
}
# finir_agents <folder>: ends the GnuPG daemons whose home lives under <folder> (`pacstrap -K` and pacman-key leave a
# gpg-agent there) and returns once they are DEAD: `gpgconf --kill` and `kill` only ask, and return at once.
finir_agents() {
  for _fa in $(pgrep -f -- "(gpg-agent|keyboxd|dirmngr) --homedir $1/"); do
    kill "$_fa" 2>/dev/null || continue
    timeout 10 tail --pid="$_fa" -s 0.05 -f /dev/null || { echo "ROUGE: process $_fa still alive 10 s after its stop (GnuPG home under $1)"; return 1; }
  done
}
# demonter <folder>: THE ONE way a script lets go of an Arch root it filled (guard 205). 🛑 NEVER a bare `umount -R` after
# pacstrap: paid twice, GitHub runs 50952712491 (agent never stopped) and 51282113706 (stopped, not yet dead: the
# unmount ran first, « target is busy », code 32). A refused unmount NAMES who holds the folder.
demonter() {
  finir_agents "$1" || return 1
  umount -R "$1" && return 0
  _dm=$(find /proc/[0-9]*/cwd /proc/[0-9]*/root /proc/[0-9]*/exe /proc/[0-9]*/fd -maxdepth 1 -lname "$1*" -printf '%p -> %l\n' 2>/dev/null | head -n 5)
  echo "ROUGE: $1 still mounted, held by: ${_dm:-no process seen}"; return 1
}
# alleger_memoire_hote: the host gets WSL's file cache back before a heavy start ONLY when that cache is worth it: over a
# sixteenth of this Linux's memory (its own size, never a number written here). 🛑 NEVER an unconditional drop at each
# start: 23/12/2026 (pass 1798001450, bench RED slow), every VM copy emptied the cache just before starting, so QEMU's
# files and the VM's disk were read cold again for EACH route. When room is really missing, forge's make-room
# (rendre-cache.sh) and the zone's lease still drop all of it. MEMINFO: the guard's fake. Guard 99 runs it.
alleger_memoire_hote() {
  awk '/^MemTotal:/ { t = $2 } /^(Buffers|Cached):/ { c += $2 } /^Shmem:/ { s = $2 } END { exit !((c - s) * 16 > t) }' "${MEMINFO:-/proc/meminfo}" || return 0
  rendre_memoire_hote
}
# place_hote <MB>: under WSL, room made INSIDE this Linux before a heavy start. Windows' door adds up Windows' memory;
# WSL has its own limit (.wslconfig `memory`), which no door reads: 23/12/2026, the install key's trial (8,600 MB) was
# let in while this Linux had 5,158 MB left, 3,904 of them held by an idle build zone: the kernel would have killed
# QEMU halfway. The zone is given back by its own command (chantier.sh rendre: refused while a build holds it, hot
# copy kept on D:), only when the job does not fit. Native: nothing, the door reads this very memory and asks the lease.
place_hote() {
  [ "$ATELIER" = wsl ] || return 0
  awk -v m="$1" '/^MemAvailable:/ { exit !($2 / 1024 < m) }' "${MEMINFO:-/proc/meminfo}" || return 0
  [ -f "$ARBRE_COMPILE/coquille/outils/chantier.sh" ] || return 0
  env "BIBLIOTHEQUES=${BIBLIOTHEQUES:-$BIBLIOTHEQUES_MACHINE}" sh "$ARBRE_COMPILE/coquille/outils/chantier.sh" rendre
}
# vm_figee_cede <MB> <command...>: the bench's FROZEN VM (off, 1.5 GB of state kept in memory) gives way BEFORE a job that does
# not fit waits at the door: no process holds that memory, so the door can ask nobody for it. 🛑 27/12/2026: the install key
# waited ten minutes and gave up beside it; the key asked the VM to give way only once let in. Who may stop it stays
# vm-idle-stop.sh's (a live bench or a player keeps it). A job whose command reads that very state never drops it
# (a copy of the VM): told by its command, never by its name. Door unreadable: nothing dropped. Guard 98 plays it.
vm_figee_cede() {
  _vf=$1; shift
  [ -n "${VM_ETAT:-}" ] && [ -e "$VM_ETAT" ] || return 0
  case " $* " in *"$VM_ETAT"*) return 0 ;; esac
  _vf_p=$(place_porte) || return 0
  [ "${_vf_p% *}" -lt "$_vf" ] || return 0
  sh "$ARBRE_COMPILE/tests/banc/vm-idle-stop.sh"
}
lancer_par_porte() {
  _lpp_unite=$1 _lpp_nom=$2 _lpp_max=$3 _lpp_coeurs=$4 _lpp_rang=${PORTE_RANG:-0}; shift 4
  case $_lpp_coeurs in ''|*[!0-9]*) echo "ROUGE: $_lpp_nom: no core count for the door (« $_lpp_coeurs »): not started"; return 1;; esac
  case $_lpp_rang in 0|1|2) ;; *) echo "ROUGE: $_lpp_nom: rank « $_lpp_rang » unknown to the door (PORTE_RANG = 0, 1 or 2): not started"; return 1;; esac
  # PORTE_CEDE=1: the job YIELDS (stopped when a higher rank waits, started again by admit): a build's shape.
  case ${PORTE_CEDE:-} in ''|1) ;; *) echo "ROUGE: $_lpp_nom: PORTE_CEDE « $PORTE_CEDE » (empty or 1): not started"; return 1;; esac
  _lpp_cpu="--cores $_lpp_coeurs"; [ "$_lpp_coeurs" -gt 0 ] || _lpp_cpu=
  _lpp_porte=$(porte_memoire)
  [ -n "$_lpp_porte" ] && [ -x "$_lpp_porte" ] || { echo "ROUGE: memory door (admit) missing at ${_lpp_porte:-?}: $_lpp_nom not started"; return 1; }
  alleger_memoire_hote 2>/dev/null || true
  place_hote "$_lpp_max" || true
  vm_figee_cede "$_lpp_max" "$@" || true
  systemctl reset-failed "$_lpp_unite.service" 2>/dev/null || true
  # shellcheck disable=SC2046 # hote_linux and unite_porte are word lists on purpose (empty under native Linux)
  # PORTE_RAPPORT=<file>: admit writes its door waits there (porte_ms reads them); without one, the report of the bench
  # step that waits for this job (ADMIT_WAIT_REPORT, set by assay). The unit gets no environment from here, so it is
  # set on the unit; WSL hands it to Windows' admit translated (`/p`), like chemin_vers_windows.
  # 🛑 23/12/2026 (pass 1797986914): the step's report stopped here; 49 s waited at the door judged as VM start. Guard 98.
  _lpp_rapport=${PORTE_RAPPORT:-${ADMIT_WAIT_REPORT:-}}
  _lpp_env=; [ -z "$_lpp_rapport" ] || _lpp_env="--setenv=ADMIT_WAIT_REPORT=$_lpp_rapport"
  [ -z "$_lpp_env" ] || [ "$ATELIER" != wsl ] || _lpp_env="$_lpp_env --setenv=WSLENV=ADMIT_WAIT_REPORT/p"
  # shellcheck disable=SC2086 # _lpp_env and _lpp_cpu are word lists on purpose (empty: no report, no core kept busy)
  systemd-run --quiet --collect --unit="$_lpp_unite" --description="$_lpp_nom" --working-directory=/ $_lpp_env \
    "$_lpp_porte" run --name "$_lpp_nom" --max "$_lpp_max" $_lpp_cpu --priority "$_lpp_rang" --no-window $(unite_porte "$_lpp_unite") \
    ${PORTE_BESOIN:+--needs "$PORTE_BESOIN"} ${PORTE_CEDE:+--yields} \
    -- $(hote_linux "$_lpp_unite") "$@"
}
# declarer_besoin <unit> <name> <needed job>: THE ONE way a script says to the door « I use this job until I end »
# (admit `--needs`: the door tells a used job from an abandoned one by that fact, never by an exemption). The
# declaration ends with the calling script, killed included (`tail --pid=$$`), and WORKS on nothing: 0 core (above),
# 512 MB = the smallest measured ceiling under which WSL's interop still starts. Guard 98 refuses another copy.
# 🛑 One unit PER CALLER (`-$$`): 25/12/2026, a pass started in the second after the last one found that one's unit still
# ending, was refused by systemd (« already loaded ») and played with its VM undeclared: free to be stopped under it.
declarer_besoin() {
  PORTE_BESOIN=$3 lancer_par_porte "$1-$$" "$2" 512 0 tail --pid=$$ -f /dev/null
}
# bail_porte <unit> <name> <MB> <release command...>: memory held OUTSIDE any process (a tmpfs zone) declared to the
# door as a LEASE (admit DESIGN.md section 12, `admit hold --stops-when-idle`), THE ONE copy (guard 12). Operator,
# 18/12/2026: « if there is memory it stays; if not, that is automatic »: no timer gives it back, the door does,
# only when a request WAITS for room. The release runs as root in this system (vers_linux); its non-zero exit
# (zone in use) keeps the lease held and declines the ask. A lease is counted as already used (never twice: its
# memory is already out of « memory left »). Re-declared at each call: the previous unit stopped first (one lease).
bail_porte() {
  _bp_unite=$1 _bp_nom=$2 _bp_mo=$3; shift 3
  case $_bp_mo in ''|*[!0-9]*|0) echo "ROUGE: $_bp_nom: no size for the lease (« $_bp_mo »): not declared"; return 1;; esac
  _bp_porte=$(porte_memoire)
  [ -n "$_bp_porte" ] && [ -x "$_bp_porte" ] || { echo "ROUGE: memory door (admit) missing at ${_bp_porte:-?}: lease $_bp_nom not declared"; return 1; }
  _bp_u=; [ "$(id -u)" = 0 ] || _bp_u=--user
  systemctl $_bp_u stop "$_bp_unite.service" 2>/dev/null || true   # none yet: not an error (callers run set -e)
  systemctl $_bp_u reset-failed "$_bp_unite.service" 2>/dev/null || true
  # shellcheck disable=SC2046 # vers_linux is a word list on purpose (empty under native Linux)
  systemd-run $_bp_u --quiet --collect --unit="$_bp_unite" --description="$_bp_nom" --working-directory=/ \
    "$_bp_porte" hold --name "$_bp_nom" --mb "$_bp_mo" --stops-when-idle -- $(vers_linux) "$@"
}
# The exit code of a job killed at the door's ceiling. ⚠️ THE ONE copy in the workshop: forge reads it as
# `ceiling-exit` in forge.conf (another file format, so written twice) and guard 134 holds both equal.
CODE_PLAFOND=12
# A build STARVED under its ceiling is not killed: the kernel drops its file pages and reads them again, without end and
# without a word (23/12/2026: 11 s of CPU in 257 s, 297 028 stops at the ceiling, 6.5 GB free; WSL has no PSI, so forge
# cannot see it there; native Linux: forge reads PSI and cuts by itself).
# etouffe <cpu us> <seconds> <stops at the ceiling>: true when the job got under a tenth of ONE core while the kernel
# stopped it at its ceiling more than 100 times a second. BOTH: a busy build at its ceiling is healthy, an idle one too.
etouffe() { [ "$1" -lt $(($2 * 100000)) ] && [ "$3" -gt $(($2 * 100)) ]; }
# surveiller_plafond <cgroup> <witness> <step s> <steps>: runs INSIDE the scope, ends as soon as its parent closes the pipe
# on its input. Starved for every step in a row = witness written, then the job killed as the kernel does at a ceiling
# (every process of the scope but its parent, which still writes the count).
surveiller_plafond() {
  _sp_n=0 _sp_c= _sp_m=
  while :; do
    _sp_cpu=$(awk '$1 == "usage_usec" { print $2 }' "$1/cpu.stat"); _sp_max=$(awk '$1 == "max" { print $2 }' "$1/memory.events")
    if [ -n "$_sp_c" ] && etouffe $((_sp_cpu - _sp_c)) "$3" $((_sp_max - _sp_m)); then _sp_n=$((_sp_n + 1)); else _sp_n=0; fi
    if [ "$_sp_n" -ge "$4" ]; then
      echo "$(($3 * $4))" > "$2"
      for _sp_p in $(cat "$1/cgroup.procs"); do [ "$_sp_p" = "$$" ] || [ "$_sp_p" = "$BASHPID" ] || kill -KILL "$_sp_p" 2>/dev/null; done
      return 0
    fi
    _sp_c=$_sp_cpu _sp_m=$_sp_max
    read -r -t "$3" _; [ $? -gt 128 ] || return 0 # DECLARED time: undecidable (slow or starved), a rate needs two looks
  done
}
# sous_plafond_porte <command...>: runs a heavy job ADMITTED BY FORGE (cargo, makepkg) under the ceiling the memory
# door counted for it, as a hard kernel ceiling. THE ONE copy (compiler.sh, paquet.sh; guard 12).
#  - WSL (POWERSHELL set): Windows' job object cannot reach WSL's memory, so the job runs in a systemd scope with
#    MemoryMax = ADMIT_CEILING_MB, no swap: it can never take more than Windows counted (06/12/2026: PC frozen twice).
#    No number (started outside forge) = REFUSED, code 11; killed at the ceiling = code 12 (forge's `ceiling-exit`).
#  - Native Linux: forge's door already holds the caller in its scope: the command runs as is.
#  - PLAFOND_SURVEILLE=1 (a build ONLY: it starts again at no loss): starved for 30 s = the same code 12, so forge starts it
#    again with more room. 🛑 NEVER for installer.sh: a half installed PC, and pacstrap waits on its disk at its ceiling.
sous_plafond_porte() {
  [ -n "${POWERSHELL:-}" ] || { "$@"; return; }
  case ${ADMIT_CEILING_MB:-} in ''|*[!0-9]*) echo "REFUSED: no memory ceiling from the door (ADMIT_CEILING_MB): build only through compiler.ps1 or forge."; return 11;; esac
  # A killed scope stays « failed » with Result=oom-kill until reset (measured 06/12/2026: 300 MB under 50 ⇒ 137, oom-kill).
  # 🛑 The scope carries the name forge gave (FORGE_WSL_SCOPE, forge_decide::wsl_scope): the memory door reads THAT
  #    scope's memory instead of counting the whole ceiling as « may still take » while the same pages already sit
  #    in vmmemWSL (counted twice: a VM or a second build beside it refused for memory nobody held, 08/12/2026).
  #    A name outside [A-Za-z0-9._-] or none (an older forge) = the former name: the build is counted whole, safe.
  _spp_unite=porte-plafond-$$
  case ${FORGE_WSL_SCOPE:-} in ''|*[!A-Za-z0-9._-]*) ;; *) _spp_unite=$FORGE_WSL_SCOPE ;; esac
  # 🛑 THE KERNEL'S OWN COUNT (memory.events of the scope), read by the job's parent INSIDE the scope, before it goes
  #    (23/12/2026: cargo killed at 3 858 MB, its scope « Deactivated successfully »: systemd saw the scope empty before
  #    it handled the kill, Result said success, forge read an ordinary 137 and never started again with more room).
  #    `trap : TERM`: systemd ends a scope hit by a kill, the parent still writes the count; its children, not trapped, end.
  #    systemd's Result stays the witness when the kernel picks the parent itself. NEVER Result alone. Guard 114 plays it.
  # 🛑 PLAFOND_SHMEM_MB = the RAM disk pages the kernel charged to THIS job (memory.stat, empty = not said): a file
  #    rewritten in a tmpfs is new memory for the job and frees an older job's, so the disk's own growth reads 0
  #    (23/12/2026: a build that wrote « 0 MB » killed at 1 324 MB with 2 jobs of 417). compiler.sh reports it to forge.
  _spp_noyau=$(mktemp) PLAFOND_SHMEM_MB= _spp_pas=0; [ -z "${PLAFOND_SURVEILLE:-}" ] || _spp_pas=${PLAFOND_PAS_S:-5}
  systemd-run --scope --quiet --unit="$_spp_unite" --property="MemoryMax=${ADMIT_CEILING_MB}M" --property=MemorySwapMax=0 -- \
    bash -c "$(declare -f etouffe surveiller_plafond)"'
      trap : TERM; t=$1 pas=$2 tours=$3; shift 3; g=/sys/fs/cgroup$(sed -n "s/^0:://p" /proc/self/cgroup)
      if [ "$pas" = 0 ]; then "$@"; c=$?
      else exec {w}> >(surveiller_plafond "$g" "$t.etouffe" "$pas" "$tours"); v=$!; "$@" {w}>&-; c=$?; exec {w}>&-; wait "$v"; fi
      cat "$g/memory.events" "$g/memory.stat" > "$t"; exit $c' plafond "$_spp_noyau" "$_spp_pas" "${PLAFOND_TOURS:-6}" "$@"
  _spp_code=$?
  _spp_tues=$(awk '$1 == "oom_kill" { print $2 }' "$_spp_noyau")
  PLAFOND_SHMEM_MB=$(awk '$1 == "shmem" { print int(($2 + 1048575) / 1048576) }' "$_spp_noyau"); rm -f "$_spp_noyau"
  if [ -s "$_spp_noyau.etouffe" ]; then
    echo "STARVED UNDER ITS MEMORY CEILING: $1 got almost no CPU for $(cat "$_spp_noyau.etouffe") s under $ADMIT_CEILING_MB MB, reading its own files back: stopped, to start again with more room (code $CODE_PLAFOND)."; _spp_code=$CODE_PLAFOND
    rm -f "$_spp_noyau.etouffe"
  elif [ "${_spp_tues:-0}" -gt 0 ] || [ "$(systemctl show -P Result "$_spp_unite.scope" 2>/dev/null)" = oom-kill ]; then
    echo "OVER ITS MEMORY CEILING: $1 killed at the $ADMIT_CEILING_MB MB the door gave it (code $CODE_PLAFOND)."; _spp_code=$CODE_PLAFOND
  fi
  # 🛑 `|| true`: after a SUCCESS the scope can already be gone, and reset-failed of an absent unit returns 1: a `set -e`
  #    caller (installer-trouver.sh) died with code 1 right after « INSTALLED » (fake PC, 08/12/2026). Guard 114 plays it.
  systemctl reset-failed "$_spp_unite.scope" 2>/dev/null || true
  return $_spp_code
}
# arbre_travail <repository>: tree of the working tree as `git add -A` sees it, the real index left untouched
# (verifier.sh, its mirror). arbre_linux = the same with Linux git; guard 104 compares both on a dirty repository.
arbre_linux() {
  _i=$(mktemp); cp -p "$(git -C "$1" rev-parse --absolute-git-dir)/index" "$_i" 2>/dev/null
  (cd "$1" && GIT_INDEX_FILE=$_i git add -A && GIT_INDEX_FILE=$_i git write-tree); rm -f "$_i"
}

# arbre_de <root>: the git tree of what this folder holds NOW; a frozen copy knows its own (miroir.sh's marker).
arbre_de() { if [ -f "$1/.arbre-miroir" ]; then cat "$1/.arbre-miroir"; else arbre_travail "$1" 2>/dev/null; fi; }

# entrees_de <root> <cargo's input list>: was the programme of this list compiled from what <root> holds? Every build reads
# $ARBRE_COMPILE, whose tree is recorded: its inputs, and they alone, are compared between both trees by git.
# 🛑 31/12/2026 (pass 1798730746): a defect placed on purpose stayed in $ARBRE_COMPILE, its programme newer than every
#    input THERE: called fresh, placed, a route red on healthy code. Dates say « built after », never « built from this ».
#    A folder git cannot read is compiled in place: its dates alone judge. Guard 246.
entrees_de() {
  _a=$(arbre_de "$1") || _a=; [ -n "$_a" ] || return 0
  _m=$(cat "$ARBRE_COMPILE/.arbre-miroir" 2>/dev/null) || return 1
  [ "$_a" != "$_m" ] || return 0
  _l=$(sed -n '1s/^[^:]*: *//p' "$2" | tr ' ' '\n' | sed -n "s|^$ARBRE_COMPILE/||p")
  [ -n "$_l" ] && printf '%s\n' "$_l" | xargs git -c safe.directory='*' -C "$1" diff --quiet "$_m" "$_a" -- 2>/dev/null
}

# etat_git <root>: the folder that holds this checkout's git state (`.git/banc`, `.git/assay` live under it). 🛑 NEVER
# write `<root>/.git/...` in a script: in a copy (assay's mutants copy, a `git worktree`) `.git` is a FILE pointing at
# the real one, and every write under it failed (17/12/2026: « vm_coquille.sh: .git/banc/programme-vm: Not a
# directory », no mutant of the coquille placed in the VM). A `.git` folder is answered at once (fake roots of the
# guards, the mirror's link); otherwise git itself says where its common folder is. Guard 171.
etat_git() {
  if [ -d "${1:-.}/.git" ]; then echo "${1:-.}/.git"
  else git -c safe.directory='*' -C "${1:-.}" rev-parse --path-format=absolute --git-common-dir; fi
}

# depot_voisin <root> <name>: the repository <name> (assay, forge, admit) beside the REAL repository of <root>. 🛑 The
# ONLY way a script finds a neighbour: a frozen copy (/dev/shm, `.git` linked) or a worktree sits elsewhere, and its
# own `../<name>` is something else (19/12/2026: /dev/shm/assay = assay's build output, stale assay kept). Guard 140.
depot_voisin() { echo "$(dirname "$(readlink -f "$(etat_git "$1")")")/../$2"; }
