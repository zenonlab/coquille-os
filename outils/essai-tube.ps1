# The pipe of a virtual PC started by a trial (essai-fenetre.ps1, essai-vraie-fenetre.ps1): ONE rule for both (guard 221).
# The caller sets $env:ADMIT_WAIT_REPORT to <report> before it starts the program.
function Connect-Tube($P, $Canal, [string]$Rapport, [double]$LimiteS = 45) {
  # The virtual PC's pipe, $LimiteS s at most, the time spent WAITING AT THE MEMORY DOOR left out: 28/12/2026, a start held at
  # the door was called DEAD without a word. The door alone says it waits (ADMIT_WAIT_REPORT); it ends its wait itself, by its
  # own limit, and the program then ends. Returns the seconds waited there.
  $porte = 0.0; $seul = 0.0; $h = [Diagnostics.Stopwatch]::StartNew()
  while ($true) {
    $h.Restart()
    try { $Canal.Connect(1000); return [int]$porte } catch [TimeoutException] { }
    $lignes = @(Get-Content $Rapport -ErrorAction SilentlyContinue)
    if (@($lignes -match '^wait ').Count -gt @($lignes -match '^done ').Count) { $porte += $h.Elapsed.TotalSeconds } else { $seul += $h.Elapsed.TotalSeconds }
    if ($P.HasExited) { throw "ended before its first picture, $([int]$porte) s waited at the memory door" }
    if ($seul -ge $LimiteS) { throw "no virtual PC in $([int]$seul) s, $([int]$porte) s more waited at the memory door" }
  }
}
