# THE WHOLE TRIAL OF THE WINDOW THAT OPENS THE INSTALLED LINUX (essayer-os.ps1 -Installe), on the FAKE PC only. Started by
# `essai-faux-pc.ps1 -Fenetre`, under the memory door, never by hand (26/12/2026: it lived in throwaway scripts).
#   1. the Linux of the disk started in the window: login screen reached, Windows' side not seen;
#   2. the WHOLE disk started as a PC does: the same Linux, what the window wrote found again, Windows' side seen;
#   3. the window cut brutally in the middle of a start, then opened again: files sound;
#   4. Windows as before (etat-windows.ps1), and the fake disk's partition table and Windows ESP untouched to the byte.
# Output: « WINDOW green|RED: <what> », then « WINDOW FIN <number of reds> » (exit code 1 if any).
# 🛑 A start is WATCHED, never waited for (26/12/2026: 10 min in front of « No bootable option »): a picture every 4 s; the
#    no new screen for $FigeS s = STUCK, cut, its picture named; $MaxS s at most in all cases.
param([Parameter(Mandatory)][string]$Fichier, [int]$MaxS = 110, [int]$FigeS = 30, [switch]$RendreWsl)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\disque-wsl.ps1"; . "$PSScriptRoot\etat-windows.ps1"; . "$PSScriptRoot\linux-gpt.ps1"; . "$PSScriptRoot\essai-tube.ps1"; . "$PSScriptRoot\essayer-os\room.ps1"
$script:Rouges = 0
$MemoireMo = 2048   # the least the window gives (essayer-os.ps1): the hardest case, and the room most often there
function Write-Verdict([bool]$Bon, [string]$Quoi) {
  if ($Bon) { "WINDOW green: $Quoi" } else { $script:Rouges++; "WINDOW RED: $Quoi" }
}
$d = Get-DiskImage -ImagePath $Fichier | Get-Disk
# 🛑 NEVER a real disk: everything below starts a system on it, cuts it, and gives it whole to QEMU.
if (-not $d -or "$($d.BusType)" -ne 'File Backed Virtual') { 'REFUSED: not the fake PC (a virtual disk)'; exit 2 }
$n = $d.Number; $guid = "$($d.Guid)".Trim('{}').ToLower()
$Photos = Join-Path (Split-Path -Parent $Fichier) 'faux-pc-fenetre'
Remove-Item $Photos -Recurse -Force -ErrorAction SilentlyContinue; $null = New-Item -ItemType Directory -Force $Photos
$depot = (Invoke-Natif wsl.exe -d archlinux wslpath -a ((Split-Path -Parent $PSScriptRoot) -replace '\\', '/')).Trim()

function Invoke-CoteLinux([string]$Mode) {
  $cote = { Invoke-Natif wsl.exe -d archlinux -u root -e sh "$depot/outils/essai-fenetre.sh" $Mode $guid; $script:CodeLinux = $LASTEXITCODE }
  $sortie = @(Use-DisqueWsl -Numero $n -Travail $cote)
  Stop-WslRallume $RendreWsl
  if ($script:CodeLinux) { throw "$Mode on the fake PC: code $script:CodeLinux, $($sortie -join ' ')" }
  $sortie
}
function Send-Qmp($Ecrit, $Lit, [string]$Commande) {
  $Ecrit.WriteLine($Commande)
  do {
    $l = $Lit.ReadLineAsync()
    if (-not $l.Wait(5000)) { throw 'the virtual PC does not answer any more' }
  } while ($null -ne $l.Result -and $l.Result -notmatch '"return"|"error"')
}
function Stop-Essai([string]$Tube) {
  # OUR virtual PC only, known by its pipe: never another one of this program.
  Get-CimInstance Win32_Process -Filter "Name='qemu-system-x86_64.exe'" | Where-Object { "$($_.CommandLine)".Contains("path=$Tube") } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
}
function Watch-Demarrage($P, [string]$Tube, [string]$Nom, [double]$CoupeS = 0) {
  # Returns how the start ended (OFF: turned off by itself; CUT: cut on purpose; STUCK, LATE, DEAD: red) and after how long.
  $null = $P.Handle; $fin = 'DEAD'; $detail = ''; $vues = New-Object 'Collections.Generic.HashSet[string]'; $depuis = 0; $photo = ''
  $canal = New-Object IO.Pipes.NamedPipeClientStream('.', $Tube, [IO.Pipes.PipeDirection]::InOut, [IO.Pipes.PipeOptions]::Asynchronous)
  $t = [Diagnostics.Stopwatch]::StartNew()
  try {
    $porte = Connect-Tube $P $canal "$Photos\$Nom.wait"; $t.Restart()
    if ($porte) { $detail = "($porte s waited at the memory door first)" }
    $ecrit = New-Object IO.StreamWriter($canal); $ecrit.AutoFlush = $true; $lit = New-Object IO.StreamReader($canal)
    Send-Qmp $ecrit $lit '{"execute":"qmp_capabilities"}'
    while ($true) {
      $pas = 4.0; if ($CoupeS) { $pas = [Math]::Max(0.1, [Math]::Min($pas, $CoupeS - $t.Elapsed.TotalSeconds)) }
      if ($P.WaitForExit([int]($pas * 1000))) { $fin = 'OFF'; break }
      $s = $t.Elapsed.TotalSeconds
      if ($CoupeS -and $s -ge $CoupeS) { $fin = 'CUT'; break }
      if ($s -ge $MaxS) { $fin = 'LATE'; break }
      $f = Join-Path $Photos "$Nom-$([int]$s).png"
      try { Send-Qmp $ecrit $lit "{`"execute`":`"screendump`",`"arguments`":{`"filename`":`"$($f -replace '\\', '/')`",`"format`":`"png`"}}" }
      catch { if ($P.WaitForExit(3000)) { $fin = 'OFF'; break }; throw }
      if (-not (Test-Path $f)) { continue }
      $photo = $f; $h = (Get-FileHash $f).Hash
      # Only a picture never seen before is progress: a dead screen whose cursor blinks shows the same two for ever.
      if ($vues.Add($h)) { $depuis = $s } elseif ($s - $depuis -ge $FigeS) { $fin = 'STUCK'; break }
    }
  } catch { $detail = "$_" }
  $duree = $t.Elapsed.TotalSeconds
  Stop-Essai $Tube
  if (-not $P.WaitForExit(8000)) { & taskkill.exe /T /F /PID $P.Id | Out-Null }
  $canal.Dispose()
  if ($fin -eq 'OFF' -and $P.ExitCode) { $fin = 'DEAD'; $detail = "code $($P.ExitCode)" }
  [pscustomobject]@{ Fin = $fin; Duree = $duree; Dit = "$fin after $([int]$duree) s $detail$(if ($fin -in 'STUCK', 'LATE') { ", last screen $photo" })".Trim() }
}
function Start-Cache([string]$Ligne, [string]$Nom) {
  # Hidden, its words in files, nothing of ours inherited (guard 165); its exit code is the program's.
  $env:ADMIT_WAIT_REPORT = "$Photos\$Nom.wait"
  Start-Process cmd.exe -WindowStyle Hidden -PassThru -ArgumentList @('/d', '/c', "`"$Ligne 1>`"$Photos\$Nom.out`" 2>`"$Photos\$Nom.err`"`"")
}
function Open-Fenetre([string]$Nom, [double]$CoupeS = 0) {
  $tube = "essai-$Nom-$PID"
  $p = Start-Cache "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$PSScriptRoot\essayer-os.ps1`" -Installe -NumeroDisque $n -MemoireMo $MemoireMo -SansEcran $tube -Garder" $Nom
  $r = Watch-Demarrage $p $tube $Nom $CoupeS
  if ($r.Fin -eq 'DEAD') { $r.Dit += " | $((Get-Content "$Photos\$Nom.out", "$Photos\$Nom.err" -ErrorAction SilentlyContinue | Select-Object -Last 4) -join ' ')" }
  $r
}
function Open-DisqueEntier([string]$Nom) {
  # The whole disk, as a real start sees it: no composition. The program is the one the window has just used.
  $qemu = (Get-ChildItem (Join-Path $env:LOCALAPPDATA 'coquille-essai') -Directory | Where-Object Name -match '^qemu-[\d-]+$' | Sort-Object Name | Select-Object -Last 1).FullName
  $tube = "essai-$Nom-$PID"; Copy-Item "$qemu\blank-settings.fd" "$Photos\$Nom.fd" -Force
  $p = Start-Cache ("admit.exe run --name `"fake PC whole start`" --max $($MemoireMo + $AutourMo) --cores 4 --priority 2 -- `"$qemu\qemu-system-x86_64.exe`" " +
    "-machine q35 -accel whpx -m $MemoireMo -smp 4 -L `"$qemu\share`" -drive `"if=pflash,format=raw,readonly=on,file=$qemu\share\edk2-x86_64-code.fd`" -drive `"if=pflash,format=raw,file=$Photos\$Nom.fd`" " +
    "-drive if=none,id=c,driver=raw,file.driver=host_device,file.filename=\\.\PhysicalDrive$n -device virtio-blk-pci,drive=c -nic none -vga std -display none " +
    "-chardev pipe,id=qmp,path=$tube -object monitor-qmp,id=e,chardev=qmp") $Nom
  $r = Watch-Demarrage $p $tube $Nom
  if ($r.Fin -eq 'DEAD') { $r.Dit += " | $((Get-Content "$Photos\$Nom.err" -ErrorAction SilentlyContinue | Select-Object -Last 4) -join ' ')" }
  $r
}

# The fake disk's own Windows side: its partition table (both ends) and its Windows ESP. Its NTFS is left out: Windows
# itself writes on it each time the disk comes back online.
$esp = Get-Partition -DiskNumber $n | Where-Object { "$($_.GptType)".ToLower() -eq $TypeEsp } | Sort-Object Offset | Select-Object -First 1
$debuts = @(0, ($d.Size - 33 * 512), $esp.Offset); $tailles = @((34 * 512), (33 * 512), $esp.Size)
$avant = @(Get-EtatWindows $n); $empreinte = Get-EmpreinteDisque $n $debuts $tailles
Write-Verdict ((Compare-EtatWindows $avant @($avant + 'planted')) -and (Compare-EtatWindows $avant @($avant | Select-Object -Skip 1))) "the reading of Windows ($($avant.Count) lines) sees a line planted and a line taken away"
$pose = $false
try {
  $null = Invoke-CoteLinux lay; $pose = $true
  $r1 = Open-Fenetre 'window'
  Write-Verdict ($r1.Fin -eq 'OFF') "window: $($r1.Dit)"
  if ($r1.Fin -eq 'OFF') {
    $j = @(Invoke-CoteLinux read); $x = @($j -match '^START')
    Write-Verdict ($x.Count -eq 1 -and $x[0] -match 'login=yes .*outside=laid_from_outside windows=0 failed=$') "the disk's own Linux in the window, login screen reached, Windows' side not seen: $($x -join ' / ')"
    Write-Verdict ($j -contains 'FILES ok') "files after the window: $($j[-1])"
    $r2 = Open-DisqueEntier 'whole'
    Write-Verdict ($r2.Fin -eq 'OFF') "whole disk: $($r2.Dit)"
    if ($r2.Fin -eq 'OFF') {
      $x = @(@(Invoke-CoteLinux read) -match '^START')
      Write-Verdict ($x.Count -eq 2 -and $x[1] -match 'login=yes .*windows=[1-9]\d* failed=$') "a real start finds what the window wrote, and sees Windows' side: $($x[-1])"
    }
    # The cut falls in the middle of a start, timed on the start this PC has just done.
    $r3 = Open-Fenetre 'cut' ($r1.Duree * 0.6)
    Write-Verdict ($r3.Fin -eq 'CUT') "window cut brutally: $($r3.Dit)"
    # 🛑 Not read from WSL now: its older kernel refuses a disk whose journal waits to be replayed (26/12/2026).
    $r4 = Open-Fenetre 'again'
    Write-Verdict ($r4.Fin -eq 'OFF') "opened again after the cut: $($r4.Dit)"
    if ($r4.Fin -eq 'OFF') {
      $j = @(Invoke-CoteLinux read); $x = @($j -match '^START')
      Write-Verdict ($x.Count -ge 3 -and $x[-1] -match 'login=yes .*failed=$' -and $j -contains 'FILES ok') "files sound after the cut: $($j[-1]), $($x[-1])"
    }
  }
} catch { Write-Verdict $false "trial stopped: $_" }
finally {
  if ($pose) { try { $null = Invoke-CoteLinux remove } catch { Write-Verdict $false "trial not removed from the fake PC: $_" } }
  Remove-Item (Join-Path $env:LOCALAPPDATA "coquille-essai\reglages-uefi-$guid.fd") -Force -ErrorAction SilentlyContinue
}
$ecart = @(Compare-EtatWindows $avant @(Get-EtatWindows $n))
Write-Verdict (-not $ecart) "Windows as before the trial (restore points, disks, partitions, startup entries) $($ecart -join ' ; ')"
Write-Verdict ((Get-EmpreinteDisque $n $debuts $tailles) -eq $empreinte) "partition table and Windows ESP of the disk untouched to the byte"
if (-not $script:Rouges) {
  # The proof goes with the code: commit it (guard 221 asks for it as soon as this code changes).
  $cle = (Invoke-Natif wsl.exe -d archlinux sh "$depot/outils/essai-cle.sh" window).Trim()
  [IO.File]::WriteAllText((Join-Path (Split-Path -Parent $PSScriptRoot) 'tests\banc\preuve-fenetre.txt'), "$cle green $(Get-Date -Format yyyy-MM-dd) fake PC`n")
}
"WINDOW FIN $script:Rouges"
exit [int]($script:Rouges -gt 0)
