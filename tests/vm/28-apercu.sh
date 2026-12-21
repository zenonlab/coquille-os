# couvre: coquille/src/preview coquille/src/launcher thunar-apercu.xml vm_theme.sh hyprland.lua
# plafond: 10
# --- Quick preview (Quick Look, PowerToys' Peek): a TEXT is shown as is; an IMAGE through tumbler's
# xx-large thumbnail (freedesktop spec); Space closes; tumblerd stopped afterwards (no Thunar open);
# Ctrl+Space in Thunar and Tab on a recent file of the launcher open the same preview.
d=$HOME/Images/apercu-essai; rm -rf "$d"; mkdir -p "$d"
# Journal since THIS route only (never a line of a previous run).
journal_repere; J="$J | grep 'coquille: preview'"
printf 'Bonjour depuis l aperçu rapide\nligne deux\n' > "$d/zznote.txt"
grim -g "0,0 400x300" "$d/photo.png"
rm -rf "$HOME/.cache/thumbnails/xx-large"
pkill -x thunar
ouvrir apercu "$d/zznote.txt"
attendre 'hyprctl activewindow | grep -qi "^[[:space:]]*class: coquille-apercu"' && attendre "$J | grep -q 'zznote.txt (text)'" \
  && vert "preview: a text is shown as is" || ko "text preview: $(journal_extrait '' 1)"
hyprctl activewindow | grep -qi "^[[:space:]]*class: coquille-apercu" && wtype ' '
attendre '! hyprctl clients | grep -qi "^[[:space:]]*class: coquille-apercu"' && vert "preview: Space closes" || ko "preview: Space does not close"
ouvrir apercu "$d/photo.png"
attendre "$J | grep -q 'thumbnail .* shown'" 60 && vert "preview: image shown through tumbler's thumbnail ($(sh -c "$J" | grep thumbnail | tail -1 | sed 's/.*thumbnail //'))" \
  || ko "image preview: $(journal_extrait '' 1)"
ls "$HOME/.cache/thumbnails/xx-large/"*.png >/dev/null 2>&1 && vert "preview: xx-large thumbnail stored per the freedesktop spec" || ko "preview: no xx-large thumbnail"
ouvrir apercu "$d/photo.png"
attendre '! hyprctl clients | grep -qi "^[[:space:]]*class: coquille-apercu"' && vert "preview: same file asked again = closed" || ko "preview: not closed on the 2nd call"
attendre '! systemctl --user is-active -q tumblerd.service' && vert "preview: tumblerd stopped on closing (no Thunar)" || ko "preview: tumblerd stays active"
# Thunar: folder opened with photo.png SELECTED by Thunar itself (org.xfce.FileManager DisplayFolderAndSelect), Ctrl+Space.
# ⚠️ NEVER `wtype -k Home` again: measured 13/12, the keyboard focus is not on the view, Home selects nothing.
busctl --user call org.xfce.FileManager /org/xfce/FileManager org.xfce.FileManager DisplayFolderAndSelect ssss \
  "file://$d" photo.png "" "" >/dev/null
if attendre 'hyprctl activewindow | grep -qi "^[[:space:]]*class: thunar"' 50; then
  # The selection is read on Thunar's status bar: AT-SPI role « statusbar » (measured 13/12; its « label » children
  # are another panel and stay empty). Ctrl+Space only once « photo.png » is named there.
  attendre "coquille ordi liste thunar 2>/dev/null | grep -q '^ *statusbar « .*photo\.png'" && wtype -M ctrl -k space -m ctrl \
    || ko "preview: Thunar selected nothing ($(coquille ordi liste thunar 2>&1 | extrait '^ *statusbar' 3))"
  attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: coquille-apercu"' && vert "preview: Ctrl+Space in Thunar" || ko "preview: Ctrl+Space in Thunar opens nothing ($(journal_extrait '' 1))"
  echap_si coquille-apercu
  attendre '! hyprctl clients | grep -qi "^[[:space:]]*class: coquille-apercu"'
else ko "preview: Thunar does not open"; fi
fermer_fenetre thunar; pkill -x thunar
# Launcher: recent file, Tab.
xbel=$HOME/.local/share/recently-used.xbel; mkdir -p "$HOME/.local/share"; [ -f "$xbel" ] && cp "$xbel" /tmp/xbel-avant-apercu
printf '<?xml version="1.0" encoding="UTF-8"?>\n<xbel version="1.0"><bookmark href="file://%s/zznote.txt" added="2026-11-29T10:00:00Z" modified="2026-11-29T10:00:00Z"></bookmark></xbel>\n' "$d" > "$xbel"
ouvrir lanceur applications
chercher_lanceur 'zznote' && wtype -k Tab || ko "preview: launcher search « zznote » never finished ($(hyprctl activewindow 2>&1 | extrait class: 5))"
attendre 'hyprctl activewindow | grep -qi "^[[:space:]]*class: coquille-apercu"' && vert "preview: Tab on a recent file of the launcher" || ko "preview: the launcher's Tab opens nothing"
echap_si coquille-apercu
if [ -f /tmp/xbel-avant-apercu ]; then mv /tmp/xbel-avant-apercu "$xbel"; else rm -f "$xbel"; fi
rm -rf "$d"
fermer_fenetre thunar
