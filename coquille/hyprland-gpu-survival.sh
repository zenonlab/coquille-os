#!/bin/sh
# Builds the plugin that lets the desktop survive a restart of the graphics card (hyprland-gpu-survival.cpp), ON THIS PC and
# for the Hyprland it has (31/12/2026): a plugin only fits the exact Hyprland it was compiled for, so shipping it built
# would leave the desktop without it after each update. This is Hyprland's own way (hyprpm compiles on the machine too).
# Run as root by coquille.install (the source changed) and by hyprland-gpu-survival.hook (Hyprland or its libraries changed).
# 🛑 Never blocks a transaction (always code 0): without the plugin, hyprland-lancer.sh still brings the desktop back.
# 🛑 A plugin that no longer fits is REMOVED, never left: hyprland.lua loads what it finds.
set -u
ici=$(cd "$(dirname "$0")" && pwd)
so=$ici/hyprland-gpu-survival.so
# What a plugin must match: __hyprland_api_get_client_hash() names Hyprland and these five libraries.
fits="$(cksum < "$ici/hyprland-gpu-survival.cpp") $(LC_ALL=C pacman -Q hyprland aquamarine hyprutils hyprlang hyprcursor hyprgraphics 2>&1 | tr '\n' ' ')"
[ -f "$so" ] && [ "$(cat "$so.for" 2>/dev/null)" = "$fits" ] && exit 0
rm -f "$so" "$so.for"
# Options with their name in the file: a new inode each time, the running Hyprland keeps the one it opened.
if flags=$(pkg-config --cflags hyprland libdrm pixman-1 libudev wayland-server egl) \
  && nice g++ -std=c++26 -O0 -fPIC -shared -fno-gnu-unique -Wno-pmf-conversions $flags "$ici/hyprland-gpu-survival.cpp" -o "$so.new" $(pkg-config --libs libudev); then
  chmod 755 "$so.new"; mv -f "$so.new" "$so"; printf '%s\n' "$fits" > "$so.for"
else
  rm -f "$so.new"
  echo "coquille: the desktop will restart after a crash of the graphics card instead of staying (plugin not built for this Hyprland)" >&2
fi
exit 0
