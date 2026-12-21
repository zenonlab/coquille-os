#!/bin/sh
# In the VM: shows the full blocks of window and layer rules of the default config.
sed -n '327,375p' /usr/share/hypr/hyprland.lua
