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
