# Enrols Linux's key (MOK.cer of the Linux ESP) WITHOUT any disk picker at the 1st startup (11/12/2026).
# Usage (ADMINISTRATOR, password on the PIPE, never an argument):  $mdp | outils\mok-depuis-windows.ps1 [-Disque n] [-Appliquer]
#   without -Appliquer: READ ONLY (key found, what would be written). installer-linux.ps1 calls it after installing.
# Does exactly what `mokutil --import` does (shim's MokVars.txt): UEFI variables MokNew = one EFI_SIGNATURE_LIST
# (X509, owner = shim lock GUID) + MokAuth = SHA-256(MokNew || password in UCS-2), GUID 605dab50-…, attributes NV|BS|RT.
# At the next startup shim sees MokNew and opens MokManager on « Enroll MOK »: Continue, Yes, the password, Reboot.
# 🛑 WHY NOT « Enroll key from disk » (paid on 11/12/2026 on the real PC): shim 16.1 lib/simple_file.c
#    simple_volume_selector() SKIPS the volumes it cannot open when it builds the names, then returns
#    vol_handles[val] with the index of the FILTERED list: one unreadable volume before LINUXESP and the name
#    « LINUXESP » opens ANOTHER disk (E: here). Upstream bug, depends on each PC's disks: NEVER send a human to the
#    disk picker again (guard 142 refuses « Enroll key from disk » in the guide and the scripts).
# 🛑 MokTimeout = -1 (what `mokutil --timeout -1` writes, INT32): that screen WAITS for its owner. Paid on 30/12/2026 on the real
#    PC: its usual ten seconds were missed, MokManager dropped the key and the start ended on « Security Violation ».
# 🛑 The password typed in MokManager is Linux's (one password to remember); MokManager reads a QWERTY keyboard.
# PROOF mode (no administrator, nothing written to the firmware): -Certificat <DER file> -Sortie <folder> writes the
# EXACT bytes into <folder>\MokNew.bin and MokAuth.bin; tests/vm-mok/prouver.sh loads them into a VM with the factory
# Microsoft keys and walks MokManager (same code path as the real PC: only the source of the cert and the sink differ).
param([int]$Disque = -1, [switch]$Appliquer, [string]$Certificat, [string]$Sortie)
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\esp-linux.ps1"
$mdp = @($input)[0]
if (-not $mdp) { Write-Output "REFUSED: password expected on the pipe (`$mdp | ...)"; exit 2 }
$mdp = "$mdp".Trim([char]0xFEFF, "`r", "`n")
if ($Certificat) { $cer = $Certificat; $ou = "file $Certificat" } else {
  try { $esp = Get-EspLinux -Disque $Disque } catch { Write-Output "REFUSED: $_"; exit 2 }
  $cer = Join-Path $esp.Volume "MOK.cer"; $ou = "disk $($esp.Partition.DiskNumber) partition $($esp.Partition.PartitionNumber)"
}
try { $cert = [IO.File]::ReadAllBytes($cer) } catch { Write-Output "REFUSED: $cer unreadable ($($_.Exception.Message))"; exit 2 }
$x509 = New-Object Security.Cryptography.X509Certificates.X509Certificate2 (, $cert)
Write-Output "Key: $($x509.Subject), SHA-1 $($x509.Thumbprint) ($ou)"
$shim = [Guid]"605dab50-e046-4300-abb6-3dd810dd8b23"
# EFI_SIGNATURE_LIST { SignatureType, ListSize, HeaderSize = 0, SignatureSize } + EFI_SIGNATURE_DATA { Owner, cert }
$liste = New-Object IO.MemoryStream
$w = New-Object IO.BinaryWriter $liste
$w.Write(([Guid]"a5c059a1-94e4-4aa7-87b5-ab155c2bf072").ToByteArray())   # EFI_CERT_X509_GUID
$w.Write([uint32](28 + 16 + $cert.Length)); $w.Write([uint32]0); $w.Write([uint32](16 + $cert.Length))
$w.Write($shim.ToByteArray()); $w.Write($cert); $w.Flush()
$mokNew = $liste.ToArray()
$sha = [Security.Cryptography.SHA256]::Create()
$mokAuth = $sha.ComputeHash([byte[]]($mokNew + [Text.Encoding]::Unicode.GetBytes($mdp)))
$attente = [BitConverter]::GetBytes([int32]-1)   # MokTimeoutvar of MokManager.c: below zero = no countdown
if ($Sortie) {
  [IO.File]::WriteAllBytes((Join-Path $Sortie "MokNew.bin"), $mokNew); [IO.File]::WriteAllBytes((Join-Path $Sortie "MokAuth.bin"), $mokAuth)
  [IO.File]::WriteAllBytes((Join-Path $Sortie "MokTimeout.bin"), $attente)
  Write-Output "PROOF: MokNew.bin ($($mokNew.Length) bytes), MokAuth.bin and MokTimeout.bin written to $Sortie, firmware untouched."; exit 0
}
if (-not $Appliquer) { Write-Output "READ ONLY: MokNew $($mokNew.Length) bytes + MokAuth + MokTimeout would be written. -Appliquer to write them."; exit 0 }
Add-Type -Namespace Mok -Name Fw -MemberDefinition @'
[DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)] public static extern bool SetFirmwareEnvironmentVariableExW(string n, string g, byte[] v, uint s, uint a);
[DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)] public static extern uint GetFirmwareEnvironmentVariableExW(string n, string g, byte[] v, uint s, out uint a);
[DllImport("advapi32.dll", SetLastError=true)] static extern bool OpenProcessToken(IntPtr h, uint acc, out IntPtr t);
[DllImport("advapi32.dll", SetLastError=true, CharSet=CharSet.Unicode)] static extern bool LookupPrivilegeValueW(string s, string n, out long luid);
[StructLayout(LayoutKind.Sequential, Pack=4)] public struct TP { public uint Count; public long Luid; public uint Attr; }
[DllImport("advapi32.dll", SetLastError=true)] static extern bool AdjustTokenPrivileges(IntPtr t, bool d, ref TP n, uint l, IntPtr p, IntPtr r);
[DllImport("kernel32.dll")] static extern IntPtr GetCurrentProcess();
public static int Enable() {
  IntPtr t; if (!OpenProcessToken(GetCurrentProcess(), 0x28, out t)) return Marshal.GetLastWin32Error();
  TP p = new TP(); p.Count = 1; p.Attr = 2;
  if (!LookupPrivilegeValueW(null, "SeSystemEnvironmentPrivilege", out p.Luid)) return Marshal.GetLastWin32Error();
  if (!AdjustTokenPrivileges(t, false, ref p, 0, IntPtr.Zero, IntPtr.Zero)) return Marshal.GetLastWin32Error();
  return Marshal.GetLastWin32Error();
}
'@
$e = [Mok.Fw]::Enable()
if ($e) { Write-Output "REFUSED: SeSystemEnvironmentPrivilege not granted (Win32 error $e): run as administrator"; exit 2 }
$g = $shim.ToString("B")
foreach ($v in @(@{ N = "MokNew"; B = $mokNew }, @{ N = "MokAuth"; B = $mokAuth }, @{ N = "MokTimeout"; B = $attente })) {
  if (-not [Mok.Fw]::SetFirmwareEnvironmentVariableExW($v.N, $g, $v.B, $v.B.Length, 7)) {
    Write-Output "REFUSED: firmware refused $($v.N) (Win32 error $([Runtime.InteropServices.Marshal]::GetLastWin32Error()))"; exit 1 }
  $lu = New-Object byte[] 65536; $attr = 0
  $n = [Mok.Fw]::GetFirmwareEnvironmentVariableExW($v.N, $g, $lu, $lu.Length, [ref]$attr)
  if ($n -ne $v.B.Length -or [Convert]::ToBase64String($lu, 0, $n) -ne [Convert]::ToBase64String($v.B)) {
    Write-Output "REFUSED: $($v.N) read back differs ($n bytes)"; exit 1 }
}
Write-Output "KEY STAGED: at the next Linux startup MokManager opens on « Enroll MOK » (Continue, Yes, Linux password, Reboot)."
