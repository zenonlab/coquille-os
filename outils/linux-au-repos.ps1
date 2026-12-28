# AN IDLE LINUX GIVES ITS MEMORY BACK BEFORE A BIG WINDOWS JOB WAITS AT THE DOOR (28/12/2026: an install refused after ten minutes, 1.2 GB
# short, while a WSL with nothing running in it kept 2.7 GB; the person's yes the same day). Loaded by the scripts that ask much:
#   . "$PSScriptRoot\linux-au-repos.ps1"; Clear-LinuxAuRepos <MB the job will ask>
# Nothing is done when the job fits, when the door cannot be read, or when anything at all runs in Linux (Stop-LinuxLibre says how
# it knows). It starts again by itself at the next command.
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
function Clear-LinuxAuRepos([int]$BesoinMo) {
  if ($env:COQUILLE_LINUX_AU_REPOS -eq 'keep') { return }
  try {
    $place = Get-PlacePorte @(Invoke-Natif admit.exe status)
    if ($null -eq $place -or $place -ge $BesoinMo) { return }
    "idle Linux: $BesoinMo MB asked, $place MB at the door: $(Stop-LinuxLibre)"
  } catch { "idle Linux left alone: $_" }   # never what stops the job: it waits as before
}
