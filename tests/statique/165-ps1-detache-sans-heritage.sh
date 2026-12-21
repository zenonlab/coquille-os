# A Start-Process that REDIRECTS (-RedirectStandardOutput/-Error/-Input) is created with INHERITED handles (Windows
# PowerShell 5.1: UseShellExecute off). A child that outlives its script (a lease, a server) then keeps the CALLER's
# output pipe open. Paid on 17/12/2026: essai-faux-pc.ps1 started `admit hold` that way; the admin job reading
# `-Bail 2>&1` waited for that pipe's end until the task's 30-minute limit killed it, the whole chain stuck.
# Rule: a redirecting Start-Process WAITS for its child (-Wait); a detached child is started through the shell
# (Start-Process without redirection: nothing inherited) and writes its files itself (cmd.exe /c … > file).
# couvre: *.ps1
# sabotage: a Start-Process with -RedirectStandardError and no -Wait
. "$(dirname "$0")/commun.sh"
detache() {
  find "$1" -name '*.ps1' -not -path '*/.git/*' -not -path '*/target/*' -print0 2>/dev/null | xargs -0 -r awk '
    /^[[:space:]]*#/ { next }
    /Start-Process/ && /-RedirectStandard/ && !/-Wait([^A-Za-z]|$)/ { print FILENAME ":" FNR }' 2>/dev/null
}
f=$(detache "$racine")
[ -z "$f" ] && ok "no redirecting Start-Process left without -Wait in a .ps1" || ko "Start-Process redirects without -Wait (its child inherits the caller's pipe): $f"
t=$(mktemp -d)
printf '%s\n' 'Start-Process a.exe -PassThru -RedirectStandardError "x.log" -ArgumentList @("hold")' > "$t/a.ps1"
printf '%s\n' 'Start-Process b.exe -Wait -RedirectStandardOutput "y.log"' '# Start-Process c.exe -RedirectStandardError z' 'Start-Process cmd.exe -WindowStyle Hidden -PassThru' > "$t/b.ps1"
s=$(detache "$t")
case "$s" in
  *a.ps1*) case "$s" in *b.ps1*) ko "detached child guard accuses valid forms: $s" ;; *) ok "detached child guard seen red on its sabotage" ;; esac ;;
  *) ko "detached child guard BLIND (redirect without -Wait not seen)" ;;
esac
rm -rf "$t"
exit $rouge
