# « Restart into Linux » for a PERSON on Windows (09/12/2026, operator: « choose without the F11 menu »): the twin of
# the launcher's « Restart into Windows » on Linux (coquille/demarrage.sh). Next startup = Linux ONCE (BootNext through
# demarrer-linux-une-fois.ps1, the SINGLE finder of the Linux entry); Windows stays the default and comes back after.
# Usage: outils\redemarrer-sur-linux.ps1 [-Appliquer] [-Raccourci]
#   without a switch: READ ONLY (the Linux entry found or not, nothing written).
#   -Appliquer  asks for the administrator right (UAC, like Windows' own system settings), sets BootNext, restarts in 5 s.
#   -Raccourci  writes the Desktop shortcut « Redémarrer sur Linux » that runs -Appliquer (icon of Windows' restart).
# 🛑 Never `bcdedit` here: the entry and the write live in demarrer-linux-une-fois.ps1 alone (one rule, one place).
# Claude's own hand-over (copy of the repository, prompt, return) is passer-a-linux.ps1, not this file.
param([switch]$Appliquer, [switch]$Raccourci)
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\natif.ps1"
$une = Join-Path $PSScriptRoot "demarrer-linux-une-fois.ps1"
if ($Raccourci) {
  $bureau = [Environment]::GetFolderPath("Desktop")
  $lnk = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path $bureau "Redémarrer sur Linux.lnk"))
  $lnk.TargetPath = (Get-Command powershell.exe).Source
  $lnk.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Appliquer"
  $lnk.IconLocation = "$env:SystemRoot\System32\shell32.dll,238"
  $lnk.Description = "Démarre Linux une fois, puis Windows revient."
  $lnk.WindowStyle = 7   # minimized: only the UAC prompt and the elevated window are seen
  $lnk.Save()
  Write-Output "shortcut written: $(Join-Path $bureau 'Redémarrer sur Linux.lnk')"
  exit 0
}
$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $Appliquer) {
  if (-not $admin) { Write-Output "READ ONLY needs the administrator right to read the firmware entries (bcdedit): run it as administrator."; exit 0 }
  & $une; exit $LASTEXITCODE
}
if (-not $admin) {
  # UAC: the same script, elevated; its window stays open on a refusal so the person reads why.
  Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Appliquer"
  exit 0
}
& $une -Appliquer
if ($LASTEXITCODE) { Write-Output "Linux will NOT start: see above. Press Enter."; [void][Console]::ReadLine(); exit $LASTEXITCODE }
Invoke-Natif shutdown.exe /r /t 5 /c "Linux, once (Redémarrer sur Linux). shutdown /a cancels."
Write-Output "Restart into Linux in 5 s."
