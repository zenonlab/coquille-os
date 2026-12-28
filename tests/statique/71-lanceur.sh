#!/bin/sh
# UNIVERSAL LAUNCHER (operator, 02/12/2026: « that it can be installed on any PC »): outils/installer-linux.ps1
# runs on PCs we never see. This check refuses any version that:
# - would hard-code a disk identity (serial, disk number, /dev/sdX): everything is READ on the PC;
# - would write BEFORE the read-only exit (the yes = exact model of the chosen disk);
# - would erase a table or a partition (Clear-Disk, Initialize-Disk, Remove-Partition, Format-Volume) or touch
#   the PC's permanent boot order (displayorder);
# - would forget to give the disk back to Windows (unmount + back online in a finally) or the refusal of Windows' disk.
# - would call an external programme (wsl.exe, bcdedit, diskpart) outside Invoke-Natif (outils/natif.ps1): under
#   $ErrorActionPreference = "Stop" and redirected output, a warning on stderr kills the script (measured on 02/12).
# couvre: outils/installer-linux.ps1 outils/disque-wsl.ps1 outils/passer-a-linux.ps1 outils/mettre-a-jour-linux.ps1 outils/passage-linux.sh outils/installer.sh outils/wsl-premier-lancement.sh outils/installer-trouver.sh outils/linux-gpt.ps1 outils/esp-linux.ps1 outils/demarrer-linux-une-fois.ps1 outils/natif.ps1 outils/essai-faux-pc.ps1 outils/guide-premier-demarrage.txt outils/guide-premier-demarrage.fr.txt outils/disque-gpt.sh outils/*.sh outils/*.ps1
# sabotage: different size floor ; x86-64 root type removed from linux-gpt.ps1 ; guide copied with -Force ; Clear-Disk added ; write before read-only ; serial hard-coded ; finally removed ; disk door copied ; wsl.exe outside Invoke-Natif ; the memory door outside Invoke-Natif ; one argument given letter by letter ; BootNext without -Disque ; new Arch without first launch ; git removed from the launcher's pacman -Sy ; variable born in a -Travail block ; missing -Bureau refused late ; password as argument, on installer.sh's command line, in arch-chroot, BOM kept (trouver, natif) ; first-startup guide not chosen by language ; translated guide missing a step ; bare -- given to Invoke-Natif ; GPT GUID read from udev
. "$(dirname "$0")/commun.sh"
juger() {   # juger <installer-linux.ps1> <installer-trouver.sh>: shows each defect
  p=$(grep -v '^[[:space:]]*#' "$1" | tr -d '\r'); t=$(grep -v '^[[:space:]]*#' "$2")
  echo "$p" | grep -qiE 'Clear-Disk|Initialize-Disk|Remove-Partition|Format-Volume|displayorder' && echo "launcher: destructive gesture or permanent boot order"
  echo "$p$t" | grep -qE '[0-9]{4}_[0-9]{4}_|PHYSICALDRIVE[0-9]|/dev/sd[a-z]|/dev/nvme' && echo "disk identity hard-coded"
  has "$p" '[int]$Disque = -1' || echo "launcher: disk imposed by default"
  l=$(echo "$p" | grep -nF 'READ ONLY' | head -1 | cut -d: -f1)
  w=$(echo "$p" | grep -nE 'Set-Disk|Use-DisqueWsl -|Resize-Partition|wsl\.exe --mount|Set-ItemProperty' | head -1 | cut -d: -f1)
  [ -n "$l" ] && [ -n "$w" ] && [ "$l" -lt "$w" ] || echo "launcher: write possible before the read-only exit"
  has "$p" 'if ($Oui -ne $modele)' || echo "launcher: the yes is not the exact model"
  has "$p" '$d.IsBoot -or $d.IsSystem' || echo "launcher: Windows' disk not refused"
  echo "$p" | grep -A4 'if ($distros -notcontains $Distro)' | grep -qF 'wsl-premier-lancement.sh' || echo "launcher: new WSL Arch without first launch (pacman keys missing on a new PC)"
  has "$p" 'Use-DisqueWsl -Numero $d.Number' || echo "launcher: disk not handed to WSL through outils/disque-wsl.ps1"
  has "$t" '/disque-gpt.sh" "$guid"' || echo "installer-trouver.sh: disk not found again by its GPT GUID"
  pl=$(grep -oE 'TailleGo -lt [0-9]+' "$1" | grep -oE '[0-9]+$'); pi=$(grep -oE 'libre_gio" -ge [0-9]+' "$racine/outils/installer.sh" | grep -oE '[0-9]+$')
  [ -n "$pl" ] && [ "$pl" = "$pi" ] || echo "different size floor: launcher ${pl:-missing}, installer.sh ${pi:-missing}"
  echo "$p" | grep -qE 'Copy-Item[^|]*-Force|Set-Content[^|]*\$bureau|F11' && echo "launcher: Desktop file overwritable or key hard-coded"
  has "$p" 'guide-premier-demarrage.$($Langue.Substring(0,2)).txt' || echo "launcher: first-startup guide not chosen by the system language"
}
guides() {   # guides <outils>: each translated first-startup guide (guide-premier-demarrage.<xx>.txt) has the English steps
  n=$(grep -cE '^ ?[0-9]+\. ' "$1/guide-premier-demarrage.txt")
  for g in "$1"/guide-premier-demarrage.*.txt; do
    [ "$(grep -cE '^ ?[0-9]+\. ' "$g")" = "$n" ] || echo "$(basename "$g"): numbered steps differ from the English guide ($n)"
  done
}
types() {   # types <linux-gpt.ps1>: the single source of the Linux GPT types, and nobody else writes them
  grep -qF '4f68bce3-e8cd-4db1-96e7-fbcaf984b709' "$1" || echo "linux-gpt.ps1: x86-64 root type missing (placed by installer.sh)"
  grep -lE '0fc63daf|4f68bce3|c12a7328' "$racine"/outils/*.ps1 | grep -v 'linux-gpt.ps1$' | while read -r f; do
    grep -v '^[[:space:]]*#' "$f" | grep -qE '0fc63daf|4f68bce3|c12a7328' && echo "GPT type copied outside linux-gpt.ps1: $f"; done
}
# A programme launched BY `Invoke-Natif $admit run … '--' wsl.exe …` is inside the door: admit runs it, Invoke-Natif
# keeps admit's stderr as text (17/12/2026, essai-faux-pc.ps1 -Chaine).
# 🛑 A BARE `--` given to Invoke-Natif (a PowerShell FUNCTION) is eaten by PowerShell as its end-of-parameters token:
#    it never reaches the programme. 17/12/2026: `admit: unknown option wsl.exe`, the chain never started; six
#    `wsl.exe … -- sh` worked by luck (wsl tolerates its absence). Write it quoted: '--'.
natif() {   # natif <folder>: every external programme of the .ps1 goes through Invoke-Natif, which never throws on stderr
  grep -qF "\$ErrorActionPreference = 'Continue'" "$1/natif.ps1" || echo "natif.ps1: stderr still fatal"
  grep -qF '$reste = @($args | Select-Object -Skip 1)' "$1/natif.ps1" || echo "natif.ps1: one argument alone given letter by letter"
  # 🛑 ONE awk over every .ps1, never a pipeline of 4 to 5 processes per file (19/12/2026: ~300 processes, rerun by each
  # sabotage, the 2nd heaviest check of the step). Same three expressions, given through the environment (no escape
  # rewritten); per file the « outside » lines first, then the « bare -- » ones, as the pipelines printed them.
  N1='(^|[^-[:alnum:]])(wsl|bcdedit|diskpart)(\.exe)?[[:space:]]' \
  N2="Invoke-Natif (wsl|bcdedit|diskpart)|Invoke-Natif \\\$admit run .* '--' (wsl|bcdedit|diskpart)(\\.exe)? |Get-Command|^function |\"[^\"]*(wsl|bcdedit|diskpart)" \
  N3='Invoke-Natif[^#]*[[:space:]]--([[:space:]]|$)' awk '
    function flush(  i) { for (i = 1; i <= n; i++) print nu[i]; n = 0 }
    FNR == 1 { flush(); b = FILENAME; sub(/.*\//, "", b) }
    /^[[:space:]]*#/ { next }
    { gsub(/\r/, "") }
    /&[[:space:]]+[$]admit[[:space:]]+run/ { print "the door outside Invoke-Natif, its « has waited » line makes a green job red (" b ") : " $0 }
    $0 ~ ENVIRON["N1"] && $0 !~ ENVIRON["N2"] { print "outside Invoke-Natif (" b ") : " $0 }
    $0 ~ ENVIRON["N3"] { nu[++n] = "bare -- eaten by PowerShell before Invoke-Natif (" b "), write \047--\047 : " $0 }
    END { flush() }' "$1"/*.ps1
}
esp() {   # esp <linux-gpt.ps1> <installer-linux.ps1>: ESP edge to edge with a Linux partition, disk passed
  grep -qF '$_.Offset -ge ($e.Offset + $e.Size)' "$1" || echo "BootNext: ESP not tied to ITS Linux partition (the neighbouring Windows counts)"
  grep -qF 'demarrer-linux-une-fois.ps1" -Disque $d.Number' "$2" || echo "launcher: BootNext without the installed disk"
}
disque() {   # disque <outils folder>: ONE door hands a disk to WSL (disque-wsl.ps1) and gives it back in its finally
  grep -A3 '^  } finally {' "$1/disque-wsl.ps1" | tr -d '\r' | grep -qF -- '--unmount' || echo "disque-wsl.ps1: disk never given back on failure"
  grep -A3 '^  } finally {' "$1/disque-wsl.ps1" | tr -d '\r' | grep -qF -- '-IsOffline $false' || echo "disque-wsl.ps1: disk left offline for Windows on failure"
  awk 'FNR == 1 { b = FILENAME; sub(/.*\//, "", b); vu = (b == "disque-wsl.ps1") }
    vu || /^[[:space:]]*#/ { next }
    /IsOffline \$true|wsl\.exe --mount/ { print "disk handed to WSL outside disque-wsl.ps1: " b; vu = 1 }' "$1"/*.ps1
}
hote() {   # hote <installer-linux.ps1>: each package the Linux scripts require from WSL's Arch is installed by the launcher
  l=$(grep -o 'pacman -Sy --needed --noconfirm [^|]*' "$1")
  for k in $(sed -n 's/.*refus "$p missing: pacman -S \([^"]*\)".*/\1/p' "$racine"/outils/*.sh); do
    case " $l " in *" $k "*) ;; *) false ;; esac || echo "package $k required by a Linux script, missing from the launcher's pacman -Sy (new PC: late failure)"; done
}
secret() {   # secret <installer-linux.ps1> <installer-trouver.sh> <installer.sh> <natif.ps1>: password never readable in ps
  grep -E 'installer-trouver\.sh' "$1" | grep -vE '^[[:space:]]*#' | grep -qF '"$mdp"' && echo "password passed as ARGUMENT to installer-trouver.sh (readable in ps)"
  grep -qE '^[[:space:]]*\$mdp \| Invoke-Natif wsl\.exe .*installer-trouver\.sh' "$1" || echo "password not passed through standard input"
  grep -qE 'read -r mdp' "$2" && grep -qF '\xEF\xBB\xBF' "$2" || echo "installer-trouver.sh: password not read on standard input, or BOM kept"
  # 08/12/2026: `env … MOTDEPASSE="$mdp" sh installer.sh` under sous_plafond_porte wrote the password in clear in WSL's
  # journal (« Started [systemd-run] /usr/sbin/env … MOTDEPASSE=… ») and in ps: only an exported variable on its own line.
  grep -vE '^[[:space:]]*#' "$2" | grep -E 'MOTDEPASSE=' | grep -qvE '^[[:space:]]*MOTDEPASSE=\$mdp; export MOTDEPASSE([[:space:]]*#.*)?$' && echo "installer-trouver.sh: password on a command line (readable in ps and in systemd-run's journal)"
  grep -vE '^[[:space:]]*#' "$3" | grep -qE 'arch-chroot.*MOTDEPASSE' && echo "installer.sh: password in arch-chroot's argument (readable in ps)"
  grep -qF '[Console]::InputEncoding = New-Object System.Text.UTF8Encoding $false' "$4" || echo "natif.ps1: pipe with BOM (wrong password)"
}
portee() {   # portee <file.ps1...>: a variable SET inside a `-Travail { }` block (child scope of Use-DisqueWsl) and read
  # after it is EMPTY there. Paid on 08/12/2026: $mdp born in the block, the Desktop file said « password » with nothing
  # after it (the user locked out of his own Linux). Set it before the block, or `$script:` it.
  awk 'FNR == 1 { n = 0; dedans = 0; split("", v) }
    /^[[:space:]]*#/ { next }
    !dedans && /-Travail \{/ { dedans = 1; p = 0 }
    dedans { l = $0; p += gsub(/\{/, "{", l) - gsub(/\}/, "}", l)
             if (match($0, /^[[:space:]]*\$[A-Za-z_][A-Za-z0-9_]*[[:space:]]*=/)) { s = substr($0, RSTART, RLENGTH); gsub(/[[:space:]$=]/, "", s); v[s] = 1 }
             if (p <= 0) dedans = 0; next }
    { for (k in v) if ($0 ~ ("\\$" k "([^A-Za-z0-9_:]|$)")) print FILENAME ": $" k " set inside -Travail { } (child scope) and read after it: empty there" }' "$@" | sort -u
}
o="$racine/outils"; d=$(juger "$o/installer-linux.ps1" "$o/installer-trouver.sh")
d="$d$(portee "$o"/*.ps1)"
bureau() {   # bureau <installer-linux.ps1>: a missing -Bureau refused BEFORE the read-only exit (08/12/2026: found at step 6,
  # Linux fully written, its password lost).
  awk '/Test-Path -LiteralPath \$Bureau -PathType Container/ && /Refus/ && !/^[[:space:]]*#/ { t = 1 } /READ ONLY: nothing was written/ { exit !t }' "$1" || echo "installer-linux.ps1: a missing -Bureau is not refused before the read-only exit (password lost at step 6)"
}
d="$d$(bureau "$o/installer-linux.ps1")"
d="$d$(secret "$o/installer-linux.ps1" "$o/installer-trouver.sh" "$o/installer.sh" "$o/natif.ps1")"
d="$d$(guides "$o")$(types "$o/linux-gpt.ps1")$(natif "$o")$(disque "$o")$(hote "$o/installer-linux.ps1")$(esp "$o/linux-gpt.ps1" "$o/installer-linux.ps1")"
a=""; t=$(mktemp)
sed 's/^\$modele = \$d.FriendlyName/Clear-Disk 9\r\n&/' "$o/installer-linux.ps1" > "$t"; [ -n "$(juger "$t" "$o/installer-trouver.sh")" ] || a="$a [Clear-Disk]"
sed 's/^\$modele = \$d.FriendlyName/Set-Disk -Number 9 -IsOffline $true\r\n&/' "$o/installer-linux.ps1" > "$t"; [ -n "$(juger "$t" "$o/installer-trouver.sh")" ] || a="$a [before]"
sed 's/^guid=.*/guid=0025_3857_6140_0339./' "$o/installer-trouver.sh" > "$t.sh"
[ -n "$(juger "$o/installer-linux.ps1" "$t.sh")" ] || a="$a [serial]"
sed 's/^Copy-Item \(.*\)$/Copy-Item \1 -Force/' "$o/installer-linux.ps1" > "$t"; [ -n "$(juger "$t" "$o/installer-trouver.sh")" ] || a="$a [overwrite]"
n=$(mktemp -d); cp "$o"/*.ps1 "$n/"; sed -i 's/^  } finally {/  }; if (0) {/' "$n/disque-wsl.ps1"; [ -n "$(disque "$n")" ] || a="$a [finally]"
printf 'Set-Disk -Number 1 -IsOffline $true\r\n' >> "$n/passer-a-linux.ps1"; sed -i 's/^  }; if (0) {/  } finally {/' "$n/disque-wsl.ps1"
[ -n "$(disque "$n")" ] || a="$a [disk-door-copied]"; rm -rf "$n"
grep -v 4f68bce3 "$o/linux-gpt.ps1" > "$t"; [ -n "$(types "$t")" ] || a="$a [types]"
sed 's/TailleGo -lt 100/TailleGo -lt 60/' "$o/installer-linux.ps1" > "$t"; [ -n "$(juger "$t" "$o/installer-trouver.sh")" ] || a="$a [floor]"
n=$(mktemp -d); cp "$o"/*.ps1 "$n/"; sed -i 's/Invoke-Natif wsl.exe \(-d [^ ]* -u root '"'"'--'"'"' pacman\)/wsl.exe \1/' "$n/installer-linux.ps1"
[ -n "$(natif "$n")" ] || a="$a [native]"; rm -rf "$n"
n=$(mktemp -d); cp "$o"/*.ps1 "$n/"; sed -i "s/ '--' pacman/ -- pacman/" "$n/installer-linux.ps1"
case "$(natif "$n")" in *"bare -- eaten"*) ;; *) a="$a [bare --]" ;; esac; rm -rf "$n"
sed 's/ parted git / parted /' "$o/installer-linux.ps1" > "$t"; [ -n "$(hote "$t")" ] || a="$a [host]"
grep -v 'wsl-premier-lancement.sh' "$o/installer-linux.ps1" > "$t"; [ -n "$(juger "$t" "$o/installer-trouver.sh")" ] || a="$a [first-launch]"
sed 's/ -Disque $d.Number -Appliquer/ -Appliquer/' "$o/installer-linux.ps1" > "$t"; [ -n "$(esp "$o/linux-gpt.ps1" "$t")" ] || a="$a [esp]"
s="$o/installer-linux.ps1 $o/installer-trouver.sh $o/installer.sh $o/natif.ps1"
sed 's/^ *\$mdp | Invoke-Natif \(.*installer-trouver.sh" "\$guid" "\$Utilisateur"\)/  Invoke-Natif \1 "$mdp"/' "$o/installer-linux.ps1" > "$t"
[ -n "$(secret "$t" "$o/installer-trouver.sh" "$o/installer.sh" "$o/natif.ps1")" ] || a="$a [password-argument]"
sed 's/^arch-chroot "\$m" sh -c "locale-gen >\/dev\/null && useradd -m -G wheel .\$utilisateur."$/& \&\& echo $MOTDEPASSE | chpasswd/' "$o/installer.sh" > "$t.sh"
grep -q 'MOTDEPASSE | chpasswd' "$t.sh" || a="$a [chroot-sabotage-not-applied]"
[ -n "$(secret "$o/installer-linux.ps1" "$o/installer-trouver.sh" "$t.sh" "$o/natif.ps1")" ] || a="$a [password-chroot]"
sed 's/ | sed .1s\/^\\xEF\\xBB\\xBF\/\/.//' "$o/installer-trouver.sh" > "$t.sh"
[ -n "$(secret "$o/installer-linux.ps1" "$t.sh" "$o/installer.sh" "$o/natif.ps1")" ] || a="$a [bom-finder]"
grep -v 'guide-premier-demarrage\.\$(' "$o/installer-linux.ps1" > "$t"; [ -n "$(juger "$t" "$o/installer-trouver.sh")" ] || a="$a [guide-language]"
n=$(mktemp -d); cp "$o"/guide-premier-demarrage*.txt "$n/"; sed -i '/^5\. /d' "$n/guide-premier-demarrage.fr.txt"
[ -n "$(guides "$n")" ] || a="$a [guide-steps]"; rm -rf "$n"
grep -v 'InputEncoding = New-Object' "$o/natif.ps1" > "$t"
[ -n "$(secret "$o/installer-linux.ps1" "$o/installer-trouver.sh" "$o/installer.sh" "$t")" ] || a="$a [bom-native]"
grep -v 'Test-Path -LiteralPath $Bureau' "$o/installer-linux.ps1" > "$t"; [ -n "$(bureau "$t")" ] || a="$a [desktop-checked-late]"
awk '/^\$mdp = -join/ { m = $0; next } { print } /-Travail \{/ && m != "" { print "  " m }' "$o/installer-linux.ps1" > "$t"
grep -A1 -- '-Travail {' "$t" | grep -q '^  \$mdp = -join' || a="$a [scope-sabotage-not-applied]"
[ -n "$(portee "$t")" ] || a="$a [variable-born-in-block]"
sed 's/^MOTDEPASSE=\$mdp; export MOTDEPASSE.*$//; s/ CONFIRMER="\$modele" / CONFIRMER="$modele" MOTDEPASSE="$mdp" /' "$o/installer-trouver.sh" > "$t.sh"
grep -q 'MOTDEPASSE="\$mdp" DEPOT' "$t.sh" || a="$a [command-line-sabotage-not-applied]"
[ -n "$(secret "$o/installer-linux.ps1" "$t.sh" "$o/installer.sh" "$o/natif.ps1")" ] || a="$a [password-command-line]"
rm -f "$t" "$t.sh"
[ -z "$d" ] && ok "launcher: nothing hard-coded, read-only first, nothing erased, disk always given back" || ko "launcher: $d"
n=$(mktemp -d); cp "$o"/*.ps1 "$n/"; sed 's/Invoke-Natif [$]admit run --name fake-pc-window/\& $admit run --name fake-pc-window/' "$o/essai-faux-pc.ps1" > "$n/essai-faux-pc.ps1"
case "$(natif "$n")" in *"the door outside"*) ;; *) a="$a [door-outside]" ;; esac; rm -rf "$n"
n=$(mktemp -d); cp "$o"/*.ps1 "$n/"; sed 's/[$]reste = @([$]args | Select-Object -Skip 1)/$reste = $args[1]/' "$o/natif.ps1" > "$n/natif.ps1"
case "$(natif "$n")" in *"letter by letter"*) ;; *) a="$a [letter by letter]" ;; esac; rm -rf "$n"
[ -z "$a" ] && ok "launcher guard seen red on its twenty-two sabotages" || ko "launcher guard BLIND:$a"
# 20/12/2026: a disk's GPT GUID, partition names and filesystems are asked of the disk (blkid -p) by outils/disque-gpt.sh ONLY; lsblk reads the udev
# database, empty right after `wsl --mount --bare` (fake PC install refused, disk plugged).
gpt() { grep -n '^[^#]*\(\(lsblk\|blkid\|udevadm\)[^#]*PTUUID\|lsblk[^#]*\(PARTLABEL\|PARTTYPE\|FSTYPE\|LABEL\|UUID\)\)' "$1"/outils/*.sh | grep -v '^[^:]*/outils/disque-gpt.sh:' | cut -d: -f1,2 | tr '\n' ' '
  grep -q '^[^#]*blkid -p -s PTUUID' "$1/outils/disque-gpt.sh" || echo "disque-gpt.sh does not ask the disk itself (blkid -p)"
  grep -q '^[^#]*blkid -p -s PART_ENTRY_NAME' "$1/outils/disque-gpt.sh" || echo "disque-gpt.sh partitions does not ask the disk for the partition name"; }
g=$(gpt "$racine")
[ -z "$g" ] && ok "a disk's GPT GUID is asked of the disk, by disque-gpt.sh only" || ko "GPT GUID read outside disque-gpt.sh or from udev: $g"
tg=$(mktemp -d); mkdir -p "$tg/outils"; cp "$racine"/outils/*.sh "$tg/outils/"
sed -i 's/blkid -p -s PTUUID -o value "$d"/lsblk -dno PTUUID "$d"/' "$tg/outils/disque-gpt.sh"
[ -n "$(gpt "$tg")" ] && ok "GPT guard seen red on a GUID read from udev" || ko "GPT guard BLIND to a GUID read from udev"
cp "$racine"/outils/*.sh "$tg/outils/"; sed -i 's|sh "$(cd "$(dirname "$0")" \&\& pwd)/disque-gpt.sh" partitions "$dev" .*|lsblk -lnpo PATH,PARTLABEL "$dev"|' "$tg/outils/essai-disque.sh"
[ -n "$(gpt "$tg")" ] && ok "GPT guard seen red on a partition name read from udev" || ko "GPT guard BLIND to a partition name read from udev"
rm -rf "$tg"
exit $rouge
