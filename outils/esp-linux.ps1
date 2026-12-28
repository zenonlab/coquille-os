# The Linux ESP seen from Windows, SINGLE SOURCE (demarrer-linux-une-fois.ps1, mok-depuis-windows.ps1).
# Usage: . "$PSScriptRoot\esp-linux.ps1"; $esp = Get-EspLinux -Disque <no.|-1>   (refusal = exception naming the count)
# What makes an ESP Linux's: Find-EspLinux (outils/linux-gpt.ps1). -Disque restricts to that disk.
# ⚠️ Measured on 02/12 (fake PC): « ESP on a disk that holds Linux » also counted the ESP of the Windows next to it
#    (3 found, refusal). NEVER copy this search into another script: guard 142 refuses a second copy.
. "$PSScriptRoot\linux-gpt.ps1"
function Get-EspLinux([int]$Disque = -1) {
  $cand = @(Get-Partition | Where-Object { $Disque -lt 0 -or $_.DiskNumber -eq $Disque } | Group-Object DiskNumber | ForEach-Object { Find-EspLinux $_.Group })
  if ($cand.Count -ne 1) { throw "$($cand.Count) Linux ESP(s) found, exactly one is needed" }
  $vol = @($cand[0].AccessPaths | Where-Object { $_ -like "\\?\Volume{*" })[0]
  if (-not $vol) { throw "volume of the Linux ESP unreadable" }
  [pscustomobject]@{ Partition = $cand[0]; Volume = $vol }   # Volume = \\?\Volume{guid}\ (files readable under it)
}
