# couvre: coquille/src/settings/audio coquille/src/settings/common.slint coquille/src/settings/mod.rs coquille/src/settings/display.rs coquille/src/settings/pages.rs coquille/src/settings/replies.rs coquille/src/settings/actions.rs coquille/src/settings/callbacks.rs coquille/src/settings/sound_piece.rs coquille/src/pw/mixer.rs
# plafond: 20
# --- Settings > Sound sets the volume of the chosen MICROPHONE (OS gap, 08/12, doc coquille-socle-pw.md): the INPUT
# card's line « Micro (VM) » (virtual source posed by vm_theme.sh) is read by name (« Volume de Micro (VM) : 50 % »,
# genre 3 label of LineVolume), raised then lowered by its step buttons clicked BY NAME; PipeWire's own value
# (`wpctl get-volume`, same cubic scale as the slider) follows each step. Delivered volume given back at the end.
vol_avant=$(wpctl get-volume @DEFAULT_AUDIO_SOURCE@ 2>/dev/null | awk '{print $2}')
[ -n "$vol_avant" ] || ko "microphone: no default source in the VM ($(wpctl status 2>&1 2>&1 | extrait -A3 Sources 5))"
wpctl set-volume @DEFAULT_AUDIO_SOURCE@ 0.5
ouvrir reglages son
attendre "coquille ordi liste coquille-reglages 2>/dev/null | grep -qF '« Volume de Micro (VM) : 50'" 50 \
  || ko "microphone: value not readable by name ($(coquille ordi liste coquille-reglages 2>/dev/null 2>&1 | extrait -i micro 5))"
cliquer_nom coquille-reglages "Monter le volume de Micro (VM)" || true
attendre "[ \"\$(wpctl get-volume @DEFAULT_AUDIO_SOURCE@ | awk '{printf \"%d\", \$2 * 100 + 0.5}')\" = 55 ]" 50 \
  && vert "microphone: « Monter » by name ⇒ PipeWire's source at 55 %" || ko "microphone: source not at 55 % ($({ wpctl get-volume @DEFAULT_AUDIO_SOURCE@; } 2>&1 | extrait '' 3))"
attendre "coquille ordi liste coquille-reglages 2>/dev/null | grep -qF '« Volume de Micro (VM) : 55'" 50 \
  || ko "microphone: shown value did not follow ($(coquille ordi liste coquille-reglages 2>/dev/null 2>&1 | extrait -i micro 5))"
cliquer_nom coquille-reglages "Baisser le volume de Micro (VM)" || true
attendre "[ \"\$(wpctl get-volume @DEFAULT_AUDIO_SOURCE@ | awk '{printf \"%d\", \$2 * 100 + 0.5}')\" = 50 ]" 50 \
  && vert "microphone: « Baisser » by name ⇒ back to 50 %" || ko "microphone: source not back at 50 % ($({ wpctl get-volume @DEFAULT_AUDIO_SOURCE@; } 2>&1 | extrait '' 3))"
# Delivered state: the volume of the start, the window closed.
[ -n "$vol_avant" ] && wpctl set-volume @DEFAULT_AUDIO_SOURCE@ "$vol_avant"
fermer_ouverte coquille-reglages
exit $rouge
