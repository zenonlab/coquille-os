# THE WINDOW A PERSON GETS, TRIED WHOLE (essayer-os.ps1: its image, its sound), from the click to the desktop. Written on
# 27/12/2026: every trial had been green without a screen, the real window died on the graphics card at the first click.
# Usage, in the person's own session (an admin job has no screen), window closed, OS already installed in it:
#   powershell -NoProfile -ExecutionPolicy Bypass -File outils\essai-vraie-fenetre.ps1 -Touches 'a,b,c'
#   -Touches  the password of the system in the window, as QEMU key names (places on a US keyboard), never kept.
# The window opens on the screen for about a minute, and plays one short sound. Judged on ITS OWN picture (never the rest of the screen):
#   1. login screen seen; 2. password typed: the desktop; 3. the Windows key opens the launcher; 4. Windows+2 then Windows+1 change
#   desktop; 5. an ordinary sitting (28/12/2026: each feature had its test, nobody had ever just USED the window): a terminal
#      opened, a line typed, the sound it plays heard by Windows, the terminal left by typing; files opened, closed by Alt+F4, which
#      closes them and never the window; the launcher opened by a click; 6. enlarged, the picture grows with it; 7. shut down from
#      the power menu, by its digit, and gone by itself.
# From 3 on, everything is pressed as a person presses them, at Windows' own door, the mouse on the title bar, and Windows must have seen
# nothing of them (28/12/2026: sent straight to QEMU the Windows key was green, and Windows+1 opened a program of the real PC).
# In front with the mouse on it, from its first picture: the only place where the image « sdl » froze (28/12/2026, a virtual
# processor changing the title waits for the window, which waits for it). A window that stops answering is said frozen.
# All of it from a folder whose name holds what QEMU does not read (accent, Chinese, comma, space): a person called so.
# Nothing kept (-snapshot); the disk is the window's own, reached by a hard link, never copied.
# Output: « REAL WINDOW green|RED: <what> »; green writes tests/banc/preuve-vraie-fenetre.txt, to commit (guard 221).
param([Parameter(Mandatory)][string]$Touches, [int]$MaxS = 110)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\natif.ps1"; . "$PSScriptRoot\essai-tube.ps1"
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System; using System.Drawing; using System.Runtime.InteropServices;
public static class Fenetre {
  [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr h, IntPtr dc, uint f);
  [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out R r);
  [DllImport("user32.dll")] static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint ms, out IntPtr r);
  [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] static extern bool GetCursorPos(out P p);
  struct P { public int X, Y; } static P avant; static bool pose;
  // A frozen window never answers, and whoever draws it waits with it.
  public static bool Answers(IntPtr h) { IntPtr r; return SendMessageTimeout(h, 0, IntPtr.Zero, IntPtr.Zero, 0, 4000, out r) != IntPtr.Zero; }
  // As a person has it: the window in front, the mouse on it; the mouse goes back where it was at the end.
  public static bool Hold(IntPtr h) { SetProcessDPIAware(); if (!pose) { GetCursorPos(out avant); pose = true; } SetForegroundWindow(h); R r; GetWindowRect(h, out r); SetCursorPos((r.L + r.Ri) / 2, (r.T + r.B) / 2); return GetForegroundWindow() == h; }
  [DllImport("user32.dll")] public static extern bool ShowWindowAsync(IntPtr h, int c);
  public static void Release() { if (pose) SetCursorPos(avant.X, avant.Y); }
  [DllImport("user32.dll")] static extern void keybd_event(byte vk, byte scan, uint f, UIntPtr e);
  [DllImport("user32.dll")] static extern short GetAsyncKeyState(int vk);
  // Keys pressed together at Windows' door, { its code, its place, second set }. The mouse on the title bar first. False: not in
  // front, nothing pressed. 🛑 Neutral F24 goes first: Windows seeing it means it would see the others, which are then never pressed.
  public static string Press(IntPtr h, params byte[] keys) {
    R r; GetWindowRect(h, out r); SetCursorPos((r.L + r.Ri) / 2, r.T + 12); System.Threading.Thread.Sleep(200);
    if (GetForegroundWindow() != h) return "the window is not in front";
    if (Seen(0x87, 0x76, 0)) return "Windows keeps the keys while the mouse is on the title bar";
    string bad = null;
    for (int i = 0; i < keys.Length; i += 3) { keybd_event(keys[i], keys[i + 1], keys[i + 2], UIntPtr.Zero); System.Threading.Thread.Sleep(40); if ((GetAsyncKeyState(keys[i]) & 0x8000) != 0) bad = "Windows saw the key " + keys[i]; }
    for (int i = keys.Length - 3; i >= 0; i -= 3) { keybd_event(keys[i], keys[i + 1], (uint)keys[i + 2] | 2, UIntPtr.Zero); System.Threading.Thread.Sleep(40); }
    return bad;
  }
  [DllImport("user32.dll")] static extern short VkKeyScanEx(char c, IntPtr layout);
  [DllImport("user32.dll")] static extern uint MapVirtualKeyEx(uint code, uint how, IntPtr layout);
  [DllImport("user32.dll")] static extern IntPtr GetKeyboardLayout(uint thread);
  [DllImport("user32.dll")] static extern void mouse_event(uint f, uint x, uint y, uint d, UIntPtr e);
  // A line, then Enter, at the places the person's own keyboard has for these letters: the OS was installed with that keyboard. No neutral key first: a terminal
  // writes it (« ;2~ », 28/12/2026), and letters open nothing in Windows.
  public static string Type(IntPtr h, string line) {
    IntPtr k = GetKeyboardLayout(0);
    foreach (char c in line + "\r") {
      if (GetForegroundWindow() != h) return "the window is not in front any more";
      short v = VkKeyScanEx(c, k); if (v == -1 || (v >> 8) > 1) return "no simple key for " + c;
      byte vk = (byte)v, scan = (byte)MapVirtualKeyEx(vk, 0, k); bool shift = (v >> 8) == 1;
      if (shift) keybd_event(0xA0, 0x2A, 0, UIntPtr.Zero);
      keybd_event(vk, scan, 0, UIntPtr.Zero); System.Threading.Thread.Sleep(15); keybd_event(vk, scan, 2, UIntPtr.Zero);
      if (shift) keybd_event(0xA0, 0x2A, 2, UIntPtr.Zero);
      System.Threading.Thread.Sleep(15);
    }
    return null;
  }
  // A click in the window, counted from its corner.
  public static string Click(IntPtr h, int x, int y) {
    if (GetForegroundWindow() != h) return "the window is not in front";
    R r; GetWindowRect(h, out r); SetCursorPos(r.L + x - 3, r.T + y); System.Threading.Thread.Sleep(150); SetCursorPos(r.L + x, r.T + y); System.Threading.Thread.Sleep(150);
    mouse_event(2, 0, 0, 0, UIntPtr.Zero); System.Threading.Thread.Sleep(60); mouse_event(4, 0, 0, 0, UIntPtr.Zero); return null;
  }
  static bool Seen(byte vk, byte scan, uint f) { keybd_event(vk, scan, f, UIntPtr.Zero); System.Threading.Thread.Sleep(40); bool s = (GetAsyncKeyState(vk) & 0x8000) != 0; keybd_event(vk, scan, f | 2, UIntPtr.Zero); return s; }
  struct R { public int L, T, Ri, B; }
  public static Bitmap Shot(IntPtr h) {
    SetProcessDPIAware(); R r; GetWindowRect(h, out r); var b = new Bitmap(Math.Max(1, r.Ri - r.L), Math.Max(1, r.B - r.T));
    using (var g = Graphics.FromImage(b)) { var dc = g.GetHdc(); PrintWindow(h, dc, 2); g.ReleaseHdc(dc); } return b;
  }
  // In thousandths of the points looked at (one in 16), the title bar left out.
  public static int Accent(Bitmap b) { int n = 0, a = 0; for (int y = 40; y < b.Height; y += 4) for (int x = 0; x < b.Width; x += 4) { n++; var c = b.GetPixel(x, y); if (c.R == 0x7d && c.G == 0xcf && c.B == 0xff) a++; } return a * 1000 / Math.Max(1, n); }
  // The launcher's own accent lines, in the middle of the screen: points counted, nothing of the bar nor of a window's edge.
  public static int Middle(Bitmap b) { int a = 0; for (int y = b.Height / 5; y < b.Height * 9 / 10; y += 2) for (int x = b.Width / 5; x < b.Width * 4 / 5; x += 2) { var c = b.GetPixel(x, y); if (c.R == 0x7d && c.G == 0xcf && c.B == 0xff) a++; } return a; }
  public static int Lit(Bitmap b) { int n = 0, a = 0; for (int y = 40; y < b.Height; y += 4) for (int x = 0; x < b.Width; x += 4) { n++; var c = b.GetPixel(x, y); if (c.R + c.G + c.B > 30) a++; } return a * 1000 / Math.Max(1, n); }
  public static int Differs(Bitmap p, Bitmap q) { if (p.Size != q.Size) return 1000; int n = 0, a = 0; for (int y = 40; y < p.Height; y += 4) for (int x = 0; x < p.Width; x += 4) { n++; if (p.GetPixel(x, y) != q.GetPixel(x, y)) a++; } return a * 1000 / Math.Max(1, n); }
}
'@
Add-Type -TypeDefinition ([IO.File]::ReadAllText("$PSScriptRoot\essai-son.cs"))
$vrai = Join-Path $env:LOCALAPPDATA 'coquille-essai'
$photos = Join-Path $env:TEMP 'real-window'; $null = New-Item -ItemType Directory -Force $photos; Remove-Item "$photos\*.png" -ErrorAction SilentlyContinue
if (Get-Process 'qemu-system-x86_64w' -ErrorAction SilentlyContinue) { 'REFUSED: the window is open'; exit 2 }
$qemu = Get-ChildItem $vrai -Directory -Filter 'qemu-*' | Select-Object -First 1
if (-not $qemu -or -not (Test-Path "$vrai\disque.qcow2")) { 'REFUSED: no OS installed in the window yet'; exit 2 }
# An accent, a Polish and a Chinese letter: written by number, this file stays plain.
$base = Join-Path $env:LOCALAPPDATA "Temp\$([char]0xC9)lodie $([char]0x141) $([char]0x5F20), John"
$ici = Join-Path $base 'coquille-essai'
function Remove-Lieu {
  # The link first, by itself: never a removal that walks through it into the real programs.
  $lien = Join-Path $ici $qemu.Name
  if (Test-Path -LiteralPath $lien) { [IO.Directory]::Delete($lien) }
  if (Test-Path -LiteralPath $base) { Remove-Item -LiteralPath $base -Recurse -Force }
}
Remove-Lieu; $null = New-Item -ItemType Directory -Force $ici
$null = New-Item -ItemType Junction -Path (Join-Path $ici $qemu.Name) -Value $qemu.FullName
$null = New-Item -ItemType HardLink -Path (Join-Path $ici 'disque.qcow2') -Value "$vrai\disque.qcow2"
foreach ($f in 'reglages-uefi.fd', 'session.txt') { if (Test-Path "$vrai\$f") { Copy-Item "$vrai\$f" $ici } }

$script:Rouges = 0; $script:Devant = $false
function Write-Verdict([bool]$Bon, [string]$Quoi) { if ($Bon) { "REAL WINDOW green: $Quoi" } else { $script:Rouges++; "REAL WINDOW RED: $Quoi" } }
$tube = "real-$PID"; $t = [Diagnostics.Stopwatch]::StartNew(); $p = $null; $canal = $null
function Send-Qmp([string]$Commande) {
  $ecrit.WriteLine($Commande)
  do { $l = $lit.ReadLineAsync(); if (-not $l.Wait(5000)) { throw 'the virtual PC does not answer any more' } } while ($null -ne $l.Result -and $l.Result -notmatch '"return"|"error"')
}
function Send-Touche([string]$Nom) { Send-Qmp "{`"execute`":`"send-key`",`"arguments`":{`"keys`":[{`"type`":`"qcode`",`"data`":`"$Nom`"}]}}"; $null = $p.WaitForExit(150) }
function Send-Vraie([byte[]]$Cles) {
  $non = [Fenetre]::Press((Get-Process 'qemu-system-x86_64w').MainWindowHandle, $Cles)
  if ($non) { throw "pressed on the real keyboard: $non" }
}
function Send-Ligne([string]$Texte) {
  $non = [Fenetre]::Type((Get-Process 'qemu-system-x86_64w').MainWindowHandle, $Texte)
  if ($non) { throw "typed on the real keyboard: $non" }
}
function Get-Image([string]$Nom) {
  $w = Get-Process 'qemu-system-x86_64w' -ErrorAction SilentlyContinue | Select-Object -First 1
  if (-not $w) { throw "the window died after $([int]$t.Elapsed.TotalSeconds) s: $((Get-Content "$ici\window.log" -ErrorAction SilentlyContinue | Where-Object { $_ -notmatch 'WHPX|hr=' } | Select-Object -Last 2) -join ' ')" }
  if ($w.MainWindowHandle -eq 0 -or -not [Fenetre]::IsWindowVisible($w.MainWindowHandle)) { return }
  if (-not [Fenetre]::Answers($w.MainWindowHandle)) { throw "the window is frozen after $([int]$t.Elapsed.TotalSeconds) s (held in front with the mouse on it: $script:Devant)" }
  if ($Nom -eq 'login') { $script:Devant = [Fenetre]::Hold($w.MainWindowHandle) }
  $b = [Fenetre]::Shot($w.MainWindowHandle); try { $b.Save((Join-Path $photos "$Nom.png")) } catch { }   # for the reader; somebody looking at it stops nothing
  $b
}
function Wait-Image([string]$Nom, [scriptblock]$Juge) {
  # The picture awaited, seen twice in a row: a passing one is not it.
  $bon = 0
  while ($t.Elapsed.TotalSeconds -lt $MaxS) {
    $b = Get-Image $Nom
    if ($b -and (& $Juge $b)) { $bon++; if ($bon -eq 2) { return $b } } else { $bon = 0 }
    $null = $p.WaitForExit(700)
  }
  throw "$Nom never seen in $MaxS s (last picture: $photos\$Nom.png)"
}
$garde = $env:LOCALAPPDATA
try {
  $env:LOCALAPPDATA = $base; $env:ADMIT_WAIT_REPORT = "$photos\door.wait"; Remove-Item $env:ADMIT_WAIT_REPORT -ErrorAction SilentlyContinue
  $p = Start-Process powershell.exe -WindowStyle Hidden -PassThru -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSScriptRoot\essayer-os.ps1`" -SansEcran $tube -Vue"
  $null = $p.Handle; $env:LOCALAPPDATA = $garde
  $canal = New-Object IO.Pipes.NamedPipeClientStream('.', $tube, 'InOut', 'Asynchronous')
  $porte = Connect-Tube $p $canal "$photos\door.wait"; if ($porte) { "$porte s waited at the memory door first" }
  $ecrit = New-Object IO.StreamWriter($canal); $ecrit.AutoFlush = $true; $lit = New-Object IO.StreamReader($canal)
  Send-Qmp '{"execute":"qmp_capabilities"}'; $t.Restart()
  $accueil = Wait-Image 'login' { param($b) [Fenetre]::Accent($b) -ge 3 }
  Write-Verdict $true "login screen on the window after $([int]$t.Elapsed.TotalSeconds) s, in front with the mouse on it: $script:Devant, from a folder named $(Split-Path -Leaf $base)"
  foreach ($k in $Touches.Split(',') + 'ret') { Send-Touche $k }
  $bureau = Wait-Image 'desktop' { param($b) [Fenetre]::Accent($b) -lt 2 -and $b.Width -gt 1200 -and [Fenetre]::Lit($b) -gt 900 -and [Fenetre]::Differs($b, $accueil) -gt 200 }
  Write-Verdict $true "desktop after $([int]$t.Elapsed.TotalSeconds) s"
  Send-Vraie 0x5B, 0x5B, 1
  $null = Wait-Image 'windows-key' { param($b) [Fenetre]::Middle($b) -gt [Fenetre]::Middle($bureau) + 40 }
  Write-Verdict $true "the Windows key opens the launcher after $([int]$t.Elapsed.TotalSeconds) s, the mouse on the title bar"
  Send-Touche 'esc'
  $avant = Wait-Image 'launcher-closed' { param($b) [Fenetre]::Differs($b, $bureau) -lt 60 }
  Send-Vraie 0x5B, 0x5B, 1, 0x32, 0x03, 0
  $deux = Wait-Image 'desktop-2' { param($b) [Fenetre]::Differs($b, $avant) -gt 100 }
  Send-Vraie 0x5B, 0x5B, 1, 0x31, 0x02, 0
  $null = Wait-Image 'desktop-1' { param($b) [Fenetre]::Differs($b, $deux) -gt 100 -and [Fenetre]::Differs($b, $avant) -lt 60 }
  Write-Verdict $true "Windows+2 then Windows+1 change desktop after $([int]$t.Elapsed.TotalSeconds) s, Windows saw nothing of them"
  # An ordinary sitting, on the empty second desktop.
  Send-Vraie 0x5B, 0x5B, 1, 0x32, 0x03, 0
  $vide = Wait-Image 'sitting' { param($b) [Fenetre]::Differs($b, $deux) -lt 60 }
  Send-Vraie 0x5B, 0x5B, 1, 0x0D, 0x1C, 0
  $null = Wait-Image 'terminal' { param($b) [Fenetre]::Differs($b, $vide) -gt 100 }
  Send-Ligne 'pw-play /usr/share/sounds/freedesktop/stereo/service-login.oga'
  $w = (Get-Process 'qemu-system-x86_64w').Id; $fort = 0; $s = [Diagnostics.Stopwatch]::StartNew()
  while ($fort -lt 5 -and $s.Elapsed.TotalSeconds -lt 8) { $fort = [Math]::Max($fort, [Son]::Level($w)); $null = $p.WaitForExit(20) }
  Write-Verdict ($fort -ge 5) "a line typed in a terminal plays a sound Windows hears (level $fort of 1000)"
  Send-Ligne 'exit'
  $null = Wait-Image 'terminal-left' { param($b) [Fenetre]::Differs($b, $vide) -lt 60 }
  Send-Vraie 0x5B, 0x5B, 1, 0x45, 0x12, 0
  $null = Wait-Image 'files' { param($b) [Fenetre]::Differs($b, $vide) -gt 100 }
  Send-Vraie 0xA4, 0x38, 0, 0x73, 0x3E, 0
  $null = Wait-Image 'files-closed' { param($b) [Fenetre]::Differs($b, $vide) -lt 60 }
  Write-Verdict $true "terminal left by typing, files opened then closed by Alt+F4, the window still there after $([int]$t.Elapsed.TotalSeconds) s"
  $non = [Fenetre]::Click((Get-Process 'qemu-system-x86_64w').MainWindowHandle, 34, 47); if ($non) { throw "clicked: $non" }
  $null = Wait-Image 'clicked' { param($b) [Fenetre]::Middle($b) -gt [Fenetre]::Middle($vide) + 40 }
  Send-Vraie 0x1B, 0x01, 0
  $null = Wait-Image 'click-closed' { param($b) [Fenetre]::Differs($b, $vide) -lt 60 }
  Write-Verdict $true "a click opens the launcher, Escape closes it after $([int]$t.Elapsed.TotalSeconds) s"
  $null = [Fenetre]::ShowWindowAsync((Get-Process 'qemu-system-x86_64w').MainWindowHandle, 3)   # enlarged, as a person does
  $grand = Wait-Image 'enlarged' { param($b) $b.Width -gt $bureau.Width + 100 -and [Fenetre]::Lit($b) -gt 800 }
  Write-Verdict $true "enlarged, the picture grows with the window after $([int]$t.Elapsed.TotalSeconds) s"
  Send-Vraie 0x5B, 0x5B, 1, 0x58, 0x2D, 0
  $null = Wait-Image 'power-menu' { param($b) [Fenetre]::Differs($b, $grand) -gt 30 }
  Send-Vraie 0x34, 0x05, 0
  Write-Verdict ($p.WaitForExit(30000) -and $p.ExitCode -eq 0) "shut down from the power menu, gone by itself after $([int]$t.Elapsed.TotalSeconds) s (code $(if ($p.HasExited) { $p.ExitCode }))"
} catch { Write-Verdict $false "$_" }
finally {
  $env:LOCALAPPDATA = $garde
  if ($canal) { $canal.Dispose() }
  [Fenetre]::Release()
  # OUR virtual PC only, known by its pipe.
  Get-CimInstance Win32_Process -Filter "Name='qemu-system-x86_64w.exe'" | Where-Object { "$($_.CommandLine)".Contains("path=$tube") } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
  if ($p) { $null = $p.WaitForExit(5000) }
  Remove-Lieu
}
if (-not $script:Rouges) {
  $depot = (Invoke-Natif wsl.exe -d archlinux wslpath -a ((Split-Path -Parent $PSScriptRoot) -replace '\\', '/')).Trim()
  $cle = (Invoke-Natif wsl.exe -d archlinux sh "$depot/outils/essai-cle.sh" real).Trim()
  [IO.File]::WriteAllText((Join-Path (Split-Path -Parent $PSScriptRoot) 'tests\banc\preuve-vraie-fenetre.txt'), "$cle green $(Get-Date -Format yyyy-MM-dd) real window`n")
}
"REAL WINDOW FIN $script:Rouges"
exit [int]($script:Rouges -gt 0)
