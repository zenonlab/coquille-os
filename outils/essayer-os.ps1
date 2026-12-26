# THE OS TRIED IN A WINDOW ON WINDOWS (operator, 20/12/2026: « I'll look for bugs myself » before the real PC): a virtual
# PC of its own, started on the install key the first time, on its own disk afterwards. Nothing of Windows is touched.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File essayer-os.ps1 [-Installe [-NumeroDisque <n>]] [-Neuf] [-Raccourci] [-SansEcran <pipe> [-Garder]]
#   (nothing)    opens the window on a system apart: on the install key first, on its own disk afterwards.
#   -Installe    the Linux installed on this PC, the same session as at a real startup
#                (essayer-os/installed-disk.ps1: Windows' side out of reach). ASKED FOR only, until proven on a whole trial.
#   -Garder      with -SansEcran: what the trial writes is kept (proof that the real startup finds it again).
#   -Neuf        forgets the installed system: the next window starts on the key again.
#   -Raccourci   writes the shortcut on the desktop, nothing else (with -Installe: the shortcut opens the installed Linux).
#   -SansEcran   for the trials of this script: no window, nothing kept on the disk, driven by QMP on \\.\pipe\<pipe>
#                (QEMU starts once somebody opened it). Never the network: this QEMU cannot open [::1], and 127.0.0.1 can be dead.
# A Windows QEMU, not WSL's: only a real Windows window can take the Windows key (win32-kbd-hook.c), and the OS lives on it.
# 🛑 The program comes from qemu.weilnetz.de (the address winget gives), PINNED by sha256, opened in its own folder, never
#    installed: no driver, no service, nothing in the registry. Removing it = deleting $Dossier.
# 🛑 Started from the shortcut there is no console: a refusal, a wait or a first preparation is SAID on the screen (Show-Mot),
#    in the PC's language (essayer-os/textes.<language>.txt), never a click that does nothing.
# 🛑 Through the memory door (admit), like every virtual PC: never beside a bench that needs the room.
param([switch]$Neuf, [switch]$Raccourci, [switch]$Installe, [string]$SansEcran, [switch]$Garder, [int]$NumeroDisque = -1)
$ErrorActionPreference = 'Stop'
$Version = '20261218'
$Sha = '43314f79211c787b33cbee2647fd7dadeb95d805643c34613279663177a1e64a'
$Dossier = Join-Path $env:LOCALAPPDATA 'coquille-essai'
$Qemu = Join-Path $Dossier "qemu-$Version"
$Disque = Join-Path $Dossier 'disque.qcow2'
$Reglages = Join-Path $Dossier 'reglages-uefi.fd'
$Cle = '\\wsl.localhost\archlinux\var\lib\coquille-cle\coquille.iso'
$MemoireMo = 4096; $Coeurs = 4
. "$PSScriptRoot\essayer-os\installed-disk.ps1"

$Textes = Join-Path $PSScriptRoot "essayer-os\textes.$((Get-UICulture).TwoLetterISOLanguageName).txt"
if (-not (Test-Path $Textes)) { $Textes = Join-Path $PSScriptRoot 'essayer-os\textes.en.txt' }
$Mots = @{}
foreach ($l in Get-Content $Textes -Encoding UTF8) { if ($l -match '^([a-z_]+)=(.*)$') { $Mots[$Matches[1]] = $Matches[2].Replace('\n', "`n") } }

function Show-Mot([string]$Texte, [int]$Secondes = 0) {
  # Silent in a trial: nobody is there to close it.
  if (-not $SansEcran) { $null = (New-Object -ComObject WScript.Shell).Popup($Texte, $Secondes, $Mots.title, 64) }
}
function Stop-Refus([string]$Texte) { Write-Host "REFUSED: $Texte"; Show-Mot ($Mots.refused -f $Texte); exit 2 }
trap { Stop-Refus "$_" }
function Invoke-Arch([string[]]$Commande) { & wsl.exe -d archlinux -u root -e $Commande; if ($LASTEXITCODE -ne 0) { Stop-Refus "$($Commande -join ' '): code $LASTEXITCODE" } }
function Get-CheminArch([string]$Chemin) { (& wsl.exe -d archlinux -e wslpath -u ($Chemin -replace '\\', '/')).Trim() }

function Install-Qemu {
  # Opened beside then renamed: a folder that carries the name is always whole.
  if (Test-Path $Qemu) { return }
  Show-Mot $Mots.preparing 6
  $archive = Join-Path $Dossier 'qemu.exe'; $neuf = "$Qemu.neuf"
  & curl.exe -sfL -C - -o $archive "https://qemu.weilnetz.de/w64/2026/qemu-w64-setup-$Version.exe"
  if ($LASTEXITCODE -ne 0) { Stop-Refus "QEMU not downloaded (curl $LASTEXITCODE)" }
  if ((Get-FileHash $archive -Algorithm SHA256).Hash -ne $Sha) { Remove-Item $archive -Force; Stop-Refus 'QEMU: unexpected sha256, file erased' }
  Invoke-Arch @('7z', 'x', '-y', '-bso0', "-o$(Get-CheminArch $Dossier)/qemu-$Version.neuf", (Get-CheminArch $archive), '*.dll', 'qemu-system-x86_64w.exe', 'qemu-system-x86_64.exe', 'qemu-img.exe', 'share/*.rom', 'share/*.bin', 'share/keymaps', 'COPYING')
  # The firmware the key's own trial is proven with (essai.sh).
  foreach ($f in 'OVMF_CODE.4m.fd', 'OVMF_VARS.4m.fd') { Copy-Item "\\wsl.localhost\archlinux\usr\share\edk2\x64\$f" $neuf }
  Move-Item $neuf $Qemu; Remove-Item $archive -Force
}
function Write-Raccourci {
  $lien = Join-Path ([Environment]::GetFolderPath('Desktop')) "$($Mots.shortcut).lnk"
  $l = (New-Object -ComObject WScript.Shell).CreateShortcut($lien)
  $l.TargetPath = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
  $l.Arguments = "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$PSCommandPath`"$(if ($Installe) { ' -Installe' })"
  $l.Save(); Write-Host "shortcut: $lien"
}
function Get-Arguments {
  # What does not change from one start to the next; the key only while nothing is installed.
  $a = @('-name', 'coquille', '-machine', 'q35', '-accel', 'whpx', '-m', $MemoireMo, '-smp', $Coeurs, '-L', "$Qemu\share",
    '-drive', "if=pflash,format=raw,readonly=on,file=$Qemu\OVMF_CODE.4m.fd", '-drive', "if=pflash,format=raw,file=$Reglages",
    '-drive', $(if ($Compose) { "if=none,id=cible,$Compose" } else { "if=none,id=cible,format=qcow2,discard=unmap,file=$Disque" }),
    # A REAL disk goes through virtio: behind QEMU's nvme the firmware found nothing to start on it, the same bytes in a file
    # started (measured 26/12/2026, four 6 s starts).
    '-device', $(if ($Compose) { 'virtio-blk-pci,drive=cible' } else { 'nvme,serial=essai,drive=cible' }),
    '-device', 'qemu-xhci', '-device', 'usb-tablet', '-nic', 'user,model=virtio-net-pci')
  if (-not $Compose -and -not (Test-Installe)) { $a += @('-drive', "if=none,id=cle,format=raw,readonly=on,file=$Cle", '-device', 'usb-storage,drive=cle') }
  if ($SansEcran) { return $a + @(if (-not $Garder) { '-snapshot' }) + @('-vga', 'std', '-display', 'none', '-chardev', "pipe,id=qmp,path=$SansEcran", '-object', 'monitor-qmp,id=essai,chardev=qmp') }
  $a + @('-device', 'virtio-vga-gl', '-display', 'sdl,gl=es', '-audiodev', 'dsound,id=son', '-device', 'ich9-intel-hda', '-device', 'hda-duplex,audiodev=son')
}
function Test-Installe {
  # An installed system weighs 5.4 GB (measured 23/12/2026); below 4, the installation was cut: it starts again on the key.
  (Test-Path $Disque) -and (Get-Item $Disque).Length -gt 4GB
}

if ($Raccourci) { Write-Raccourci; exit 0 }
if (Get-Process 'qemu-system-x86_64w' -ErrorAction SilentlyContinue) { Stop-Refus $Mots.already }
$null = New-Item -ItemType Directory -Force $Dossier
if ($Neuf) { Remove-Item $Disque, $Reglages -Force -ErrorAction SilentlyContinue }
Install-Qemu
$Compose = $null
$linux = if ($Installe) { Get-InstalledLinux $NumeroDisque }
if ($Installe -and -not $linux) { Stop-Refus 'no Linux installed on this PC' }
if ($linux) {
  $moi = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
  if (-not $moi.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    # Windows gives a disk to an administrator only: its own question, once per opening.
    Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Installe -NumeroDisque $NumeroDisque"
    exit 0
  }
  # One per disk: a trial on another disk never touches the settings of this PC's own Linux.
  $Reglages = Join-Path $Dossier "reglages-uefi-$($linux.Id).fd"
  if (-not (Test-Path $Reglages)) { Copy-Item "$Qemu\OVMF_VARS.4m.fd" $Reglages }
  $Compose = New-ComposedDisk $linux $Dossier "$Qemu\qemu-img.exe"
} elseif (-not (Test-Installe)) {
  if (-not (Test-Path $Cle)) { Stop-Refus $Mots.no_key }
  Remove-Item $Disque, $Reglages -Force -ErrorAction SilentlyContinue
  & "$Qemu\qemu-img.exe" create -q -f qcow2 $Disque 120G
  Copy-Item "$Qemu\OVMF_VARS.4m.fd" $Reglages
}
$programme = if ($SansEcran) { 'qemu-system-x86_64.exe' } else { 'qemu-system-x86_64w.exe' }
# The door waits in silence: said once when the window is not there after a few seconds (this script's end comes first
# when it opens and closes at once).
$guet = $null
if (-not $SansEcran) {
  $guet = Start-Job -ArgumentList $PID, $Mots.waiting, $Mots.title {
    param($script, $texte, $titre)
    Wait-Process -Id $script -Timeout 6 -ErrorAction SilentlyContinue
    if ((Get-Process -Id $script -ErrorAction SilentlyContinue) -and -not (Get-Process 'qemu-system-x86_64w' -ErrorAction SilentlyContinue)) {
      $null = (New-Object -ComObject WScript.Shell).Popup($texte, 30, $titre, 64)
    }
  }
}
& admit.exe run --name 'OS tried in a window' --max ($MemoireMo + 700) --cores $Coeurs --priority 2 -- "$Qemu\$programme" @(Get-Arguments)
$code = $LASTEXITCODE
if ($guet) { Remove-Job $guet -Force }
if ($code -eq 4) { Stop-Refus $Mots.gave_up }
if ($code -eq 5) { Show-Mot $Mots.stopped; exit 5 }
if ($code -ne 0) { Stop-Refus "QEMU: code $code" }
exit 0
