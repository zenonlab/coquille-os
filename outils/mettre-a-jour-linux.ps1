# Brings the installed Linux's arch-config up to date and leaves it the goal prompt (08/12/2026, hand-over to Linux).
# Usage (ADMINISTRATOR, through the admin door: outils\passer-a-linux.ps1 calls it): outils\mettre-a-jour-linux.ps1
#   -Invite "<prompt for the first Linux session>" [-Disque n] [-Distro archlinux] [-Appliquer]   (without -Appliquer: read only)
#   -Disque: required when several disks hold Linux (the fake PC trial beside the real one), and must be one of them.
# The Linux disk = the ONE disk holding a Linux partition (types: outils/linux-gpt.ps1), never Windows' disk; it is handed
# to WSL by outils/disque-wsl.ps1 (offline, then ALWAYS given back), outils/passage-linux.sh does the Linux side.
# ⚠️ While the disk is offline (seconds), its Windows volumes (E:) disappear: run it right before the restart only.
param([Parameter(Mandatory)][string]$Invite, [int]$Disque = -1, [string]$Distro = "archlinux", [switch]$Appliquer)
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\linux-gpt.ps1"
. "$PSScriptRoot\disque-wsl.ps1"
$disques = @(Get-Partition | Where-Object { Test-PartitionLinux $_ } | Select-Object -ExpandProperty DiskNumber -Unique)
if ($Disque -ge 0) {
  if ($disques -notcontains $Disque) { Write-Output "REFUSED: disk no.$Disque holds no Linux partition"; exit 2 }
  $disques = @($Disque)
}
if ($disques.Count -ne 1) { Write-Output "REFUSED: $($disques.Count) disk(s) holding Linux, exactly one is needed (-Disque n)"; exit 2 }
$d = Get-Disk -Number $disques[0]
if ($d.IsBoot -or $d.IsSystem) { Write-Output "REFUSED: Linux sits on Windows' own disk (it cannot go offline)"; exit 2 }
$guid = "$($d.Guid)".Trim("{}").ToLower()
$depot = (Invoke-Natif wsl.exe -d $Distro wslpath -a ((Resolve-Path "$PSScriptRoot\..").ProviderPath -replace '\\','/')).Trim()
Write-Output "Linux disk: no.$($d.Number) '$($d.FriendlyName)' (GPT $guid); repository $depot"
if (-not $Appliquer) { Write-Output "READ ONLY: nothing was written. -Appliquer to update the Linux copy."; exit 0 }
try { Use-DisqueWsl -Numero $d.Number -Travail {
  $Invite | Invoke-Natif wsl.exe -d $Distro -u root '--' sh "$depot/outils/passage-linux.sh" $guid $depot
  $script:code = $LASTEXITCODE
} } catch { Write-Output "REFUSED: $_"; exit 2 }
exit $code
