# WHAT THE PC ALREADY KNOWS OF ITS OWNER, read on Windows for the Linux installation (23/12/2026): time zone, keyboard,
# user name. Before, every PC got Paris, a French keyboard and the operator's own name.
# Usage: . pc-depuis-windows.ps1; Get-FuseauPc; Get-ClavierPc; Get-UtilisateurPc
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
function ConvertTo-NomLinux([string]$Nom) {
  # useradd's rule (useradd(8)): lower case, digits, « _ » and « - », a letter first, 32 characters. Nothing left => user.
  $n = ((ConvertTo-Ascii $Nom).ToLower() -replace '[^a-z0-9_-]', '') -replace '^[^a-z_]+', ''
  if (-not $n) { return 'user' }
  $n.Substring(0, [Math]::Min(32, $n.Length))
}
function Get-UtilisateurPc { ConvertTo-NomLinux $env:USERNAME }
