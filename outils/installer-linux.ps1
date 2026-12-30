# UNIVERSAL LAUNCHER (operator, 02/12/2026: « that it can be installed on any PC »): installs the Linux desktop
# from Windows, without a USB stick, on ANY Windows 10/11 PC in UEFI. Nothing is hard-coded: disk, serial,
# model, space, repository path are READ on the PC.
# Usage (PowerShell ADMINISTRATEUR) :
#   powershell -ExecutionPolicy Bypass -File outils\installer-linux.ps1                 # READ ONLY: plan shown
#   powershell -ExecutionPolicy Bypass -File outils\installer-linux.ps1 -Oui "<model>"  # installs (model = the yes)
#   -Remplacer: a Linux already installed is ERASED and installed again in its own place, Windows and its files untouched
#            (28/12/2026: such a disk was skipped without a word). Same two steps: the plan, then -Oui.
#   Options: -Disque <no.> (otherwise chosen alone) -TailleGo 200 ; read on the PC when not given (pc-depuis-windows.ps1):
#            -Utilisateur <name> -Fuseau Europe/Paris -Clavier "fra FR 0000040c French" -Langue fr_FR.UTF-8
# Steps: 1. guards (UEFI, admin, BitLocker, page file, fast startup); 2. space: free space at the END of the
# disk, otherwise the LAST NTFS partition shrunk (Resize-Partition, minimum size read by Windows); 3. disk off
# line + `wsl --mount --bare`; 4. outils/installer.sh in WSL's Arch (installed if missing); 5. disk given back,
# original partitions COMPARED (same starts; only the shrunk partition changed size); 6. MokManager guide and
# password on the Desktop.
# 🛑 NEVER: erase a table, touch a partition other than the last NTFS one (and, with -Remplacer alone, those of the old Linux:
#    Get-BlocLinux, judged again on the disk by linux-a-remplacer.sh; Windows itself erases none), write the PC's boot order,
#    act without -Oui equal to the exact model of the chosen disk. Any uncertainty = named REFUSAL, before any write.
param([int]$Disque = -1, [int]$TailleGo = 200, [string]$Utilisateur = "", [string]$Oui = "",
      [string]$Fuseau = "", [string]$Clavier = "",
      [string]$Bureau = [Environment]::GetFolderPath("Desktop"),   # trial: a throwaway folder, never the real Desktop
      [string]$Distro = "archlinux", [string]$LieuDistro = "",     # trial of the « new PC » branch: another name, placed on R:
      [switch]$Remplacer,
      [string]$Langue = "")   # system language (en_US.UTF-8 form); empty = Windows' display language, read below
$ErrorActionPreference = "Stop"
function Refus($m) { Write-Host "REFUSED: $m"; exit 2 }
$depot = Split-Path -Parent $PSScriptRoot
. "$PSScriptRoot\linux-gpt.ps1"   # types GPT Linux : source unique
. "$PSScriptRoot\natif.ps1"       # Invoke-Natif: external programs without a fatal error on stderr
. "$PSScriptRoot\pc-depuis-windows.ps1"   # the owner's name, time zone and keyboard, read on this Windows
. "$PSScriptRoot\disque-wsl.ps1"   # Use-DisqueWsl: the disk handed to WSL and always given back
. "$PSScriptRoot\esp-linux.ps1"       # Get-EspLinux: the startup partition of a Linux already there
. "$PSScriptRoot\version-linux.ps1"   # the version that Linux says it has
$env:WSL_UTF8 = "1"

# 1. GARDES
$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) { Refus "to be run as administrator" }
if ($env:firmware_type -and $env:firmware_type -ne "UEFI") { Refus "PC in old BIOS mode ($env:firmware_type): UEFI required" }
if (-not (Get-Command wsl.exe -ErrorAction SilentlyContinue)) { Refus "WSL missing: run « wsl --install --no-distribution », restart, run this launcher again" }
$sb = try { Confirm-SecureBootUEFI } catch { $null }
Write-Host "Secure Boot: $(if ($sb) { 'on (MokManager screen once at the 1st startup)' } elseif ($sb -eq $false) { 'off' } else { 'unreadable' })"
# System language = the PC's display language (Get-UICulture, "fr-FR" => fr_FR.UTF-8) unless -Langue is given.
# 🛑 Refused HERE, before any write, when it is not a plain language_REGION culture (installer.sh refuses it too).
if (-not $Langue) { $Langue = ((Get-UICulture).Name -replace '-', '_') + ".UTF-8" }
if ($Langue -cnotmatch '^[a-z]{2,3}_[A-Z]{2}\.UTF-8$') { Refus "-Langue « $Langue » : expected a UTF-8 locale such as en_US.UTF-8 or fr_FR.UTF-8" }
Write-Host "Language: $Langue"
# Owner's name, time zone and keyboard (23/12/2026: every PC got the operator's name, Paris and a French keyboard).
# 🛑 Shown in the plan and refused HERE when unreadable: never a guess, the option gives it by hand. Guard 201.
if (-not $Utilisateur) { $Utilisateur = Get-UtilisateurPc }
if ($Utilisateur -cnotmatch '^[a-z_][a-z0-9_-]{0,31}$') { Refus "-Utilisateur « $Utilisateur »: small letters, digits, _ and - only, a letter first" }
if (-not $Fuseau) { $Fuseau = Get-FuseauPc }
if ("$Fuseau" -cnotmatch '^[A-Za-z][A-Za-z0-9_+/-]*$') { Refus "time zone of this PC unreadable (« $Fuseau »): give it, e.g. -Fuseau Europe/Paris" }
if (-not $Clavier) { $Clavier = Get-ClavierPc }
if ("$Clavier" -cnotmatch '^[a-z]{3} [A-Z]{2} [0-9a-f]{8}( [A-Za-z0-9 ]+)?$') { Refus "keyboard of this PC unreadable (« $Clavier »): give it, e.g. -Clavier `"fra FR 0000040c French`"" }
$ecrans = Get-EcransPc; if (-not $ecrans) { $ecrans = '-' }   # « - » = Linux places them itself
Write-Host "User: $Utilisateur ; time zone: $Fuseau ; keyboard: $Clavier ; screens: $ecrans"
# Step 6 writes the password and the guide in -Bureau: a missing folder found THERE (08/12/2026, fake PC) meant Linux
# fully written and its password lost. Refused here, before any write. Guard 71 (bureau).
if (-not (Test-Path -LiteralPath $Bureau -PathType Container)) { Refus "-Bureau « $Bureau »: folder missing (the password is written there)" }

# 2. DISK AND SPACE: candidates = non-removable disks, GPT, online; space = free at the end OR last shrinkable NTFS.
# ⚠️ Same floor as installer.sh (« -ge 100 »): refused HERE, before any write (guard 71: both equal).
if ($TailleGo -lt 100) { Refus "-TailleGo ${TailleGo}: 100 GB at least (installer.sh's floor)" }
$besoin = [int64]$TailleGo * 1GB
# Replaced in its own place: the room is the old one's, the floor is enough unless a size is asked for.
if ($Remplacer -and -not $PSBoundParameters.ContainsKey('TailleGo')) { $besoin = 100GB }
$plans = foreach ($d in Get-Disk | Where-Object { $_.PartitionStyle -eq "GPT" -and $_.BusType -notin "USB","SD","File Backed Virtual" -or ($Disque -ge 0 -and $_.Number -eq $Disque) }) {
  if ($Disque -ge 0 -and $d.Number -ne $Disque) { continue }
  $parts = @(Get-Partition -DiskNumber $d.Number | Sort-Object Offset)
  $derniere = $parts[-1]
  $finUtilisee = if ($derniere) { $derniere.Offset + $derniere.Size } else { 0 }
  $libreFin = $d.Size - $finUtilisee - 1MB
  if ($parts | Where-Object { Test-PartitionLinux $_ }) {   # Linux already there (any Linux GPT type): SAID, never skipped in silence
    $ancien = Get-BlocLinux $parts; $nom = "Disk no.$($d.Number) « $($d.FriendlyName) » already holds a Linux"
    $e = try { Get-EtatLinux (Read-MarqueLinux (Get-EspLinux $d.Number).Volume) (Get-Date) } catch { $null }
    $nom += $(if ($e -and $e.Version) { " ($($e.Version), last update $($e.Jours) days ago)" } else { ' (version unknown)' })
    if (-not $Remplacer) { Write-Host "${nom}: left alone. To erase it and install this one in its place: -Disque $($d.Number) -Remplacer"; continue }
    if ($ancien.Refus) { Write-Host "${nom}: it cannot be replaced: $($ancien.Refus)"; continue }
    $garde = @($parts | Where-Object { $_.Offset -lt $ancien.Bloc[0].Offset })
    $place = $d.Size - $(if ($garde) { $garde[-1].Offset + $garde[-1].Size } else { 1MB }) - 1MB
    if ($place -lt $besoin) { Write-Host "${nom}: only $([math]::Round($place/1GB)) GB in its place"; continue }
    [pscustomobject]@{ Disque = $d; Reduire = $null; Libre = $place; Efface = $ancien.Bloc }; continue
  }
  if ($Remplacer) { continue }   # nothing to replace there
  if ($libreFin -ge $besoin) { [pscustomobject]@{ Disque = $d; Reduire = $null; Libre = $libreFin }; continue }
  if ($derniere -and $derniere.DriveLetter -and (Get-Volume -Partition $derniere).FileSystem -eq "NTFS") {
    $min = (Get-PartitionSupportedSize -DiskNumber $d.Number -PartitionNumber $derniere.PartitionNumber).SizeMin
    $cible = $derniere.Size - ($besoin - [math]::Max($libreFin, 0))
    if ($cible -ge $min + 20GB) { [pscustomobject]@{ Disque = $d; Reduire = $derniere; Cible = $cible; Libre = $besoin } }
  }
}
$plans = @($plans | Sort-Object { $_.Disque.IsBoot }, { $_.Reduire -ne $null })   # disk without Windows first, without shrinking first
if ($Remplacer -and -not $plans) { Refus "no Linux to replace" }
if ($Remplacer -and $plans.Count -gt 1) { Refus "several disks hold a Linux: say which one, -Disque <no.>" }
if (-not $plans) { Refus "no disk has $TailleGo GB free at the end nor a last NTFS partition shrinkable by as much" }
$p = $plans[0]; $d = $p.Disque
$efface = @($p.Efface | Where-Object { $_ })
# Identity = GUID of the GPT table (Windows Get-Disk .Guid = Linux lsblk PTUUID): EVERY GPT disk has one, while the
# serial number is missing on some disks (measured on 02/12: empty on a virtual disk).
$guid = "$($d.Guid)".Trim("{}").ToLower()
if (-not $guid) { Refus "disk no.$($d.Number) without a readable GPT identifier" }
Write-Host "Chosen disk: no.$($d.Number) « $($d.FriendlyName) », GPT $guid, $([math]::Round($d.Size/1GB)) GB"
Get-Partition -DiskNumber $d.Number | Sort-Object Offset | ForEach-Object {
  Write-Host ("  {3} no.{0} {1} {2} GB" -f $_.PartitionNumber, $(if ($_.DriveLetter) { "$($_.DriveLetter):" } else { $_.Type }), [math]::Round($_.Size/1GB,1), $(if ($efface.PartitionNumber -contains $_.PartitionNumber) { 'ERASES the old Linux, its files included:' } else { 'keeps' })) }
if ($p.Reduire) { Write-Host "  shrinking: $($p.Reduire.DriveLetter): from $([math]::Round($p.Reduire.Size/1GB,1)) to $([math]::Round($p.Cible/1GB,1)) GB (data kept)" }
# Size SHOWN = the one installer.sh will take: ALL the free space at the end (sgdisk up to the end), never
# $TailleGo, which is only the required minimum (03/12: plan « 100 GB », 110 GB taken on the fake PC).
Write-Host "  Linux: $([math]::Round($p.Libre/1GB,1)) GB at the end of the disk, all the free space (Linux ESP 1 GB + system)"

# Guards of the chosen disk: BitLocker and page file on one of its volumes = refusal (read through the official tool).
$lettres = @(Get-Partition -DiskNumber $d.Number | Where-Object DriveLetter | ForEach-Object { "$($_.DriveLetter):" })
foreach ($l in $lettres) {
  $bl = Get-CimInstance -Namespace root\cimv2\Security\MicrosoftVolumeEncryption -ClassName Win32_EncryptableVolume -Filter "DriveLetter='$l'" -ErrorAction SilentlyContinue
  if ($bl -and $bl.ProtectionStatus -ne 0) { Refus "BitLocker on for ${l}: suspend it first (its recovery key at hand)" }
}
$pf = @((Get-CimInstance Win32_PageFileUsage).Name)
foreach ($f in $pf | Where-Object { $_ }) { if ($lettres -contains $f.Substring(0,2)) { Refus "page file on $($f.Substring(0,2)) (disk to take offline)" } }
if ($d.IsBoot -or $d.IsSystem) { Refus "the chosen disk carries the running Windows: it cannot be taken offline. Install from another disk (-Disque); single disk = USB stick (outside this launcher)" }
$modele = $d.FriendlyName
$wdepot = $null; $partDepot = $null
function Lire-DepotWsl { $script:wdepot = (Invoke-Natif wsl.exe -d $Distro wslpath -a ($depot -replace '\\','/')).Trim() }   # repository seen from Linux
function Pret {   # packages outside Arch's repositories present? (outils/installer-pret.sh); REFUSAL before any write
  Lire-DepotWsl
  $r = Invoke-Natif wsl.exe -d $Distro -u root '--' sh "$script:wdepot/outils/installer-pret.sh"
  if ($LASTEXITCODE) { Refus "$r" }
  Write-Host "  coquille: $r"
  # Partition that HOLDS this repository (read, never a written letter): the installed system mounts it read-only by its
  # GPT GUID (installer.sh's fstab). Named refusal if Linux will not be able to read it.
  $w = "$(Invoke-Natif wsl.exe -d $Distro wslpath -w $r)".Trim()
  $part = Get-Partition -DriveLetter $w.Substring(0,1) -ErrorAction SilentlyContinue
  if (-not $part -or -not $part.Guid) { Refus "coquille repository ($w): partition without a GPT GUID (MBR disk?): the installed system would not find it" }
  if ((Get-Volume -DriveLetter $w.Substring(0,1)).FileSystem -ne 'NTFS') { Refus "coquille repository ($w): non-NTFS volume" }
  $blD = Get-CimInstance -Namespace root\cimv2\Security\MicrosoftVolumeEncryption -ClassName Win32_EncryptableVolume -Filter "DriveLetter='$($w.Substring(0,2))'" -ErrorAction SilentlyContinue
  if ($blD -and $blD.ProtectionStatus -ne 0) { Refus "BitLocker on for $($w.Substring(0,2)) (coquille repository): Linux could not read it" }
  $script:partDepot = $part.Guid.Trim('{}')
  Write-Host "  repository read by the installed system: $w (partition $script:partDepot, read only)" }
$distros = (Invoke-Natif wsl.exe --list --quiet) -replace "`0", ""
if ($distros -contains $Distro) { Pret } else { Write-Host "  WSL's Arch missing: installed then checked before any write to the disk" }
if ($Oui -ne $modele) { Write-Host "READ ONLY: nothing was written. To install: $(if ($efface) { "-Disque $($d.Number) -Remplacer " })-Oui `"$modele`""; exit 0 }
# 🛑 FAKE PC = MEMORY DOOR (07/12/2026, PC frozen: Windows event 2004 at 12:12, vmmemWSL 10.7 GB + RamDyn 6.6 GB): a
#    virtual disk lives on R:, so every package written takes RAM that nobody counted. Its installation DOES go
#    through admit (`essai-faux-pc.ps1 -Installer`, which sets ADMIT_CEILING_MB); without it = REFUSED here, before
#    any write. Read by BusType (Get-Disk), never a name. Guard 114.
if ($d.BusType -eq "File Backed Virtual" -and -not $env:ADMIT_CEILING_MB) { Refus "fake PC (virtual disk held in RAM) installed outside the memory door: run outils\essai-faux-pc.ps1 -Installer" }

# 3. WRITING (the yes = exact model). Fast startup turned off (it locks NTFS disks): Windows setting, reversible.
Set-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power" HiberbootEnabled 0
$avant = Get-Partition -DiskNumber $d.Number | Where-Object { $efface.PartitionNumber -notcontains $_.PartitionNumber } | Sort-Object Offset | Select-Object PartitionNumber, Offset, Size
if ($distros -notcontains $Distro) {   # new PC: WSL's Arch installed, first launch done WITHOUT an interactive shell, then check
  $opt = @("--install", "archlinux", "--name", $Distro, "--no-launch"); if ($LieuDistro) { $opt += "--location", $LieuDistro }
  Invoke-Natif wsl.exe @opt; if ($LASTEXITCODE) { Refus "installing the WSL Arch impossible (code $LASTEXITCODE)" }
  Lire-DepotWsl
  $r = Invoke-Natif wsl.exe -d $Distro -u root '--' sh "$wdepot/outils/wsl-premier-lancement.sh"; if ($LASTEXITCODE) { Refus "$r" }
  Write-Host "  WSL Arch: $r"; Pret }
Invoke-Natif wsl.exe -d $Distro -u root '--' pacman -Sy --needed --noconfirm gptfdisk dosfstools btrfs-progs arch-install-scripts parted git gnupg pacman sbsigntools libarchive binutils openssl curl kmod libxkbcommon | Out-Null
# The Linux name of this keyboard, asked to xkeyboard-config: a refusal comes BEFORE the first write to the disk.
$k = $Clavier -split ' ', 4
$xkb = "$(Invoke-Natif wsl.exe -d $Distro -u root '--' sh "$wdepot/outils/clavier-xkb.sh" $k[0] $k[1] $k[2] "$($k[3])")".Trim()
if ($LASTEXITCODE) { Refus "$xkb" }
Write-Host "Linux keyboard: $xkb"
if ($p.Reduire) { Resize-Partition -DiskNumber $d.Number -PartitionNumber $p.Reduire.PartitionNumber -Size $p.Cible }
# Set BEFORE the -Travail block: a variable born inside it (child scope) is empty after it, and step 6 writes it to the
# Desktop (08/12/2026: « password » with nothing after it). Guard 71 (portee).
$mdp = -join (1..12 | ForEach-Object { "bcdefghknprstuvx"[(Get-Random -Maximum 16)] })   # letters at the same place on every keyboard: the blue screen reads a QWERTY
# Windows' saved Wi-Fi networks carried into Linux (outils/wifi-vers-nm.sh): exported WITH their keys (admin), so the
# folder holds secrets: 🛑 erased in `finally`, whatever happens, and never printed (netsh's output dropped). No Wi-Fi
# service (desktop without Wi-Fi) = nothing exported, nothing carried. Guard 71.
# Graphics cards as Linux modaliases (WSL sees none): the target's kernel picks each driver (pilotes-graphiques.sh).
. "$PSScriptRoot\cartes-modalias.ps1"
$cartes = Get-CartesModalias
# 🛑 « - » = nothing: PowerShell 5.1 DROPS an empty argument, and the next one takes its place (measured 23/12/2026: a PC
#    without Wi-Fi handed its graphics cards over as the Wi-Fi folder). installer-trouver.sh turns « - » back to empty.
if (-not $cartes) { $cartes = '-' }
$remplace = if ($efface) { ($efface | ForEach-Object { "$($_.Guid)".Trim('{}') }) -join ',' } else { '-' }   # GPT GUIDs, judged again on the disk
$wifi = Join-Path $env:TEMP "linux-wifi-$([guid]::NewGuid().ToString('N'))"
New-Item -ItemType Directory -Path $wifi | Out-Null
try {
  Invoke-Natif netsh.exe wlan export profile key=clear "folder=$wifi" | Out-Null
  $wwifi = if (Get-ChildItem $wifi -Filter *.xml) { (Invoke-Natif wsl.exe -d $Distro wslpath -a ($wifi -replace '\\','/')).Trim() } else { '-' }
  try { Use-DisqueWsl -Numero $d.Number -Travail {   # outils/disque-wsl.ps1: offline, handed to WSL, ALWAYS given back
    # 🛑 Password through STANDARD INPUT, never as an argument: an argument can be read in Windows' process list
    #    and in WSL's `ps` during the whole installation (seen on 02/12 on the fake PC). Guard 71.
    $mdp | Invoke-Natif wsl.exe -d $Distro -u root '--' sh "$wdepot/outils/installer-trouver.sh" "$guid" "$Utilisateur" "$script:partDepot" "$Langue" "$wwifi" "$cartes" "$Fuseau" "$xkb" "$remplace" "$ecrans"
    $script:code = $LASTEXITCODE
  } } catch { Refus "$_" }
} finally { Remove-Item -LiteralPath $wifi -Recurse -Force -ErrorAction SilentlyContinue }
# 5. Original partitions compared: same numbers, same starts; equal sizes except the shrunk partition.
$apres = Get-Partition -DiskNumber $d.Number | Sort-Object Offset
foreach ($a in $avant) {
  $b = $apres | Where-Object PartitionNumber -eq $a.PartitionNumber
  if (-not $b -or $b.Offset -ne $a.Offset -or ($b.Size -ne $a.Size -and -not ($p.Reduire -and $a.PartitionNumber -eq $p.Reduire.PartitionNumber))) {
    Refus "partition no.$($a.PartitionNumber) modified: do NOT restart, call Claude" }
}
if ($code) { Refus "Linux installation failed (code $code), Windows partitions intact" }
# 6. Desktop: password and guide of the 1st startup (in the system's language when the repository has it).
# ⚠️ NEVER overwrite a file of the Desktop (02/12: a trial replaced the operator's customised guide): free name found.
function Libre($nom) { $c = Join-Path $Bureau "$nom.txt"; $n = 2; while (Test-Path $c) { $c = Join-Path $Bureau "$nom-$n.txt"; $n++ }; $c }
$fm = Libre "linux-mot-de-passe"; $fg = Libre "guide-premier-demarrage-linux"
"Linux: user $Utilisateur, password $mdp" | Set-Content -Encoding utf8 $fm
# Guide in the system's language: guide-premier-demarrage.<2 letters>.txt when the repository has it (fr), else English.
$guide = "$depot\outils\guide-premier-demarrage.$($Langue.Substring(0,2)).txt"
if (-not (Test-Path $guide)) { $guide = "$depot\outils\guide-premier-demarrage.txt" }
Copy-Item $guide $fg
# Linux's key staged in the firmware (MokNew + MokAuth): the 1st startup shows « Enroll MOK », NEVER shim's disk picker
# (its names and the disk it opens drift apart: 11/12/2026, doc coquille-installateur-shim.md). Password on the pipe.
# 🛑 FAKE PC (virtual disk, BusType read by Get-Disk): the key goes into FILES beside the password (MokNew.bin, MokAuth.bin),
#    NEVER into this PC's firmware: the host is not the machine that boots that disk (16/12/2026: a trial staged its key
#    in the real PC's NVRAM, MokManager would have offered it at the real Linux's next start). `essai-disque.sh demarrer
#    ms <folder>` loads them into the trial VM's firmware. Guard 142.
if ($d.BusType -eq "File Backed Virtual") { $mdp | & "$PSScriptRoot\mok-depuis-windows.ps1" -Disque $d.Number -Sortie $Bureau }
else { $mdp | & "$PSScriptRoot\mok-depuis-windows.ps1" -Disque $d.Number -Appliquer }
if ($LASTEXITCODE) { Write-Host "REFUSED: Linux's key not staged (code $LASTEXITCODE): the 1st startup would need the disk picker"; exit 1 }
# Next startup into Linux, once only (outils/demarrer-linux-une-fois.ps1); without a firmware entry
# (PC that has never seen this disk): code 3, the guide's boot menu stays the way.
& "$PSScriptRoot\demarrer-linux-une-fois.ps1" -Disque $d.Number -Appliquer
Write-Host "INSTALLED. At the next restart: Linux (otherwise boot menu key, list in $fg; disk « $modele »). Password: $fm"
