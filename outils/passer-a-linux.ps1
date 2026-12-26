# HAND-OVER Windows -> the installed Linux, and back (08/12/2026, goal « the AI works on the OS exactly as on Windows »).
# Usage (user, NOT administrator): outils\passer-a-linux.ps1 [-Session <id>] [-Dossier <folder>] [-Appliquer]
#   without -Appliquer: READ ONLY, prints what it would do.
# 1. Return: HKCU RunOnce `claude-reprise` = the terminal reopens THIS conversation at the next Windows logon, with a
#    prompt that reads the Linux proofs (Windows' own one-shot mechanism: erased by Windows once run, never a task of ours).
# 2. Linux brought up to date, through the admin door: outils\mettre-a-jour-linux.ps1 fast-forwards the Linux disk's
#    arch-config from this repository and leaves it the goal prompt (Claude starts on it by itself at the first session).
# 3. Go: outils\demarrer-linux-une-fois.ps1 -Appliquer through the admin door (BootNext: ONE startup; Windows comes back
#    by itself at the next one), then a restart in 60 s (`shutdown /a` cancels it).
# 2b. Work done under Linux comes BACK first: the Linux copy ahead ⇒ passage-linux.sh bundles its commits (code 5),
#    merged here (git.exe, Windows' hooks), then step 2 is played once more (a fast-forward). A conflict = refused, by name.
# 🛑 The FIRST Linux startup shows MokManager (8 keys, guide on the Desktop): a human at the keyboard, once. Without it,
#    shim reboots and Windows comes back: nothing is lost, the RunOnce resumes this conversation.
# On Linux the agent follows its memory (project-goal-os-serieux.md, « REPRISE SOUS LINUX »), started by $versLinux.
# 🛑 $versLinux holds NO single quote: it travels inside a single-quoted string of the admin job.
param([string]$Session = $env:CLAUDE_CODE_SESSION_ID, [string]$Dossier = (Get-Location).ProviderPath, [switch]$Appliquer)
$ErrorActionPreference = "Stop"
. "$PSScriptRoot\natif.ps1"
if (-not $Session) { Write-Output "REFUSED: no conversation to resume (-Session <id> or CLAUDE_CODE_SESSION_ID)"; exit 2 }
$claude = (Get-Command claude -ErrorAction SilentlyContinue).Source
if (-not $claude) { Write-Output "REFUSED: claude not found in PATH"; exit 2 }
$wt = (Get-Command wt.exe -ErrorAction SilentlyContinue).Source
$versLinux = "Reprise sous Linux : suis la section REPRISE SOUS LINUX de la memoire project-goal-os-serieux.md (etapes 3 a 6 du goal), ecris les preuves sur la partition ESP Linux, puis lance systemctl reboot."
$invite = "Retour de Linux : lis les preuves ecrites sur l'ESP Linux, puis continue le goal (memoire project-goal-os-serieux.md)."
$ligne = if ($wt) { "`"$wt`" -d `"$Dossier`" `"$claude`" --resume $Session `"$invite`"" } else { "`"$claude`" --resume $Session `"$invite`"" }
$depotWin = (Resolve-Path "$PSScriptRoot\..").ProviderPath
$porte = Join-Path $HOME ".diagnostics\ctxroute-8787"
if (-not (Test-Path "$porte\lancer-job.ps1")) { Write-Output "REFUSED: admin door missing ($porte)"; exit 2 }
Write-Output "return at the next Windows logon: $ligne"
Write-Output "Linux copy: mettre-a-jour-linux.ps1 -Appliquer (admin door), prompt: $versLinux"
Write-Output "go: demarrer-linux-une-fois.ps1 -Appliquer (admin door), then restart in 60 s"
if (-not $Appliquer) { Write-Output "READ ONLY: nothing was written. -Appliquer to hand over."; exit 0 }
New-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce" -Name "claude-reprise" -Value $ligne -PropertyType String -Force | Out-Null
for ($essai = 1; $essai -le 2; $essai++) {
  "& `"$PSScriptRoot\mettre-a-jour-linux.ps1`" -Invite '$versLinux' -Appliquer`nif (`$LASTEXITCODE) { `"linux-copy=`$LASTEXITCODE`"; exit }`n" +
    "& `"$PSScriptRoot\demarrer-linux-une-fois.ps1`" -Appliquer`n`"code=`$LASTEXITCODE`"" | Set-Content -Encoding utf8 "$porte\jobs\job.ps1"
  # 180 s: the job fetches git objects of this repository through drvfs (full clone measured at ~50 s on 08/12), then BootNext.
  $sortie = & powershell -NoProfile -ExecutionPolicy Bypass -File "$porte\lancer-job.ps1" -DureeMaxS 600 -AttenteS 180
  Write-Output $sortie
  if ($essai -eq 2 -or ($sortie -join "`n") -notmatch "linux-copy=5") { break }
  # RETURN of the work done under Linux (passage-linux.sh code 5): its commits, bundled, merged HERE with Windows' own
  # git and hooks (this repository is clean: checked by passage-linux.sh), then the hand-over is played once more.
  $retour = Join-Path (Invoke-Natif git.exe -C $depotWin rev-parse --absolute-git-dir).Trim() "linux-retour.bundle"
  Invoke-Natif git.exe -C $depotWin fetch -q $retour HEAD
  if (-not $LASTEXITCODE) { Invoke-Natif git.exe -C $depotWin merge --no-edit FETCH_HEAD }
  if ($LASTEXITCODE) {
    Invoke-Natif git.exe -C $depotWin merge --abort
    Remove-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce" -Name "claude-reprise"
    Write-Output "REFUSED: the Linux commits ($retour) do not merge with Windows' own: merge them by hand; RunOnce removed"; exit 3
  }
  Remove-Item $retour
  Write-Output "LINUX WORK BACK: merged into $depotWin"
}
if (($sortie -join "`n") -notmatch "code=0") {
  Remove-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce" -Name "claude-reprise"
  Write-Output "REFUSED: Linux copy not updated or BootNext not set (see above); RunOnce removed"; exit 3
}
Invoke-Natif shutdown.exe /r /t 60 /c "Linux, once (passer-a-linux.ps1). shutdown /a cancels."
Write-Output "HANDED OVER: restart in 60 s"
