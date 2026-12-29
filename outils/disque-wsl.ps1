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
function Test-WslEteint { -not @(Invoke-Natif wsl.exe --list --running --quiet | Where-Object { "$_".Trim() }).Count }
function Stop-WslRallume([bool]$Eteint) { if ($Eteint -and -not (Test-WslEteint)) { $null = Stop-LinuxLibre } }
# THE ONE WAY WSL IS STOPPED: never one somebody uses. Another Linux open, a wsl.exe alive in Windows (a terminal, a command), a job
# or a program left inside (outils/linux-au-repos.sh asks the system) = left alone. Returns what it did, in words.
function Stop-LinuxLibre {
  # WSL writes its list in UTF-16: the zeros between the letters are taken out before a name is compared.
  $ouvertes = @(Invoke-Natif wsl.exe --list --running --quiet | ForEach-Object { "$_".Replace("$([char]0)", '').Trim() } | Where-Object { $_ })
  if (-not $ouvertes.Count) { return 'already stopped' }
  if ("$ouvertes" -ne 'archlinux') { return "kept, another Linux is open ($ouvertes)" }
  if (Get-Process -Name 'wsl' -ErrorAction SilentlyContinue) { return 'kept, a window or a command uses it' }
  $ici = "$(Invoke-Natif wsl.exe -d archlinux -u root -e wslpath -a ($PSScriptRoot -replace '\\', '/'))".Trim()
  $dit = @(Invoke-Natif wsl.exe -d archlinux -u root -e sh "$ici/linux-au-repos.sh")
  if ($LASTEXITCODE -or $dit[-1] -ne 'IDLE') { return "kept, $(if ($dit) { $dit[-1] } else { "no answer from Linux (code $LASTEXITCODE)" })" }
  if (Get-Process -Name 'wsl' -ErrorAction SilentlyContinue) { return 'kept, a window or a command uses it' }
  $null = Invoke-Natif wsl.exe --shutdown
  'stopped, its memory given back'
}
