# A POWERSHELL SCRIPT CALLED FROM A SHELL SCRIPT CARRIES ITS EXECUTION POLICY (19/12/2026). The single launch plays a
# frozen copy in /dev/shm, which Windows reaches as \\wsl.localhost\…, a REMOTE path for PowerShell's policy
# (RemoteSigned: « n'est pas signé numériquement »). Paid: forge-test, rebuild and build-tests red in 270 ms, three
# lines of the launch, while the live folder (C:) passed. Rule: every `-File` given to PowerShell in a shell script
# carries `-ExecutionPolicy Bypass` on the same line. The checks' own fixtures (tests/statique) are not judged.
# Same copy, next trap (19/12/2026): `(Resolve-Path …).Path` there is « Microsoft.PowerShell.Core\FileSystem::\\wsl… »,
# which forge cannot open (os error 161, forge-test red again). A .ps1 takes `.ProviderPath`, the real path.
# couvre: *.sh *.ps1
# sabotage: compiler_coquille's call without its policy ; compiler.ps1 back on Resolve-Path .Path ; the probe's escaped loop
. "$(dirname "$0")/commun.sh"
juge() {   # juge <file>...: « file:line » of a PowerShell -File call without its policy, comments left out
  grep -nE -- '-File[[:space:]]' "$@" 2>/dev/null | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' | grep -v -- '-ExecutionPolicy Bypass' | cut -d: -f1,2
}
cd "$racine" || exit 1
fichiers=$(git ls-files '*.sh' | grep -v '^tests/statique/')
[ "$(echo "$fichiers" | grep -c .)" -ge 50 ] || ko "too few shell scripts read ($(echo "$fichiers" | grep -c .)): this guard would judge nothing"
# shellcheck disable=SC2086 # one file per word: tracked paths carry no space
trouve=$(juge $fichiers)
[ -z "$trouve" ] && ok "every PowerShell -File call of a shell script carries -ExecutionPolicy Bypass" \
  || ko "PowerShell -File without -ExecutionPolicy Bypass (refused on a \\\\wsl.localhost copy): $(echo "$trouve" | tr '\n' ' ')"
t=$(mktemp -d)
sed 's/ -ExecutionPolicy Bypass//' tests/banc/assay/commun.sh > "$t/commun.sh"
[ -n "$(juge "$t/commun.sh")" ] && ok "policy guard seen red on its sabotage (compiler_coquille without its policy)" || ko "policy guard BLIND"
chemin() {   # chemin <file>...: « file:line » of a Resolve-Path result read by .Path, comments left out
  grep -nE 'Resolve-Path.*\)\.Path([^A-Za-z]|$)' "$@" 2>/dev/null | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' | cut -d: -f1,2
}
# shellcheck disable=SC2046 # tracked paths carry no space
trouve=$(chemin $(git ls-files '*.ps1'))
[ -z "$trouve" ] && ok "every .ps1 reads Resolve-Path by .ProviderPath (a \\\\wsl.localhost copy stays a real path)" \
  || ko "Resolve-Path read by .Path (provider-qualified on a \\\\wsl.localhost copy, unreadable by forge): $(echo "$trouve" | tr '\n' ' ')"
sed 's/)\.ProviderPath/).Path/' coquille/outils/compiler.ps1 > "$t/compiler.ps1"
[ -n "$(chemin "$t/compiler.ps1")" ] && ok "path guard seen red on its sabotage (compiler.ps1 on .Path)" || ko "path guard BLIND"
# A command handed to lancer_par_porte carries no escaped `\$` (19/12/2026: the WSL host layer evaluates it again,
# the foreign load probe died on an empty `$i`): an inline `sh -c "…\$…"` AFTER lancer_par_porte on its logical line.
# A `\$` before it belongs to the caller's own string (essai-banc.sh `v "…" "…"`), evaluated once: not this class.
echappe() { awk '/lancer_par_porte/ && !/^[[:space:]]*#/ { l = $0; while (l ~ /\\$/ && (getline n) > 0) l = l n; l = substr(l, index(l, "lancer_par_porte")); if (l ~ /sh -c "[^"]*\\\$/) print FILENAME ":" FNR }' "$@"; }
# shellcheck disable=SC2086 # tracked paths carry no space
trouve=$(echappe $fichiers)
[ -z "$trouve" ] && ok "no escaped \$ in a command handed to lancer_par_porte" || ko "escaped \$ handed to lancer_par_porte (evaluated again by the WSL host, arrives empty): $trouve"
printf '%s\n' 'lancer_par_porte u "n" 1 1 \' '  sh -c "i=0; [ \$i -lt 2 ]"' > "$t/s.sh"
[ -n "$(echappe "$t/s.sh")" ] && ok "escape guard seen red on its sabotage (the probe's old loop)" || ko "escape guard BLIND"
rm -rf "$t"
exit $rouge
