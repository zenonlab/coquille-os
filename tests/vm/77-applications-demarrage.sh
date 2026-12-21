# couvre: coquille/src/settings/software.rs coquille/src/settings/system coquille/src/settings/common.slint coquille/src/dashboard
# plafond: 20
# --- « Startup apps » (OS gap, code of 07/12, doc coquille-applications.md): Settings > Apps opens the task manager
# on its Startup section (ctx.open(Dashboard, software::OPEN_STARTUP)), the one autostart list, like Windows 11.
# Proof by name: only the Startup section shows the « Lancer au démarrage : <app> » switches (the VM has XDG
# autostart entries: at-spi, kdeconnect).
fermer_fenetre coquille-tableau
ouvrir reglages applications
attendre "coquille ordi liste coquille-reglages 2>/dev/null | grep -q '« Applications au démarrage »'" 50 || ko "startup apps: « Applications au démarrage » missing from Settings > Apps"
cliquer_nom coquille-reglages "Applications au démarrage"
attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: coquille-tableau"' 50 || ko "startup apps: the task manager did not open"
attendre "coquille ordi liste coquille-tableau 2>/dev/null | grep -q '« Lancer au démarrage : '" 50 \
  && vert "startup apps: Settings > Apps opens the task manager on Startup ($(coquille ordi liste coquille-tableau 2>/dev/null | grep -c '« Lancer au démarrage : ') apps)" \
  || ko "startup apps: task manager not on Startup ($({ ls /etc/xdg/autostart ~/.config/autostart 2>/dev/null | tr '\n' ' '; } 2>&1 | extrait '' 3))"
fermer_fenetre coquille-tableau
fermer_ouverte coquille-reglages
exit $rouge
