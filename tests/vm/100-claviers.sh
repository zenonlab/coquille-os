# couvre: coquille/src/settings/layouts.rs coquille/src/settings/input.rs coquille/src/settings/input coquille/src/settings/devices_piece.rs coquille/src/bridge/keyboard.rs coquille/pc.lua
# plafond: 15
# --- Settings > Mouse and keyboard, the layout (23/12/2026, doc coquille-claviers.md).
# Every layout of the system is searched by its name; its variant reaches Hyprland, then the login screen (locale1,
# administrator password) whose file coquille/pc.lua reads. Put back: the session by the same search, the login screen by root.
lit() { $HOPT "$1"; }
ouvrir reglages souris-clavier
v0=$(sed -n 's/^XKBVARIANT=//p' /etc/vconsole.conf)
[ -z "$v0" ] || ko "keyboard: the VM's login keyboard is not the delivered one ($v0)"
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "« Chercher une disposition de clavier »"' || ko "keyboard: search field missing"
cliquer_nom coquille-reglages "Chercher une disposition de clavier"; wtype "bepo"
cliquer_nom coquille-reglages "Français (BÉPO)" \
  && attendre "[ \"\$(\$HOPT input:kb_variant)\" = bepo ]" \
  && vert "keyboard: BÉPO found by its name, Hyprland types with it at once" \
  || ko "keyboard: BÉPO not applied ($(journal_extrait 'settings' 3))"
cliquer_nom coquille-reglages "Utiliser aussi à la connexion"; mdp_admin "keyboard (login screen)"
attendre 'grep -qx XKBVARIANT=bepo /etc/vconsole.conf' \
  && vert "keyboard: the login screen has it too (/etc/vconsole.conf)" \
  || ko "keyboard: login screen unchanged ($(extrait_fichier /etc/vconsole.conf XKB 3); $(journal_extrait 'settings' 3))"
cliquer_nom coquille-reglages "Chercher une disposition de clavier"; wtype "français"
cliquer_nom coquille-reglages "Français"
attendre "[ \"\$(\$HOPT input:kb_variant)\" != bepo ]" || ko "keyboard: French not put back ($({ lit input:kb_variant; } 2>&1 | extrait '' 3))"
sudo -n localectl set-x11-keymap fr
! grep -q '^XKBVARIANT=.' /etc/vconsole.conf || ko "keyboard: login screen not put back ($(extrait_fichier /etc/vconsole.conf XKB 3))"
fermer_ouverte coquille-reglages
