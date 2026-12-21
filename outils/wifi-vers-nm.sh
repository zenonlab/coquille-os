#!/bin/sh
# Windows' saved Wi-Fi networks => NetworkManager keyfiles of the INSTALLED system, so Linux joins the user's Wi-Fi at
# its 1st startup (12/12/2026: done by hand on the real disk). Called by installer.sh with the export that
# installer-linux.ps1 made (`netsh wlan export profile key=clear`, XML, erased by the launcher in its `finally`).
# Usage: sh outils/wifi-vers-nm.sh <export dir> <target root>
# 🛑 NEVER prints a key: only the file written, the SSID length, the security and the mode (600). Files root:root 600 in
#    a 700 directory: NetworkManager ignores a keyfile readable by others (nm-settings-keyfile(5)).
# 🛑 Only what NetworkManager can join without a question: WPA/WPA2 personal (wpa-psk), WPA3 personal (sae), open.
#    Enterprise (802.1X) and a key still encrypted (export without admin rights) are SKIPPED by name, never guessed.
set -eu
src=${1:?"export dir"}; racine=${2:?"target root"}
[ -d "$src" ] || { echo "Wi-Fi: no export ($src), nothing carried"; exit 0; }
dest=$racine/etc/NetworkManager/system-connections
mkdir -p "$dest"; chmod 700 "$dest"
champ() { tr -d '\r\n' < "$1" | sed -n "s#.*<$2>\([^<]*\)</$2>.*#\1#p" | head -1; }
prio=10; n=0
for x in "$src"/*.xml; do
  [ -e "$x" ] || continue
  hex=$(champ "$x" hex); auth=$(champ "$x" authentication); prot=$(champ "$x" protected); cle=$(champ "$x" keyMaterial)
  [ -n "$hex" ] || { echo "Wi-Fi: skipped $(basename "$x"): no SSID"; continue; }
  case $auth in
    WPA2PSK|WPAPSK) km=wpa-psk ;; WPA3SAE) km=sae ;; open) km="" ;;
    *) echo "Wi-Fi: skipped $(basename "$x"): security $auth not joinable without a question"; continue ;;
  esac
  [ -z "$km" ] || [ "$prot" = false ] || { echo "Wi-Fi: skipped $(basename "$x"): key still encrypted"; continue; }
  octets=$(printf '%s' "$hex" | sed 's/../&\n/g' | grep . | while read -r h; do printf '%d;' "0x$h"; done)
  nom=$(printf "$(printf '%s' "$hex" | sed 's/../\\x&/g')" | tr -c 'A-Za-z0-9 ._-' '_' | sed 's/ *$//')
  f="$dest/$nom.nmconnection"
  ( umask 077
    { printf '[connection]\nid=%s\nuuid=%s\ntype=wifi\nautoconnect=true\nautoconnect-priority=%s\n\n' \
        "$nom" "$(cat /proc/sys/kernel/random/uuid)" "$prio"
      printf '[wifi]\nmode=infrastructure\nssid=%s\n\n' "$octets"
      if [ -n "$km" ]; then printf '[wifi-security]\nkey-mgmt=%s\npsk=%s\n\n' "$km" "$cle"; fi
      printf '[ipv4]\nmethod=auto\n\n[ipv6]\naddr-gen-mode=default\nmethod=auto\n'; } > "$f" )
  chown 0:0 "$f"; chmod 600 "$f"
  echo "Wi-Fi: written $(basename "$f") (SSID ${#hex} hex chars, $auth, mode $(stat -c %a "$f"))"
  prio=$((prio - 5)); n=$((n + 1))
done
echo "Wi-Fi: $n network(s) carried"
