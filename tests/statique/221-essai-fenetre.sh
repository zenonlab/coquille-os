# THE WINDOW'S WHOLE TRIAL IS PART OF THE PROJECT, AND NO TRIAL IS WAITED FOR BLINDLY (26/12/2026: 10 min in front of a dead
# screen, a trial kept in throwaway scripts, a restore point of the person lost with nothing comparing before and after).
# (1) the code of the window is the one the trial saw GREEN: tests/banc/preuve-fenetre.txt holds the key of these files
#     (outils/essai-fenetre.sh key: comments left out); changed since = RED until `essai-faux-pc.ps1 -Fenetre` is green again;
# (2) the trial refuses a real disk before it touches one, cuts a start that no longer moves, compares Windows before and after;
# (3) every admin job of this repository announces how long it may last;
# (4) nothing under outils/ makes or takes back a photo of a Windows volume (reading their number is free);
# (5) the fake PC's chain gives up on a trial PC that says nothing more, and the launch plays the window's trial.
# (6) the fake disk is declared in use by another live job before the trial asks its room (else its own request frees the disk).
# couvre: outils/essai-fenetre.ps1 outils/essai-fenetre.sh outils/etat-windows.ps1 outils/essayer-os.ps1 outils/essayer-os/installed-disk.ps1 outils/disque-wsl.ps1 outils/linux-gpt.ps1 outils/essai-chaine.sh outils/essai-faux-pc.ps1 outils/passer-a-linux.ps1 tests/banc/faux-pc-porte.sh tests/banc/preuve-fenetre.txt outils/*.ps1
# sabotage: window changed after its proof ; real disk accepted ; still screen never cut ; blinking cursor taken for progress ; no limit ; Windows not compared ; job without its duration ; photo of a volume ; silent chain waited for ; window's trial not played ; disk not declared in use
. "$(dirname "$0")/commun.sh"
o=$racine/outils; d=$(mktemp -d); a=""
prouve() {   # prouve <repository>: the window's code against its proof
  c=$(sh "$1/outils/essai-fenetre.sh" key); p=$(awk 'NR == 1 { print $1 }' "$1/tests/banc/preuve-fenetre.txt" 2>/dev/null)
  [ -n "$c" ] && [ "$c" = "$p" ] || echo "the window changed since its last green trial (powershell -File outils/essai-faux-pc.ps1 -Fenetre, by the admin door)"
}
essai() {   # essai <essai-fenetre.ps1>
  avant "$1" "File Backed Virtual.*exit 2|File Backed Virtual'[)]" 'PhysicalDrive|Use-DisqueWsl|Remove-Item' || echo "a real disk is not refused first"
  appelle "$1" '[-]ge [$]FigeS[)] [{] [$]fin = .STUCK.; break' || echo "a still screen is not cut"
  appelle "$1" 'if [(][$]vues[.]Add[(][$]h[)][)] [{] [$]depuis = [$]s' || echo "a blinking cursor passes for progress"
  appelle "$1" '[-]ge [$]MaxS[)] [{] [$]fin = .LATE.; break' || echo "a start has no limit"
  appelle "$1" '^[$]ecart = @[(]Compare-EtatWindows [$]avant' && appelle "$1" '^Write-Verdict [(]-not [$]ecart[)]' || echo "Windows is not compared before and after"
}
durees() {   # durees <files>: an admin job started without -DureeMaxS
  for x in "$@"; do awk -v b="$(basename "$x")" '/^[[:space:]]*#/ { next } /-AttenteS [0-9]/ && !/-DureeMaxS [0-9]/ { print "admin job without its duration: " b ":" FNR }' "$x"; done
}
photos() { for x in "$@"; do awk -v b="$(basename "$x")" '/^[[:space:]]*#/ { next } /vssadmin|wmic.*shadow/ || (/Win32_ShadowCopy/ && !/Get-CimInstance Win32_ShadowCopy/) || /Win32_ShadowCopy.*(Remove-|Invoke-|Delete)/ { print "photo of a Windows volume: " b ":" FNR }' "$x"; done; }
chaine() {   # chaine <essai-chaine.sh> <faux-pc-porte.sh>
  appelle "$1" '^until .*BANC-OS FIN.*muet. -ge [0-9]+ []]; do' || echo "a silent trial PC is waited for to the end"
  appelle "$2" '^job -Fenetre; c_fenetre=' && appelle "$2" 'c_fenetre. -eq 0 []] [|][|] exit' || echo "the launch does not play the window's trial, or drops its verdict"
}
usage() { avant "$1" 'run --name .*fake PC user.*--needs .*fake PC disk.*Wait-Process -Id [$]PID' 'run --name fake-pc-window' || echo "the disk is not declared in use before the trial asks its room"; }
v=$(prouve "$racine"); [ -z "$v" ] && ok "window: its code is the one its whole trial saw green" || ko "$v"
v=$(essai "$o/essai-fenetre.ps1"); [ -z "$v" ] && ok "window's trial: fake disk only, a still screen cut, Windows compared" || ko "essai-fenetre.ps1: $(echo "$v" | tr '\n' ';')"
v=$(durees "$o"/*.ps1 "$racine/tests/banc/faux-pc-porte.sh"; photos "$o"/*.ps1 "$o"/essayer-os/*.ps1); [ -z "$v" ] && ok "admin jobs announce their duration, no photo of a Windows volume" || ko "$(echo "$v" | tr '\n' ';')"
v=$(chaine "$o/essai-chaine.sh" "$racine/tests/banc/faux-pc-porte.sh"); [ -z "$v" ] && ok "fake PC chain: silence ends the wait, the window's trial is played" || ko "$(echo "$v" | tr '\n' ';')"
v=$(usage "$o/essai-faux-pc.ps1"); [ -z "$v" ] && ok "window's trial: its disk declared in use before its room is asked" || ko "essai-faux-pc.ps1: $v"
# Sabotages, each on a copy that really differs.
mkdir -p "$d/r/outils/essayer-os" "$d/r/tests/banc"
cp "$o"/*.ps1 "$o/essai-fenetre.sh" "$d/r/outils/"; cp "$o/essayer-os/installed-disk.ps1" "$d/r/outils/essayer-os/"
echo "$(sh "$d/r/outils/essai-fenetre.sh" key) copy" > "$d/r/tests/banc/preuve-fenetre.txt"
[ -z "$(prouve "$d/r")" ] || a="$a [intact copy judged changed]"
echo '# a comment' >> "$d/r/outils/essayer-os.ps1"; [ -z "$(prouve "$d/r")" ] || a="$a [a comment judged a change]"
echo 'exit 0' >> "$d/r/outils/essayer-os.ps1"; [ -n "$(prouve "$d/r")" ] || a="$a [window changed after its proof]"
sab() { sed "$3" "$2" > "$d/s"; [ "$(cat "$d/s")" != "$(cat "$2")" ] || a="$a [$1: nothing changed]"; }
f=$o/essai-fenetre.ps1
sab "real disk accepted" "$f" '/File Backed Virtual/d'; [ -n "$(essai "$d/s")" ] || a="$a [real disk accepted]"
sab "still screen never cut" "$f" 's/-ge [$]FigeS/-ge 99999/'; [ -n "$(essai "$d/s")" ] || a="$a [still screen never cut]"
sab "blinking cursor taken for progress" "$f" 's/[$]vues[.]Add([$]h)/$h -ne $image/'; [ -n "$(essai "$d/s")" ] || a="$a [blinking cursor taken for progress]"
sab "no limit" "$f" '/-ge [$]MaxS/d'; [ -n "$(essai "$d/s")" ] || a="$a [no limit]"
sab "Windows not compared" "$f" 's/^Write-Verdict (-not [$]ecart)/Write-Verdict ($true)/'; [ -n "$(essai "$d/s")" ] || a="$a [Windows not compared]"
p=$racine/tests/banc/faux-pc-porte.sh
sab "job without its duration" "$p" 's/ -DureeMaxS 1700//'; [ -n "$(durees "$d/s")" ] || a="$a [job without its duration]"
sab "photo of a volume" "$o/etat-windows.ps1" 's/Get-CimInstance Win32_ShadowCopy/Invoke-CimMethod Win32_ShadowCopy/'; [ -n "$(photos "$d/s")" ] || a="$a [photo of a volume]"
sab "silent chain waited for" "$o/essai-chaine.sh" 's/ || \[ "[$]muet" -ge 240 \]; do/; do/'; [ -n "$(chaine "$d/s" "$p")" ] || a="$a [silent chain waited for]"
sab "window's trial not played" "$p" '/^job -Fenetre/d'; [ -n "$(chaine "$o/essai-chaine.sh" "$d/s")" ] || a="$a [window's trial not played]"
sab "disk not declared in use" "$o/essai-faux-pc.ps1" '/fake PC user.*Wait-Process/d'; [ -n "$(usage "$d/s")" ] || a="$a [disk not declared in use]"
rm -rf "$d"
[ -z "$a" ] && ok "window trial guard seen red on its sabotages" || ko "window trial guard BLIND:$a"
exit $rouge
