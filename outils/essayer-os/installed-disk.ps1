# THE INSTALLED LINUX, OPENED IN THE TRY-OUT WINDOW (operator, 26/12/2026: « you see everything before starting the real
# Linux, and find exactly the same thing again »). Loaded by outils/essayer-os.ps1, never started alone.
# 🛑 QEMU never receives the disk: it receives a COMPOSED one (VMDK descriptor, « monolithicFlat »), where only the range
#    of the Linux partitions is the real disk; all the rest is a hollow file of our own. Whatever the system in the window
#    writes, no byte can land on Windows' side. Proven on a throwaway disk, 26/12/2026: written everywhere from inside,
#    the Linux range received every byte, 0 block changed before or after it.
# 🛑 ONE range: QEMU opens the disk once per piece and Windows refuses the second one (« used by another process »). The
#    ESP and the Linux partitions stand side by side (installer.sh lays them so); otherwise refused.
# 🛑 The composition is READ BACK (qemu-img map) before anything opens it: an empty line before the first « RW » made QEMU
#    read that piece twice, and everything after it was shifted, without an error (paid 26/12/2026).
. "$PSScriptRoot\..\linux-gpt.ps1"

function Get-InstalledLinux([int]$Only = -1) {
  # The range [Start, End[ of the Linux installed on this PC, or nothing. Two of them: refused, never a guess ($Only = the disk's number).
  $found = @()
  foreach ($d in Get-Disk | Where-Object { $_.PartitionStyle -eq 'GPT' -and -not $_.IsOffline -and ($Only -lt 0 -or $_.Number -eq $Only) }) {
    $parts = @(Get-Partition -DiskNumber $d.Number | Sort-Object Offset)
    $linux = @($parts | Where-Object { Test-PartitionLinux $_ })
    if (-not $linux) { continue }
    # Its own ESP: the one that ends where Linux starts, never Windows'.
    $esp = $parts | Where-Object { "$($_.GptType)".ToLower() -eq $TypeEsp -and $_.Offset + $_.Size -eq $linux[0].Offset }
    if (-not $esp) { continue }
    $end = $esp.Offset
    foreach ($p in @($esp) + $linux) {
      if ($p.Offset -ne $end) { throw "disk $($d.Number): the Linux partitions are not side by side" }
      $end = $p.Offset + $p.Size
    }
    $found += [pscustomobject]@{ Number = $d.Number; Size = [long]$d.Size; Sector = [int]$d.LogicalSectorSize; Start = [long]$esp.Offset; End = [long]$end; Id = "$($d.Guid)".Trim('{}').ToLower() }
  }
  if ($found.Count -gt 1) { throw "$($found.Count) disks hold a Linux" }
  $found
}

function Copy-Range([string]$From, [string]$To, [long]$Offset, [int]$Length) {
  $r = [IO.File]::Open($From, 'Open', 'Read', 'ReadWrite'); $w = [IO.File]::Open($To, 'Open', 'Write', 'Read')
  try {
    $b = New-Object byte[] $Length; $null = $r.Seek($Offset, 'Begin')
    if ($r.Read($b, 0, $Length) -ne $Length) { throw "short read at $Offset" }
    $null = $w.Seek($Offset, 'Begin'); $w.Write($b, 0, $Length)
  } finally { $r.Close(); $w.Close() }
}

function New-HollowDisk($Piece, [string]$Folder, [string]$QemuImg, [string]$Name) {
  # A file of the disk's size, empty but for the partition table. Made again at each start: the real table may have moved.
  if ($Piece.Sector -ne 512) { throw "sectors of $($Piece.Sector) bytes: not supported" }
  $real = "\\.\PhysicalDrive$($Piece.Number)"; $hollow = Join-Path $Folder "$Name-hollow.raw"
  Remove-Item $hollow -Force -ErrorAction SilentlyContinue
  # Named from its folder: QEMU does not read every person's name (Get-Nom, essayer-os.ps1).
  Push-Location $Folder
  try { $null = & $QemuImg create -q -f raw "$Name-hollow.raw" $Piece.Size } finally { Pop-Location }
  if ($LASTEXITCODE -ne 0) { throw "hollow file: code $LASTEXITCODE" }
  # The partition table, at both ends (GPT: 34 sectors, then 33), COPIED: the window may write its copy, never the real one.
  Copy-Range $real $hollow 0 (34 * 512)
  Copy-Range $real $hollow ($Piece.Size - 33 * 512) (33 * 512)
  $hollow
}
function New-ComposedDisk($Linux, [string]$Folder, [string]$QemuImg) {
  # Returns QEMU's description of the disk where only Linux's range is the real one.
  $real = "\\.\PhysicalDrive$($Linux.Number)"; $desc = Join-Path $Folder 'composed.vmdk'
  $hollow = Split-Path -Leaf (New-HollowDisk $Linux $Folder $QemuImg 'composed')
  $s = $Linux.Start / 512; $e = $Linux.End / 512; $t = $Linux.Size / 512
  [IO.File]::WriteAllText($desc, (@('# Disk DescriptorFile', 'version=1', 'CID=fffffffe', 'parentCID=ffffffff', 'createType="monolithicFlat"', '# Extent description',
    "RW $s FLAT `"$hollow`" 0", "RW $($e - $s) FLAT `"$real`" $s", "RW $($t - $e) FLAT `"$hollow`" $e", 'ddb.adapterType = "ide"', '') -join "`n"))
  $disk = "driver=vmdk,file.driver=file,file.filename=composed.vmdk,extents.0.driver=raw,extents.1.driver=raw,extents.2.driver=raw"
  Push-Location $Folder
  try { $map = & $QemuImg map --output=json --image-opts $disk | Out-String } finally { Pop-Location }
  if ($LASTEXITCODE -ne 0) { throw "composed disk not readable: code $LASTEXITCODE" }
  Assert-Composed ($map | ConvertFrom-Json) $Linux
  $disk
}

function Assert-Composed($Map, $Piece) {
  # Each piece at its own place on the disk, the real one exactly on its range, nothing missing at the end.
  $seen = (@($Map) | ForEach-Object { "$($_.start):$($_.offset):$($_.length)" }) -join ' '
  $due = "0:0:$($Piece.Start) $($Piece.Start):$($Piece.Start):$($Piece.End - $Piece.Start) $($Piece.End):$($Piece.End):$($Piece.Size - $Piece.End)"
  if ($seen -ne $due) { throw "composed disk shifted: $seen instead of $due" }
}

# 🛑 WINDOWS' DISK IS NEVER SHOWN TO THE WINDOW, not even as a photo (volume shadow copy). Tried and removed on 26/12/2026: all
# the photos of a volume share one storage, and taking ours back made Windows delete the person's own restore point
# (event Volsnap 95). The environment is brought over from Windows' side instead, never read from inside the window.
