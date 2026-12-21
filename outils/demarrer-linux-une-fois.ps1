# Next restart into Linux, ONCE ONLY (BootNext), without a boot menu or BIOS (operator, 02/12/2026).
# Microsoft doc (bcdedit /bootsequence): the sequence holds for ONE startup, the original order comes back afterwards;
# the PC's permanent order (displayorder) is NEVER touched.
# Finds, without anything hard-coded: the Linux ESP (outils/esp-linux.ps1, single source); -Disque <no.> (the launcher
# passes the disk it has just installed) restricts to that disk.
# Then the firmware entry whose device is this volume and whose path is
# \EFI\BOOT\BOOTX64.EFI. The firmware only creates this entry after seeing the disk at a startup: missing =
# message (boot menu key, guide on the Desktop), code 3, nothing written.
# Usage (ADMINISTRATOR): outils\demarrer-linux-une-fois.ps1 [-Disque <no.>] [-Appliquer]   (without -Appliquer: read only)
param([switch]$Appliquer, [int]$Disque = -1)
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\esp-linux.ps1"   # Get-EspLinux : source unique
. "$PSScriptRoot\natif.ps1"       # Invoke-Natif
try { $esp = Get-EspLinux -Disque $Disque } catch { Write-Host "REFUSED: $_"; exit 2 }
$vol = $esp.Volume
# Volume{guid} -> \Device\HarddiskVolumeN (kernel name, the one bcdedit shows), through QueryDosDevice (Windows API).
Add-Type -Namespace W -Name K -MemberDefinition '[DllImport("kernel32.dll", CharSet=CharSet.Unicode)] public static extern uint QueryDosDevice(string n, System.Text.StringBuilder b, uint l);'
$b = New-Object System.Text.StringBuilder 512
[void][W.K]::QueryDosDevice($vol.Substring(4).TrimEnd("\"), $b, 512); $noyau = $b.ToString()
Write-Host "Linux ESP: disk $($esp.Partition.DiskNumber) partition $($esp.Partition.PartitionNumber) ($noyau)"
# Blocks of `bcdedit /enum firmware`: read by their CONTENT (GUID, partition=, path), never by the labels (translated).
$id = $null; $entree = $null
foreach ($l in (Invoke-Natif bcdedit /enum firmware) + "") {
  if ($l -match '^\s*$') { if ($entree -and $entree.Dev -eq $noyau -and $entree.Chemin) { $id = $entree.Id }; $entree = $null; continue }
  if (-not $entree) { $entree = @{ Id = $null; Dev = $null; Chemin = $false } }
  if (-not $entree.Id -and $l -match '(\{[0-9a-f-]{36}\})') { $entree.Id = $Matches[1] }
  if ($l -match 'partition=(\\Device\\HarddiskVolume\d+)\s*$') { $entree.Dev = $Matches[1] }
  if ($l -match '\\EFI\\BOOT\\BOOTX64\.EFI\s*$') { $entree.Chemin = $true }
}
if (-not $id) { Write-Host "No boot entry for Linux yet (the PC creates it at its 1st pass): at restart, boot menu key, then the Linux disk (guide on the Desktop)."; exit 3 }
Write-Host "Linux boot entry: $id"
if (-not $Appliquer) { Write-Host "READ ONLY: nothing was written. For the next startup only: -Appliquer"; exit 0 }
Invoke-Natif bcdedit /set "{fwbootmgr}" bootsequence $id | Out-Null
if ($LASTEXITCODE) { Write-Host "REFUSED: bcdedit refused (code $LASTEXITCODE)"; exit 1 }
Write-Host "The NEXT startup will go into Linux, once only; then Windows takes its place back."
