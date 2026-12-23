# THE OS TRIED IN A WINDOW ON WINDOWS (outils/essayer-os.ps1, 23/12/2026): a program from the network runs on somebody's
# Windows, next to their files. Judged here: nothing opened before its sha256 is checked, the memory door, the key only
# read, nothing written outside its own folder, no window when a trial asks for none, a refusal always seen on the screen.
# couvre: outils/essayer-os.ps1 outils/essayer-os/textes.en.txt outils/essayer-os/textes.fr.txt
# sabotage: opened before the check ; started beside the door ; key written ; registry touched ; trial that shows a window ; refusal said to nobody ; text missing in a language
. "$(dirname "$0")/commun.sh"
f=$racine/outils/essayer-os.ps1; d=$(mktemp -d); a=""
juger() {   # juger <essayer-os.ps1>: what is wrong
  grep -v '^[[:space:]]*#' "$1" | tr -d '\r' > "$d/p"; p=$(cat "$d/p")
  avant "$d/p" 'Get-FileHash .*SHA256' "'7z', 'x'" || echo "QEMU opened before its sha256 is checked"
  echo "$p" | grep -qE "^[$]Sha = '[0-9a-f]{64}'" || echo "QEMU not pinned"
  [ "$(echo "$p" | grep -c 'admit[.]exe run')" = 1 ] && ! echo "$p" | grep -v 'admit[.]exe' | grep -qE '^[[:space:]]*(&|Start-Process) .*(programme|qemu-system)' || echo "started beside the memory door"
  echo "$p" | grep -F 'file=$Cle' | grep -vq 'readonly=on' && echo "the install key may be written"
  echo "$p" | grep -qiE 'HK(LM|CU)|Set-ItemProperty|New-Service|Register-ScheduledTask|PHYSICALDRIVE|RunAs' && echo "Windows itself is touched"
  echo "$p" | grep '^function Stop-Refus' | grep -q 'Show-Mot' && has "$p" 'trap { Stop-Refus' || echo "started from the shortcut, a refusal is seen by nobody"
  echo "$p" | grep -F 'if ($SansEcran) { return' | grep -F "'-snapshot'" | grep -qF "'-display', 'none'" || echo "a trial of the script shows a window or keeps what it wrote"
}
langues() {   # langues <folder>: a text the script names, absent in one language
  noms=$(grep -o '[$]Mots[.][a-z_]*' "$f" | cut -d. -f2 | sort -u)
  for x in "$1"/textes.*.txt; do for n in $noms; do grep -q "^$n=." "$x" || echo "$(basename "$x"): $n missing"; done; done
}
t=$racine/outils/essayer-os; v=$(langues "$t"); [ -z "$v" ] && ok "try-out window: every message exists in every language" || ko "$v"
mkdir "$d/t"; cp "$t"/textes.*.txt "$d/t/"; sed '/^waiting=/d' "$t/textes.fr.txt" > "$d/t/textes.fr.txt"
[ -n "$(langues "$d/t")" ] || a="$a [text missing in a language]"
v=$(juger "$f"); [ -z "$v" ] && ok "try-out window: pinned QEMU in its own folder, memory door, key only read, silent trials" || ko "essayer-os.ps1: $(echo "$v" | tr '\n' ';')"
sab() { sed "$2" "$f" > "$d/s"; [ "$(cat "$d/s")" != "$(cat "$f")" ] && [ -n "$(juger "$d/s")" ] || a="$a [$1]"; }
sab "opened before the check" '/Get-FileHash/d'
sab "started beside the door" 's/^& admit[.]exe run .* -- /\& /'
sab "key written" 's/id=cle,format=raw,readonly=on/id=cle,format=raw/'
sab "registry touched" "s/^exit 0/Set-ItemProperty HKCU:\\\\x y 1/"
sab "refusal said to nobody" 's/; Show-Mot (.*); exit 2 }/; exit 2 }/'
sab "trial that shows a window" "s/'-display', 'none'/'-display', 'sdl'/"
rm -rf "$d"
[ -z "$a" ] && ok "try-out window guard seen red on its sabotages" || ko "try-out window guard BLIND:$a"
exit $rouge
