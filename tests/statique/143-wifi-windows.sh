#!/bin/sh
# WINDOWS' WI-FI CARRIED INTO LINUX (12/12/2026: done by hand on the real disk, Linux without network at its 1st startup).
# installer-linux.ps1 exports the saved networks WITH their keys, installer.sh hands them to outils/wifi-vers-nm.sh,
# which writes NetworkManager keyfiles in the target. This check EXECUTES wifi-vers-nm.sh on a fake export and refuses:
# - a key printed (a run's output that holds a fake key);
# - a keyfile readable by others (NetworkManager ignores it) or a directory other than 700;
# - an SSID not written as its bytes, an enterprise network or a still-encrypted key not skipped by name;
# - a launcher that no longer erases the export in `finally`, or that prints netsh's output;
# - an installer that no longer passes the export to wifi-vers-nm.sh.
# couvre: outils/wifi-vers-nm.sh outils/installer.sh outils/installer-trouver.sh outils/installer-linux.ps1
# sabotage: key printed ; keyfile 644 ; enterprise kept ; export left behind ; netsh output shown ; installer without the call
. "$(dirname "$0")/commun.sh"
d=$(mktemp -d)
profil() {   # profil <file> <ssid hex> <authentication> <protected> <key>
  printf '<?xml version="1.0"?>\n<WLANProfile><SSIDConfig><SSID><hex>%s</hex></SSID></SSIDConfig><MSM><security><authEncryption><authentication>%s</authentication></authEncryption><sharedKey><protected>%s</protected><keyMaterial>%s</keyMaterial></sharedKey></security></MSM></WLANProfile>\n' \
    "$2" "$3" "$4" "$5" > "$d/export/$1.xml"
}
mkdir -p "$d/export"
profil box 426F782D3432 WPA2PSK false CleSecrete4242   # « Box-42 »
profil tel 54C3A96CC3A9 WPA3SAE false CleTel777        # « Télé » (UTF-8)
profil ent 4F6666696365 WPA2 false CleEntreprise       # enterprise
profil chiffre 4361666565 WPA2PSK true 01000000D08C9DDF # still encrypted
juger() {   # juger <script> : faults of one run, one per line
  rm -rf "$d/cible"; mkdir -p "$d/cible"
  o=$(sh "$1" "$d/export" "$d/cible" 2>&1); c="$d/cible/etc/NetworkManager/system-connections"
  printf '%s\n' "$o" | grep -qE 'CleSecrete4242|CleTel777|CleEntreprise' && echo "a key was printed"
  [ "$(stat -c %a "$c" 2>/dev/null)" = 700 ] || echo "connections directory not 700"
  for f in "$c"/*.nmconnection; do [ "$(stat -c %a "$f" 2>/dev/null)" = 600 ] || echo "$(basename "$f") not 600"; done
  grep -qx 'ssid=66;111;120;45;52;50;' "$c/Box-42.nmconnection" 2>/dev/null || echo "Box-42 SSID not written as its bytes"
  grep -qx 'key-mgmt=sae' "$c"/T*.nmconnection 2>/dev/null || echo "WPA3 network not carried as sae"
  ls "$c" 2>/dev/null | grep -q 'Office\|Caffe' && echo "enterprise or encrypted network kept"
  printf '%s\n' "$o" | grep -q 'skipped ent.xml' || echo "enterprise network not skipped by name"
  printf '%s\n' "$o" | grep -q 'skipped chiffre.xml' || echo "encrypted key not skipped by name"
  true
}
f=$(juger "$racine/outils/wifi-vers-nm.sh")
[ -z "$f" ] && ok "wifi-vers-nm.sh: keys never printed, 600 in 700, SSID as bytes, enterprise and encrypted skipped" \
  || ko "wifi-vers-nm.sh: $(echo "$f" | tr '\n' ';')"
# Launcher and installer wiring (comments ignored).
cablage() {   # cablage <installer-linux.ps1> <installer.sh> <installer-trouver.sh>
  grep -v '^[[:space:]]*#' "$1" | grep -q 'finally { Remove-Item -LiteralPath \$wifi -Recurse -Force' || echo "export not erased in finally"
  grep -v '^[[:space:]]*#' "$1" | grep 'netsh[.]exe wlan export' | grep -q '| Out-Null' || echo "netsh output not dropped"
  grep -v '^[[:space:]]*#' "$1" | grep -q 'installer-trouver.sh" .*"\$wwifi"' || echo "export not passed to the installer"
  grep -v '^[[:space:]]*#' "$3" | grep -q 'WIFI_EXPORT="${wifi#-}"' && grep -q '^wifi=${5:-}' "$3" || echo "installer-trouver.sh drops the export"
  grep -v '^[[:space:]]*#' "$2" | grep -q 'wifi-vers-nm.sh" "\$WIFI_EXPORT" "\$m"' || echo "installer.sh does not carry the networks"
  true
}
L="$racine/outils/installer-linux.ps1"; I="$racine/outils/installer.sh"; T="$racine/outils/installer-trouver.sh"
f=$(cablage "$L" "$I" "$T")
[ -z "$f" ] && ok "launcher: export erased in finally, netsh silent, path passed down to installer.sh" || ko "Wi-Fi wiring: $(echo "$f" | tr '\n' ';')"
# Sabotages.
a=""
s() { [ -n "$1" ] || a="$a [$2]"; }
sed 's/^  echo "Wi-Fi: written .*$/  echo "Wi-Fi: written $cle"/' "$racine/outils/wifi-vers-nm.sh" > "$d/w1.sh"; s "$(juger "$d/w1.sh")" "key printed"
sed 's/chmod 600 "\$f"/chmod 644 "$f"/' "$racine/outils/wifi-vers-nm.sh" > "$d/w2.sh"; s "$(juger "$d/w2.sh")" "keyfile 644"
sed 's/^    WPA2PSK|WPAPSK) km=wpa-psk ;;/    WPA2PSK|WPAPSK|WPA2) km=wpa-psk ;;/' "$racine/outils/wifi-vers-nm.sh" > "$d/w3.sh"; s "$(juger "$d/w3.sh")" "enterprise kept"
sed 's/finally { Remove-Item -LiteralPath \$wifi -Recurse -Force[^}]*}/finally { }/' "$L" > "$d/l1.ps1"; s "$(cablage "$d/l1.ps1" "$I" "$T")" "export left behind"
sed 's/\(netsh[.]exe wlan export profile key=clear "folder=\$wifi"\) | Out-Null/\1/' "$L" > "$d/l2.ps1"; s "$(cablage "$d/l2.ps1" "$I" "$T")" "netsh output shown"
sed '/wifi-vers-nm.sh" "\$WIFI_EXPORT"/d' "$I" > "$d/i1.sh"; s "$(cablage "$L" "$d/i1.sh" "$T")" "installer without the call"
rm -rf "$d"
[ -z "$a" ] && ok "sabotages seen red" || ko "sabotage not seen:$a"
exit $rouge
