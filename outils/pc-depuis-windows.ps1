# WHAT THE PC ALREADY KNOWS OF ITS OWNER, read on Windows for the Linux installation (23/12/2026): time zone, keyboard,
# user name. Before, every PC got Paris, a French keyboard and the operator's own name.
# Usage: . pc-depuis-windows.ps1; Get-FuseauPc; Get-ClavierPc; Get-UtilisateurPc; Get-EcransPc
# (ConvertTo-FuseauIana, ConvertTo-ClavierPc, ConvertTo-NomLinux: pure, guard 200)
# 🛑 No table: Windows translates its own time zones (ICU, shipped with Windows since 1903) and its own keyboard ids.
function ConvertTo-FuseauIana([string]$Windows, [string]$Region) {
  # ucal_getTimeZoneIDForWindowsID: « Romance Standard Time » + FR => Europe/Paris, + BE => Europe/Brussels. $null = unknown.
  if (-not ('Pc.Icu' -as [type])) {
    Add-Type -Namespace Pc -Name Icu -MemberDefinition '[DllImport("icu.dll", CharSet = CharSet.Unicode, CallingConvention = CallingConvention.Cdecl)] public static extern int ucal_getTimeZoneIDForWindowsID(string winid, int len, [MarshalAs(UnmanagedType.LPStr)] string region, System.Text.StringBuilder id, int capacity, ref int status);'
  }
  $id = New-Object System.Text.StringBuilder 128; $etat = 0
  $n = [Pc.Icu]::ucal_getTimeZoneIDForWindowsID($Windows, -1, $Region, $id, 128, [ref]$etat)
  if ($etat -gt 0 -or $n -le 0) { return $null }
  $id.ToString()
}
function Get-RegionPc { (Get-ItemProperty 'HKCU:\Control Panel\International\Geo' -ErrorAction SilentlyContinue).Name }
function Get-FuseauPc { ConvertTo-FuseauIana (Get-TimeZone).Id (Get-RegionPc) }
function ConvertTo-Ascii([string]$Texte) {
  # Accents dropped (an e with an acute accent becomes e), what has no Latin letter disappears.
  -join ($Texte.Normalize([Text.NormalizationForm]::FormD).ToCharArray() | Where-Object { [int]$_ -ge 32 -and [int]$_ -lt 127 })
}
function ConvertTo-ClavierPc([string]$Klid, [string]$Nom) {
  # 0000100c => « fra CH 0000100c Swiss French » (letters and digits only: it travels through wsl.exe): the low half is the layout's culture. $null = not a layout id.
  if ($Klid -notmatch '^[0-9a-fA-F]{8}$') { return $null }
  try { $c = New-Object Globalization.CultureInfo ([Convert]::ToInt32($Klid.Substring(4), 16)); $r = New-Object Globalization.RegionInfo $c.Name } catch { return $null }
  "$($c.ThreeLetterISOLanguageName) $($r.TwoLetterISORegionName) $($Klid.ToLower()) $((ConvertTo-Ascii $Nom) -replace '[^A-Za-z0-9]+', ' ')".Trim()
}
function Get-ClavierPc {
  # The first keyboard of the session (Preload 1), replaced by its substitute when the language and the layout differ.
  $k = (Get-ItemProperty 'HKCU:\Keyboard Layout\Preload' -ErrorAction SilentlyContinue).'1'
  $s = (Get-ItemProperty 'HKCU:\Keyboard Layout\Substitutes' -ErrorAction SilentlyContinue).$k
  if ($s) { $k = $s }
  ConvertTo-ClavierPc "$k" "$((Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Control\Keyboard Layouts\$k" -ErrorAction SilentlyContinue).'Layout Text')"
}
function ConvertTo-EcranPc([byte[]]$Edid, [int]$L, [int]$H, [int]$Hz, [int]$X, [int]$Y) {
  # One screen, one word: who it is (bytes 8 to 15 of its EDID: maker, model, serial), its mode, its place. Read by coquille/pc.lua.
  if (-not $Edid -or $Edid.Length -lt 16 -or $L -le 0 -or $H -le 0 -or $Hz -le 1) { return $null }
  "$(-join ($Edid[8..15] | ForEach-Object { $_.ToString('x2') }))_${L}x${H}@${Hz}_${X}x${Y}"
}
function Get-EcransPc {
  # Where Windows has each screen (30/12/2026: the second one, on the left, was reached from the right on Linux). One screen,
  # a turned one or an unreadable one = nothing: Linux then places them by itself. Never a half picture.
  if (-not ('Pc.Ecran' -as [type])) { Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices;
namespace Pc { public static class Ecran {
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] public struct Appareil { public int Taille;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string Nom; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string Texte; public int Etat;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string Id; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string Cle; }
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool EnumDisplayDevices(string d, uint i, ref Appareil a, uint f);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool EnumDisplaySettings(string d, int m, byte[] o);
  public static Appareil Lire(string d, uint i, uint f) { var a = new Appareil(); a.Taille = Marshal.SizeOf(typeof(Appareil)); if (!EnumDisplayDevices(d, i, ref a, f)) a.Nom = null; return a; }
  // DEVMODEW, 220 bytes: its size at 68, position at 76, rotation at 84, width 172, height 176, frequency 184.
  public static int[] Mode(string d) { var o = new byte[220]; o[68] = 220; if (!EnumDisplaySettings(d, -1, o)) return null;
    return new[] { BitConverter.ToInt32(o, 172), BitConverter.ToInt32(o, 176), BitConverter.ToInt32(o, 184), BitConverter.ToInt32(o, 76), BitConverter.ToInt32(o, 80), BitConverter.ToInt32(o, 84) }; }
} }
'@ }
  $mots = @()
  for ($i = 0; ($c = [Pc.Ecran]::Lire([NullString]::Value, $i, 0)).Nom; $i++) {
    if (-not ($c.Etat -band 1)) { continue }   # not part of the desktop
    $m = [Pc.Ecran]::Mode($c.Nom); $p = "$([Pc.Ecran]::Lire($c.Nom, 0, 1).Id)" -split '#'
    if (-not $m -or $m[5] -or $p.Count -lt 3) { return $null }
    $edid = (Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Enum\DISPLAY\$($p[1])\$($p[2])\Device Parameters" -ErrorAction SilentlyContinue).EDID
    $mot = ConvertTo-EcranPc $edid $m[0] $m[1] $m[2] $m[3] $m[4]
    if (-not $mot) { return $null }
    $mots += $mot
  }
  if ($mots.Count -gt 1) { $mots -join ',' }
}
function ConvertTo-NomLinux([string]$Nom) {
  # useradd's rule (useradd(8)): lower case, digits, « _ » and « - », a letter first, 32 characters. Nothing left => user.
  $n = ((ConvertTo-Ascii $Nom).ToLower() -replace '[^a-z0-9_-]', '') -replace '^[^a-z_]+', ''
  if (-not $n) { return 'user' }
  $n.Substring(0, [Math]::Min(32, $n.Length))
}
function Get-UtilisateurPc { ConvertTo-NomLinux $env:USERNAME }
