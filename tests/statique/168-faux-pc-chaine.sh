# THE FAKE PC CHAIN IS ONE COMMAND OF THE REPOSITORY (17/12/2026: it lived in throwaway scripts run by the admin door,
# retyped at each trial). `essai-faux-pc.ps1 -Chaine` keeps four facts, all required:
#  1. the disk is plugged into WSL ONLY by Use-DisqueWsl (disque-wsl.ps1: offline, mount, unmount + online in a
#     `finally`; guard 71 holds its order), never by a mount of its own;
#  2. the chain runs INSIDE that door's work, under `admit run --needs "fake PC disk"` (a waiting build never releases
#     the disk mid-chain, 17/12), and plays outils/essai-chaine.sh, never a script from elsewhere;
#  3. essai-chaine.sh finds the disk by ESSAI_PTUUID (GPT GUID), never a /dev/sdX;
#  4. it pipes the last word of the NEWEST password file into `connecter` (never an argument).
#  5. its WSL work lives in a systemd scope NAMED to the door (`--wsl-unit "$distro/$unite.scope"` + `systemd-run --scope
#     "--unit=$unite"`): admit refuses wsl.exe without it (the same pages counted twice, 17/12).
# couvre: outils/essai-faux-pc.ps1 outils/essai-chaine.sh
# sabotage: a mount of its own ; the chain outside the door's work ; the chain outside --needs ; a disk named /dev/sdX ; no --wsl-unit ; VM left running
. "$(dirname "$0")/commun.sh"
juge() {   # juge <essai-faux-pc.ps1> <essai-chaine.sh>: empty = compliant
  awk '/^[[:space:]]*#/ { next } /^if \(\$Chaine\) \{/ { c = 1 } c && /^}/ { c = 0 }
    c && /wsl\.exe --mount|wsl\.exe --unmount|Set-Disk/ { own = 1 }
    c && /Use-DisqueWsl -Numero \$d\.Number -Travail \{/ { door = NR }
    c && /\$admit run / && /--needs .fake PC disk./ && /outils\/essai-chaine\.sh/ { run = NR }
    c && /\$admit run / && /essai-chaine/ && /--wsl-unit "\$distro\/\$unite\.scope"/ && /systemd-run --quiet --scope --collect "--unit=\$unite"/ { unit = 1 }
    END {
      if (own || !door) print "-Chaine plugs the disk into WSL by itself, not through Use-DisqueWsl"
      if (!(run && door && door < run)) print "-Chaine runs the chain outside the door work or outside `admit run --needs \"fake PC disk\"`"
      if (!unit) print "-Chaine runs WSL work outside a scope named to the door (--wsl-unit + systemd-run --scope)"
    }' "$1"
  grep -v '^[[:space:]]*#' "$2" | grep -q 'outils/disque-gpt.sh "${ESSAI_PTUUID' && ! grep -v '^[[:space:]]*#' "$2" | grep -q '/dev/sd[a-z]' \
    || echo "essai-chaine.sh names the disk otherwise than by its GPT GUID"
  grep -v '^[[:space:]]*#' "$2" | grep -q 'ls -t "$b"/linux-mot-de-passe\*\.txt' && grep -q 'printf .%s. "$mdp" | sh outils/essai-disque.sh connecter' "$2" \
    || echo "essai-chaine.sh no longer pipes the newest password file's word"
  # 6. 17/12/2026: the trial VM is stopped once FIN is read (kept up, it made the next chain fail « already loaded »).
  awk '/^[[:space:]]*#/ { next } /until grep -aq .BANC-OS FIN./ { w = NR } /systemctl stop essai-vm\.service/ { s = NR } /^exit "\$fin"/ { e = NR }
    END { if (!(w && s > w && s < e)) print "essai-chaine.sh leaves the trial VM running after the chain" }' "$2"
}
p=$racine/outils/essai-faux-pc.ps1; s=$racine/outils/essai-chaine.sh
m=$(juge "$p" "$s")
[ -z "$m" ] && ok "fake PC chain: one command, disk through Use-DisqueWsl, chain under --needs inside it, disk by GUID" || ko "$(echo "$m" | tr '\n' ';')"
t=$(mktemp -d)
sed 's/^\(    \. "\$PSScriptRoot\\disque-wsl\.ps1"\)/\1; Set-Disk -Number $d.Number -IsOffline $true/' "$p" > "$t/a"
awk '/\$admit run / && /essai-chaine/ { l = $0; next } { print } /^    "fake PC chain: disk/ && l == "" { print "    PLACE" }' "$p" \
  | awk -v r="$(grep '\$admit run ' "$p" | grep essai-chaine)" '$0 == "    PLACE" { print r; next } { print }' > "$t/b"
sed "s/--needs 'fake PC disk' //" "$p" > "$t/c"
sed "s/ --wsl-unit \"\$distro\/\$unite.scope\"//" "$p" > "$t/e"
sed 's/export ESSAI_DISQUE=\$d/export ESSAI_DISQUE=\/dev\/sdc/' "$s" > "$t/d"
a=$(juge "$t/a" "$s"); b=$(juge "$t/b" "$s"); c=$(juge "$t/c" "$s"); d=$(juge "$p" "$t/d"); e=$(juge "$t/e" "$s")
case "$a|$b|$c|$d|$e" in *"not through Use-DisqueWsl"*"|"*"outside the door work"*"|"*"outside the door work"*"|"*"GPT GUID"*"|"*"scope named to the door"*) ok "chain guard seen red on its five sabotages" ;;
  *) ko "chain guard BLIND: « $a » « $b » « $c » « $d » « $e »" ;; esac
grep -v 'systemctl stop essai-vm.service' "$s" > "$t/v"; v=$(juge "$p" "$t/v")
case "$v" in *"leaves the trial VM running"*) ok "chain guard seen red on a chain that leaves its VM running" ;; *) ko "chain guard BLIND (VM left running): « $v »" ;; esac
rm -rf "$t"
exit $rouge
