# A PowerShell script that does not even PARSE: `"... $name: ..."` reads `$name:` as a variable on a DRIVE named
# `name` (InvalidVariableReferenceWithDrive), so PowerShell refuses the WHOLE file before its first line. Paid on
# 07/12/2026: outils/installer-linux.ps1 (« $TailleGo: », « $l: ») was dead since its messages were translated,
# and no check saw it; found only by running the installer on the fake PC. Fix: `${name}:` or `$($name):`.
# Valid forms kept: a scope or a drive followed by a name (`$env:PATH`, `$script:x`), a static member (`[x]::y`).
# couvre: *.ps1
# sabotage: a script with « $x: » in a message
. "$(dirname "$0")/commun.sh"
lecteur() {
  find "$1" -name '*.ps1' -not -path '*/.git/*' -not -path '*/target/*' -print0 2>/dev/null |
    xargs -0 -r grep -nE '\$[A-Za-z_][A-Za-z0-9_]*:([^A-Za-z0-9_:]|$)' 2>/dev/null | grep -vE '^[^:]*:[0-9]+:[[:space:]]*#'
}
f=$(lecteur "$racine")
[ -z "$f" ] && ok "no « \$name: » read as a drive variable in a .ps1" || ko "« \$name: » in a .ps1 (PowerShell refuses the whole file; write \${name}:): $f"
t=$(mktemp -d)
printf '%s\n' 'param([int]$x = 1)' 'Write-Output "value $x: too small"' > "$t/a.ps1"
printf '%s\n' '# comment $x: ignored' 'Write-Output "${x}: ok $env:PATH [IO.Path]::Combine(1,2)"' > "$t/b.ps1"
s=$(lecteur "$t")
case "$s" in
  *a.ps1*) case "$s" in *b.ps1*) ko "drive variable guard accuses valid forms: $s" ;; *) ok "drive variable guard seen red on its sabotage" ;; esac ;;
  *) ko "drive variable guard BLIND (« \$x: » not seen)" ;;
esac
rm -rf "$t"
exit $rouge
