# TRIAL FAKE PC of the universal launcher (installer-linux.ps1), IN RAM (operator, 02/12/2026: « we only write
# when there is no other solution »; measured on 02/12: 5.1 GB written on the SSD by a trial installation).
# Usage (ADMIN, through the door):
#   essai-faux-pc.ps1 -Creer   [-Fichier R:\faux-pc.vhdx]  expandable VHDX disk, GPT: ESP 100 MB + NTFS 20 GB + 110 GB
#                                                         free; plugged; shows « DISK <no.> GUID <guid> »
#   essai-faux-pc.ps1 -Detruire [-Fichier …]              unplugged then deleted
#   essai-faux-pc.ps1 -Installer <installer-linux.ps1 arguments>   installation THROUGH admit (the PC's memory door)
#   essai-faux-pc.ps1 -Bail    [-Fichier …]              the disk's lease at the memory door, declared again
#   essai-faux-pc.ps1 -Preparer [-Fichier …] [-Coffre …]  disk kept (lease declared again) or made: -Creer then -Installer
#   essai-faux-pc.ps1 -Remplacement [-Fichier …] [-Coffre …]  its installed Linux REPLACED (installer-linux.ps1 -Remplacer): a file
#                                                         of its Windows, its other partitions, the startup partition's GUID
#                                                         compared; lines « REPLACE ... ». Disk not ready = -Preparer first
#   essai-faux-pc.ps1 -Chaine  [-Fichier …] [-Coffre <-Bureau folder of the install>]   the WHOLE trial in one command:
#                                                         disk plugged bare into WSL by its GPT GUID, outils/essai-chaine.sh
#                                                         (banc, retour, demarrer ms, mok, connecter, BANC-OS lines) under
#                                                         `admit run --max 256 --needs "fake PC disk"`, ALWAYS unplugged after
#   essai-faux-pc.ps1 -Fenetre [-Fichier …]              the window that opens the installed Linux, tried whole on this disk
#                                                         (outils/essai-fenetre.ps1: both ways, brutal cut, Windows intact)
#                                                         disk not there = made first (-Preparer), by itself
# 🛑 -Installer is the ONLY way to install on the fake PC (installer-linux.ps1 refuses a virtual disk without
#    ADMIT_CEILING_MB; guard 114). The memory it takes lives OUTSIDE its processes (vmmemWSL, RamDyn), so it is
#    declared as --beside: MEASURED on 07/12/2026 when the uncounted trial froze the PC at step 3/8 (vmmemWSL
#    1 400 => 10 700 MB, VHDX 5 200 MB). MEASURED under the ceiling on 08/12/2026 (full install, code 0): WSL scope
#    4 600 MB held (anonymous 308 MB, the rest page cache the kernel reclaims under MemoryMax; 0 OOM; no memory.peak
#    on WSL's 5.15 kernel), R: +5 184 MB. Defaults = those measures (6 144 keeps one GB of margin on R:). 🛑 WSL's part is what
#    the install NEEDS, never its page cache: 28/12/2026, 4 600 asked for 308 used, refused beside an open browser.
#    Split in two (07/12/2026): --max = WSL's part ($BesoinWslMo), given to WSL as ADMIT_CEILING_MB, where
#    installer-trouver.sh runs installer.sh in a systemd scope MemoryMax of that number (sous_plafond_porte: Windows'
#    job never reaches vmmemWSL); --beside = the VHDX on R: ($BesoinDisqueMo), written by the RamDyn driver, which
#    no scope holds.
# 🛑 REFUSAL if the file lands on an SSD or a hard disk (MediaType of Get-PhysicalDisk: measured on 02/12, R: = disk
#    « Arsenal Virtual », MediaType Unspecified; C:, D:, E: = SSD). Never a fake PC on a real disk.
# Expandable: only the WRITTEN blocks take up R: (the installation writes ~5 GB; R: 12 GB of which 6 for the compilation
# zone); free space checked before creating. Guard: tests/statique/71-lanceur.sh.
# remade-when: by tests/banc/faux-pc-porte.sh
param([switch]$Creer, [switch]$Detruire, [switch]$Installer, [switch]$Bail, [switch]$Chaine, [switch]$Preparer, [switch]$Remplacement, [switch]$Fenetre, [string]$Coffre = '',
      [string]$Fichier = 'R:\faux-pc.vhdx', [int]$LibreMinGo = 6,
      [int]$BesoinWslMo = 2048, [int]$BesoinDisqueMo = 6144, [ValidateSet(0, 1, 2)] [int]$Rang = 0, [Parameter(ValueFromRemainingArguments)] [string[]]$Reste)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\natif.ps1"   # Invoke-Natif
function Refus($m) { "REFUSED: $m"; exit 2 }
# 🛑 LEASE at the memory door (admit DESIGN.md section 12, 17/12/2026): the VHDX on R: is memory held outside any
#    process. Left after its chain it held 5.5 GB and a build waited 25 min for nothing. `admit hold` counts it as
#    held and, when ANY request waits for room (idle: it never works), runs -Detruire itself; the trial VM names it
#    in --needs (PORTE_BESOIN, lancer_par_porte) so it is never released under its own chain. ONE lease per file:
#    its `admit hold` pid in <file>.bail, ended by -Detruire (a lease outliving its disk would hold room forever).
function Stop-BailFauxPc {
    $b = "$Fichier.bail"
    if (Test-Path $b) {
        $p = Get-Process -Id ([int](Get-Content $b)) -ErrorAction SilentlyContinue
        if ($p -and $p.ProcessName -eq 'admit') { Stop-Process -Id $p.Id -Force }
        Remove-Item $b -ErrorAction SilentlyContinue
    }
}
function Set-BailFauxPc {
    Stop-BailFauxPc
    $admit = (Get-Command admit -ErrorAction SilentlyContinue).Source
    if (-not $admit -or -not (Test-Path $Fichier)) { return }
    $mo = [Math]::Max(1, [int]((Get-Item $Fichier).Length / 1MB))
    # Its voice kept (17/12/2026: a lease ended in silence, its cause unreadable): admit's messages AND the release's
    # output (-Detruire runs as its child) go to <file>.bail.log and .bail.out, read after any end.
    # 🛑 NEVER `Start-Process -RedirectStandard*` for the lease (garde 165): PowerShell 5.1 then creates the child with
    #    INHERITED handles, and the lease, which outlives this script by design, kept the CALLER's output pipe open:
    #    17/12/2026, the admin job reading `-Bail 2>&1` waited for that pipe's end forever. Started through the shell
    #    (ShellExecute: nothing inherited), cmd.exe writes the two files; the lease's pid is cmd's admit child.
    # 🛑 Start-Process (PowerShell 5.1) joins -ArgumentList with spaces and quotes NOTHING: every value holding a space
    #    carries its own quotes. 17/12/2026: « fake PC disk » arrived as 3 words, admit refused, the lease never existed.
    $ligne = "`"`"$admit`" hold --name `"fake PC disk`" --mb $mo --stops-when-idle -- powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Detruire -Fichier `"$Fichier`" 1>`"$Fichier.bail.out`" 2>`"$Fichier.bail.log`"`""
    $c = Start-Process -FilePath cmd.exe -WindowStyle Hidden -PassThru -ArgumentList @('/d', '/c', $ligne)
    # Announced only once the DOOR shows it (asked of `admit status`, bounded), never on a started process alone.
    $vu = $false; $p = $null
    for ($i = 0; $i -lt 50 -and -not $c.HasExited; $i++) {
        if (-not $p) { $p = Get-CimInstance Win32_Process -Filter "ParentProcessId=$($c.Id) AND Name='admit.exe'" | Select-Object -First 1 }
        if ($p) { Set-Content -Path "$Fichier.bail" -Value $p.ProcessId }
        if ($p -and (& $admit status 2>&1 | Out-String) -match 'fake PC disk') { $vu = $true; break }
        Start-Sleep -Milliseconds 100
    }
    if (-not $vu) { Stop-BailFauxPc; Refus "lease NOT held: $(Get-Content "$Fichier.bail.log" -Raw -ErrorAction SilentlyContinue)" }
    "LEASE fake PC disk: $mo MB held at the memory door (released by -Detruire when a request needs the room)"
}
if (@($Creer, $Detruire, $Installer, $Bail, $Chaine, $Preparer, $Remplacement, $Fenetre | Where-Object { $_ }).Count -ne 1) { Refus 'say -Creer, -Detruire, -Installer, -Bail, -Chaine, -Preparer, -Remplacement or -Fenetre' }
if ($Preparer) {
    # A fake PC READY for -Chaine, made by itself (19/12/2026, operator: « fais passer par la porte, fais tout »): the
    # lease's release IS -Detruire, so after the door gave its room back the next trial finds no disk (measured
    # 19/12: R: empty, the single launch could not play the chain). Disk there = its lease declared again (-Bail,
    # idempotent); absent = -Creer, then -Installer on THAT disk, its model READ on it (the installer's yes), the
    # password folder = -Coffre (default: faux-pc-bureau beside the disk, the one -Chaine reads). Each step is THIS
    # script in its own process, so every refusal keeps its name. Played by tests/banc/faux-pc-porte.sh.
    if (-not $Coffre) { $Coffre = Join-Path (Split-Path -Parent $Fichier) 'faux-pc-bureau' }
    $moi = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $PSCommandPath, '-Fichier', $Fichier)
    # 🛑 A disk is kept ONLY with its password beside it: on 19/12/2026 a disk kept without linux-mot-de-passe*.txt in
    #    -Coffre was said READY, then -Chaine refused (no login possible), the whole chain unplayed. Unusable = made again.
    # 🛑 ...and ONLY once its installation FINISHED (`$Fichier.installe`, written by -Installer on code 0 alone): on
    #    20/12/2026 (pass 1797776891) the door refused the install (code 4), the disk stayed EMPTY, the next two launches
    #    kept it READY and the chain died on « mount … on , » (no Arch partition at all). Guard 176.
    $mdpLa = [bool](Get-ChildItem -Path $Coffre -Filter 'linux-mot-de-passe*.txt' -ErrorAction SilentlyContinue)
    $installe = Test-Path "$Fichier.installe"
    if ((Test-Path $Fichier) -and -not ($mdpLa -and $installe)) {
        "FAKE PC UNUSABLE: password in $Coffre $mdpLa, installation finished $installe; the disk is made again"
        Invoke-Natif powershell.exe @moi -Detruire; if ($LASTEXITCODE) { Refus "unusable fake PC not destroyed (code $LASTEXITCODE)" }
    }
    if (Test-Path $Fichier) { Invoke-Natif powershell.exe @moi -Bail; $c = $LASTEXITCODE; "FAKE PC READY: $Fichier kept (lease code $c)"; exit $c }
    $sortie = @(Invoke-Natif powershell.exe @moi -Creer); $c = $LASTEXITCODE; $sortie
    $n = ($sortie | Select-String -Pattern '^DISQUE (\d+) GUID' | Select-Object -First 1).Matches.Groups[1].Value
    if ($c -or -not $n) { Refus "fake PC not created (code $c)" }
    $disque = Get-Disk -Number ([int]$n); $modele = $disque.FriendlyName
    # 🛑 The size asked is the free space READ on the disk just made, never the installer's default (20/12/2026:
    #    -TailleGo 200 asked of a 110 GB fake disk, « no disk has 200 GB free », the whole chain unplayed). Guard 176.
    $tailleGo = [int][math]::Floor($disque.LargestFreeExtent / 1GB)
    New-Item -ItemType Directory -Force -Path $Coffre | Out-Null
    Invoke-Natif powershell.exe @moi -Installer -Disque $n -Bureau $Coffre -Oui $modele -TailleGo $tailleGo
    $c = $LASTEXITCODE; "FAKE PC PREPARED: disk $n ($modele), install code $c"; exit $c
}
# THE ONE WAY A TRIAL TAKES THE FAKE PC'S DISK (-Fenetre, -Chaine, -Remplacement): declared in use, then ready. 28/12/2026: written in
# -Fenetre alone; -Chaine, short of room for a minute after an install, made the door free its own disk before its first line.
# Guard 221: whoever asks the door with « --needs fake PC disk », or replaces its Linux, calls this first.
function Use-FauxPc {
    # 🛑 The disk is DECLARED in use by ANOTHER live job, before that room is asked. A request's own --needs is only its last
    #    resort: 26/12/2026, the room was short for a minute (WSL's cache after the install) and the trial made the door
    #    destroy the very disk it was going to try. Needed by a live job = never released, the trial waits. Guard 221.
    $admit = (Get-Command admit -ErrorAction SilentlyContinue).Source
    if (-not $admit) { Refus 'admit missing: no trial of the fake PC runs outside the memory door' }
    # 🛑 Declared FIRST, the disk looked at AFTER, made here when it is not there: 28/12/2026, right after an install (WSL's
    #    cache still held, 2,746 MB left), the declaration itself waited for room and the door freed the disk for it.
    $usage = "`"`"$admit`" run --name `"fake PC user`" --max 128 --needs `"fake PC disk`" -- powershell.exe -NoProfile -Command `"Wait-Process -Id $PID`" >nul 2>`"$Fichier.usage.log`"`""
    $u = Start-Process -FilePath cmd.exe -WindowStyle Hidden -PassThru -ArgumentList @('/d', '/c', $usage)
    $vu = $false
    for ($i = 0; $i -lt 100 -and -not $u.HasExited -and -not $vu; $i++) { $vu = (& $admit status 2>&1 | Out-String) -match 'fake PC user'; Start-Sleep -Milliseconds 100 }
    if (-not $vu) { Refus "the disk is not declared in use at the door: $(Get-Content "$Fichier.usage.log" -Raw -ErrorAction SilentlyContinue)" }
    . "$PSScriptRoot\linux-au-repos.ps1"; $eteint = Test-WslEteint
    $dossier = @(if ($Coffre) { '-Coffre', $Coffre })
    $img = if (Test-Path $Fichier) { Get-DiskImage -ImagePath $Fichier -ErrorAction SilentlyContinue }
    # 🛑 ...and made again when its installation never FINISHED: 28/12/2026, an install refused by the door left an EMPTY
    #    disk plugged, the next trial tried its window on it (« no Linux on /dev/sdc »). -Preparer judges it, in one place.
    if (-not ($img -and $img.Attached -and (Test-Path "$Fichier.installe"))) {
        Invoke-Natif powershell.exe -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath -Preparer -Fichier $Fichier @dossier
        if ($LASTEXITCODE) { Refus "no fake PC to try (-Preparer code $LASTEXITCODE)" }
        Stop-WslRallume $eteint
    }
}
if ($Remplacement) {
    # AN INSTALLED LINUX REPLACED, as its owner does it (28/12/2026: the launcher skipped such a disk without a word, so nobody
    # had ever tried). Planted before: a file in the fake Windows (must stay), one on the old Linux's startup partition (must go).
    if (-not $Coffre) { $Coffre = Join-Path (Split-Path -Parent $Fichier) 'faux-pc-bureau' }
    $moi = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $PSCommandPath, '-Fichier', $Fichier)
    Use-FauxPc
    . "$PSScriptRoot\esp-linux.ps1"; . "$PSScriptRoot\version-linux.ps1"
    $n = (Get-DiskImage -ImagePath $Fichier | Get-Disk).Number
    function Read-Etat {   # what the replacement must leave, and what it must change
        $esp = Get-EspLinux $n; $parts = @(Get-Partition -DiskNumber $n | Sort-Object Offset)
        [pscustomobject]@{ Esp = $esp
            Gardees = ($parts | Where-Object Offset -lt $esp.Partition.Offset | ForEach-Object { "$($_.PartitionNumber) $($_.Offset) $($_.Size) $($_.Guid)" }) -join ';'
            Depart = "$($esp.Partition.Offset) $($esp.Partition.Size) $($esp.Partition.Guid)"; Linux = @($parts | Where-Object { Test-PartitionLinux $_ }).Count }
    }
    $win = (Get-Partition -DiskNumber $n | Get-Volume | Where-Object FileSystemLabel -eq 'FAUXWIN').Path
    $ecrit = [guid]::NewGuid().ToString(); [IO.File]::WriteAllText("${win}witness.txt", $ecrit)
    $a = Read-Etat; [IO.File]::WriteAllText("$($a.Esp.Volume)old-linux.txt", $ecrit)
    Invoke-Natif powershell.exe @moi -Installer -Disque $n -Remplacer -Bureau $Coffre -Oui (Get-Disk -Number $n).FriendlyName
    $c = $LASTEXITCODE; $b = Read-Etat; $rouges = 0
    $e = Get-EtatLinux (Read-MarqueLinux $b.Esp.Volume) (Get-Date)
    $vus = [ordered]@{
        "install code $c" = $c -eq 0
        "the partitions of Windows are the same" = $a.Gardees -and $a.Gardees -eq $b.Gardees
        "the file of Windows is the same" = $(try { [IO.File]::ReadAllText("${win}witness.txt") } catch { '' }) -eq $ecrit
        "the old Linux is gone" = -not [IO.File]::Exists("$($b.Esp.Volume)old-linux.txt")
        "one Linux, its startup partition at the same place with the same GUID" = $b.Linux -eq 1 -and $a.Depart -eq $b.Depart
        "its version is said to Windows ($($e.Version), $($e.Etat))" = $e.Etat -eq 'ok'
    }
    foreach ($v in $vus.Keys) { if (-not $vus[$v]) { $rouges++ }; "REPLACE $(if ($vus[$v]) { 'VERT ' } else { 'ROUGE' }) $v" }
    "REPLACE FIN $rouges"; exit [int]($rouges -gt 0)
}
# -Bail: (re)declares the lease of a disk already there (made before leases, or its lease process ended), idempotent.
if ($Bail) { if (-not (Test-Path $Fichier)) { Refus "$Fichier missing: no disk to lease" }; Set-BailFauxPc; exit 0 }
if ($Fenetre) {
    Use-FauxPc
    # 🛑 --max covers the virtual PC started inside (a ceiling is inherited, 26/12/2026: 512 left it no room): its 2,748 MB
    #    door job (2 GB, the least the window gives) + this trial's own scripts. Room asked for nothing is waited for: 28/12/2026, 5,400 + 512 (56 used by the
    #    declaration) refused after 10 min for 800 MB nobody was going to touch.
    $admit = (Get-Command admit -ErrorAction SilentlyContinue).Source
    if (-not $admit) { Refus 'admit missing: the window trial never runs outside the memory door' }
    # 🛑 LAST before the door: the install above leaves Linux awake. 28/12/2026: asked before it, the window was 900 MB short
    #    and the door, out of any other room, took back the very disk of the trial. Guard 228.
    . "$PSScriptRoot\linux-au-repos.ps1"; Clear-LinuxAuRepos 3052 -PatienceS 600
    $rendre = @(if (Test-WslEteint) { '-RendreWsl' })
    Invoke-Natif $admit run --name fake-pc-window --max 3052 --priority $Rang --needs 'fake PC disk' '--' powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\essai-fenetre.ps1" -Fichier $Fichier @rendre
    exit $LASTEXITCODE
}
if ($Chaine) {
    # THE TRIAL CHAIN as ONE command (17/12/2026: it lived in throwaway scripts run by the admin door, retyped at each
    # trial). The disk is found by ITS FILE (Get-DiskImage), its identity handed to WSL as the GPT GUID (= lsblk PTUUID,
    # never a /dev/sdX nor a number written anywhere), the password folder as a Linux path (WSLENV /p).
    # 🛑 The disk goes through Use-DisqueWsl (disque-wsl.ps1, guard 71): offline, `wsl --mount --bare`, the chain,
    #    then ALWAYS unmount and online in its `finally`. A disk left plugged in WSL keeps R: held, -Detruire stuck (03/12).
    # 🛑 The chain runs under `admit run --needs "fake PC disk"`: a waiting build then never releases the disk's lease
    #    in the middle of the chain (17/12). --max 256, never --learn: admit refuses --learn with --wsl-unit (the memory
    #    lives in the scope). 256: scripts only, 4 MB held on 28/12, the trial VM is its own door job; 64 made WSL
    #    answer « cmd.exe: Invalid argument ».
    Use-FauxPc
    $admit = (Get-Command admit -ErrorAction SilentlyContinue).Source
    if (-not $admit) { Refus 'admit missing: the fake PC chain never runs outside the memory door' }
    $img = if (Test-Path $Fichier) { Get-DiskImage -ImagePath $Fichier -ErrorAction SilentlyContinue }
    if (-not ($img -and $img.Attached)) { Refus "$Fichier is not plugged (-Creer, then -Installer first)" }
    $d = $img | Get-Disk
    if (-not $Coffre) { $Coffre = Join-Path (Split-Path -Parent $Fichier) 'faux-pc-bureau' }
    if (-not (Get-ChildItem -Path $Coffre -Filter 'linux-mot-de-passe*.txt' -ErrorAction SilentlyContinue)) { Refus "no linux-mot-de-passe*.txt in $Coffre (the -Bureau folder of -Installer)" }
    $distro = 'archlinux'
    $w = (Invoke-Natif wsl.exe -d $distro wslpath -a ((Split-Path -Parent $PSScriptRoot) -replace '\\', '/')).Trim()
    $env:ESSAI_PTUUID = "$($d.Guid)".Trim('{}').ToLower()
    $env:ESSAI_COFFRE = $Coffre
    $env:WSLENV = if ($env:WSLENV) { "ESSAI_PTUUID/u:ESSAI_COFFRE/p:$($env:WSLENV)" } else { 'ESSAI_PTUUID/u:ESSAI_COFFRE/p' }
    "fake PC chain: disk $($d.Number), GPT $env:ESSAI_PTUUID"
    . "$PSScriptRoot\disque-wsl.ps1"   # Use-DisqueWsl: the ONE door that plugs a disk into WSL and gives it back
    $script:code = 1
    try {
        Use-DisqueWsl -Numero $d.Number -Travail {
            # 🛑 Its WSL work lives in a scope NAMED to the door (--wsl-unit): otherwise admit counts the same pages twice
            #    and refuses (17/12/2026; a first version hid wsl.exe behind powershell.exe and got through unseen).
            $unite = "faux-pc-chaine-$PID"
            Invoke-Natif $admit run --max 256 --name fake-pc-chain --needs 'fake PC disk' --wsl-unit "$distro/$unite.scope" '--' wsl.exe -d $distro -u root -e systemd-run --quiet --scope --collect "--unit=$unite" sh "$w/outils/essai-chaine.sh"
            $script:code = $LASTEXITCODE
        }
    } catch { "REFUSED: $($_.Exception.Message)"; exit 2 }
    "chain code $script:code (disk unplugged from WSL, online again)"
    exit $script:code
}
if ($Installer) {
    # Waits for room (never --no-wait: the room must exist BEFORE the first package); rank 0, nothing waits on it.
    $admit = (Get-Command admit -ErrorAction SilentlyContinue).Source
    if (-not $admit) { Refus 'admit missing: the fake PC is never installed outside the memory door' }
    # 🛑 A VHDX ALREADY WRITTEN already holds its blocks on R: (RamDyn): counted again as --beside, the door waited
    # forever IN SILENCE (17/12/2026: 4 600 + 6 144 + floor 3 072 MB asked while the 5 511 MB file was already in
    # « memory left »; two reinstalls hung 12 min each, nothing written). Only what the file can still GROW is beside.
    $deja = if (Test-Path $Fichier) { [int]((Get-Item $Fichier).Length / 1MB) } else { 0 }
    $BesoinDisqueMo = [Math]::Max(512, $BesoinDisqueMo - $deja)
    . "$PSScriptRoot\linux-au-repos.ps1"
    # WSL's freed pages go back to Windows BEFORE the door counts (like forge's make-room and lancer_par_porte): on
    # 08/12/2026 the door saw 8 942 MB right after -Creer and refused; dropped and compacted, 14 128 MB. Guard 114.
    $distro = 'archlinux'; $i = if ($Reste) { [array]::IndexOf($Reste, '-Distro') } else { -1 }; if ($i -ge 0) { $distro = $Reste[$i + 1] }
    # 🛑 Only a WSL ALREADY AWAKE has anything to give, and an idle one is stopped LAST: from there to the door, not a word
    #    to WSL. 28/12/2026: stopped, then woken by this very cache drop, it held 1 GB more beside its whole part already
    #    asked (--max): 300 MB short for ten minutes, refused. Guard 228.
    if (-not (Test-WslEteint)) {
        $w = (Invoke-Natif wsl.exe -d $distro wslpath -a ((Split-Path -Parent $PSScriptRoot) -replace '\\', '/')).Trim()
        Invoke-Natif wsl.exe -d $distro -u root '--' sh "$w/coquille/outils/rendre-cache.sh" | Out-Null
    }
    Clear-LinuxAuRepos ($BesoinWslMo + $BesoinDisqueMo) -PatienceS 600
    # The install's WSL work (installer.sh under sous_plafond_porte) runs in a scope WE name, passed to the door:
    # admit reads that scope's memory instead of counting the whole ceiling while vmmemWSL holds the same pages
    # (counted twice, 09/12/2026). FORGE_WSL_SCOPE = the scope name sous_plafond_porte takes (lieux.sh), handed to
    # WSL by WSLENV. Guard 114.
    $env:FORGE_WSL_SCOPE = "faux-pc-$PID"
    "fake PC install: asking the door for $BesoinWslMo MB in WSL + $BesoinDisqueMo MB beside (VHDX already $deja MB)"
    $env:WSLENV = if ($env:WSLENV) { "FORGE_WSL_SCOPE:$($env:WSLENV)" } else { 'FORGE_WSL_SCOPE' }
    # The lease is ended first: during the install its room is counted by --beside (never twice), re-leased after.
    Stop-BailFauxPc
    Invoke-Natif $admit run --name 'fake PC install' --max $BesoinWslMo --beside $BesoinDisqueMo --priority $Rang --wsl-unit "$distro/faux-pc-$PID.scope" '--' powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\installer-linux.ps1" @Reste
    $code = $LASTEXITCODE
    # The disk's « installation finished » mark: code 0 ONLY (-Preparer keeps nothing else). Guard 176.
    if ($code -eq 0) { Set-Content -Encoding ascii -Path "$Fichier.installe" -Value (Get-Date -Format o) } else { Remove-Item "$Fichier.installe" -ErrorAction SilentlyContinue }
    Set-BailFauxPc
    exit $code
}
$lettre = (Split-Path -Qualifier $Fichier).TrimEnd(':')
$disque = Get-Partition -DriveLetter $lettre | Get-Disk
$phys = Get-PhysicalDisk | Where-Object { "$($_.DeviceId)" -eq "$($disque.Number)" }
if ($phys -and @('SSD', 'HDD') -contains "$($phys.MediaType)") { Refus "$Fichier is on a real disk ($($phys.FriendlyName), $($phys.MediaType)): the fake PC lives in RAM" }
$script = Join-Path (Split-Path -Parent $Fichier) 'faux-pc.diskpart.txt'
function Invoke-ScriptDiskpart($lignes) { $lignes | Set-Content -Encoding ascii $script; $s = Invoke-Natif diskpart.exe /s $script; Remove-Item $script; $s }
if ($Detruire) {
    # The lease first (its own release calls this: then its pid is the caller's parent, stopped after we return).
    # 🛑 NEVER `$bail` here: PowerShell names ignore case, `$bail` IS the [switch]$Bail parameter (17/12/2026: a string
    #    assigned to it = « cannot convert to SwitchParameter », -Detruire dead). Shared gate `ps-param-shadow` (assay gates).
    $fichierBail = "$Fichier.bail"
    if ((Test-Path $fichierBail) -and [int](Get-Content $fichierBail) -ne (Get-CimInstance Win32_Process -Filter "ProcessId=$PID").ParentProcessId) { Stop-BailFauxPc }
    Remove-Item "$Fichier.installe" -ErrorAction SilentlyContinue
    # 🛑 Unplugged from WSL FIRST (03/12: plugged bare for the fake PC's bench, `wsl --mount --bare`): otherwise the
    #    disk stays held by WSL. Number READ on the image, never assumed; not plugged ⇒ non-zero code ignored.
    $img = if (Test-Path $Fichier) { Get-DiskImage -ImagePath $Fichier -ErrorAction SilentlyContinue }
    if ($img -and $img.Attached) { Invoke-Natif wsl.exe --unmount "\\.\PHYSICALDRIVE$(($img | Get-Disk).Number)" | Out-Null }
    if (Test-Path $Fichier) { Invoke-ScriptDiskpart @("select vdisk file=`"$Fichier`"", 'detach vdisk') | Out-Null; Remove-Item $Fichier }
    # 🛑 The RAM disk gives a deleted file's memory back to Windows only on TRIM: measured 08/12/2026, VHDX deleted =
    #    6 425 => 6 373 MB left at the door; ReTrim = 11 297 MB in 3.4 s. Without it the next -Installer was refused.
    # 🛑 The disk IS destroyed by now: a retrim refused never makes this fail, or admit keeps a lease on nothing. 28/12/2026:
    #    « another optimization is in progress » (the disque-ram service, each minute), 5,700 MB counted for a file gone, and
    #    every later lease refused. The other one's end is waited for, 20 s at most; past it that service gives the room back.
    for ($i = 1; $i -le 20; $i++) {
        try { Optimize-Volume -DriveLetter $lettre -ReTrim -ErrorAction Stop | Out-Null; break }
        catch { if ($i -eq 20) { "retrim left to the disque-ram service: $($_.Exception.Message)" } else { Start-Sleep -Seconds 1 } }
    }
    # The lease's pid LAST: gone before, a destruction that fails half-way leaves a lease nobody can find any more.
    Remove-Item $fichierBail -ErrorAction SilentlyContinue
    "FAKE PC DESTROYED: $Fichier"; exit 0
}
if (Test-Path $Fichier) { Refus "$Fichier already exists (-Detruire first)" }
$libre = (Get-Volume -DriveLetter $lettre).SizeRemaining / 1GB
if ($libre -lt $LibreMinGo) { Refus ("{0:N1} GB free on {1}: {2} required" -f $libre, $lettre, $LibreMinGo) }
Invoke-ScriptDiskpart @("create vdisk file=`"$Fichier`" maximum=133120 type=expandable", "select vdisk file=`"$Fichier`"", 'attach vdisk',
    'convert gpt', 'create partition efi size=100', 'format fs=fat32 quick', 'create partition primary size=20480',
    'format fs=ntfs quick label=FAUXWIN') | Out-Null
$d = Get-DiskImage -ImagePath $Fichier | Get-Disk
"DISQUE $($d.Number) GUID $($d.Guid) TAILLE $([math]::Round($d.Size / 1GB)) Go"
Set-BailFauxPc
