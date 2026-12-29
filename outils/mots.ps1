# THE TEXTS A PERSON READS ON WINDOWS, one reader (essayer-os.ps1, redemarrer-sur-linux.ps1): « name=text » lines of
# <folder>\textes.<language>.txt, English when the PC's language has none; \n = a new line, {0} = the detail.
function Read-Mots([string]$DossierTextes) {
  $f = Join-Path $DossierTextes "textes.$((Get-UICulture).TwoLetterISOLanguageName).txt"
  if (-not (Test-Path $f)) { $f = Join-Path $DossierTextes 'textes.en.txt' }
  $m = @{}
  foreach ($l in Get-Content $f -Encoding UTF8) { if ($l -match '^([a-z_]+)=(.*)$') { $m[$Matches[1]] = $Matches[2].Replace('\n', "`n") } }
  $m
}
