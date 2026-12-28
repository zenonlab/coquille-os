# ONE door to hand a whole physical disk to WSL's Arch and ALWAYS give it back (installer-linux.ps1, passer-a-linux.ps1).
# Usage: . "$PSScriptRoot\disque-wsl.ps1"; Use-DisqueWsl -Numero <n> -Travail { <work done in WSL> }
# 🛑 Windows must let go of the disk first (offline), otherwise `wsl --mount` fails with ERROR_DRIVE_LOCKED (measured on
#    02/12). The disk is given back in `finally` (unmount + online) even when the work throws: a disk left offline
#    hides E: from Windows. NEVER copy these four lines elsewhere: guard 71 (function `disque`).
. "$PSScriptRoot\natif.ps1"
function Use-DisqueWsl([int]$Numero, [scriptblock]$Travail) {
  Set-Disk -Number $Numero -IsOffline $true
  try {
    Invoke-Natif wsl.exe --mount "\\.\PHYSICALDRIVE$Numero" --bare | Out-Null
    if ($LASTEXITCODE) { throw "wsl --mount refused (code $LASTEXITCODE)" }
    & $Travail
  } finally {
    Invoke-Natif wsl.exe --unmount "\\.\PHYSICALDRIVE$Numero" | Out-Null
    Set-Disk -Number $Numero -IsOffline $false
  }
}

# WSL keeps the memory of what it read until it stops: 28/12/2026, woken by the window's trial to read the disk, it left the next
# start 90 MB short, and the memory door ended by taking the trial's own disk. Who found it stopped leaves it stopped:
#   $eteint = Test-WslEteint; ...work...; Stop-WslRallume $eteint
# 🛑 Never a WSL somebody uses: found running before, a wsl.exe alive in Windows, or a job started inside = left alone.
function Test-WslEteint { -not @(Invoke-Natif wsl.exe --list --running --quiet | Where-Object { "$_".Trim() }).Count }
function Stop-WslRallume([bool]$Eteint) {
    if (-not $Eteint -or (Test-WslEteint) -or (Get-Process -Name 'wsl' -ErrorAction SilentlyContinue)) { return }
    $travaux = @(Invoke-Natif wsl.exe -d archlinux -u root -e find /run/systemd/transient -name '*.service')
    if (-not $LASTEXITCODE -and -not $travaux.Count) { $null = Invoke-Natif wsl.exe --shutdown }
}
