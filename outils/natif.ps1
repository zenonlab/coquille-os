# SINGLE DOOR of the external programs (wsl.exe, bcdedit, diskpart…) of the installation's Windows scripts (02/12/2026).
# 🛑 Measured on 02/12: PowerShell 5.1 + $ErrorActionPreference = "Stop" + redirected output (admin door, scheduled task,
#    calling script) ⇒ the SLIGHTEST line on stderr of an external program becomes a FATAL error (« warning:
#    gptfdisk is up to date » from pacman killed the launcher). In a console, nothing: the defect only shows when automated.
# If you call an external program in outils/*.ps1, you MUST go through Invoke-Natif (guard 71-lanceur.sh), then
# judge $LASTEXITCODE: the CODE says the failure, never stderr (where pacman and wsl also write warnings).
# 🛑 Encoding (measured on 02/12): a CAPTURED output is decoded by [Console]::OutputEncoding (OEM page 850 in France)
#    ⇒ Linux's French (UTF-8) arrived as « syst├¿me ». For wsl.exe: WSL_UTF8=1 (its own messages in UTF-8
#    instead of UTF-16, Microsoft doc) and UTF-8 decoding for the time of the call, then restored.
function Invoke-Natif {
    $ErrorActionPreference = 'Continue'   # local to the function: stderr stays text, never an exception
    # 🛑 Always a LIST: 28/12/2026, one argument alone was a text, and `@reste` gave it to the program letter by letter
    #    (`wsl --shutdown` never arrived, no error said).
    $exe = $args[0]; $reste = @($args | Select-Object -Skip 1)
    # Standard input: what arrives through the pipe (`$secret | Invoke-Natif …`), for a secret that must never be
    # an argument (readable in the process list). Nothing received = no input, as before.
    $entree = @($input)
    if ($exe -notmatch '^wsl(\.exe)?$') {
        if ($entree.Count) { $entree | & $exe @reste 2>&1 | ForEach-Object { "$_" } } else { & $exe @reste 2>&1 | ForEach-Object { "$_" } }
        return }
    $avant = [Console]::OutputEncoding; $utf8 = $env:WSL_UTF8; $avantEntree = [Console]::InputEncoding
    # 🛑 Pipe WITHOUT BOM (measured on 02/12: a console whose [Console]::InputEncoding carries a BOM writes EF BB BF in front of
    #    what goes into the pipe, so in front of the password; $OutputEncoding changes nothing there, measured too).
    try { $env:WSL_UTF8 = '1'; [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false
          [Console]::InputEncoding = New-Object System.Text.UTF8Encoding $false
          if ($entree.Count) { $entree | & $exe @reste 2>&1 | ForEach-Object { "$_" } } else { & $exe @reste 2>&1 | ForEach-Object { "$_" } } }
    finally { [Console]::OutputEncoding = $avant; $env:WSL_UTF8 = $utf8; [Console]::InputEncoding = $avantEntree }
}
