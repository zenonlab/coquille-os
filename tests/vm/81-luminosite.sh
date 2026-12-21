# couvre: coquille/src/brightness.rs coquille/src/osd coquille/src/settings/display coquille/src/settings/common.slint coquille/src/settings/view.rs
# plafond: 30
# --- Screen BRIGHTNESS (OS gap, 08/12, doc coquille-luminosite.md): the VM screen has neither DDC/CI (no monitor on
# an I2C bus) nor a kernel backlight, so the probe (ddcutil detect + brightnessctl) ends with NO control: Settings >
# Écrans says so on the screen's card BY NAME (InfoText, genre 3) instead of a dead slider, and the brightness key
# (`Ouvrir osd luminosite:+5`, what XF86MonBrightnessUp sends) is refused in the journal, never kept pending.
# The real slider (DDC/CI monitor, laptop backlight) is proven on the real machine only. Nothing is changed here.
e=$(hyprctl monitors | awk '/^Monitor/ {print $2; exit}')
[ -n "$e" ] || ko "brightness: no screen read from hyprctl monitors"
journal_repere
ouvrir reglages ecrans
attendre "coquille ordi liste coquille-reglages 2>/dev/null | grep -qF \"La luminosité de l'écran $e ne peut pas être réglée.\"" 150 \
  && vert "brightness: Settings says $e has no brightness control (by name)" \
  || ko "brightness: no « cannot be set » text for $e ($(coquille ordi liste coquille-reglages 2>/dev/null 2>&1 | extrait -i lumino 5); journal: $(journal_extrait brightness 2))"
coquille ordi liste coquille-reglages 2>/dev/null | grep -qF "Luminosité de $e" && ko "brightness: a slider value is offered for $e, which has no control"
fermer_ouverte coquille-reglages
journal_repere
ouvrir osd luminosite:+5
attendre "$J | grep -q 'has no brightness control'" 150 \
  && vert "brightness: the key is refused in the journal ($(sh -c "$J" | grep -m1 'has no brightness control' | cut -c1-120))" \
  || ko "brightness: no « has no brightness control » after luminosite:+5 ($(journal_extrait brightness 2))"
exit $rouge
