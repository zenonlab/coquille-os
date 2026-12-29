# GPT types of a Linux partition, SINGLE SOURCE of the Windows scripts (installer-linux.ps1, demarrer-linux-une-fois.ps1).
# Sources: « Discoverable Partitions » specification (uapi-group.org) + generic Linux type.
# ⚠️ Measured on 02/12: our installer places the root as type « x86-64 root » (4f68bce3…), NOT as generic
# (0fc63daf…); recognising only the generic one made the Linux ESP impossible to find and an installed Linux invisible.
$TypesLinux = @(
  "{0fc63daf-8483-4772-8e79-3d69d8477de4}",  # Linux data (generic)
  "{4f68bce3-e8cd-4db1-96e7-fbcaf984b709}",  # racine x86-64
  "{b921b045-1df0-41c3-af44-4c6f280d3fae}",  # racine ARM64
  "{933ac7e1-2eb4-4f13-b844-0e14e2aef915}",  # /home
  "{3b8f8425-20e0-4f3b-907f-1a25a76f98e8}",  # /srv
  "{4d21b016-b534-45c2-a9fb-5c16e091fd2d}",  # /var
  "{0657fd6d-a4ab-43c4-84e5-0933c84b4f4f}",  # swap
  "{e6d6d379-f507-44c2-a23c-238f2a3df928}",  # LVM
  "{ca7d7ccb-63ed-4c53-861c-1742536059cc}"   # LUKS
)
$TypeEsp = "{c12a7328-f81f-11d2-ba4b-00a0c93ec93b}"
function Test-PartitionLinux($p) { $TypesLinux -contains "$($p.GptType)".ToLower() }
# The Linux ESP among the partitions of ONE disk: an EFI partition not used by Windows and FOLLOWED, edge to edge (alignment gap of
# 1 MiB at most), by a Linux partition; installer.sh lays them so. THE ONE rule (guard 142): esp-linux.ps1, essayer-os/installed-disk.ps1.
function Find-EspLinux($Parts) {
  $Parts | Where-Object { "$($_.GptType)".ToLower() -eq $TypeEsp -and -not $_.IsSystem } | Where-Object { $e = $_
    $Parts | Where-Object { (Test-PartitionLinux $_) -and $_.Offset -ge ($e.Offset + $e.Size) -and $_.Offset -le ($e.Offset + $e.Size + 1MB) } }
}
# WHAT A REPLACEMENT MAY ERASE among the partitions of ONE disk (28/12/2026): Linux's startup partition and all that follows it,
# only when every one of them is Linux's and none lies elsewhere. Anything else = .Refus, named, and nothing in .Bloc.
# outils/linux-a-remplacer.sh judges the same thing again on the disk itself, just before the erasure. Guard 231.
function Get-BlocLinux($Parts) {
  $esp = @(Find-EspLinux $Parts); $refus = ''; $bloc = @()
  if ($esp.Count -ne 1) { $refus = "$($esp.Count) startup partitions of Linux, exactly one is needed" }
  else {
    $bloc = @($Parts | Where-Object { $_.Offset -ge $esp[0].Offset } | Sort-Object Offset)
    foreach ($q in $Parts) {
      $dedans = $q.Offset -gt $esp[0].Offset; $linux = Test-PartitionLinux $q
      if ($dedans -and -not $linux) { $refus = "partition no.$($q.PartitionNumber), after Linux, is not Linux's" }
      if ($linux -and -not $dedans) { $refus = "another Linux partition, no.$($q.PartitionNumber), lies before" }
      if ($q.Offset -ge $esp[0].Offset -and ($q.DriveLetter -or $q.IsBoot -or $q.IsSystem)) { $refus = "Windows uses partition no.$($q.PartitionNumber)" }
    }
  }
  if ($refus) { $bloc = @() }
  [pscustomobject]@{ Bloc = $bloc; Refus = $refus }
}
