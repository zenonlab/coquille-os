#!/bin/sh
# WSL half of the universal launcher (outils/installer-linux.ps1): finds the disk exposed by `wsl --mount --bare`
# through the GUID of its GPT table (read by Windows, = lsblk PTUUID; never an assumed /dev/sdX name, never the serial
# number, missing on some disks), then starts
# outils/installer.sh with the model READ here as confirmation (WSL truncates the model: lsblk's one is authoritative).
# Usage (root): echo <password> | sh outils/installer-trouver.sh <GPT guid> <user> <GUID of the repository partition> [<language, e.g. fr_FR.UTF-8>] [<Wi-Fi export dir>] [<cards>] [<time zone>] [<keyboard>] [<GPT GUIDs of the old Linux to erase, comma-separated>] [<screens>]
set -eu
guid=${1:?"GPT GUID of the disk"}; utilisateur=${2:?"user"}; part_depot=${3:?"GPT GUID of the partition of the coquille repository (D:)"}
# 🛑 Password read on STANDARD INPUT (one line; PowerShell adds \r to it), never as an argument: an argument can be read
#    in `ps` and in Windows' process list (seen on 02/12). Guard 71.
#    UTF-8 BOM removed too (PowerShell wrote it in front, measured on 02/12: silently wrong password otherwise).
IFS= read -r mdp || true; mdp=$(printf '%s' "$mdp" | tr -d '\r' | sed '1s/^\xEF\xBB\xBF//')
[ -n "$mdp" ] || { echo "REFUSED: password expected on standard input"; exit 2; }
ici=$(cd "$(dirname "$0")" && pwd)
disque=$(sh "$ici/disque-gpt.sh" "$guid" 2>&1) || { echo "$disque (wsl --mount done?)"; exit 2; }
modele=$(lsblk -dno MODEL "$disque" | sed 's/ *$//')
echo "Disk $disque « $modele » (GPT $guid)"
# 4th argument = system language read by the launcher (empty ⇒ installer.sh's English default).
# 5th argument = Linux path of the Windows Wi-Fi export (empty ⇒ no network carried; wifi-vers-nm.sh).
# 6th argument = the graphics cards' PCI modaliases read on Windows (space-separated; pilotes-graphiques.sh).
# 7th, 8th = time zone (Europe/Paris) and keyboard (clavier-xkb.sh's word), read on Windows. « - » = nothing (an empty
#    argument does not survive PowerShell 5.1: the next one would take its place, 23/12/2026). Guard 201.
# 9th = the partitions of the Linux it replaces (-Remplacer), « - » = none; linux-a-remplacer.sh judges them on the disk.
# 10th = where the screens stand (Get-EcransPc's word), « - » = unknown.
wifi=${5:-}; cartes=${6:-}; remplace=${9:-}; ecrans=${10:-}
# 🛑 Under the memory door's ceiling (sous_plafond_porte, lieux.sh; 07/12/2026: a trial run outside it froze the PC):
#    under WSL, ADMIT_CEILING_MB (set by admit: essai-faux-pc.ps1 -Installer) or REFUSED (11); over it = code 12. Guard 114.
. "$ici/../coquille/outils/lieux.sh"
# 🛑 Password through the ENVIRONMENT, never on a command line: `env MOTDEPASSE=…` under systemd-run wrote it in clear in
#    WSL's journal (« Started [systemd-run] /usr/sbin/env … », fake PC 08/12/2026) and in ps. Guard 71 (secret).
MOTDEPASSE=$mdp; export MOTDEPASSE
sous_plafond_porte env LANGUE="${4:-}" WIFI_EXPORT="${wifi#-}" CARTES_MODALIAS="${cartes#-}" FUSEAU="${7:-}" CLAVIER="${8:-}" REMPLACER="${remplace#-}" ECRANS="${ecrans#-}" CONFIRMER="$modele" DEPOT_PARTUUID="$part_depot" sh "$ici/installer.sh" "$disque" "$utilisateur"
