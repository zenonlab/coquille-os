# CRLF line endings forbidden in the WORKING COPY of text files (read under Linux: scripts, bench lists,
# sources). Paid on 30/11/2026: a-faire.txt and preuves.txt rewritten by Python under Windows in CRLF; .gitattributes
# (eol=lf) fixes only at checkout and commit, never what the bench scripts read in the meantime.
# couvre: tout
# sabotage: a bench list rewritten in CRLF
. "$(dirname "$0")/commun.sh"
r=$(printf '\r')
crlf() { grep -rlI --exclude-dir=.git --exclude-dir=target "$r" "$1" 2>/dev/null | grep -vE '\.(png|wav|svg|ico)$'; }
f=$(crlf "$racine")
[ -z "$f" ] && ok "no text file in CRLF in the working copy" || ko "files in CRLF (sed -i 's/\\r\$//' <file>): $f"
t=$(mktemp -d); sed "s/\$/$r/" "$racine/tests/banc/a-faire.txt" > "$t/a-faire.txt"
[ -n "$(crlf "$t")" ] && ok "line endings guard seen red on a list in CRLF" || ko "line endings guard BLIND"
rm -rf "$t"
exit $rouge
