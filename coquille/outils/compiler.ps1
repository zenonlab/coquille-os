param([string]$Commande = 'build --release', [switch]$Paquet, [ValidateSet('release', 'apercu', 'outils')][string]$Profil = 'release', [string]$Bibliotheques,
      # Floors: they can only be RAISED for one run (proof of the refusal), never under forge.conf's.
      [int]$PlancherRMo = 0, [int]$PlancherEngageMo = 0)
# Compiles the coquille in WSL's Arch, output in WSL's native memory (outils/chantier.sh), NEVER on an SSD
# (the hooks refuse).
#   powershell -File coquille/outils/compiler.ps1                      binaire : $ZONE/release/coquille (WSL, lieux.sh)
#   powershell -File coquille/outils/compiler.ps1 'build --tests'      compiles the tests (separate call: the tests lock)
#   powershell -File coquille/outils/compiler.ps1 'test'               runs the tests (< 1 min once compiled)
#   powershell -File coquille/outils/compiler.ps1 -Paquet              paquet pacman (outils/paquet.sh)
#   powershell -File coquille/outils/compiler.ps1 -Paquet -Profil apercu   FAST package of the bench VM (without LTO)
#   powershell -File coquille/outils/compiler.ps1 -Paquet -Profil outils   tools package (forge, stack, assay, admit)
# Workspace (29/11/2026): without `-p`, cargo acts on the socle, EACH piece and the binary (default-members).
# 🛑 THROUGH FORGE (06/12/2026, Desktop/forge): the PC lock, the floors (R: free, RAM, commit), the budget, the
# eviction of idle projects on R: and make-room (WSL cache, then the idle bench VM, one turn of grace, then the
# cut) are forge's, set in forge.conf at the repository root. NEVER a watchdog, a floor or a kill here again: two doors diverge.
# Codes: 4 refused (lock, floors after make-room; was 6 before forge), 6 over budget, 7 cut; compiler.sh's own
# 5 (zone ceiling), 8 (mold), 9 (zone), 10 (counters) and cargo's pass through.
# ⚠️ forge HOLDS the machine lock and hands it down (FORGE_LOCK_HELD, carried by WSLENV): WSL's /usr/bin/cargo
# (forge's tools/cargo-lock.sh) then does not take it again. NEVER take the mutex here: deadlock (doc verrou-cargo-wsl.md).
# 🛑 LIBRARIES KEPT ON D: (operator, 29/11/2026): `chantier.sh monter` restores the D: archive ($Bibliotheques),
# `chantier.sh garder` rewrites it ONLY if the fingerprint changes. '' = off. Given to WSL by BIBLIOTHEQUES (WSLENV).
# 🛑 NO DEFAULT HERE (07/12/2026): absent ⇒ compiler.sh takes the machine's folder from lieux.sh, so a forge build run
# without this relay keeps its copies too (it rebuilt everything, 1 min 15). Guard 12.
# 🛑 SINGLE WORKSHOP (01/12/2026): every compilation rule (mold, zone, counters, cleanup, ceiling, libraries)
# lives in outils/compiler.sh, called as is on the OS. Guard tests/statique/64-atelier-natif.sh.
if ($PSBoundParameters.ContainsKey('Bibliotheques')) {
  $bib = $Bibliotheques.Trim()
  $env:BIBLIOTHEQUES = if ($bib -match '^([A-Za-z]):\\(.*)$') { '/mnt/' + $Matches[1].ToLower() + '/' + ($Matches[2] -replace '\\', '/') } else { '' }
  $env:WSLENV = (@($env:WSLENV -split ':' | Where-Object { $_ -and $_ -ne 'BIBLIOTHEQUES' }) + 'BIBLIOTHEQUES') -join ':'
}
$conf = (Resolve-Path (Join-Path $PSScriptRoot '../../forge.conf')).ProviderPath
# A floor given here only RAISES the one forge applies for this run (FORGE_<KEY>), never lowers it. The floors
# are the MACHINE's (forge-machine.conf, 06/12/2026): read from forge itself, never from forge.conf alone.
$plancherParams = @(@('floor-disk-mb', $PlancherRMo), @('floor-commit-mb', $PlancherEngageMo))
if (($plancherParams | Where-Object { $_[1] -gt 0 }).Count -gt 0) {
  $vus = [regex]::Match((& forge --conf $conf --status | Out-String), 'floors (\d+)/(\d+)/(\d+)')
  for ($i = 0; $i -lt 2; $i++) {
    $p = $plancherParams[$i]
    # Group 2 is the RAM floor: the memory door's own (admit's floor-mb), never raised from here.
    if ($p[1] -gt [int]$vus.Groups[2 * $i + 1].Value) { Set-Item "env:FORGE_$($p[0].ToUpper().Replace('-', '_'))" "$($p[1])" }
  }
}
# The idle bench VM is stopped by compiler.sh itself (both systems); under a floor forge's make-room does the rest.
$forge = (Get-Command forge -ErrorAction SilentlyContinue).Source
if (-not $forge) { $forge = Join-Path $(if ($env:CARGO_HOME) { $env:CARGO_HOME } else { Join-Path $HOME '.cargo' }) 'bin\forge.exe' }
if (-not (Test-Path $forge)) { Write-Output "REFUSED: forge not installed ($forge; Desktop/forge README, Install)."; exit 4 }
if ($Paquet) {
  # The package is built by makepkg in the same WSL, under the same lock and floors; its budget covers a
  # release build with LTO (paquet.sh), far over the development one.
  $env:FORGE_RUNNER = '{linux} sh outils/paquet.sh'
  $env:FORGE_BUDGET_S = '1800'
  & $forge --conf $conf $Profil
} else {
  & $forge --conf $conf @($Commande -split ' ' | Where-Object { $_ })
}
$code = $LASTEXITCODE
if ($Paquet) { Write-Output "code=$code" }
exit $code
