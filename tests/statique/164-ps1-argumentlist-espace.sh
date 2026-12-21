# Start-Process (Windows PowerShell 5.1) joins an -ArgumentList ARRAY with spaces and quotes nothing: a value holding
# a space arrives as several words. Paid on 17/12/2026: essai-faux-pc.ps1 passed 'fake PC disk' to `admit hold`, which
# refused « unknown option PC »; the script announced the lease anyway, and the disk held 5.5 GB that no door saw.
# Rule: in an -ArgumentList array, a single-quoted value with a space carries its own double quotes ('"a b"').
# Known, not judged: a double-quoted value whose VARIABLE holds a space ("$x"): write "`"$x`"" (as -File does).
# couvre: *.ps1
# sabotage: an -ArgumentList array with 'two words'
. "$(dirname "$0")/commun.sh"
espace() {
  find "$1" -name '*.ps1' -not -path '*/.git/*' -not -path '*/target/*' -print0 2>/dev/null | xargs -0 -r awk '
    FNR == 1 { dans = 0 }
    /^[[:space:]]*#/ { next }
    /-ArgumentList[[:space:]]+@\(/ { dans = 1 }
    dans {
      l = $0
      while (match(l, /\047[^\047]*\047/)) {
        v = substr(l, RSTART + 1, RLENGTH - 2)
        if (v ~ / / && v !~ /^".*"$/) print FILENAME ":" FNR ": \047" v "\047"
        l = substr(l, RSTART + RLENGTH)
      }
      if ($0 !~ /,[[:space:]]*$/) dans = 0
    }' 2>/dev/null
}
f=$(espace "$racine")
[ -z "$f" ] && ok "no -ArgumentList value split at its spaces in a .ps1" || ko "-ArgumentList value with a space and no quotes of its own (Start-Process splits it): $f"
t=$(mktemp -d)
printf '%s\n' "Start-Process a.exe -ArgumentList @('hold', '--name'," "  'two words', '--mb')" > "$t/a.ps1"
printf '%s\n' "Start-Process b.exe -ArgumentList @('hold', '\"two words\"')" "# -ArgumentList @('a comment')" "\$x = 'not an argument list'" > "$t/b.ps1"
s=$(espace "$t")
case "$s" in
  *a.ps1*) case "$s" in *b.ps1*) ko "argument list guard accuses valid forms: $s" ;; *) ok "argument list guard seen red on its sabotage" ;; esac ;;
  *) ko "argument list guard BLIND ('two words' not seen)" ;;
esac
rm -rf "$t"
exit $rouge
