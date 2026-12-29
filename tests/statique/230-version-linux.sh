#!/bin/sh
# WINDOWS KNOWS HOW OLD THE INSTALLED LINUX IS (28/12/2026): the shortcut « Restart into Linux » started one installed weeks
# before, which could not show its login screen, and nothing said so.
#   1. Linux writes « <version> <day of its last update> » on its startup partition, the only one Windows opens, after every
#      transaction (marque-version.sh PLAYED on a false /efi; not mounted = nothing written);
#   2. the package ships the script and its pacman hook, for any package, after the transaction;
#   3. Windows' reader, PLAYED in its PowerShell on what the script really wrote: today = ok, two months = old, no mark = unknown;
#   4. the shortcut asks it BEFORE the next startup is set, « No » by default, in every language of the texts.
# couvre: coquille/marque-version.sh coquille/marque-version.hook coquille/PKGBUILD outils/version-linux.ps1 outils/redemarrer-sur-linux.ps1 outils/redemarrer-sur-linux/textes.en.txt outils/redemarrer-sur-linux/textes.fr.txt coquille/outils/lieux.sh
# sabotage: mark written outside a mounted partition ; day left out ; hook for our package alone ; hook not shipped ; age never judged ; shortcut that does not ask ; asked once the startup is set ; « Yes » by default ; text missing in a language
. "$(dirname "$0")/commun.sh"
. "$racine/coquille/outils/lieux.sh"   # POWERSHELL
C=$racine/coquille; o=$racine/outils
km=$(memo_cle "$C/marque-version.sh" "$C/marque-version.hook" "$C/PKGBUILD" "$o/version-linux.ps1" "$o/redemarrer-sur-linux.ps1" "$o"/redemarrer-sur-linux/textes.*.txt)
if memo_lire version-linux "$km" > /dev/null; then ok "the installed Linux says its age to Windows: kept verdict"; exit $rouge; fi
t=$(mktemp -d); mkdir "$t/bin" "$t/efi" "$t/nu"
printf '%s\n' '#!/bin/sh' 'echo "coquille 0.1.0.r1070-1"' > "$t/bin/pacman"
printf '%s\n' '#!/bin/sh' 'case $2 in */efi) exit 0 ;; esac; exit 1' > "$t/bin/mountpoint"
chmod +x "$t/bin/"*
marque() { rm -f "$t/efi/"* "$t/nu/"*   # marque <marque-version.sh>: what is wrong
  for x in efi nu; do PATH="$t/bin:$PATH" sh "$1" "$t/$x" > /dev/null 2>&1; done
  [ "$(cat "$t/efi/"* 2>/dev/null)" = "0.1.0.r1070-1 $(date +%F)" ] || echo "the mark is not « version day »: $(cat "$t/efi/"* 2>/dev/null)"
  [ -z "$(ls "$t/nu")" ] || echo "a mark written where no startup partition is mounted"; }
livre() {   # livre <PKGBUILD> <hook>
  appelle "$1" 'install -Dm755 marque-version[.]sh .*/usr/lib/coquille/marque-version[.]sh' && appelle "$1" 'install -Dm644 marque-version[.]hook .*/usr/share/libalpm/hooks/.*[.]hook' || echo "the package does not ship the mark and its hook"
  appelle "$2" '^Target = [*]' && appelle "$2" '^When = PostTransaction' && appelle "$2" '^Exec = /usr/lib/coquille/marque-version[.]sh' || echo "the hook does not follow every update"; }
icone() {   # icone <redemarrer-sur-linux.ps1>
  avant "$1" '^[$]etat = .*Get-EtatLinux [(]Read-MarqueLinux [(]Get-EspLinux[)]' '^& [$]une -Appliquer' && avant "$1" 'Popup[(][$]texte.* -ne 6[)] [{].*exit 0' '^& [$]une -Appliquer' || echo "Linux is set for the next startup before its age is asked"
  appelle "$1" 'Popup[(].* 4 [+] 48 [+] 256[)]' || echo "« Yes » is the default answer"; }
langues() { for x in "$1"/textes.*.txt; do for n in title shortcut description unknown old; do grep -q "^$n=." "$x" || echo "$(basename "$x"): $n missing"; done; done; }
m=$(marque "$C/marque-version.sh"); ecrit=$(cat "$t/efi/coquille.version" 2>/dev/null)
v="$m$(livre "$C/PKGBUILD" "$C/marque-version.hook")$(icone "$o/redemarrer-sur-linux.ps1")$(langues "$o/redemarrer-sur-linux")"
[ -z "$v" ] && ok "the installed Linux writes its version for Windows, the shortcut asks it first" || ko "$v"
age() {   # age <version-linux.ps1>: the reader's answers, on the mark just written, today then later, and on no mark
  e=$({ cat "$1"; echo "\$j = [datetime]::ParseExact('$(date +%F)', 'yyyy-MM-dd', \$null)"
    echo "'R ' + ((@(@('$ecrit', 0), @('$ecrit', 60), @('$ecrit', 61), @('', 0), @('x', 0)) | ForEach-Object { (Get-EtatLinux \$_[0] \$j.AddDays(\$_[1])).Etat }) -join ' ')"; } \
    | sed '1s/^\xef\xbb\xbf//' | iconv -f UTF-8 -t UTF-16LE | base64 -w0)
  "$POWERSHELL" -NoProfile -NonInteractive -EncodedCommand "$e" 2>&1 | tr -d '\r' | grep '^R '; }
a=""; s() { [ -n "$1" ] || a="$a [$2]"; }
if [ -z "$POWERSHELL" ]; then ok "version-linux.ps1 NOT RUN here (no Windows: unknown on this system)"
else
  veut="R ok ok old unknown unknown"; v=$(age "$o/version-linux.ps1")
  [ "$v" = "$veut" ] && ok "Windows' reader: today, two months, no mark" || ko "version-linux.ps1 gave « $v », expected « $veut »"
  sed "s/{ 'old' }/{ 'ok' }/" "$o/version-linux.ps1" > "$t/x"; [ "$(age "$t/x")" != "$veut" ] || a="$a [age never judged]"
fi
sed '/^mountpoint/d' "$C/marque-version.sh" > "$t/x"; s "$(marque "$t/x")" "mark written outside a mounted partition"
sed 's/ "$(date +%F)"/ ""/' "$C/marque-version.sh" > "$t/x"; s "$(marque "$t/x")" "day left out"
sed 's/^Target = .*/Target = coquille/' "$C/marque-version.hook" > "$t/x"; s "$(livre "$C/PKGBUILD" "$t/x")" "hook for our package alone"
sed '/marque-version[.]hook/d' "$C/PKGBUILD" > "$t/x"; s "$(livre "$t/x" "$C/marque-version.hook")" "hook not shipped"
r=$o/redemarrer-sur-linux.ps1
sed '/^[$]etat = /d' "$r" > "$t/x"; s "$(icone "$t/x")" "shortcut that does not ask"
awk '/^[$]etat = / { k = $0; next } { print } /^& [$]une -Appliquer/ { print k }' "$r" > "$t/x"; s "$(icone "$t/x")" "asked once the startup is set"
sed 's/ + 256)/)/' "$r" > "$t/x"; s "$(icone "$t/x")" "« Yes » by default"
mkdir "$t/l"; cp "$o"/redemarrer-sur-linux/textes.*.txt "$t/l/"; sed '/^old=/d' "$o/redemarrer-sur-linux/textes.fr.txt" > "$t/l/textes.fr.txt"; s "$(langues "$t/l")" "text missing in a language"
rm -rf "$t"
[ -z "$a" ] && ok "sabotages seen red" || ko "sabotage not seen:$a"
[ "$rouge" = 0 ] && memo_garder version-linux "$km" vert
exit $rouge
