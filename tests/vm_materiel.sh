#!/bin/sh
# 🛑 PREVIEW VM ONLY (started by `vm_run.sh tests/vm_materiel.sh`, once, rerunnable): places the TEST TOOLS for the
# hardware the VM does not have (Wi-Fi, Bluetooth, real keyboard and real mouse) so that the VM routes (tests/vm) are played
# Wi-Fi, Bluetooth and Super+H like a user. NEVER on the real machine, NEVER in paquets.txt: the real desktop
# only uses networkmanager and bluez (already in paquets.txt).
#  - ydotool: real keys and real pointer (wtype does not trigger Hyprland's shortcuts, measured on 28/11).
#  - hostapd + iw + dnsmasq: WPA2 test access point on a radio simulated by the kernel (mac80211_hwsim).
#  - dosfstools: the FAT image of the simulated USB stick (routes 14, 34).
#  - dhcpcd: DHCP client of the simulated phone of connection sharing (route 65).
#  - python-dbus: the simulated phone of route 91 HOLDS its Bluetooth network server (BlueZ NetworkServer1.Register lives as
#    long as the D-Bus connection that called it, BlueZ network-api; busctl would drop it at once).
#  - btvirt: virtual Bluetooth controllers (bluez emulator, through /dev/vhci). MISSING from Arch's packages (measured on
#    29/11: `pacman -F btvirt` empty; bluez-utils and bluez-deprecated-tools do not have it): compiled here from bluez's
#    OFFICIAL archive (kernel.org, SHA-256 fingerprint pinned from sha256sums.asc), SAME version as the bluez package.
# Space: only the btvirt binary stays (~1 MB, ~/.cache/vm-essai); the sources are erased after the compilation.
set -e
echo arch | sudo -S true 2>/dev/null
sudo -n pacman -S --noconfirm --needed ydotool hostapd iw dnsmasq dhcpcd dosfstools tigervnc gcc make pkgconf python-dbus >/tmp/materiel-pacman.txt 2>&1 \
  || { tail -n 8 /tmp/materiel-pacman.txt; echo "ROUGE: test tools not installed (pacman)"; exit 1; }

# NetworkManager manages the ONLY simulated client radio (wlan0). 🛑 eth0 stays with systemd-networkd: managed by NetworkManager,
# it would cut the VM's SSH. Official NetworkManager.conf doc (1.58, read on 29/11/2026): `[keyfile]
# unmanaged-devices` (« devices that should be ignored »); a list made ONLY of `except:` means « everything except »
# (« the behavior is the same as if there is also match-all »). `dns=none`: /etc/resolv.conf is not touched.
# The service is NOT enabled at startup: the VM routes (tests/vm) start and stop it (desktop at rest unchanged).
sudo -n install -d /etc/NetworkManager/conf.d
printf '[main]\ndns=none\n[keyfile]\nunmanaged-devices=except:interface-name:wlan0\n' | sudo -n tee /etc/NetworkManager/conf.d/90-vm-essai.conf >/dev/null

B=$HOME/.cache/vm-essai
V=$(pacman -Q bluez | awk '{print $2}' | cut -d- -f1)
if [ ! -x "$B/btvirt" ] || [ "$(cat "$B/btvirt.version" 2>/dev/null)" != "$V" ]; then
  # Fingerprint of the official archive (https://www.kernel.org/pub/linux/bluetooth/sha256sums.asc, read on 29/11/2026).
  # bluez changed version ⇒ add its line here (named refusal otherwise, never an unchecked archive).
  case "$V" in
    5.88) h=6952c39eb5f8b0ee712cc50ab3bcff03be17c410dd97ca640f4849d9a1653ba3 ;;
    *) echo "vm_materiel: bluez $V without a pinned fingerprint: add it (kernel.org's sha256sums.asc)" >&2; exit 2 ;;
  esac
  rm -rf "$B/src"; mkdir -p "$B/src"; cd "$B/src"
  curl -fsSLo bluez.tar.xz "https://www.kernel.org/pub/linux/bluetooth/bluez-$V.tar.xz"
  echo "$h  bluez.tar.xz" | sha256sum -c --quiet
  tar xf bluez.tar.xz; cd "bluez-$V"
  ./configure -q --enable-testing --disable-obex --disable-cups --disable-manpages --disable-udev --disable-systemd \
    --disable-client --disable-monitor --disable-mesh --disable-midi --disable-tools --disable-datafiles >/dev/null
  make -s -j"$(nproc)" emulator/btvirt >/dev/null
  cp emulator/btvirt "$B/btvirt"; echo "$V" > "$B/btvirt.version"
  cd "$B"; rm -rf "$B/src"
fi
echo "materiel-ok (btvirt $V)"
