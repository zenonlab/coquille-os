# AN IDLE LINUX GIVES ITS MEMORY BACK BEFORE A BIG WINDOWS JOB WAITS AT THE DOOR (28/12/2026: an install refused after ten minutes, 1.2 GB
# short, while a WSL with nothing running in it kept 2.7 GB; the person's yes the same day). Loaded by the scripts that ask much:
#   . "$PSScriptRoot\linux-au-repos.ps1"; Clear-LinuxAuRepos <MB the job will ask>
# Nothing is done when the job fits, when the door cannot be read, or when anything at all runs in Linux (Stop-LinuxLibre says how
# it knows). It starts again by itself at the next command.
# -PatienceS <seconds>: a Linux busy with a JOB is asked again until the job ends (28/12/2026: asked once, two minutes before the
# bench's queue ended, the install then waited at the door for 3 GB nobody was using any more). For a background trial only: it
# would have waited at the door all the same. 0 (default) = asked once: the window somebody opens never waits for a job.
# SETTING: COQUILLE_LINUX_AU_REPOS=keep (environment): never stopped, the job waits as before.
. "$PSScriptRoot\disque-wsl.ps1"
function Get-PlacePorte([string[]]$Etat) {
  # What the door could still give, in MB: memory left, minus its floor, minus what the running jobs may still take. Same rule as
  # place_porte (coquille/outils/lieux.sh). Nothing when it cannot be read.
  $place = $null
  foreach ($l in $Etat) {
    if ($l -match '^memory left (\d+) MB, floor (\d+) MB') { $place = [int]$Matches[1] - [int]$Matches[2] }
    elseif ($null -ne $place -and $l -match ' may still take (\d+) MB\s*$') { $place -= [int]$Matches[1] }
  }
  $place
}
# What an answer of Stop-LinuxLibre leaves to wait for: a job ends by itself, a window or a program of somebody may never.
function Test-LinuxFinira([string]$Dit) { $Dit -like 'kept, BUSY: unit *' -or $Dit -like 'kept, BUSY: a build *' }
function Clear-LinuxAuRepos([int]$BesoinMo, [int]$PatienceS = 0) {
  if ($env:COQUILLE_LINUX_AU_REPOS -eq 'keep') { return }
  try {
    $t = [Diagnostics.Stopwatch]::StartNew(); $avant = ''
    while ($true) {
      $place = Get-PlacePorte @(Invoke-Natif admit.exe status)
      if ($null -eq $place -or $place -ge $BesoinMo) { return }
      $dit = Stop-LinuxLibre
      if ($dit -ne $avant) { "idle Linux: $BesoinMo MB asked, $place MB at the door: $dit"; $avant = $dit }
      if (-not (Test-LinuxFinira $dit) -or $t.Elapsed.TotalSeconds -ge $PatienceS) { return }
      Start-Sleep -Seconds 5   # DECLARED time: the end of a job inside WSL is no event Windows can wait on without waking it
    }
  } catch { "idle Linux left alone: $_" }   # never what stops the job: it waits as before
}
