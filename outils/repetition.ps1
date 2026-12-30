# REHEARSAL OF THE REAL START (operator, 30/12/2026: « much more realistic, what I will have on the real OS »): the Linux INSTALLED on
# this PC, its own disk, settings, account and programs, started in a virtual PC without a window, from the login screen to a
# full memory. ONE command before anybody is told to start it for real, by the admin door:
#   powershell -NoProfile -ExecutionPolicy Bypass -File outils\repetition.ps1 [-NumeroDisque <n>]     (REPETITION_TOUCHES = the login's keys)
# Output: the lines « REHEARSAL green|RED: <fact> » written from inside (repetition-dedans.sh), screens in $Lieu, exit code 1 if any red.
# 🛑 NOTHING is written on the disk: `-snapshot` sends every write to a throwaway file on the RAM disk, and the disk is compared
#    before and after (partition table, startup partition, superblock of the system).
# 🛑 NO NETWORK (`-nic none`): two PCs renewing one login throw each other out; this start would disconnect the owner's Claude.
# -Preuve: says whether the disk AS IT IS NOW passed its rehearsal (code 0), or was written since (code 1). Asked before anybody is
# told to start it: any update, copy or start changes the disk, and the proof falls.
# NOT SEEN here, never to be called ready from this alone: the real graphics cards, the Wi-Fi key, two screens, the PC's own firmware.
param([int]$NumeroDisque = -1, [string]$Lieu = 'R:\repetition', [int]$MemoireMo = 4096, [int]$MaxS = 480, [int]$MuetS = 230, [switch]$Preuve)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\essayer-os\installed-disk.ps1"; . "$PSScriptRoot\essayer-os\room.ps1"; . "$PSScriptRoot\essai-tube.ps1"; . "$PSScriptRoot\etat-windows.ps1"
if (Get-Process 'qemu-system-x86_64*' -ErrorAction SilentlyContinue) { 'REFUSED: a virtual PC is already open'; exit 2 }
if (-not $Preuve -and "$env:REPETITION_TOUCHES" -notmatch '^[a-z0-9]+$') { 'REFUSED: REPETITION_TOUCHES: the keys of the login (key names of QEMU, letters and digits)'; exit 2 }
$linux = Get-InstalledLinux $NumeroDisque
if (-not $linux) { 'REFUSED: no Linux installed on this PC'; exit 2 }
$qemu = (Get-ChildItem (Join-Path $env:LOCALAPPDATA 'coquille-essai') -Directory | Where-Object Name -match '^qemu-[\d-]+$' | Sort-Object Name | Select-Object -Last 1).FullName
if (-not $qemu) { 'REFUSED: QEMU not prepared (open the try-out window once: essayer-os.ps1)'; exit 2 }
Remove-Item $Lieu -Recurse -Force -ErrorAction SilentlyContinue; $null = New-Item -ItemType Directory -Force $Lieu

$parts = @(Get-Partition -DiskNumber $linux.Number | Sort-Object Offset); $esp = @(Find-EspLinux $parts)[0]
$racine = @($parts | Where-Object { (Test-PartitionLinux $_) -and $_.Offset -gt $esp.Offset })[0]
$debuts = @(0, ($linux.Size - 33 * 512), $esp.Offset, ($racine.Offset + 64KB)); $tailles = @((34 * 512), (33 * 512), $esp.Size, 4096)
$avant = Get-EmpreinteDisque $linux.Number $debuts $tailles
$passee = Join-Path $env:LOCALAPPDATA 'coquille-essai\rehearsed.txt'
if ($Preuve) {
  if ((Test-Path $passee) -and (Get-Content $passee -TotalCount 1) -eq "$avant") { "REHEARSED: this disk, as it is, started and was judged ($((Get-Item $passee).LastWriteTime.ToString('yyyy-MM-dd HH:mm')))"; exit 0 }
  'NOT REHEARSED: the disk was written since its last green rehearsal, or never had one'; exit 1
}

# What the inside runs, in the firmware's table: the script laid in /run, its service, and who asks for it (systemd.system-credentials(7)).
$64 = { param($t) [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($t)) }
$dedans = (Get-Content "$PSScriptRoot\repetition-dedans.sh" -Raw -Encoding UTF8) -replace "`r", ''
$dit = [ordered]@{
  'tmpfiles.extra' = "f+~ /run/repetition.sh 0700 root root - $(& $64 $dedans)`n"
  'systemd.extra-unit.repetition.service' = "[Unit]`nAfter=systemd-tmpfiles-setup.service local-fs.target`nBefore=greetd.service`n[Service]`nType=exec`nExecStartPre=/bin/sh /run/repetition.sh hide`nExecStart=/bin/sh /run/repetition.sh`n"
  'systemd.unit-dropin.multi-user.target' = "[Unit]`nWants=repetition.service`n"
}
$table = ''; $i = 0
foreach ($k in $dit.Keys) { $i++; [IO.File]::WriteAllText("$Lieu\said-$i", "io.systemd.credential.binary:$k=$(& $64 $dit[$k])"); $table += " -smbios type=11,path=said-$i" }

$disque = New-ComposedDisk $linux $Lieu "$qemu\qemu-img.exe"
Copy-Item "$qemu\blank-settings.fd" "$Lieu\settings.fd" -Force
$tube = "repetition-$PID"
$env:TMP = $Lieu; $env:TEMP = $Lieu   # where -snapshot keeps the throwaway writes: RAM, never an SSD
$env:ADMIT_WAIT_REPORT = "$Lieu\door.wait"
$ligne = "admit.exe run --name `"rehearsal of the installed Linux`" --max $($MemoireMo + $AutourMo) --cores 4 --priority 2 -- `"$qemu\qemu-system-x86_64.exe`" -machine q35 -accel whpx -cpu host -m $MemoireMo -smp 4 -L `"$qemu\share`" " +
  "-drive `"if=pflash,format=raw,readonly=on,file=$qemu\share\edk2-x86_64-code.fd`" -drive if=pflash,format=raw,file=settings.fd -drive `"if=none,id=c,$disque`" -device virtio-blk-pci,drive=c -snapshot " +
  "-audiodev none,id=s -device intel-hda -device hda-duplex,audiodev=s -rtc base=localtime -device qemu-xhci -device usb-tablet -nic none -vga none -device virtio-vga,xres=1920,yres=1080 -display none -serial file:serial.txt$table -chardev pipe,id=qmp,path=$tube -object monitor-qmp,id=r,chardev=qmp"
$p = Start-Process cmd.exe -WindowStyle Hidden -PassThru -WorkingDirectory $Lieu -ArgumentList @('/d', '/c', "`"$ligne 1>out.txt 2>err.txt`"")
$null = $p.Handle
$canal = New-Object IO.Pipes.NamedPipeClientStream('.', $tube, [IO.Pipes.PipeDirection]::InOut, [IO.Pipes.PipeOptions]::Asynchronous)
function Send-Ordre([string]$Commande) {
  $ecrit.WriteLine($Commande)
  do { $l = $lit.ReadLineAsync(); if (-not $l.Wait(8000)) { throw 'the virtual PC does not answer any more' } } while ($null -ne $l.Result -and $l.Result -notmatch '"return"|"error"')
}
function Send-Touches([string[]]$Touches) {
  # One press of these keys together, by their place on the keyboard.
  $k = ($Touches | ForEach-Object { "{`"type`":`"qcode`",`"data`":`"$_`"}" }) -join ','
  Send-Ordre "{`"execute`":`"send-key`",`"arguments`":{`"keys`":[$k],`"hold-time`":80}}"; Start-Sleep -Milliseconds 200
}
function Read-Serie {
  # The lines written so far, the unfinished last one left out.
  $f = [IO.File]::Open("$Lieu\serial.txt", 'OpenOrCreate', 'Read', 'ReadWrite'); $r = New-Object IO.StreamReader($f, [Text.Encoding]::UTF8)
  try { $tout = $r.ReadToEnd() } finally { $r.Close() }
  # The screen codes of the firmware and of GRUB (ECMA-48 sequences) say nothing to a reader.
  @(($tout -replace "$([char]27)\[[0-9;?=]*[A-Za-z]", '') -split "`r?`n" | Select-Object -SkipLast 1)
}
$rouges = 0; $lu = 0; $fin = 'silent'; $perdu = ''; $dernier = [Diagnostics.Stopwatch]::StartNew()
try {
  $porte = Connect-Tube $p $canal $env:ADMIT_WAIT_REPORT
  if ($porte) { "($porte s waited at the memory door)" }
  $ecrit = New-Object IO.StreamWriter($canal); $ecrit.AutoFlush = $true; $lit = New-Object IO.StreamReader($canal)
  Send-Ordre '{"execute":"qmp_capabilities"}'
  $t = [Diagnostics.Stopwatch]::StartNew(); $dernier.Restart()
  while ($true) {
    $parti = $p.WaitForExit(300)
    $lignes = @(Read-Serie)
    foreach ($x in @($lignes | Select-Object -Skip $lu)) {
      $dernier.Restart()
      if ($x -match 'REHEARSAL PHOTO (\S+)') { if (-not $parti) { Send-Ordre "{`"execute`":`"screendump`",`"arguments`":{`"filename`":`"$($Matches[1]).png`",`"format`":`"png`"}}" } }
      elseif ($x -match 'REHEARSAL KEYS password') { foreach ($c in $env:REPETITION_TOUCHES.ToCharArray()) { Send-Touches "$c" }; Send-Touches 'ret' }
      elseif ($x -match 'REHEARSAL KEYS terminal') { Send-Touches 'meta_l', 'ret' }
      elseif ($x -match 'REHEARSAL KEYS close') { Send-Touches 'esc' }
      elseif ($x -match 'REHEARSAL FIN (\d+)') { $fin = 'judged'; $rouges = [int]$Matches[1] }
      elseif ($x.Trim()) { "$([int]$t.Elapsed.TotalSeconds) s  $x" }
      # GRUB waits for a key after an error: nobody will press it, the start is lost.
      if ($x -match '^\s*error: |Kernel panic|emergency mode') { $perdu = $x.Trim() }
    }
    $lu = $lignes.Count
    if ($parti) { break }
    if ($perdu) { "REHEARSAL RED: Linux does not start: $perdu"; $rouges++; $fin = 'judged'; break }
    if ($t.Elapsed.TotalSeconds -ge $MaxS -or $dernier.Elapsed.TotalSeconds -ge $MuetS) {
      "REHEARSAL RED: cut after $([int]$t.Elapsed.TotalSeconds) s, $([int]$dernier.Elapsed.TotalSeconds) s without a word"; $rouges++; break
    }
  }
} catch { "REHEARSAL RED: $_"; $rouges++ }
finally {
  # OUR virtual PC only, known by its pipe.
  Get-CimInstance Win32_Process -Filter "Name='qemu-system-x86_64.exe'" | Where-Object { "$($_.CommandLine)".Contains("path=$tube") } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
  $canal.Dispose()
}
if ($fin -ne 'judged') { $rouges++; "REHEARSAL RED: never reached its end: $((Get-Content "$Lieu\err.txt", "$Lieu\out.txt" -ErrorAction SilentlyContinue | Select-Object -Last 4) -join ' ')" }
if ((Get-EmpreinteDisque $linux.Number $debuts $tailles) -eq $avant) { 'REHEARSAL green: the real disk untouched' } else { $rouges++; 'REHEARSAL RED: the real disk changed during the rehearsal' }
if ($rouges) { Remove-Item $passee -Force -ErrorAction SilentlyContinue } else { Set-Content -LiteralPath $passee -Value "$avant" -Encoding utf8 }
"REHEARSAL END $rouges (screens: $Lieu)"
exit [int]($rouges -gt 0)
