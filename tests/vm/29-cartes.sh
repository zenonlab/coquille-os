# couvre: coquille/src/bus/gpu.rs coquille/src/settings coquille/src/core.rs coquille/src/core_app.rs coquille/src/core_engine.rs coquille/src/launcher
# plafond: 15
# --- Graphics card per app (Settings > Graphics cards). VM: TWO virtio cards. Settings READS the machine's
# cards (none hard-coded); the choice written in gpu.conf is applied at the app's LAUNCH (process
# environment: DRI_PRIME=pci-... + GSK_RENDERER=ngl for a card, LIBGL_ALWAYS_SOFTWARE=true for « aucune », the DEFAULT).
conf=$HOME/.config/coquille/gpu.conf; [ -f "$conf" ] && cp "$conf" /tmp/gpu-avant
journal_repere
ouvrir reglages cartes
attendre "$J | grep -q 'settings: 2 graphics card(s)'" && vert "cards: Settings reads the VM's 2 cards ($(sh -c "$J" | grep 'card(s)' | tail -1 | sed 's/.*: //'))" \
  || ko "cards: $(journal_extrait 'card' 1)"
fermer_ouverte coquille-reglages
deux=$(for c in /sys/class/drm/card[0-9]; do basename "$(readlink -f $c/device)"; done | sort -u | tail -1)
pci=pci-$(echo "$deux" | tr ':.' '__')
mkdir -p "$(dirname "$conf")"; printf 'global = aucune\nfoot.desktop = %s\n' "$deux" > "$conf"
e=$(lancer_foot); echo "$e" | grep -qx "DRI_PRIME=$pci" && echo "$e" | grep -qx "GSK_RENDERER=ngl" && vert "cards: foot launched on the 2nd card ($pci, GTK in OpenGL)" || ko "cards: foot without DRI_PRIME=$pci or GSK_RENDERER=ngl"
printf 'global = aucune\n' > "$conf"
lancer_foot | grep -qx "LIBGL_ALWAYS_SOFTWARE=true" && vert "cards: global « aucune » = rendering by the processor" || ko "cards: foot without LIBGL_ALWAYS_SOFTWARE"
rm -f "$conf"
e=$(lancer_foot); echo "$e" | grep -qx "LIBGL_ALWAYS_SOFTWARE=true" && ! echo "$e" | grep -q "^DRI_PRIME=" && vert "cards: no choice = processor (software default)" \
  || ko "cards: with no choice, foot is not in software"
printf 'global = auto\n' > "$conf"
lancer_foot | grep -qE "^(DRI_PRIME|LIBGL_ALWAYS_SOFTWARE)=" && ko "cards: « automatic » imposes a variable" || vert "cards: « automatic » imposes nothing"
rm -f "$conf"
pkill -x foot
if [ -f /tmp/gpu-avant ]; then mv /tmp/gpu-avant "$conf"; fi
