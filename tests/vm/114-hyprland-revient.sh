# couvre: coquille/reprise.sh coquille/hyprland-lancer.sh coquille/terminal-garde.sh coquille/terminal-garde.conf foot.ini vm_session.sh coquille/src/settings/boot_health.rs coquille/src/process.rs coquille/src/dock/files.rs coquille/src/dock/places.rs coquille/src/bus/hypr_place.rs
# plafond: 40
# --- HYPRLAND CRASHES FOR REAL (31/12/2026, real PC: the graphics card restarted, Hyprland stopped on purpose, came back
# in safe mode with a box of questions, and the terminal died with the work in progress). Expected here, nobody touching
# anything: the usual desktop back, no safe mode, the same program still working in a terminal back on screen, said once.
_t=/tmp/reprise-travail; rm -f "$_t" "$XDG_RUNTIME_DIR/coquille-hyprland-crashes"
printf 'echo $$ > %s.pid; n=0; while :; do n=$((n+1)); echo $n > %s; echo work-$n; sleep 0.2; done\n' "$_t" "$_t" > "$_t.sh"   # DECLARED time: pace of the counter that plays the work, nothing waits on it
_sig=$HYPRLAND_INSTANCE_SIGNATURE; _hp=$(hyprland_compositeur); _depart=$(date +%s)
# It finishes dying AFTER the new desktop is up (the real disk's rehearsal, 31/12): the time alone called it sick.
printf 'foot; r=$?; until hyprctl -i 0 layers | grep -q "namespace: coquille-barre,"; do sleep 0.1; done; exit $r\n' > "$_t.app"
# Opened as a « start at login » app is (Claude Code on the real PC): by a unit of the user manager.
_unite='app-essai\x2dreprise@autostart.service'; mkdir -p "$HOME/.config/autostart"
printf '[Desktop Entry]\nType=Application\nName=Essai\nExec=sh %s.app\n' "$_t" > "$HOME/.config/autostart/essai-reprise.desktop"
systemctl --user daemon-reload; systemctl --user start "$_unite" || ko "crash: the startup app never started ($(systemctl --user status "$_unite" --no-pager 2>&1 | extrait '' 3))"
attendre 'hyprctl activewindow | grep -qi "^[[:space:]]*class: foot"' || ko "crash: no terminal opened ($(hyprctl clients 2>&1 | extrait 'class:' 3))"
wtype "sh $_t.sh" -k Return
attendre "[ -s $_t ]" || ko "crash: the work never started in the terminal ($({ pgrep -af coquille-; } 2>&1 | extrait '' 3))"
_travail=$(cat "$_t.pid" 2>/dev/null)
# An application in a window dies with the desktop: it is opened again by itself (31/12/2026), as another process.
hyprctl dispatch 'hl.dsp.exec_cmd("thunar")' >/dev/null
attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: thunar"' || ko "crash: Thunar never opened ($(hyprctl clients 2>&1 | extrait 'class:' 3))"
# Each on its desktop, one of them at the user's size: both must be found there again.
_fen() { hyprctl clients | awk -v c="$1" '/^Window /{ a = $2 } tolower($0) ~ "^[ \t]*class: " c "$" { print a; exit }'; }
_ou=/tmp/place-vue   # a file, not a function: `attendre` asks in another shell
cat > $_ou <<'FIN'
hyprctl clients | awk -v c="$1" '/^[ \t]*(at|size|workspace|floating): /{ v[$1] = $2 } tolower($0) ~ "^[ \t]*class: " c "$" { print v["workspace:"], v["floating:"], v["at:"], v["size:"]; exit }'
FIN
_w="window = \"address:0x$(_fen thunar)\""
for _g in "float({ $_w, action = \"set\" })" "resize({ $_w, x = 700, y = 480 })" "move({ $_w, x = 120, y = 90 })" "move({ $_w, workspace = \"4\", follow = false })"; do hyprctl dispatch "hl.dsp.window.$_g" >/dev/null; done
hyprctl dispatch "hl.dsp.window.move({ window = \"address:0x$(_fen foot)\", workspace = \"3\", follow = false })" >/dev/null
[ "$(sh /tmp/place-vue thunar)" = '4 1 120,90 700,480' ] || ko "crash: the window was never set ($(sh /tmp/place-vue thunar 2>&1 | extrait '' 3))"
attendre 'grep -q "^thunar.*4 [^ ]* 120 90 700 480 1 0$" "$XDG_RUNTIME_DIR/coquille-hyprland-ouvertes" && grep -q "^foot.*coquille-.*3 " "$XDG_RUNTIME_DIR/coquille-hyprland-ouvertes"' || ko "crash: the open application never noted ($(extrait_fichier "$XDG_RUNTIME_DIR/coquille-hyprland-ouvertes" '' 4))"
_app=$(pgrep -x thunar); journal_repere
# The real end of a crash (SIGABRT, as its own assertion does); limit 1 = no core file written (core(5)).
prlimit --core=1 --pid "$_hp" 2>/dev/null; kill -ABRT "$_hp"
attendre "s=\$(ls -t $XDG_RUNTIME_DIR/hypr | head -1); [ \"\$s\" != '$_sig' ] && HYPRLAND_INSTANCE_SIGNATURE=\$s hyprctl version" 200 \
  || ko "crash: Hyprland never came back ($(extrait_fichier /tmp/hypr.log '' 3))"
export HYPRLAND_INSTANCE_SIGNATURE=$(ls -t "$XDG_RUNTIME_DIR/hypr" | head -1)
attendre 'hyprctl layers | grep -q "namespace: coquille-barre," && hyprctl layers | grep -q "namespace: coquille-dock,"' 200 \
  && vert "crash: Hyprland, bar and dock back by themselves" || ko "crash: bar or dock never back ($(hyprctl layers 2>&1 | extrait 'namespace' 6))"
jalon "crash: full desktop back"
tr '\0' ' ' < "/proc/$(hyprland_compositeur)/cmdline" | grep -q -- --safe-mode && ko "crash: back in safe mode ($(extrait_fichier /tmp/hypr.log 'hyprland-lancer' 3))"
attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: foot"' 100 || ko "crash: the terminal never came back ($({ pgrep -af coquille-; } 2>&1 | extrait '' 3))"
_compte=$(cat "$_t")
attendre "[ \"\$(cat $_t)\" -gt '$_compte' ]" && kill -0 "$_travail" && vert "crash: the same work goes on, its terminal back on screen" || ko "crash: the work stopped ($({ pgrep -af reprise-travail; } 2>&1 | extrait '' 3))"
attendre 'hyprctl clients | grep -qi "^[[:space:]]*class: thunar"' 100 && [ "$(pgrep -x thunar)" != "$_app" ] && vert "crash: the application open before is open again" \
  || ko "crash: the application never opened again ($(journal_extrait 'dock' 4))"
attendre '[ "$(sh /tmp/place-vue thunar)" = "4 1 120,90 700,480" ]' 60 && vert "crash: the application is back on its desktop, in its place, at its size" || ko "crash: the application is elsewhere ($(sh /tmp/place-vue thunar 2>&1 | extrait '' 3))"
attendre '[ "$(sh /tmp/place-vue foot | cut -d" " -f1)" = 3 ]' 60 && vert "crash: the terminal is back on its desktop" || ko "crash: the terminal is elsewhere ($(sh /tmp/place-vue foot 2>&1 | extrait '' 3))"
hyprctl dispatch 'hl.dsp.focus({ workspace = "1" })' >/dev/null
_autres=$(hyprctl clients | grep -i '^[[:space:]]*class: ' | grep -Evic 'class: (foot|thunar)')
[ "$_autres" -eq 0 ] && vert "crash: no box of questions" || ko "crash: a window nobody asked for ($(hyprctl clients 2>&1 | extrait -i 'class: ' 4))"
attendre 'pgrep -x hypridle && pgrep -x hyprsunset' 100 || ko "crash: idle or evening colours not back ($({ pgrep -a hypr; } 2>&1 | extrait '' 4))"
attendre "journalctl --user -u coquille-sante --since @$_depart --no-pager -o cat | grep -q 'came back by itself'" 150 \
  && vert "crash: said once to the user" || ko "crash: not said ($(journalctl --user -u coquille-sante --since "@$_depart" --no-pager -o cat 2>&1 | extrait '' 4))"
# 31/12/2026: the terminal's unit died with Hyprland, and the desktop back on screen said « Something does not work ».
attendre "[ \"\$(journalctl --user -u coquille-sante --since @$_depart --no-pager -o cat | grep -c 'sante: healthy')\" -ge 1 ]" 150 || ko "crash: health never said ($(journalctl --user -u coquille-sante --since "@$_depart" --no-pager -o cat 2>&1 | extrait '' 4))"
fermer_fenetre thunar
# Closed by the user: its programs end, as in any terminal.
fermer_fenetre foot
attendre "! kill -0 '$_travail'" && vert "crash: a terminal closed by the user ends its programs" || ko "crash: programs left behind by a closed terminal ($({ pgrep -af coquille-; } 2>&1 | extrait '' 3))"
attendre "systemctl --user is-failed -q '$_unite'" || ko "crash: the startup app never ended ($(systemctl --user status "$_unite" --no-pager 2>&1 | extrait '' 4))"
coquille sante >/dev/null 2>&1 && vert "crash: what died with the desktop is no sickness of the one that came back" || ko "crash: a false alarm after the return ($(coquille sante 2>&1 | extrait 'sick' 3))"
rm -f "$HOME/.config/autostart/essai-reprise.desktop"; systemctl --user daemon-reload; systemctl --user reset-failed "$_unite" 2>/dev/null
ouvrir notifications fermer-tout; rm -f "$_t" "$_t.app" "$_t.sh" "$_t.pid" "$XDG_RUNTIME_DIR/coquille-hyprland-crashes"
