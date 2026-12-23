# couvre: coquille/src/settings/proxy.rs coquille/src/settings/proxy_piece.rs coquille/src/settings/mod.rs coquille/src/settings/display.rs coquille/src/settings/pages.rs coquille/src/settings/replies.rs coquille/src/settings/actions.rs coquille/src/settings/callbacks.rs coquille/src/core.rs coquille/src/core_app.rs coquille/src/core_engine.rs coquille/src/piece.rs coquille/src/bus/hypr.rs hyprland.lua coquille/src/settings/vpn coquille/src/settings/common.slint
# plafond: 30
# --- Proxy (OS gap 9/21, doc coquille-proxy.md). Fake proxy = socat on 127.0.0.1:3128 that keeps what it receives.
# Off by default; address and port TYPED; « Serveur proxy » on ⇒ dconf in manual mode (GLib apps), curl started
# by HYPRLAND REALLY goes through the proxy, an app started by the COQUILLE and systemd receive the variables;
# off ⇒ mode none, variables empty everywhere, no process left. Delivered state put back: dconf emptied, kept line
# removed from ~/.config/coquille/hyprland.lua, variables removed from systemd.
P=org.gnome.system.proxy; ID="Serveur proxy"; U=http://127.0.0.1:3128/; G=$HOME/.config/coquille/hyprland.lua
dconf reset -f /system/proxy/; rm -f /tmp/proxy-recu /tmp/env-hypr
env_hypr="hyprctl dispatch 'hl.dsp.exec_cmd(\"env > /tmp/env-hypr\")' >/dev/null"
jalon "open settings"; ouvrir reglages vpn-parefeu; attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: coquille-reglages"'
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "Adresse du proxy"' && [ "$(gsettings get $P mode)" = "'none'" ] \
  && vert "Proxy: off by default, fields offered" || ko "Proxy: default state (mode $({ gsettings get $P mode; } 2>&1 | extrait '' 3); $(coquille ordi liste coquille-reglages 2>&1 | extrait -i proxy 3))"
coquille ordi taper coquille-reglages "Adresse du proxy" 127.0.0.1 && coquille ordi taper coquille-reglages "Port du proxy" 3128 \
  || ko "Proxy: fields not written"
socat -u TCP-LISTEN:3128,bind=127.0.0.1,reuseaddr OPEN:/tmp/proxy-recu,creat,trunc & faux=$!
jalon "switch on"; cliquer_nom coquille-reglages "$ID"
attendre "gsettings get $P mode | grep -q manual" && [ "$(gsettings get $P.https host)" = "'127.0.0.1'" ] && [ "$(gsettings get $P.http port)" = 3128 ] \
  && vert "Proxy: GTK apps in manual mode (127.0.0.1:3128, https included)" || ko "Proxy: dconf (mode $({ gsettings get $P mode; } 2>&1 | extrait '' 3), http $({ gsettings get $P.http host; } 2>&1 | extrait '' 3):$({ gsettings get $P.http port; } 2>&1 | extrait '' 3), https $({ gsettings get $P.https host; } 2>&1 | extrait '' 3))"
hyprctl dispatch 'hl.dsp.exec_cmd("curl -s -m 3 http://exemple.invalid/essai-proxy")' >/dev/null
attendre 'grep -q "GET http://exemple.invalid/essai-proxy" /tmp/proxy-recu 2>/dev/null' \
  && vert "Proxy: curl started by Hyprland goes through the proxy" || ko "Proxy: request not received by the fake proxy ($({ head -c 120 /tmp/proxy-recu 2>&1; } 2>&1 | extrait '' 3))"
kill "$faux" 2>/dev/null
e=$(lancer_foot); echo "$e" | grep -qx "http_proxy=$U" && echo "$e" | grep -qx "NO_PROXY=localhost,127.0.0.0/8,::1" \
  && vert "Proxy: app started by the coquille receives http_proxy and NO_PROXY" || ko "Proxy: foot without proxy ($(echo "$e" 2>&1 | extrait -i proxy 5))"
pkill -x foot
systemctl --user show-environment | grep -qx "https_proxy=$U" && vert "Proxy: systemd gives it to the services started afterwards" || ko "Proxy: systemd ($(systemctl --user show-environment 2>&1 | extrait -i proxy 5))"
grep -q 'hl.env("http_proxy", "http://127.0.0.1:3128/")' "$G" && config_hypr_ok && vert "Proxy: kept for the next startup, Hyprland config valid" || ko "Proxy: kept line missing or config refused"
jalon "switch off"; cliquer_nom coquille-reglages "$ID"
attendre "gsettings get $P mode | grep -q none" && sh -c "$env_hypr" && attendre '[ -s /tmp/env-hypr ]' && grep -qx "http_proxy=" /tmp/env-hypr \
  && systemctl --user show-environment | grep -qx "http_proxy=" && vert "Proxy: off ⇒ mode none, empty variables (Hyprland, systemd)" \
  || ko "Proxy: off badly applied (mode $({ gsettings get $P mode; } 2>&1 | extrait '' 3); $(extrait_fichier /tmp/env-hypr -i proxy 5))"
! pgrep -x socat >/dev/null && ! pgrep -x dconf >/dev/null && ! pgrep -x gsettings >/dev/null && vert "Proxy: no process left" || ko "Proxy: processes left ($({ pgrep -ax 'socat|dconf|gsettings'; } 2>&1 | extrait '' 3))"
fermer_fenetre coquille-reglages
dconf reset -f /system/proxy/; [ -f "$G" ] && sed -i '/^-- coquille:proxy$/,+1d' "$G"
systemctl --user unset-environment http_proxy https_proxy no_proxy HTTP_PROXY HTTPS_PROXY NO_PROXY
