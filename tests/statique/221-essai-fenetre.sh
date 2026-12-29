# THE WINDOW'S WHOLE TRIAL IS PART OF THE PROJECT, AND NO TRIAL IS WAITED FOR BLINDLY (26/12/2026: 10 min in front of a dead
# screen, a trial kept in throwaway scripts, a restore point of the person lost with nothing comparing before and after).
# (1) the code of the window is the one the trial saw GREEN: tests/banc/preuve-fenetre.txt holds the key of these files
#     (outils/essai-cle.sh window: comments left out, the files READ in the code, never a list); changed since = RED until `essai-faux-pc.ps1 -Fenetre` is green again;
#     tests/banc/preuve-vraie-fenetre.txt holds the key of what IT shows (essai-cle.sh real: 28/12/2026, a line of the
#     keyboard asks for this one alone), written by outils/essai-vraie-fenetre.ps1: the window ON THE SCREEN, to
#     the desktop (27/12/2026: every trial green without a screen, dead at the operator's first click);
# (2) the trial refuses a real disk before it touches one, cuts a start that no longer moves, compares Windows before and after;
# (3) every admin job of this repository announces how long it may last;
# (4) nothing under outils/ makes or takes back a photo of a Windows volume (reading their number is free);
# (5) the fake PC's chain gives up on a trial PC that says nothing more, and the launch plays the window's trial.
# (6) the fake disk is declared in use by another live job before the trial asks its room (else its own request frees the disk),
#     and a disk freed all the same, by that very declaration, is made again before the trial (28/12/2026).
# couvre: outils/essai-fenetre.ps1 outils/essai-vraie-fenetre.ps1 outils/essai-son.cs outils/essai-fenetre.sh outils/essai-cle.sh outils/linux-au-repos.sh outils/disque-gpt.sh outils/etat-windows.ps1 outils/essayer-os.ps1 outils/essayer-os/installed-disk.ps1 outils/essayer-os/room.ps1 outils/essayer-os/keyboard.cs outils/disque-wsl.ps1 outils/linux-gpt.ps1 outils/essai-chaine.sh outils/essai-faux-pc.ps1 outils/passer-a-linux.ps1 tests/banc/faux-pc-porte.sh tests/banc/preuve-fenetre.txt tests/banc/preuve-vraie-fenetre.txt outils/*.ps1
# sabotage: chain takes the disk undeclared ; replacement takes the disk undeclared ; window changed after its proof ; sound never listened to ; Alt+F4 never pressed ; window cut instead of shut down ; real window never opened ; real window judged without its desktop ; Windows key never pressed on the real keyboard ; real disk accepted ; still screen never cut ; blinking cursor taken for progress ; no limit ; Windows not compared ; job without its duration ; photo of a volume ; silent chain waited for ; window's trial not played ; disk not declared in use ; freed disk not made again ; empty disk taken for ready ; wait at the memory door taken for a death ; key of another locale ; WSL left swollen by the trial ; keyboard changed asks for the wrong trial ; installed disk changed asks for the wrong trial ; loaded file not counted
. "$(dirname "$0")/commun.sh"
o=$racine/outils; d=$(mktemp -d); a=""
prouve() {   # prouve <repository>: each trial's code against its proof
  c=$(sh "$1/outils/essai-cle.sh" window); p=$(awk 'NR == 1 { print $1 }' "$1/tests/banc/preuve-fenetre.txt" 2>/dev/null)
  [ "${#c}" = 32 ] && [ "$c" = "$p" ] || echo "the window on the installed Linux changed since its last green trial (powershell -File outils/essai-faux-pc.ps1 -Fenetre, by the admin door) $c"
  c=$(sh "$1/outils/essai-cle.sh" real); p=$(awk 'NR == 1 { print $1 }' "$1/tests/banc/preuve-vraie-fenetre.txt" 2>/dev/null)
  [ "${#c}" = 32 ] && [ "$c" = "$p" ] || echo "the window changed since it was last seen on a screen (powershell -File outils/essai-vraie-fenetre.ps1, in the person's session) $c"
}
wsl() {   # wsl <essai-faux-pc.ps1> <essai-fenetre.ps1>: woken by the trial = stopped again
  avant "$1" '[$]eteint = Test-WslEteint' '[-]Preparer -Fichier' && appelle "$1" 'essai-fenetre[.]ps1.* @rendre' && appelle "$2" 'Stop-WslRallume [$]RendreWsl' || echo "WSL, woken to read the disk, keeps the room of the next start"
}
langue() {   # langue <essai-cle.sh>: one key, and nothing else, whatever the locale
  for x in window real; do c=$(LC_ALL=C sh "$1" "$x" 2>&1); [ "${#c}" = 32 ] && [ "$c" = "$(LC_ALL=C.UTF-8 sh "$1" "$x" 2>&1)" ] || echo "its key changes with the locale, or carries a message"; done
}
attente() {   # attente <trial.ps1>: the time held at the memory door is told apart from a dead start
  appelle "$1" 'env:ADMIT_WAIT_REPORT = .*[.]wait' && appelle "$1" '[$]porte = Connect-Tube [$][Pp] [$]canal .*[.]wait' && ! appelle "$1" '[$]canal[.]Connect[(]' || echo "a wait at the memory door passes for a death"
}
vraie() {   # vraie <essai-vraie-fenetre.ps1>: the real image, to the desktop, from a name QEMU does not read
  appelle "$1" 'essayer-os[.]ps1.* -SansEcran [$]tube -Vue' && avant "$1" "Wait-Image 'login'" "Wait-Image 'desktop'" && avant "$1" "Wait-Image 'desktop'" "Wait-Image 'windows-key'" || echo "the real window is not followed to its desktop"
  appelle "$1" 'Send-Vraie 0x5B, 0x5B, 1, 0x32' && ! appelle "$1" "Send-Touche 'meta" || echo "the Windows key is not pressed as a person presses it"
  avant "$1" "Send-Ligne 'pw-play" '[[]Son[]]::Level' && appelle "$1" 'Write-Verdict [(][$]fort -ge [1-9]' || echo "nobody listens to the sound of the OS"
  avant "$1" "Wait-Image 'files'" 'Send-Vraie 0xA4, 0x38, 0, 0x73, 0x3E' && avant "$1" 'Send-Vraie 0xA4, 0x38, 0, 0x73, 0x3E' "Wait-Image 'files-closed'" || echo "Alt+F4 is not tried on a window of the OS"
  avant "$1" "Wait-Image 'power-menu'" 'WaitForExit[(]30000[)]' && ! appelle "$1" '"execute":"quit"' || echo "the OS is cut, not shut down as a person does"
  appelle "$1" '^[$]base = .*0xC9.*0x5F20.*, John' || echo "the person's name is an easy one"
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
usage() {
  avant "$1" 'run --name .*fake PC user.*--needs .*fake PC disk.*Wait-Process -Id [$]PID' 'run --name fake-pc-window' || echo "the disk is not declared in use before the trial asks its room"
  avant "$1" 'run --name .*fake PC user.*--needs .*fake PC disk' 'Invoke-Natif powershell[.]exe .*-File [$]PSCommandPath -Preparer' || echo "a disk freed at the last moment is not made again"
  awk '/^if [(][$][A-Z][A-Za-z]*[)] [{]/ { nom = $2; pris = 0 } /^[}]/ { nom = "" } /^ *#/ { next } nom && /Use-FauxPc/ { pris = 1 }
    nom && !pris && (/--needs .fake PC disk./ || / -Installer .*-Remplacer/) { print "the trial " nom " takes the disk without declaring it"; exit }' "$1"
  appelle "$1" '[-]not [(][$]img -and [$]img[.]Attached -and [(]Test-Path "[$]Fichier[.]installe"[)][)]' || echo "an empty disk, its installation refused, is tried as if it were ready"
}
v=$(prouve "$racine"); [ -z "$v" ] && ok "window: its code is the one its whole trial saw green" || ko "$v"
v=$(attente "$o/essai-fenetre.ps1"; attente "$o/essai-vraie-fenetre.ps1"); [ -z "$v" ] && ok "both trials: a wait at the memory door is no death" || ko "$v"
v=$(wsl "$o/essai-faux-pc.ps1" "$o/essai-fenetre.ps1"); [ -z "$v" ] && ok "window's trial: WSL left as it was found" || ko "$v"
v=$(langue "$o/essai-cle.sh"); [ -z "$v" ] && ok "window: one key per trial, the same in every locale" || ko "essai-cle.sh: $v"
v=$(vraie "$o/essai-vraie-fenetre.ps1"); [ -z "$v" ] && ok "real window: followed on the screen to its desktop" || ko "essai-vraie-fenetre.ps1: $(echo "$v" | tr '\n' ';')"
v=$(essai "$o/essai-fenetre.ps1"); [ -z "$v" ] && ok "window's trial: fake disk only, a still screen cut, Windows compared" || ko "essai-fenetre.ps1: $(echo "$v" | tr '\n' ';')"
v=$(durees "$o"/*.ps1 "$racine/tests/banc/faux-pc-porte.sh"; photos "$o"/*.ps1 "$o"/essayer-os/*.ps1); [ -z "$v" ] && ok "admin jobs announce their duration, no photo of a Windows volume" || ko "$(echo "$v" | tr '\n' ';')"
v=$(chaine "$o/essai-chaine.sh" "$racine/tests/banc/faux-pc-porte.sh"); [ -z "$v" ] && ok "fake PC chain: silence ends the wait, the window's trial is played" || ko "$(echo "$v" | tr '\n' ';')"
v=$(usage "$o/essai-faux-pc.ps1"); [ -z "$v" ] && ok "window's trial: its disk declared in use before its room is asked" || ko "essai-faux-pc.ps1: $v"
# Sabotages, each on a copy that really differs.
mkdir -p "$d/r/outils/essayer-os" "$d/r/tests/banc"
cp "$o"/*.ps1 "$o/essai-son.cs" "$o/essai-fenetre.sh" "$o/essai-cle.sh" "$o/linux-au-repos.sh" "$o/disque-gpt.sh" "$d/r/outils/"; cp "$o"/essayer-os/*.ps1 "$o"/essayer-os/*.cs "$d/r/outils/essayer-os/"
echo "$(sh "$d/r/outils/essai-cle.sh" window) copy" > "$d/r/tests/banc/preuve-fenetre.txt"
[ -n "$(prouve "$d/r")" ] || a="$a [real window never opened]"
echo "$(sh "$d/r/outils/essai-cle.sh" real) copy" > "$d/r/tests/banc/preuve-vraie-fenetre.txt"
[ -z "$(prouve "$d/r")" ] || a="$a [intact copy judged changed]"
change() {   # change <sabotage> <file> <words of the proof it must ask for>: that one, and no other
  cp "$d/r/outils/$2" "$d/garde"; echo 'changed' >> "$d/r/outils/$2"; v=$(prouve "$d/r"); cp "$d/garde" "$d/r/outils/$2"
  case $(printf '%s\n' "$v" | grep -c .)$v in 1*"$3"*) ;; *) a="$a [$1]" ;; esac
}
change "keyboard changed asks for the wrong trial" essayer-os/keyboard.cs "seen on a screen"
change "installed disk changed asks for the wrong trial" essayer-os/installed-disk.ps1 "installed Linux changed"
mv "$d/r/outils/natif.ps1" "$d/garde"; [ -n "$(prouve "$d/r")" ] || a="$a [loaded file not counted]"; mv "$d/garde" "$d/r/outils/natif.ps1"
echo '# a comment' >> "$d/r/outils/essayer-os.ps1"; [ -z "$(prouve "$d/r")" ] || a="$a [a comment judged a change]"
echo 'exit 0' >> "$d/r/outils/essayer-os.ps1"; [ -n "$(prouve "$d/r")" ] || a="$a [window changed after its proof]"
sab() { sed "$3" "$2" > "$d/s"; [ "$(cat "$d/s")" != "$(cat "$2")" ] || a="$a [$1: nothing changed]"; }
f=$o/essai-vraie-fenetre.ps1
sab "real window judged without its desktop" "$f" "/Wait-Image 'desktop'/d"; [ -n "$(vraie "$d/s")" ] || a="$a [real window judged without its desktop]"
sab "Windows key never pressed on the real keyboard" "$f" 's/Send-Vraie 0x5B, 0x5B, 1$/Send-Touche "x"/;/0x32, 0x03/d'; [ -n "$(vraie "$d/s")" ] || a="$a [Windows key never pressed on the real keyboard]"
sab "sound never listened to" "$f" 's/[$]fort -ge 5) "/$true) "/'; [ -n "$(vraie "$d/s")" ] || a="$a [sound never listened to]"
sab "Alt+F4 never pressed" "$f" '/0x73, 0x3E/d'; [ -n "$(vraie "$d/s")" ] || a="$a [Alt+F4 never pressed]"
sab "window cut instead of shut down" "$f" "/Wait-Image 'power-menu'/d"; [ -n "$(vraie "$d/s")" ] || a="$a [window cut instead of shut down]"
f=$o/essai-fenetre.ps1
sab "real disk accepted" "$f" '/File Backed Virtual/d'; [ -n "$(essai "$d/s")" ] || a="$a [real disk accepted]"
sab "still screen never cut" "$f" 's/-ge [$]FigeS/-ge 99999/'; [ -n "$(essai "$d/s")" ] || a="$a [still screen never cut]"
sab "blinking cursor taken for progress" "$f" 's/[$]vues[.]Add([$]h)/$h -ne $image/'; [ -n "$(essai "$d/s")" ] || a="$a [blinking cursor taken for progress]"
sab "wait at the memory door taken for a death" "$f" '/env:ADMIT_WAIT_REPORT/d'; [ -n "$(attente "$d/s")" ] || a="$a [wait at the memory door taken for a death]"
sab "WSL left swollen by the trial" "$f" '/Stop-WslRallume/d'; [ -n "$(wsl "$o/essai-faux-pc.ps1" "$d/s")" ] || a="$a [WSL left swollen by the trial]"
sab "key of another locale" "$o/essai-cle.sh" "s/^LC_ALL=C; export LC_ALL/:/;s/ | grep -av/ | tr -d '\\\\273' | grep -v/"; cp "$d/s" "$d/r/outils/langue.sh"; [ -n "$(langue "$d/r/outils/langue.sh")" ] || a="$a [key of another locale]"
sab "no limit" "$f" '/-ge [$]MaxS/d'; [ -n "$(essai "$d/s")" ] || a="$a [no limit]"
sab "Windows not compared" "$f" 's/^Write-Verdict (-not [$]ecart)/Write-Verdict ($true)/'; [ -n "$(essai "$d/s")" ] || a="$a [Windows not compared]"
p=$racine/tests/banc/faux-pc-porte.sh
sab "job without its duration" "$p" 's/ -DureeMaxS 1700//'; [ -n "$(durees "$d/s")" ] || a="$a [job without its duration]"
sab "photo of a volume" "$o/etat-windows.ps1" 's/Get-CimInstance Win32_ShadowCopy/Invoke-CimMethod Win32_ShadowCopy/'; [ -n "$(photos "$d/s")" ] || a="$a [photo of a volume]"
sab "silent chain waited for" "$o/essai-chaine.sh" 's/ || \[ "[$]muet" -ge 240 \]; do/; do/'; [ -n "$(chaine "$d/s" "$p")" ] || a="$a [silent chain waited for]"
sab "window's trial not played" "$p" '/^job -Fenetre/d'; [ -n "$(chaine "$o/essai-chaine.sh" "$d/s")" ] || a="$a [window's trial not played]"
sab "freed disk not made again" "$o/essai-faux-pc.ps1" '/Invoke-Natif powershell.exe .*PSCommandPath -Preparer/d'; [ -n "$(usage "$d/s")" ] || a="$a [freed disk not made again]"
sab "empty disk taken for ready" "$o/essai-faux-pc.ps1" 's/ -and (Test-Path "[$]Fichier[.]installe")//'; [ -n "$(usage "$d/s")" ] || a="$a [empty disk taken for ready]"
sab "chain takes the disk undeclared" "$o/essai-faux-pc.ps1" '/^if ([$]Chaine) {/,/^}/{/^    Use-FauxPc$/d;}'; [ -n "$(usage "$d/s")" ] || a="$a [chain takes the disk undeclared]"
sab "replacement takes the disk undeclared" "$o/essai-faux-pc.ps1" '/^if ([$]Remplacement) {/,/^}/{/^    Use-FauxPc$/d;}'; [ -n "$(usage "$d/s")" ] || a="$a [replacement takes the disk undeclared]"
sab "disk not declared in use" "$o/essai-faux-pc.ps1" '/fake PC user.*Wait-Process/d'; [ -n "$(usage "$d/s")" ] || a="$a [disk not declared in use]"
rm -rf "$d"
[ -z "$a" ] && ok "window trial guard seen red on its sabotages" || ko "window trial guard BLIND:$a"
exit $rouge
