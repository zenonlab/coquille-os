# THE OS TRIED IN A WINDOW ON WINDOWS (operator, 20/12/2026: « I'll look for bugs myself » before the real PC): a virtual
# PC of its own, started on the install key the first time, on its own disk afterwards. Nothing of Windows is touched.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File essayer-os.ps1 [-Installe [-NumeroDisque <n>]] [-Neuf] [-Raccourci] [-Image <file>] [-SansEcran <pipe> [-Garder] [-Vue]]
#   (nothing)    opens the window on a system apart: on the install key first, on its own disk afterwards.
#   -Installe    the Linux installed on this PC, the same session as at a real startup
#                (essayer-os/installed-disk.ps1: Windows' side out of reach). ASKED FOR only, until proven on a whole trial.
#   -Garder      with -SansEcran: what the trial writes is kept (proof that the real startup finds it again).
#   -Vue         with -SansEcran: the window a person gets, its image and its sound, driven by the same pipe. 🛑 Without it a
#                trial never sees them: the real window had never been opened, it died at once (27/12/2026).
#   -Neuf        forgets the installed system: the next window starts on the key again.
#   -Image       the install image (.iso) to start on; without it: coquille.iso beside the project, the one made on this PC, else
#                the window asks for the file.
#   -Raccourci   writes the shortcut on the desktop, nothing else (with -Installe: the shortcut opens the installed Linux).
#   -SansEcran   for the trials of this script: no window, nothing kept on the disk, driven by QMP on \\.\pipe\<pipe>
#                (QEMU starts once somebody opened it). Never the network: this QEMU cannot open [::1], and 127.0.0.1 can be dead.
# A Windows QEMU, not WSL's: only a real Windows window can take the Windows key (win32-kbd-hook.c), and the OS lives on it.
# On ANY Windows 10/11, nothing else to install (27/12/2026): 7-Zip opens the archive, the firmware is the archive's own, the
# memory door (admit) serves when it is there. WSL is needed only to MAKE the install image.
# 🛑 The programs come from qemu.weilnetz.de (the address winget gives) and 7-Zip's releases, PINNED by sha256, opened in their folder, never
#    installed: no driver, no service, nothing in the registry. Removing it = deleting $Dossier.
# 🛑 Started from the shortcut there is no console: a refusal, a wait or a first preparation is SAID on the screen (Show-Mot),
#    in the PC's language (essayer-os/textes.<language>.txt), never a click that does nothing.
# 🛑 Through the memory door (admit), like every virtual PC: never beside a bench that needs the room. A PC without admit:
#    the free memory is read before the start, refused if the window does not fit.
param([switch]$Neuf, [switch]$Raccourci, [switch]$Installe, [string]$SansEcran, [switch]$Garder, [switch]$Vue, [int]$NumeroDisque = -1, [string]$Image, [int]$MemoireMo = 4096)
$ErrorActionPreference = 'Stop'
$Version = '20261218'
$Programmes = @(
  @{ Nom = 'qemu.exe'; Url = "https://qemu.weilnetz.de/w64/2026/qemu-w64-setup-$Version.exe"; Sha = '43314f79211c787b33cbee2647fd7dadeb95d805643c34613279663177a1e64a' }
  # Two steps: only 7z.exe opens QEMU's installer, and only 7zr.exe is given as a lone file.
  @{ Nom = '7zr.exe'; Url = 'https://github.com/ip7z/7zip/releases/download/26.06/7zr.exe'; Sha = 'e80db2dad715a6c5adabe292d31ed54e11f4e9b99ca349827b50573b175891bc' }
  @{ Nom = '7z-x64.exe'; Url = 'https://github.com/ip7z/7zip/releases/download/26.06/7z2606-x64.exe'; Sha = '9b697f65ecc2d9b0152f5ee96d72dde522a7827690349d9307935dacf40f42ec' }
)
$Dossier = Join-Path $env:LOCALAPPDATA 'coquille-essai'
# The last number moves with what the folder holds: a folder of another number is an old one, removed.
$Qemu = Join-Path $Dossier "qemu-$Version-2"
$Disque = Join-Path $Dossier 'disque.qcow2'
$Reglages = Join-Path $Dossier 'reglages-uefi.fd'
$Session = Join-Path $Dossier 'session.txt'
$Cle = $null
$Compte = $null
# The OS gets what the PC can lend, from $MemoireMinMo to $MemoireMo (29/12/2026: 4 GB or nothing, the window was refused after ten
# minutes on a PC of 32 GB whose browser was open, 3.7 GB still to give).
. "$PSScriptRoot\essayer-os\room.ps1"   # $AutourMo
$MemoireMinMo = 2048; $Coeurs = 4
$PlaceGo = 15   # the disk of an installed system: 5.4 GB just installed, 11.6 with a whole session (27/12/2026)
# What draws the window. 🛑 Never `gl=`, never virtio-vga-gl: the image would then depend on the card and its driver. Measured
# 27/12/2026 on an AMD card, nobody having opened the window before: `gl=es` dies at once (« compile vertex error »), `gl=on`
# dies without a word when the OS takes the screen. This one asks nothing of the card.
# 🛑 Never `sdl`: at startup, the window in front and the mouse on it, a virtual processor changes the title and waits for the
# window, which waits for that processor: frozen for good (28/12/2026, stacks read, made again at will). gtk only changes the
# mouse pointer there. `grab-on-hover` holds the keyboard only while the mouse is on the picture: the net under Start-Clavier,
# which gives every key to the OS as soon as the window is in front (essayer-os/keyboard.cs). The OS takes the size of its
# window, which gtk opens at 640x480 (a menu cut in two): Start-Taille gives it a real one; enlarged, the picture grows too.
$Affichage = @('-device', 'virtio-vga', '-display', 'gtk,show-menubar=off,show-tabs=off,zoom-to-fit=on,grab-on-hover=on')
$Journal = Join-Path $Dossier 'window.log'
$Touches = "coquille-keys-$PID"   # the pipe of the keyboard, this window's alone
if (-not $SansEcran) { $Vue = $true }   # a person always gets the window
# 🛑 What only one option uses is loaded under `if ($Option) {`: that line tells which trial proves it (essai-cle.sh).
if ($Installe) { . "$PSScriptRoot\essayer-os\installed-disk.ps1" }

. "$PSScriptRoot\mots.ps1"   # Read-Mots: the texts, in the PC's language
$Mots = Read-Mots (Join-Path $PSScriptRoot 'essayer-os')

function Show-Mot([string]$Texte, [int]$Secondes = 0) {
  # Silent in a trial: nobody is there to close it.
  if (-not $SansEcran) { $null = (New-Object -ComObject WScript.Shell).Popup($Texte, $Secondes, $Mots.title, 64) }
}
function Stop-Refus([string]$Texte) { Write-Host "REFUSED: $Texte"; Show-Mot ($Mots.refused -f $Texte); exit 2 }
trap { Stop-Refus "$_" }
function Get-Nom([string]$F) {
  # 🛑 How a file is named to QEMU, ALWAYS: from our own folder, where it starts. Its command line is read in the PC's old
  # code page and split on commas: measured 27/12/2026, an accent, a Polish or Chinese letter, a comma in the person's name, and no window.
  if ($F.StartsWith("$Dossier\")) { return $F.Substring($Dossier.Length + 1) }
  if ($F -match '[^\x20-\x7E]') {
    # Elsewhere (the image in somebody's downloads): its folder is reached by a link of ours, taken away at the next one.
    $nom = Split-Path -Leaf $F; $lien = Join-Path $Dossier 'image'
    if ($nom -match '[^\x20-\x7E]') { Stop-Refus $Mots.rename }
    if (Test-Path $lien) { [IO.Directory]::Delete($lien) }
    $null = New-Item -ItemType Junction -Path $lien -Value (Split-Path $F)
    $F = "image\$nom"
  }
  $F.Replace(',', ',,')
}
function Get-Programme($P) {
  # Downloaded, then checked, before anybody opens it.
  $f = Join-Path $Dossier $P.Nom
  & curl.exe -sfL -C - -o (Get-Nom $f) $P.Url
  if ($LASTEXITCODE -ne 0) { Stop-Refus "$($P.Nom) not downloaded (curl $LASTEXITCODE)" }
  if ((Get-FileHash $f -Algorithm SHA256).Hash -ne $P.Sha) { Remove-Item $f -Force; Stop-Refus "$($P.Nom): unexpected sha256, file erased" }
  $f
}
function Open-Archive([string]$Outil, [string]$Archive, [string]$Vers, [string[]]$Fichiers) {
  & $Outil x -y -bso0 -bsp0 "-o$Vers" $Archive @Fichiers
  if ($LASTEXITCODE -ne 0) { Stop-Refus "$(Split-Path -Leaf $Archive) not opened (7-Zip $LASTEXITCODE)" }
}
function New-ReglagesVierges([string]$Fichier) {
  # The settings of a firmware never started: empty flash, the two headers edk2 writes in it (a volume of 540672 bytes, its
  # variables, its work area). The archive has none for this firmware; compared to edk2's own file, byte for byte (27/12/2026).
  $b = New-Object byte[] 540672
  for ($i = 0; $i -lt $b.Length; $i++) { $b[$i] = 255 }
  $entetes = @{ 0 = '000000000000000000000000000000008d2bf1ff96768b4ca9852747075b4f5000400800000000005f465648fffe04004800afb80000000284000000001000000000000000000000782cf3aa7b949a43a1802e144ec37792b8ff03005afe000000000000'
    0x41000 = '2b29589e687c7d49a0ce6500fd9f1b952caf2c64feffffffe00f000000000000' }
  foreach ($o in $entetes.Keys) { $h = $entetes[$o]; for ($i = 0; $i -lt $h.Length; $i += 2) { $b[$o + $i / 2] = [Convert]::ToByte($h.Substring($i, 2), 16) } }
  [IO.File]::WriteAllBytes($Fichier, $b)
}
function Install-Qemu {
  # Opened beside then renamed: a folder that carries the name is always whole.
  if (Test-Path $Qemu) { return }
  Show-Mot $Mots.preparing 6
  $neuf = "$Qemu.neuf"; $outils = "$Qemu.7z"
  Remove-Item $neuf, $outils -Recurse -Force -ErrorAction SilentlyContinue
  $archive, $petit, $grand = $Programmes | ForEach-Object { Get-Programme $_ }
  Open-Archive $petit $grand $outils @('7z.exe', '7z.dll')
  Open-Archive "$outils\7z.exe" $archive $neuf @('*.dll', 'qemu-system-x86_64w.exe', 'qemu-system-x86_64.exe', 'qemu-img.exe', 'share\*.rom', 'share\*.bin', 'share\keymaps', 'share\edk2-x86_64-code.fd', 'share\edk2-licenses.txt', 'COPYING')
  foreach ($f in 'qemu-system-x86_64w.exe', 'share\edk2-x86_64-code.fd') { if (-not (Test-Path "$neuf\$f")) { Stop-Refus "QEMU's archive has no $f" } }
  New-ReglagesVierges "$neuf\blank-settings.fd"
  Move-Item $neuf $Qemu
  Remove-Item $outils -Recurse -Force; Remove-Item $archive, $petit, $grand -Force
  Get-ChildItem $Dossier -Directory -Filter 'qemu-*' | Where-Object FullName -ne $Qemu | Remove-Item -Recurse -Force
}
function Find-Image {
  # The image given, the one beside the project, the one this PC made; else the person shows it.
  if ($Image) { if (Test-Path $Image) { return $Image }; Stop-Refus "$Image does not exist" }
  foreach ($f in (Join-Path (Split-Path $PSScriptRoot) 'coquille.iso'), '\\wsl.localhost\archlinux\var\lib\coquille-cle\coquille.iso') {
    if (Test-Path $f -ErrorAction SilentlyContinue) { return $f }
  }
  if ($SansEcran) { Stop-Refus $Mots.no_key }
  Add-Type -AssemblyName System.Windows.Forms
  $q = New-Object System.Windows.Forms.OpenFileDialog
  $q.Title = $Mots.choose_image; $q.Filter = "$($Mots.image) (*.iso)|*.iso"
  if ($q.ShowDialog() -ne 'OK') { Stop-Refus $Mots.no_key }
  $q.FileName
}
function Assert-Virtualisation {
  # Asked to Windows itself (WHvCapabilityCodeHypervisorPresent): without it QEMU dies with a code nobody understands.
  if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { Stop-Refus $Mots.arm }
  Add-Type -Namespace Coquille -Name Hyperviseur -MemberDefinition '[DllImport("WinHvPlatform.dll")] public static extern int WHvGetCapability(int code, out int value, int size, out int written);'
  $la = 0; $n = 0
  try { $r = [Coquille.Hyperviseur]::WHvGetCapability(0, [ref]$la, 4, [ref]$n) } catch [DllNotFoundException] { $r = -1 }
  if ($r -eq 0 -and $la) { return }
  # Two causes, two gestures: turned off in the PC's own settings (BIOS), or a feature of Windows not ticked.
  if (@(Get-CimInstance Win32_Processor)[0].VirtualizationFirmwareEnabled) { Stop-Refus $Mots.no_hypervisor } else { Stop-Refus $Mots.no_firmware }
}
function Assert-Disque {
  # A disk that fills up freezes the OS in the middle of its installation: said before the first byte.
  if ((New-Object IO.DriveInfo $Dossier.Substring(0, 1)).AvailableFreeSpace -lt $PlaceGo * 1GB) { Stop-Refus ($Mots.no_disk -f $PlaceGo) }
}
function Get-Son {
  # A PC with no loudspeaker plugged has no DirectSound to open: the OS then gets a silent card, never a dead window.
  Add-Type -Namespace Coquille -Name Son -MemberDefinition '[DllImport("winmm.dll")] public static extern int waveOutGetNumDevs();'
  if ([Coquille.Son]::waveOutGetNumDevs() -gt 0) { 'dsound' } else { 'none' }
}
function Get-Memoire($PlaceMo) {
  # $AutourMo: what QEMU takes beside the OS; 256: what the other programs may take between this reading and the start. Unreadable = the most.
  if ($null -eq $PlaceMo) { return $MemoireMo }
  [int][Math]::Max($MemoireMinMo, [Math]::Min($MemoireMo, [Math]::Floor(($PlaceMo - $AutourMo - 256) / 256) * 256))
}
function Test-Place([long]$LibreKo, [long]$EngageableKo) { [Math]::Min($LibreKo, $EngageableKo) -ge ($MemoireMo + $AutourMo) * 1024 }

function Write-Raccourci {
  $lien = Join-Path ([Environment]::GetFolderPath('Desktop')) "$($Mots.shortcut).lnk"
  $l = (New-Object -ComObject WScript.Shell).CreateShortcut($lien)
  $l.TargetPath = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
  $l.Arguments = "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$PSCommandPath`"$(if ($Installe) { ' -Installe' })"
  $l.Save(); Write-Host "shortcut: $lien"
}
function New-CompteDuJour {
  # The disk prepared with the owner's session (outils/essayer-session.sh, session.txt says for whom) keeps no login: Claude's
  # login of the day is handed at each opening by the firmware's table, systemd lays it at startup (systemd-tmpfiles(8),
  # credential tmpfiles.extra). 🛑 WITHOUT what renews it: two PCs renewing one login throw each other out. It ends within
  # hours; the window opened again brings a fresh one.
  $la = Join-Path $env:USERPROFILE '.claude\.credentials.json'
  if (-not ((Test-Path $Session) -and (Test-Path $la))) { return }
  $u = (Get-Content $Session -TotalCount 1).Trim()
  $c = (Get-Content $la -Raw -Encoding UTF8 | ConvertFrom-Json).claudeAiOauth | Select-Object * -ExcludeProperty refresh*
  if (-not $c.accessToken) { return }
  $64 = { param($t) [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($t)) }
  $ligne = "f+~ /home/$u/.claude/.credentials.json 0600 $u - - $(& $64 (ConvertTo-Json -Compress -Depth 9 @{ claudeAiOauth = $c }))`n"
  $f = Join-Path $Dossier 'login-of-the-day'
  [IO.File]::WriteAllText($f, "io.systemd.credential.binary:tmpfiles.extra=$(& $64 $ligne)")
  $f
}
function Get-Arguments {
  # What does not change from one start to the next; the key only while nothing is installed.
  # -cpu host: without it the OS sees a 2006 processor (no AVX), and programs of today die at once: Claude Code, code 134,
  # its terminal gone in half a second (27/12/2026).
  $a = @('-name', 'coquille', '-machine', 'q35', '-accel', 'whpx', '-cpu', 'host', '-m', $MemoireMo, '-smp', $Coeurs, '-L', (Get-Nom "$Qemu\share"),
    '-drive', "if=pflash,format=raw,readonly=on,file=$(Get-Nom "$Qemu\share\edk2-x86_64-code.fd")", '-drive', "if=pflash,format=raw,file=$(Get-Nom $Reglages)",
    '-drive', $(if ($Compose) { "if=none,id=cible,$Compose" } else { "if=none,id=cible,format=qcow2,discard=unmap,file=$(Get-Nom $Disque)" }),
    # A REAL disk goes through virtio: behind QEMU's nvme the firmware found nothing to start on it, the same bytes in a file
    # started (measured 26/12/2026, four 6 s starts).
    '-device', $(if ($Compose) { 'virtio-blk-pci,drive=cible' } else { 'nvme,serial=essai,drive=cible' }),
    '-device', 'qemu-xhci', '-device', 'usb-tablet', '-nic', 'user,model=virtio-net-pci')
  if (-not $Compose -and -not (Test-Installe)) { $a += @('-drive', "if=none,id=cle,format=raw,readonly=on,file=$Cle", '-device', 'usb-storage,drive=cle') }
  if ($Compte) { $a += @('-smbios', "type=11,path=$(Get-Nom $Compte)") }
  if ($SansEcran) { $a += @(if (-not $Garder) { '-snapshot' }) + @('-chardev', "pipe,id=qmp,path=$SansEcran", '-object', 'monitor-qmp,id=essai,chardev=qmp') }
  if ($SansEcran -and -not $Vue) { return $a + @('-vga', 'std', '-display', 'none') }
  $a + $Affichage + @('-chardev', "pipe,id=keys,path=$Touches", '-object', 'monitor-qmp,id=keyboard,chardev=keys') + @('-audiodev', "$(Get-Son),id=son", '-device', 'ich9-intel-hda', '-device', 'hda-duplex,audiodev=son')
}
function Start-Clavier([string]$Source) {
  # Compiled here, before QEMU: it waits for this pipe to be opened, a failure must be a refusal said, never a window that never comes.
  Add-Type -TypeDefinition ([IO.File]::ReadAllText($Source))
  [Coquille.Keyboard]::Start($Touches)
}
function Start-Taille {
  # A thread of this script, gone with it: the window gets its size as soon as it shows, long before the OS reads it. Never
  # larger than the screen; asked without waiting for the window's answer.
  $fil = [PowerShell]::Create().AddScript({
    Add-Type -Namespace Coquille -Name Cadre -MemberDefinition @'
public struct R { public int L, T, Ri, B; }
[DllImport("user32.dll")] public static extern bool GetWindowRect(System.IntPtr h, out R r);
[DllImport("user32.dll")] public static extern bool GetClientRect(System.IntPtr h, out R r);
[DllImport("user32.dll")] public static extern bool IsWindowVisible(System.IntPtr h);
[DllImport("user32.dll")] public static extern bool SystemParametersInfo(uint a, uint b, out R r, uint c);
[DllImport("user32.dll")] public static extern bool SetWindowPos(System.IntPtr h, System.IntPtr after, int x, int y, int w, int t, uint f);
'@
    do {
      [Threading.Thread]::Sleep(200)
      $w = Get-Process 'qemu-system-x86_64w' -ErrorAction SilentlyContinue | Select-Object -First 1
    } until ($w -and $w.MainWindowHandle -ne 0 -and [Coquille.Cadre]::IsWindowVisible($w.MainWindowHandle))
    $h = $w.MainWindowHandle; $o = New-Object Coquille.Cadre+R; $i = New-Object Coquille.Cadre+R; $e = New-Object Coquille.Cadre+R
    $null = [Coquille.Cadre]::GetWindowRect($h, [ref]$o); $null = [Coquille.Cadre]::GetClientRect($h, [ref]$i)
    $null = [Coquille.Cadre]::SystemParametersInfo(0x30, 0, [ref]$e, 0)
    $l = [Math]::Min(1280 + ($o.Ri - $o.L) - $i.Ri, $e.Ri - $e.L); $t = [Math]::Min(800 + ($o.B - $o.T) - $i.B, $e.B - $e.T)
    # 0x4014: asked and not waited for, order of the windows and focus untouched.
    $null = [Coquille.Cadre]::SetWindowPos($h, [IntPtr]::Zero, $e.L + ($e.Ri - $e.L - $l) / 2, $e.T + ($e.B - $e.T - $t) / 2, $l, $t, 0x4014)
  })
  $null = $fil.BeginInvoke()
}
function Test-Installe {
  # An installed system weighs 5.4 GB (measured 23/12/2026); below 4, the installation was cut: it starts again on the key.
  (Test-Path $Disque) -and (Get-Item $Disque).Length -gt 4GB
}

if ($Raccourci) { Write-Raccourci; exit 0 }
# ONE at a time from the first instant, its wait at the memory door included: the kernel holds the answer and frees it if this
# script dies. Two clicks while it waited gave two openings, the first one's end erasing the login of the other (27/12/2026).
$Seul = New-Object Threading.Mutex($false, 'Local\coquille-window')
$libre = try { $Seul.WaitOne(0) } catch [Threading.AbandonedMutexException] { $true }
if (-not $libre -or (Get-Process 'qemu-system-x86_64w' -ErrorAction SilentlyContinue)) { Stop-Refus $Mots.already }
Assert-Virtualisation
$null = New-Item -ItemType Directory -Force $Dossier
if ($Image -and (Test-Path $Image)) { $Image = (Resolve-Path $Image).ProviderPath }
Set-Location $Dossier   # QEMU starts here: Get-Nom
if ($Neuf) { Remove-Item $Disque, $Reglages, $Session -Force -ErrorAction SilentlyContinue }
Install-Qemu
$Compose = $null
$linux = if ($Installe) { Get-InstalledLinux $NumeroDisque }
if ($Installe -and -not $linux) { Stop-Refus 'no Linux installed on this PC' }
if ($linux) {
  $moi = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
  if (-not $moi.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    # Windows gives a disk to an administrator only: its own question, once per opening. The place goes to that second one.
    $Seul.ReleaseMutex()
    Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Installe -NumeroDisque $NumeroDisque -MemoireMo $MemoireMo"
    exit 0
  }
  # One per disk: a trial on another disk never touches the settings of this PC's own Linux.
  $Reglages = Join-Path $Dossier "reglages-uefi-$($linux.Id).fd"
  $Compose = New-ComposedDisk $linux $Dossier "$Qemu\qemu-img.exe"
} elseif (-not (Test-Installe)) {
  Assert-Disque
  $Cle = Get-Nom (Find-Image)
  Remove-Item $Disque, $Reglages, $Session -Force -ErrorAction SilentlyContinue
  & "$Qemu\qemu-img.exe" create -q -f qcow2 (Get-Nom $Disque) 120G
} else { $Compte = New-CompteDuJour }
if (-not (Test-Path $Reglages)) { Copy-Item "$Qemu\blank-settings.fd" $Reglages }
$programme = if ($SansEcran -and -not $Vue) { 'qemu-system-x86_64.exe' } else { 'qemu-system-x86_64w.exe' }
# The door waits in silence: said once when the window is not there after a few seconds (this script's end comes first
# when it opens and closes at once).
$guet = $null
$porte = Get-Command admit.exe -ErrorAction SilentlyContinue
if ($porte -and -not $SansEcran) {
  $guet = Start-Job -ArgumentList $PID, $Mots.waiting, $Mots.title {
    param($script, $texte, $titre)
    Wait-Process -Id $script -Timeout 6 -ErrorAction SilentlyContinue
    if ((Get-Process -Id $script -ErrorAction SilentlyContinue) -and -not (Get-Process 'qemu-system-x86_64w' -ErrorAction SilentlyContinue)) {
      $null = (New-Object -ComObject WScript.Shell).Popup($texte, 30, $titre, 64)
    }
  }
}
# Room taken by a Linux that does nothing is given back first; not when the image itself is read there (a network path).
if ($porte) { . "$PSScriptRoot\linux-au-repos.ps1" }
if ($porte -and "$Cle" -notlike '\\*') { Clear-LinuxAuRepos ($MemoireMo + $AutourMo) }
if ($porte) { $MemoireMo = Get-Memoire $(try { Get-PlacePorte @(Invoke-Natif admit.exe status) } catch { $null }) }
if ($Vue) { Start-Clavier "$PSScriptRoot\essayer-os\keyboard.cs"; Start-Taille }
$ErrorActionPreference = 'Continue'   # what QEMU says goes to the log, it is no refusal of this script
if ($porte) {
  & admit.exe run --name 'OS tried in a window' --max ($MemoireMo + $AutourMo) --cores $Coeurs --priority 2 -- "$Qemu\$programme" @(Get-Arguments) 2> $Journal
} else {
  $m = Get-CimInstance Win32_OperatingSystem
  # Without the door nobody keeps a floor for Windows: 1 GB is left to it.
  $MemoireMo = Get-Memoire ([Math]::Min($m.FreePhysicalMemory, $m.FreeVirtualMemory) / 1024 - 1024)
  if (-not (Test-Place $m.FreePhysicalMemory $m.FreeVirtualMemory)) { Stop-Refus $Mots.gave_up }
  # A program with a window gives the hand back at once: the pipe waits for its end.
  & "$Qemu\$programme" @(Get-Arguments) 2> $Journal | Out-Null
}
$code = $LASTEXITCODE
if ($Compte) { Remove-Item $Compte -Force -ErrorAction SilentlyContinue }
if ($guet) { Remove-Job $guet -Force }
if ($code -eq 4) { Stop-Refus $Mots.gave_up }
if ($code -eq 5) { Show-Mot $Mots.stopped; exit 5 }
if ($code -ne 0) { Stop-Refus "QEMU: code $code`n$((Get-Content $Journal -ErrorAction SilentlyContinue | Where-Object { $_ -match 'qemu' -and $_ -notmatch 'WHPX|warning' } | Select-Object -Last 2) -join "`n")" }
exit 0
