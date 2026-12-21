#!/bin/sh
# System firewall (Settings > Private network and firewall, function 10, 30/11/2026). Run as ROOT by
# `pkexec /usr/lib/coquille/parefeu.sh …` (polkit action fr.coquille.parefeu). Tool = nftables (rules IN the kernel:
# 0 bytes, 0 daemon at rest; firewalld = permanent Python daemon, rejected). Man nft(8) and Arch wiki « nftables » read.
#   charger      (ExecStart/ExecReload of the service) REWRITES /etc/coquille/parefeu.nft from THIS package, checks it
#                (`nft -c`) then loads it. 🛑 Rules regenerated at EVERY boot: a file frozen at activation never
#                followed an update (30/11: the DHCPv4 rule would never have reached a user).
#   activer      service coquille-parefeu enabled and (re)started (so `charger`)
#   desactiver   service stopped and disabled (its table removed)
# 🛑 ONE table of ours (`inet coquille`): never `flush ruleset` (Docker, libvirt, VPNs have theirs). NO `forward`
#    chain: a machine that routes (VMs, containers) wanted it, and a drop here would break their network.
# 🛑 Exceptions DECIDED HERE, never received from the caller: SSH only if sshd is enabled; KDE Connect ports
#    (1714-1764, KDE Connect doc) only if it is installed; VNC (5900) on tailscale0 only, if wayvnc is. Code 2 = argument refused, 5 = invalid rules.
set -eu
F=/etc/coquille/parefeu.nft
regles() {
  echo 'table inet coquille'
  echo 'delete table inet coquille'
  echo 'table inet coquille {'
  echo '  chain entree {'
  echo '    type filter hook input priority filter; policy drop;'
  echo '    ct state invalid drop'
  echo '    ct state { established, related } accept'
  echo '    iif lo accept'
  echo '    meta l4proto { icmp, ipv6-icmp } accept'
  # DHCP client: server answers (v4: 67 ⇒ 68, like ufw's before.rules; v6: port 546). Without the v4 one, an
  # answer outside connection tracking was dropped (30/11: Wi-Fi « getting IP configuration », no lease).
  echo '    udp sport 67 udp dport 68 accept'
  echo '    ip6 daddr fe80::/64 udp dport 546 accept'
  echo '    udp dport 5353 accept'
  # Connection sharing (gap 8/21): DHCP (67) and DNS (53) of the linked devices, on the Wi-Fi interfaces ONLY
  # (`wl*`, systemd's predictable names), like firewalld's `nm-shared` zone (dhcp + dns services). Without them, a
  # phone associates but never gets an address. Nothing listens on these ports outside sharing: NetworkManager's
  # dnsmasq only lives while sharing is on (measured on 04/12: 0 process once off).
  echo '    iifname "wl*" udp dport { 53, 67 } accept'
  echo '    iifname "wl*" tcp dport 53 accept'
  if systemctl -q is-enabled sshd.service 2>/dev/null; then echo '    tcp dport 22 accept'; fi
  if [ -x /usr/bin/kdeconnectd ] || [ -x /usr/lib/kdeconnectd ]; then
    echo '    tcp dport 1714-1764 accept'
    echo '    udp dport 1714-1764 accept'
  fi
  # Remote desktop (gap 4/21): VNC on the TAILSCALE interface ONLY (devices already authenticated by Tailscale),
  # never on the local network; nothing listens while the Settings switch is off.
  if [ -x /usr/bin/wayvnc ]; then echo '    iifname "tailscale0" tcp dport 5900 accept'; fi
  echo '  }'
  echo '}'
}
case "${1:-}" in
  charger)
    mkdir -p /etc/coquille
    regles > "$F.tmp"
    nft -c -f "$F.tmp" || { rm -f "$F.tmp"; echo "rules refused by nft" >&2; exit 5; }
    mv "$F.tmp" "$F"
    nft -f "$F" ;;
  activer)
    systemctl enable coquille-parefeu.service
    systemctl restart coquille-parefeu.service ;;
  desactiver)
    systemctl disable --now coquille-parefeu.service ;;
  *) echo "usage: parefeu.sh charger | activer | desactiver" >&2; exit 2 ;;
esac
