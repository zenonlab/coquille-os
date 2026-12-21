# couvre: coquille/src/boot_choice.rs coquille/src/launcher coquille/src/settings/power.rs coquille/src/settings/keys.rs coquille/src/settings/keys_piece.rs coquille/src/settings/system/ui.slint
# plafond: 15
# --- Startup choice (09/12/2026, doc coquille-demarrage-choix.md): the VM has NO Windows boot entry, so nothing of
# the choice is offered. Launcher power mode: « Redémarrer » shown, « Redémarrer sur Windows » absent. Settings >
# Power: no « Système démarré par défaut ». Key `default-system`: no value read. The real PC (Windows entry) is an
# operator proof (a-faire.txt); here we prove the choice never shows where it cannot work.
ouvrir lanceur alimentation
if attendre 'coquille ordi liste coquille-lanceur 2>/dev/null | grep -q "« Redémarrer »"'; then
  coquille ordi liste coquille-lanceur 2>/dev/null | grep -q "« Redémarrer sur Windows »" \
    && ko "startup: « Redémarrer sur Windows » offered without a Windows entry" \
    || vert "startup: power mode without « Redémarrer sur Windows » (no Windows entry)"
else ko "startup: power mode without « Redémarrer » ($(coquille ordi liste coquille-lanceur 2>&1 | extrait '' 5))"; fi
echap_si coquille-lanceur
ouvrir reglages alimentation
if attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "« Équilibré »"'; then
  coquille ordi liste coquille-reglages 2>/dev/null | grep -q "Système démarré par défaut\|« Système suivant »" \
    && ko "startup: the STARTUP card shown without a Windows entry" \
    || vert "startup: Settings > Power without the STARTUP card"
else ko "startup: Settings > Power did not open"; fi
fermer_ouverte coquille-reglages
v=$(coquille reglage default-system 2>/dev/null)
case "$v" in windows|linux) ko "startup: default-system reads « $v » without a Windows entry" ;; *) vert "startup: default-system has no value without a Windows entry" ;; esac
