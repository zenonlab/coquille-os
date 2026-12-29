# THE VERSION OF THE LINUX INSTALLED ON THIS PC, SEEN FROM WINDOWS (28/12/2026: the shortcut « Restart into Linux » started one
# installed weeks before, that could not show its login screen, and nothing said so). Windows opens one partition of Linux, its
# startup one (FAT): our package writes « <version> <day> » there after every installation and update (coquille/marque-
# version.sh). One writer, this one reader (redemarrer-sur-linux.ps1, installer-linux.ps1). Guard 230.
$JoursSansMiseAJour = 60   # an OS in use updates itself every day (coquille-maj-auto): two months = nobody started it
function Read-MarqueLinux([string]$Volume) {
  try { [IO.File]::ReadAllText("${Volume}coquille.version").Trim() } catch { '' }
}
# unknown = a Linux from before the mark, or somebody else's; old = no update for too long; ok.
function Get-EtatLinux([string]$Marque, [datetime]$Jour) {
  if ($Marque -notmatch '^(\S+) (\d{4}-\d{2}-\d{2})$') { return [pscustomobject]@{ Etat = 'unknown'; Version = ''; Jours = 0 } }
  $v = $Matches[1]; $j = ($Jour.Date - [datetime]::ParseExact($Matches[2], 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)).Days
  [pscustomobject]@{ Etat = $(if ($j -gt $JoursSansMiseAJour) { 'old' } else { 'ok' }); Version = $v; Jours = $j }
}
