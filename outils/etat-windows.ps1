# WHAT A TRIAL MUST LEAVE AS IT FOUND IT ON WINDOWS (26/12/2026: photos of the system volume, made and taken back by a trial, cost
# the person's own restore point, and nothing compared before and after). READ ONLY: it asks Windows, it creates nothing.
# Usage: . "$PSScriptRoot\etat-windows.ps1"; $before = @(Get-EtatWindows); <trial>; Compare-EtatWindows $before @(Get-EtatWindows)
# 🛑 One line per thing, sorted: a line gone or new = one difference, named. Never a size that lives by itself (free space).
# 🛑 -Sans <n>: the trial's own virtual disk, judged apart (Get-EmpreinteDisque). Never a real disk's number.
. "$PSScriptRoot\natif.ps1"

function Get-EtatWindows([int]$Sans = -1) {
  # Needs an administrator: without it the restore points and the startup entries read as « none », a false calm.
  $moi = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
  if (-not $moi.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'state of Windows: to be read as administrator' }
  $lignes = @(
    Get-CimInstance Win32_ShadowCopy -ErrorAction Stop | ForEach-Object { "restore point $($_.ID) of $($_.InstallDate)" }
    Get-Disk | Where-Object Number -ne $Sans | ForEach-Object { "disk $($_.Number) $($_.UniqueId) offline=$($_.IsOffline) readonly=$($_.IsReadOnly) $($_.PartitionStyle) $($_.Guid)" }
    Get-Partition | Where-Object DiskNumber -ne $Sans | ForEach-Object { "partition $($_.DiskNumber)/$($_.PartitionNumber) at $($_.Offset) size $($_.Size) type $($_.GptType) letter $([int]$_.DriveLetter) $($_.Guid)" }
    Invoke-Natif bcdedit.exe /enum all | Where-Object { "$_".Trim() } | ForEach-Object { "startup: $_" }
  )
  if ($LASTEXITCODE) { throw "state of Windows: bcdedit code $LASTEXITCODE" }
  $lignes | Sort-Object
}

function Compare-EtatWindows([string[]]$Avant, [string[]]$Apres) {
  # Nothing when Windows is as it was; otherwise one line per difference.
  if (-not $Avant -or -not $Apres) { 'state of Windows not read'; return }
  Compare-Object $Avant $Apres | ForEach-Object { "$(if ($_.SideIndicator -eq '<=') { 'LOST' } else { 'NEW' }) $($_.InputObject)" }
}

function Get-EmpreinteDisque([int]$Numero, [long[]]$Debuts, [long[]]$Tailles) {
  # One sha256 of the given ranges of a disk, read raw.
  $f = New-Object IO.FileStream("\\.\PhysicalDrive$Numero", 'Open', 'Read', 'ReadWrite')
  $sha = [Security.Cryptography.SHA256]::Create(); $b = New-Object byte[] 1MB
  try {
    for ($i = 0; $i -lt $Debuts.Count; $i++) {
      $null = $f.Seek($Debuts[$i], 'Begin'); $reste = $Tailles[$i]
      while ($reste -gt 0) {
        $n = $f.Read($b, 0, [int][Math]::Min($b.Length, $reste))
        if ($n -le 0) { throw "disk ${Numero}: short read" }
        $null = $sha.TransformBlock($b, 0, $n, $null, 0); $reste -= $n
      }
    }
    $null = $sha.TransformFinalBlock($b, 0, 0)
    [BitConverter]::ToString($sha.Hash) -replace '-'
  } finally { $f.Close(); $sha.Dispose() }
}
