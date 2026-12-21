# couvre: coquille/src/settings/keys.rs coquille/src/settings/keys_piece.rs coquille/src/computer.rs coquille/src/computer_mcp.rs coquille/src/pw/mixer.rs coquille/src/pw/connection.rs
# plafond: 50
# --- Every setting by its KEY (goal step 5, doc coquille-reglages-par-cle.md): an agent changes the OS without the
# Settings window, through `coquille reglage` AND the MCP tools of `coquille ordi mcp`. Each change is checked on the
# SYSTEM's own state (tor service, NetworkManager radio, power-profiles-daemon, timedated), never on the answer alone;
# the Settings window stays absent the whole time. Delivered state given back by the same door: tor off, Wi-Fi
# stopped (wifi_fin), profile balanced, time zone of the start.
fermer_fenetre coquille-reglages
conf=$HOME/.config/coquille/tor.conf; rm -f "$conf"; systemctl --user stop coquille-tor.service 2>/dev/null
l=$(coquille reglage liste)
echo "$l" | grep -qx 'tor off on|off' && echo "$l" | grep -q '^power-profile ' && echo "$l" | grep -q '^vpn:<member> ' \
  && vert "key: liste gives every key, its value and its accepted values" || ko "key: liste ($(echo "$l" 2>&1 | extrait '' 3))"
coquille reglage tor peut-etre 2>/tmp/essai-cle.err; c=$?
[ "$c" = 1 ] && vert "key: a value outside the accepted ones refused (code 1, nothing played)" || ko "key: bad value code $c ($(extrait_fichier /tmp/essai-cle.err '' 3))"
sans_fenetre liste
# --- Tor: on by the command, off by the MCP tool; 0 process once off.
[ "$(coquille reglage tor on)" = on ] && attendre 'systemctl --user is-active -q coquille-tor.service' && attendre 'pgrep -x tor >/dev/null' \
  && vert "key: tor on by the command (service active, tor running)" || ko "key: tor on ($({ systemctl --user is-active coquille-tor.service; } 2>&1 | extrait '' 3))"
mcp_un settings_set '{"key":"tor","value":"off"}' | grep -q '"isError":false' && attendre '! pgrep -x tor >/dev/null' 50 \
  && vert "key: tor off by the MCP tool (0 tor process)" || ko "key: tor off by MCP ($({ pgrep -ax tor; } 2>&1 | extrait '' 3))"
sans_fenetre tor
# --- Power profile: power-saver by MCP, back to balanced (delivered) by the command; the daemon's saved state follows.
st='sed -n "/^\[State\]/,/^\[/p" /var/lib/power-profiles-daemon/state.ini'
mcp_un settings_set '{"key":"power-profile","value":"power-saver"}' | grep -q '"isError":false' && attendre "$st | grep -qx Profile=power-saver" \
  && vert "key: power profile power-saver by the MCP tool (daemon saved it)" || ko "key: power profile by MCP ($(sh -c "$st" 2>&1 | extrait Profile 5))"
[ "$(coquille reglage power-profile balanced)" = balanced ] && attendre "$st | grep -qx Profile=balanced" \
  && vert "key: power profile balanced by the command" || ko "key: power profile by the command ($(sh -c "$st" 2>&1 | extrait Profile 5))"
mcp_un settings_get '{"key":"power-profile"}' | grep -q '"text":"balanced' && vert "key: settings_get reads the profile back" || ko "key: settings_get power-profile"
sans_fenetre profile
# --- Time zone: another zone by the command, the start one put back by MCP.
z0=$(timedatectl show -p Timezone --value); z1=Europe/Paris; [ "$z0" = "$z1" ] && z1=America/New_York
[ "$(coquille reglage time-zone $z1)" = "$z1" ] && attendre "[ \"\$(timedatectl show -p Timezone --value)\" = $z1 ]" \
  && vert "key: time zone $z1 by the command (timedated follows)" || ko "key: time zone by the command ($({ timedatectl show -p Timezone --value; } 2>&1 | extrait '' 3))"
mcp_un settings_set "{\"key\":\"time-zone\",\"value\":\"$z0\"}" | grep -q '"isError":false' && attendre "[ \"\$(timedatectl show -p Timezone --value)\" = $z0 ]" \
  && vert "key: time zone $z0 put back by the MCP tool" || ko "key: time zone by MCP ($({ timedatectl show -p Timezone --value; } 2>&1 | extrait '' 3))"
sans_fenetre time-zone
# --- Wi-Fi radio: off by MCP, on by the command (simulated radio, NetworkManager started then stopped by wifi_fin).
if wifi_essai; then
  mcp_un settings_set '{"key":"wifi","value":"off"}' | grep -q '"isError":false' && attendre '[ "$(nmcli radio wifi)" = disabled ]' \
    && vert "key: Wi-Fi radio off by the MCP tool (NetworkManager follows)" || ko "key: Wi-Fi off by MCP ($({ nmcli radio wifi; } 2>&1 | extrait '' 3))"
  [ "$(coquille reglage wifi on)" = on ] && attendre '[ "$(nmcli radio wifi)" = enabled ]' \
    && vert "key: Wi-Fi radio on by the command" || ko "key: Wi-Fi on by the command ($({ nmcli radio wifi; } 2>&1 | extrait '' 3))"
  box_relevee
  sans_fenetre wifi
  wifi_fin
else ko "key: simulated Wi-Fi tools missing (tests/vm_materiel.sh)"; fi
# --- Private network: members listed, an unknown member refused by name.
coquille reglage vpn:absent-essai on 2>/tmp/essai-cle.err; c=$?
[ "$c" = 1 ] && grep -q "no private-network connection named 'absent-essai'" /tmp/essai-cle.err \
  && vert "key: private network, unknown member refused by name" || ko "key: vpn member code $c ($(extrait_fichier /tmp/essai-cle.err '' 3))"
mcp_un settings_get '{"key":"unknown-key"}' | grep -q '"isError":true' && vert "key: unknown key refused as isError by MCP" || ko "key: unknown key by MCP"
sans_fenetre end
rm -f "$conf" /tmp/essai-cle.err
exit $rouge
