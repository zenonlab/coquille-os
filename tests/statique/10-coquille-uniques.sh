# Coquille, one single copy of each thing:
# - ONE reader of .desktop files (socle `src/apps.rs`; the dock and the launcher each had their own, 28/11);
# - ONE Slint component name = ONE definition (library `theme/components.slint`; 8 copied elements had diverged, 29/11);
# - ONE folder of proof images: the APERCU variable, read by `preview_memory::folder()` ALONE (six names had grown, 29/11);
# - ONE reader of the hardware name databases (pci.ids, usb.ids): brick `src/hardware.rs` (bus::gpu and the dashboard
#   each had their own, 29/11).
# couvre: coquille/src coquille/theme
# sabotage: a 2nd .desktop reader, a component defined twice, a 2nd image folder variable, a 2nd pci.ids reader ; a group window outside src/<piece>/<group>, a dead group exception
. "$(dirname "$0")/commun.sh"
# TYPED exception, closed list « type name »: `groupe` = the window of each page group of ONE piece (src/<piece>/<group>/ui.slint,
# 06/12/2026): one compiled window per group, same name ON PURPOSE (it is the @tr context of their texts, fr.po unchanged).
# Defined outside a group window, or fewer than twice (dead) = RED.
exceptions="groupe PanelSettings"
groupes_hors() { for n in $(echo "$exceptions" | awk '{print $2}'); do
  grep -rlE "^(export )?component $n " --include='*.slint' "$1/src" "$1/theme" | grep -vE '/src/[a-z]+/[a-z]+/ui[.]slint$' | sed "s|^|$n outside a group window: |"
  [ "$(grep -rlE "^export component $n inherits Window" --include='*.slint' "$1/src" | wc -l)" -ge 2 ] || echo "dead exception (groupe): $n"
done; }
lecteurs_desktop() { grep -rlF '"[Desktop Entry]"' "$1" | sed 's|.*/src/||' | sort | tr '\n' ' '; }
composants_doubles() { grep -rhoE '^(export )?component [A-Za-z]+' --include='*.slint' "$1/src" "$1/theme" | sed 's/^export //' | sort | uniq -d \
  | grep -vxF "$(echo "$exceptions" | awk '{print "component " $2}')" | tr '\n' ' '; }
vars_apercu() { grep -rnoE 'env::var(_os)?\("[A-Z_]*(APERCU|RENDU)[A-Z_]*"' "$1" --include='*.rs' | grep -v '/preview_memory.rs:'; }
lecteurs_hwdata() { grep -rlE '(pci|usb)\.ids"' --include='*.rs' "$1" | sed 's|.*/src/||' | sort | tr '\n' ' '; }
q="$racine/coquille"
[ "$(lecteurs_hwdata "$q/src")" = "hardware.rs " ] && ok "coquille: one single reader of pci.ids and usb.ids (src/hardware.rs)" \
  || ko "coquille: pci.ids or usb.ids read outside the materiel brick: $(lecteurs_hwdata "$q/src")"
[ "$(lecteurs_desktop "$q/src")" = "apps.rs " ] && ok "coquille: one single .desktop reader (src/apps.rs)" || ko "coquille: .desktop reader outside the socle: $(lecteurs_desktop "$q/src")"
[ -z "$(composants_doubles "$q")" ] && ok "coquille: each screen component defined once" \
  || ko "coquille: screen component defined several times (put it in theme/components.slint): $(composants_doubles "$q")"
[ -z "$(groupes_hors "$q")" ] && ok "coquille: group windows sharing a name live in src/<piece>/<group>/ui.slint only" \
  || ko "coquille: typed exception broken: $(groupes_hors "$q" | tr '\n' ' ')"
g=$(mktemp -d); mkdir -p "$g/src/a/b" "$g/src/c" "$g/theme"
printf 'export component PanelSettings inherits Window {}\n' | tee "$g/src/a/b/ui.slint" > "$g/src/c/ui.slint"
[ -n "$(groupes_hors "$g")" ] && rm "$g/src/c/ui.slint" && [ -n "$(groupes_hors "$g")" ] \
  && ok "group exception seen red outside a group window and dead" || ko "group exception guard BLIND"
rm -rf "$g"
[ -z "$(vars_apercu "$q/src")" ] && ok "coquille: proof image folder read in one single place (APERCU)" \
  || ko "coquille: image folder read outside preview_memory::folder(): $(vars_apercu "$q/src" | head -c 200)"
t=$(mktemp -d); mkdir -p "$t/src/a" "$t/theme"; cp "$q/theme/components.slint" "$t/theme/"
printf 'component Card inherits Rectangle {}\n' > "$t/src/a/ui.slint"; printf 'let d = std::env::var("APERCU_X"); let e = "[Desktop Entry]"; let f = "/usr/share/hwdata/pci.ids";\n' > "$t/src/a/mod.rs"
[ -n "$(composants_doubles "$t")" ] && [ -n "$(vars_apercu "$t/src")" ] && [ "$(lecteurs_desktop "$t/src")" != "apps.rs " ] \
  && [ "$(lecteurs_hwdata "$t/src")" != "hardware.rs " ] && ok "coquille copy guards seen red on four sabotages" || ko "coquille copy guard BLIND"
rm -rf "$t"
exit $rouge
