-- The desktop: modern, clean, Japanese spirit, a discreet cyberpunk touch (decided on 28/11/2026).
-- 🛑 PARETO'S LAW: no blur, no shadow, no transparency. Every effect costs graphics memory,
-- and the machine is made for local AI. NEVER turn blur/shadow back on without a measurement and the operator's consent.

-- Scale 1: the main screen (Samsung 32" 2560×1440) needs no enlargement; « auto » doubled everything in the VM.
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1 })

-- An application started by Hyprland gets ITS OWN scope in app.slice, like those of the launcher: memory full, systemd-oomd
-- closes it alone (coquille/memoire/app-slice.conf). Bare, it would live with Hyprland, where nothing is ever closed.
local function app(c) return "systemd-run --user --scope -q --collect --slice=app.slice " .. c end
local terminal = app("foot")            -- terminal drawn by the processor: almost nothing in graphics memory
-- 🛑 The COQUILLE (bar, dock, launcher, notifications, gauge, settings: skill /arch-coquille) opens through ITS
-- D-Bus service, never through a script: `Ouvrir(piece, argument)`. Pieces and arguments = each piece's contract.
local function coquille(piece, argument)
  return "busctl --user call fr.coquille.Coquille /fr/coquille/Coquille fr.coquille.Coquille Ouvrir ss " .. piece .. " '" .. argument .. "'"
end
-- ⚠️ Argument between single quotes: an EMPTY argument (`tableau ""`) must stay an argument for busctl.

-- Tokyo Night palette: indigo, blue, a thin cyan neon accent (the cyberpunk touch).
local fond     = "rgb(1a1b26)"
local neon     = "rgb(7dcfff)"
local inactif  = "rgb(2a2e42)"

hl.env("XCURSOR_SIZE", "24")
-- Language: NEVER set here. The session takes the system's (/etc/locale.conf, written by outils/installer.sh from the
-- PC's language; LANG reaches the user services through the environment import below). Guard 102.
-- ⚠️ NEVER hl.env("GTK_THEME", ...): GTK 4 looks for this theme, does not find it and falls back to LIGHT (white pavucontrol,
-- capture of 28/11). Dark comes from gtk-3.0/gtk-4.0 settings.ini + gsettings color-scheme (placed by vm_theme.sh).
hl.env("XCURSOR_THEME", "capitaine-cursors")
hl.env("QT_QPA_PLATFORMTHEME", "qt6ct")      -- Qt apps (OBS, VLC...) in dark, set by qt6ct.conf
-- 🛑 GTK 4 apps (Loupe, Papers...) drawn by the PROCESSOR: zero graphics memory, and less RAM
-- (measured on 28/11: Nautilus 147 ⇒ 56 MB, Papers 100 ⇒ 42 MB). NEVER remove without a measurement and the operator's consent.
hl.env("GSK_RENDERER", "cairo")
hl.env("ELECTRON_OZONE_PLATFORM_HINT", "auto") -- Discord, VS Code... in native Wayland: sharp, never blurry

hl.on("hyprland.start", function ()
  hl.exec_cmd("sh ~/.config/hypr/fond.sh") -- still (swaybg) or animated (awww, GIF/WEBP) wallpaper: SINGLE SOURCE
  -- Home-made coquille (bar, dock, launcher, notifications, gauge, settings): user service restarted by systemd
  -- if it crashes; it is also the ONLY listener of the events (game mode, tumblerd). Replaces waybar,
  -- nwg-dock-hyprland, wofi, mako, swayosd, nm-applet, pavucontrol, blueman, nm-connection-editor, mode-jeu.sh and
  -- udiskie (USB sticks mounted by themselves: « disques » piece, through UDisks2; -43 MB at rest)
  -- (28/11/2026). Environment passed to systemd first: Wayland AND each hl.env above, because the apps
  -- started by the dock and the launcher inherit the coquille's environment (Thunar in English and GTK 4 on the
  -- card without GSK_RENDERER, seen on 28/11). 🛑 An added hl.env MUST enter this list (verifier.sh ROUGE).
  -- AQ_DRM_DEVICES: set by Settings > Graphics cards (« Desktop ») as an hl.env of the kept file loaded at the END of
  -- this config (block `bureau-carte`, PCI address resolved to /dev/dri/cardN at each start; wiki 0.57: hl.env is set
  -- « before the display server initializes » ⇒ next session only). The dashboard deduces from it the SCREENS' card to
  -- encode a video; never chosen (automatic) = missing = ignored by systemctl (warning only, code 0).
  -- Proxy (http_proxy… NO_PROXY): set by Settings > Private network (hl.env kept in ~/.config/coquille/hyprland.lua,
  -- loaded below); never set = missing, ignored the same way.
  -- 🛑 `reset-failed` MANDATORY before `restart`: the user's systemd manager OUTLIVES the session; at
  -- closing, the coquille restarted without a compositor fails in bursts (start-limit-hit), and systemd then REFUSES
  -- the restart of the next session: desktop without bar or dock (seen on 28/11 after a session restart).
  -- 🛑 Startup apps (~/.config/autostart): NEVER `systemctl --user start xdg-desktop-autostart.target` here
  -- (RefuseManualStart=yes, silently refused: nothing started, seen on 01/12). Pulled by Wants= of
  -- hyprland-session.target (coquille/session-autostart.conf, the way of systemd.special(7)).
  -- ONE systemctl per verb, both units together (16/12/2026, route 54: Hyprland took 460 ms before starting the coquille,
  -- five systemctl processes in a row; three now). The coquille is named FIRST: its job is queued before hypridle's.
  hl.exec_cmd("systemctl --user import-environment PATH WAYLAND_DISPLAY HYPRLAND_INSTANCE_SIGNATURE XDG_CURRENT_DESKTOP XCURSOR_SIZE LANG XCURSOR_THEME QT_QPA_PLATFORMTHEME GSK_RENDERER ELECTRON_OZONE_PLATFORM_HINT AQ_DRM_DEVICES http_proxy https_proxy no_proxy HTTP_PROXY HTTPS_PROXY NO_PROXY && systemctl --user reset-failed coquille.service hypridle.service; systemctl --user restart coquille.service hypridle.service")
  -- 🛑 hypridle: `restart`, NEVER `start` (30/11, route 39): session restarted, the old hypridle still runs
  -- when the new session arrives (`start` = nothing), then dies with the old compositor ⇒ session WITHOUT locking.
  -- hypridle (locking, screens, sleep) = ITS systemd service, started above AFTER import-environment:
  -- Settings > Power rewrites its config then restarts it (`systemctl --user restart`), it never rereads it by itself.
  hl.exec_cmd("wl-paste --watch cliphist store")        -- clipboard history
  hl.exec_cmd("hyprsunset")                             -- warmer colours in the evening
  hl.exec_cmd("/usr/lib/coquille/terminal-garde.sh rouvrir") -- after a crash: the terminals come back (coquille/reprise.sh)
  hl.exec_cmd("xdg-user-dirs-update")                   -- Documents, Pictures, Downloads... folders
  -- « Start at login » apps (Discord, Steam...: ~/.config/autostart and /etc/xdg/autostart, managed in
  -- Dashboard › Startup). 🛑 Hyprland does NOT start them by itself: systemd makes units of them (systemd-xdg-autostart-
  -- generator), and this target must be started by the desktop (systemd.special(7)). NEVER remove it. It is
  -- AFTER import-environment, in the same command as the coquille (otherwise apps started without WAYLAND_DISPLAY).
end)

-- Keyboard and language of THIS PC (coquille/pc.lua, placed by the package): `io.open` first, a missing file would fail
-- the whole configuration; without it, Hyprland's own default. NEVER a layout written here (guard 201).
local pc = { layout = "", variant = "", options = "", lang = "C.UTF-8", ecrans = {} }
do
  local f = "/usr/lib/coquille/pc.lua"
  local o = io.open(f)
  if o then o:close(); pc = dofile(f) end
end
for _, e in ipairs(pc.ecrans) do hl.monitor(e) end   -- each screen where Windows had it (pc.lua)
-- 🛑 The keyboard goes to a window on a CLICK (30/12/2026): it followed the mouse, so the launcher, the power menu and every
-- panel closed as soon as the mouse crossed another window; nobody could switch the PC off. 2 = the wheel still serves
-- the window under the mouse, like Windows. float_switch_override_focus = 0 GOES WITH IT: its default gives the
-- keyboard to a tiled window the mouse crosses when it leaves a floating one, which is exactly a panel. Guard 234, route 108.
hl.config({
  general = {
    gaps_in = 6,
    gaps_out = 14,
    border_size = 1,
    -- A window is resized by its edge, with the mouse alone (as everywhere).
    resize_on_border = true,
    col = { active_border = neon, inactive_border = inactif },
    layout = "dwindle",
  },
  decoration = {
    rounding = 8,
    active_opacity = 1.0,
    inactive_opacity = 1.0,
    shadow = { enabled = false },
    blur = { enabled = false },
  },
  animations = { enabled = true },
  misc = {
    force_default_wallpaper = 0,
    disable_hyprland_logo = true,
    disable_splash_rendering = true,
    allow_session_lock_restore = true,  -- a lock screen that dies is started again (coquille/verrou.sh)
    background_color = fond,  -- « rgb(…) »: a bare 0x number has no opacity and shows BLACK (23/12/2026)
  },
  -- Updates are announced by the coquille, in the user's language: never by Hyprland's own English window (24/12/2026).
  ecosystem = { no_update_news = true, no_donation_nag = true },
  dwindle = { preserve_split = true },
  input = { kb_layout = pc.layout, kb_variant = pc.variant, kb_options = pc.options, follow_mouse = 2, float_switch_override_focus = 0 },
})

-- Short, sober animations (~150 ms): the pleasure without slowing down.
hl.curve("doux", { type = "bezier", points = { {0.23, 1}, {0.32, 1} } })
hl.animation({ leaf = "global",     enabled = true, speed = 3, bezier = "doux" })
hl.animation({ leaf = "windowsIn",  enabled = true, speed = 2, bezier = "doux", style = "popin 92%" })
hl.animation({ leaf = "workspaces", enabled = true, speed = 2, bezier = "doux", style = "fade" })
hl.animation({ leaf = "border",     enabled = false })

-- Windows that MUST float: the coquille's Settings, launcher and dashboard (size set by the window
-- itself, 960×640, 720×528 and 1040×600: centred under the bar, it does not touch the dock), notification centre (full height on the right, under the 32 px bar: size and place
-- given HERE, monitor_w/monitor_h expressions of the « Window Rules » wiki, read on 28/11/2026), « open /
-- save » dialogs, picture-in-picture video. 🛑 The coquille's panels = NORMAL windows rounded by Hyprland (no
-- transparency): the classes are those of coquille/src (Rust tests regle_hyprland_du_lanceur, regle_hyprland_du_tableau, surfaces_opaques_et_valides).
hl.window_rule({ name = "reglages-coquille", match = { class = "^coquille-reglages$" }, float = true, center = true })
hl.window_rule({ name = "lanceur-coquille", match = { class = "^coquille-lanceur$" }, float = true, center = true })
hl.window_rule({ name = "apercu-coquille", match = { class = "^coquille-apercu$" }, float = true, center = true })
hl.window_rule({ name = "tableau-coquille", match = { class = "^coquille-tableau$" }, float = true, center = true })
-- System password (the coquille's polkit agent, replaces hyprpolkitagent on 29/11/2026): centred, floating.
hl.window_rule({ name = "motdepasse-coquille", match = { class = "^coquille-motdepasse$" }, float = true, center = true })
hl.window_rule({ name = "notifications-coquille", match = { class = "^coquille-historique$" }, float = true, size = { 400, "monitor_h - 52" }, move = { "monitor_w - 410", 42 } })
-- A PANEL KEEPS THE KEYBOARD WHILE IT IS OPEN, whatever the user chose for the mouse (30/12/2026: these panels close when
-- they lose the keyboard, so « the keyboard follows the mouse » made them unreachable, and a password being typed could go
-- to the window under the pointer). The compositor says when a panel opens and closes: the hover is suspended in between,
-- then the user's choice comes back. A click elsewhere still closes the panel. 🛑 A piece that closes on `WindowLeft` MUST
-- have its class here (guard 234).
local panneaux = { ["coquille-lanceur"] = true, ["coquille-apercu"] = true, ["coquille-tableau"] = true, ["coquille-historique"] = true, ["coquille-motdepasse"] = true }
local panneaux_ouverts, survol_choisi = {}, nil
hl.on("window.open_early", function (w)
  if not panneaux[w.class] then return end
  panneaux_ouverts[w.address] = true
  -- A click on the bare desktop leaves the keyboard where it is: said to the coquille, which closes the panel.
  coquille_gestes.suivre_clics(true, "panneau")
  if hl.get_config("input.follow_mouse") == 1 then
    survol_choisi = 1
    hl.config({ input = { follow_mouse = 2 } })
  end
end)
hl.on("window.close", function (w)
  if not panneaux_ouverts[w.address] then return end
  panneaux_ouverts[w.address] = nil
  if next(panneaux_ouverts) ~= nil then return end
  coquille_gestes.suivre_clics(false, "panneau")
  if survol_choisi then
    hl.config({ input = { follow_mouse = survol_choisi } })
    survol_choisi = nil
  end
end)
hl.window_rule({ name = "portail-flottant", match = { class = "^xdg-desktop-portal-gtk$" }, float = true, center = true, size = "900 600" })
hl.window_rule({ name = "dialogues-flottants", match = { title = "^(Ouvrir|Enregistrer|Open|Save|Choisir).*" }, float = true, center = true })
hl.window_rule({ name = "video-incrustee", match = { title = "^(Picture-in-Picture|Incrustation vidéo)$" }, float = true, pin = true, size = "640 360", move = "100%-660 100%-380" })

-- Drop-down terminal (Super+T): a special workspace that opens with a terminal already ready.
-- ⚠️ NEVER `on_created_empty` (deprecated in 0.57, warning banner seen on 28/11): the Lua event replaces it.
hl.on("workspace.created", function (ws)
  if ws.name == "special:terminal" and ws.is_empty then hl.exec_cmd(terminal) end
end)

-- 🛑 SHORTCUTS: each hl.bind line ENDS with « -- aide: <sentence> » (ENGLISH: translated through the coquille's catalogue,
-- outils/traductions.sh). The launcher (help mode, Super+F1) draws the help window from it: SINGLE SOURCE. A shortcut without « aide: » turns tests/verifier.sh ROUGE.
-- Layout wanted by the operator (28/11): WINDOWS' gestures. Declared gap: Super+digit = workspace N (under
-- Windows, the Nth app of the dock; tiling needs it more).
local mod = "SUPER"

-- 🛑 EDITABLE SHORTCUTS (Settings > Keyboard): BEFORE any hl.bind. Every shortcut goes through ONE place, here:
-- Super alone, the digits of the desktops, the mouse, and the shortcuts the user creates to open an application.
-- Switch `raccourcis` on (file ~/.config/coquille/raccourcis.conf, line « actif = oui », format of the
-- door coquille/src/switches.rs, drift test `shortcuts_read_by_hyprland`) ⇒ the table
-- ~/.config/coquille/raccourcis.lua (default ⇒ new, written by the coquille ALONE, coquille/src/bus/hypr_shortcuts.rs):
--   ["SUPER + E"] = "SUPER + F5"             other keys;            = "none": no shortcut at all
--   ["SUPER + code:"] = "SUPER + ALT + code:"  the ten digits together (key codes 10 to 19)
--   ["app:foot.desktop"] = "SUPER + F6"      a shortcut of the user's own: opens that application
-- Off ⇒ original shortcuts, choices kept. `bind` = the ORIGINAL hl.bind (kept if the Lua state survives a reload:
-- never a wrapper wrapped). `changer` = the same table applied LIVE (Settings calls it, never a second way).
coquille_raccourcis = { touches = {}, actions = {}, bind = rawget(_G, "coquille_raccourcis") and coquille_raccourcis.bind or hl.bind }
do
  local r = coquille_raccourcis
  -- Keys in force for the default `k` (nil = none).
  function r.choisi(k)
    local famille, chiffre = k:match("^(.*code:)(1%d)$")
    local n = r.touches[k]
    if not n and famille and r.touches[famille] then
      n = r.touches[famille]
      if n ~= "none" then n = n .. chiffre end
    end
    if n == "none" or (not n and k:sub(1, 4) == "app:") then return nil end
    return n or k
  end
  function r.poser(k)
    local n, a = r.choisi(k), r.actions[k]
    if not n then return end
    -- A key alone acts on its release; the combination that replaces it acts at once, like every other.
    local o = a.o
    if o and o.release and n ~= k then o = nil end
    return r.bind(n, a.d, o)
  end
  function r.applis()
    for k in pairs(r.touches) do
      if k:sub(1, 4) == "app:" and not r.actions[k] then
        r.actions[k] = { d = hl.dsp.exec_cmd(coquille("lanceur", "appli:" .. k:sub(5))) }
      end
    end
  end
  -- 🛑 ALL removals BEFORE any binding: otherwise a chain (E ⇒ F then F ⇒ G) would remove the key just bound.
  function r.changer(touches)
    local avant, change = {}, {}
    for k in pairs(r.actions) do avant[k] = r.choisi(k) end
    r.touches = touches
    r.applis()
    for k in pairs(r.actions) do
      if r.choisi(k) ~= avant[k] then
        change[#change + 1] = k
        if avant[k] then hl.unbind(avant[k]) end
      end
    end
    for _, k in ipairs(change) do r.poser(k) end
  end
  local dossier = os.getenv("HOME") .. "/.config/coquille/"
  local c = io.open(dossier .. "raccourcis.conf")
  local actif = c and c:read("a"):find("actif = oui", 1, true)
  if c then c:close() end
  local f = actif and io.open(dossier .. "raccourcis.lua")
  if f then f:close(); r.touches = dofile(dossier .. "raccourcis.lua") or {} end
  r.applis()
  for k in pairs(r.actions) do r.poser(k) end
  hl.bind = function(k, d, o)
    r.actions[k] = { d = d, o = o }
    return r.poser(k)
  end
  -- Typing a combination (Settings > Keyboard): submap WITHOUT a shortcut, the keys go to the window. An
  -- empty submap is not registered (measured): Ctrl+Alt+Esc leaves it if the coquille did not.
  hl.define_submap("coquille-saisie", function() r.bind("CTRL + ALT + Escape", hl.dsp.submap("reset")) end)
end

-- OUT OF SIGHT AND BACK (minimised, or put away by « show the desktop »): ONE way out, ONE way back, whoever asks (the
-- coquille, a program's own button, Super+D). A window comes back to the desktop it left when a screen shows it, else to
-- the desktop in front of the user. Paid on 30/12: minimised on one screen, it came back on the screen of the dock.
local depart = {}
local function cacher(w, ou)
  if not w or w.workspace.name == ou then return end
  if w.workspace.name:sub(1, 8) ~= "special:" then depart[w.address] = w.workspace.name end
  hl.dispatch(hl.dsp.window.move({ window = w, workspace = ou, follow = false }))
end
local function ramener(w)
  if not w then return end
  local d, bureau = depart[w.address], hl.get_active_workspace().name
  for _, m in ipairs(hl.get_monitors()) do
    if m.active_workspace and m.active_workspace.name == d then bureau = d end
  end
  depart[w.address] = nil
  hl.dispatch(hl.dsp.window.move({ window = w, workspace = bureau, follow = false }))
end
hl.on("window.close", function (w) depart[w.address] = nil end)

-- Show the desktop (Super+D, Super+M): toggle WITHOUT polling. The windows of the current workspace go into the special
-- workspace « bureau-cache »; at the 2nd press (cache not empty), they come back.
local function montrer_bureau()
  local ici = hl.get_active_workspace()
  local cache = hl.get_workspace("special:bureau-cache")
  if cache and not cache.is_empty then
    for _, w in ipairs(hl.get_windows({ workspace = cache })) do
      ramener(w)
    end
  else
    for _, w in ipairs(hl.get_windows({ workspace = ici })) do
      cacher(w, "special:bureau-cache")
    end
  end
end
-- 🛑 Exposed to the coquille (bottom-right hot corner: `hyprctl eval 'coquille_gestes.montrer_bureau()'`, coquille/src/corners):
-- the SAME function as Super+D, never a copy. Renaming = changing coins::LUA_BUREAU (Rust test bureau_par_la_fonction_de_super_d).
coquille_gestes = {
  montrer_bureau = montrer_bureau,
  reduire = function (w) cacher(hl.get_window(w), "special:coquille-reduites") end,
  ramener = function (w) ramener(hl.get_window(w)) end,
}

-- Close the workspace (Super+Ctrl+F4): its windows go to the previous workspace, then we go there (the empty workspace disappears).
local function fermer_bureau()
  local ici = hl.get_active_workspace()
  for _, w in ipairs(hl.get_windows({ workspace = ici })) do
    hl.dispatch(hl.dsp.window.move({ window = w, workspace = "e-1", follow = false }))
  end
  hl.dispatch(hl.dsp.focus({ workspace = "e-1" }))
end
coquille_gestes.fermer_bureau = fermer_bureau

-- While a menu or a panel of the coquille is open, every click is SAID to it (a click elsewhere closes it); the click still
-- does its work. Asked by `qui` when it opens, taken back when it closes: nothing at rest.
local suivent = {}
local function suivre_clics(oui, qui)
  local avant = next(suivent) ~= nil
  suivent[qui] = oui or nil
  oui = next(suivent) ~= nil
  if oui == avant then return end
  for _, bouton in ipairs({ "mouse:272", "mouse:273" }) do
    if oui then
      coquille_raccourcis.bind(bouton, hl.dsp.event("coquille-clic"), { non_consuming = true, ignore_mods = true })
    else
      hl.unbind(bouton)
    end
  end
end
coquille_gestes.suivre_clics = suivre_clics

-- A program that minimises itself (its own button) goes where the coquille's « Minimise » sends a window: the dock keeps
-- its icon and brings it back.
hl.on("window.minimize", function (w, oui)
  if oui then cacher(w, "special:coquille-reduites") else ramener(w) end
end)

-- Super+↓: maximised window ⇒ restored; otherwise floated, like « restore » under Windows.
local function restaurer()
  local w = hl.get_active_window()
  if not w then return end
  if w.fullscreen ~= 0 then
    -- ⚠️ `mode` MANDATORY: « unset » alone leaves the window maximised (measured in the VM on 28/11).
    hl.dispatch(hl.dsp.window.fullscreen({ mode = w.fullscreen == 1 and "maximized" or "fullscreen", action = "unset" }))
  else
    hl.dispatch(hl.dsp.window.float({ action = "toggle" }))
  end
end

-- Super alone opens the launcher, EXCEPT with sticky keys (Settings > Accessibility): there, Super pressed alone is the
-- first half of a combination typed one key after the other. Super+Space always opens it.
local function super_seule()
  local collantes = (hl.get_config("input.kb_options") or ""):find("coquille:sticky", 1, true)
  if collantes and coquille_raccourcis.choisi("Super_L") == "Super_L" then return end
  hl.dispatch(hl.dsp.exec_cmd(coquille("lanceur", "applications")))
end

hl.bind("Super_L", super_seule, { release = true }) -- aide: Launch an application (key alone)
hl.bind(mod .. " + space",  hl.dsp.exec_cmd(coquille("lanceur", "applications"))) -- aide: Launch an application
hl.bind(mod .. " + S",      hl.dsp.exec_cmd(coquille("lanceur", "applications"))) -- aide: Search for an application
hl.bind(mod .. " + Tab",    hl.dsp.exec_cmd(coquille("lanceur", "fenetres")))     -- aide: See all open windows
hl.bind(mod .. " + R",      hl.dsp.exec_cmd(coquille("lanceur", "applications"))) -- aide: Run an application
hl.bind(mod .. " + Return", hl.dsp.exec_cmd(terminal))                          -- aide: Open a terminal
-- Accessibility, Windows 11 gestures (Win+Plus / Win+Minus = magnifier, Win+Ctrl+Enter = Narrator): applied by
-- Settings WITHOUT opening the window (acces.rs).
-- 🛑 A digit or a sign is bound by its KEY CODE (`code:N` = the place of the key), never by the sign it types: on an
-- AZERTY keyboard the digits need Shift and « - » is the key of the 6, so `SUPER + 2` never fired (measured 27/12/2026).
-- code:21 and code:20 = the two keys left of Backspace; code:86 and code:82 = + and - of the number pad.
hl.bind(mod .. " + code:21", hl.dsp.exec_cmd(coquille("reglages", "acces:loupe+")))  -- aide: Magnifier: zoom in
hl.bind(mod .. " + code:20", hl.dsp.exec_cmd(coquille("reglages", "acces:loupe-")))  -- aide: Magnifier: zoom out
hl.bind(mod .. " + code:86", hl.dsp.exec_cmd(coquille("reglages", "acces:loupe+")))  -- aide: Magnifier: zoom in
hl.bind(mod .. " + code:82", hl.dsp.exec_cmd(coquille("reglages", "acces:loupe-")))  -- aide: Magnifier: zoom out
hl.bind(mod .. " + CTRL + Return", hl.dsp.exec_cmd(coquille("reglages", "acces:lecteur"))) -- aide: Screen reader (turn on or off)
-- Win+Ctrl+O = on-screen keyboard (squeekboard, started only while open); Win+Ctrl+L = live captions (dictation piece).
hl.bind(mod .. " + CTRL + O", hl.dsp.exec_cmd(coquille("reglages", "acces:clavier"))) -- aide: On-screen keyboard (open or close)
hl.bind(mod .. " + CTRL + L", hl.dsp.exec_cmd(coquille("dictee", "sous-titres")))    -- aide: Live captions (turn on or off)
hl.bind(mod .. " + E",      hl.dsp.exec_cmd(app("thunar")))                           -- aide: Open files
hl.bind(mod .. " + F1",     hl.dsp.exec_cmd(coquille("lanceur", "aide")))      -- aide: Show this help
hl.bind(mod .. " + Q",      hl.dsp.window.close())                              -- aide: Close the window
hl.bind("ALT + F4",         hl.dsp.window.close())                              -- aide: Close the window
hl.bind(mod .. " + SHIFT + space", hl.dsp.window.float({ action = "toggle" }))  -- aide: Float or tile the window
hl.bind(mod .. " + F",      hl.dsp.window.fullscreen())                         -- aide: Full screen
hl.bind(mod .. " + up",     hl.dsp.window.fullscreen({ mode = "maximized", action = "set" })) -- aide: Maximise the window (the bar stays)
hl.bind(mod .. " + down",   restaurer)                                          -- aide: Restore or float the window
hl.bind(mod .. " + left",   hl.dsp.window.move({ direction = "left" }))         -- aide: Snap the window to the left
hl.bind(mod .. " + right",  hl.dsp.window.move({ direction = "right" }))        -- aide: Snap the window to the right
hl.bind(mod .. " + SHIFT + up",    hl.dsp.window.move({ direction = "up" }))    -- aide: Snap the window to the top
hl.bind(mod .. " + SHIFT + down",  hl.dsp.window.move({ direction = "down" }))  -- aide: Snap the window to the bottom
hl.bind(mod .. " + SHIFT + left",  hl.dsp.window.move({ monitor = "-1" }))      -- aide: Send the window to the left screen
hl.bind(mod .. " + SHIFT + right", hl.dsp.window.move({ monitor = "+1" }))      -- aide: Send the window to the right screen
hl.bind(mod .. " + ALT + left",    hl.dsp.focus({ direction = "left" }))        -- aide: Go to the window on the left
hl.bind(mod .. " + ALT + right",   hl.dsp.focus({ direction = "right" }))       -- aide: Go to the window on the right
hl.bind(mod .. " + ALT + up",      hl.dsp.focus({ direction = "up" }))          -- aide: Go to the window above
hl.bind(mod .. " + ALT + down",    hl.dsp.focus({ direction = "down" }))        -- aide: Go to the window below
hl.bind(mod .. " + D",             montrer_bureau)                              -- aide: Show the desktop (and come back)
hl.bind(mod .. " + M",             montrer_bureau)                              -- aide: Show the desktop (and come back)
hl.bind(mod .. " + CTRL + left",   hl.dsp.focus({ workspace = "e-1" }))         -- aide: Previous desktop
hl.bind(mod .. " + CTRL + right",  hl.dsp.focus({ workspace = "e+1" }))         -- aide: Next desktop
hl.bind(mod .. " + CTRL + D",      hl.dsp.focus({ workspace = "empty" }))       -- aide: New empty desktop
hl.bind(mod .. " + CTRL + F4",     fermer_bureau)                               -- aide: Close the desktop (windows to the previous one)
-- Key codes 10 to 19 = the keys 1 to 0 of the top row, on every keyboard (see the magnifier above).
for i = 1, 10 do
  hl.bind(mod .. " + code:" .. (i + 9),         hl.dsp.focus({ workspace = i }))        -- aide: Go to desktop 1 to 10 (Super + digit)
  hl.bind(mod .. " + SHIFT + code:" .. (i + 9), hl.dsp.window.move({ workspace = i }))  -- aide: Send the window to desktop 1 to 10 (Super + Shift + digit)
end
hl.bind(mod .. " + X",             hl.dsp.exec_cmd(coquille("lanceur", "alimentation")))         -- aide: Lock, log out, restart, shut down
hl.bind(mod .. " + Escape",        hl.dsp.exec_cmd(coquille("lanceur", "alimentation")))         -- aide: Lock, log out, restart, shut down
hl.bind(mod .. " + V",             hl.dsp.exec_cmd(coquille("lanceur", "presse-papiers")))       -- aide: Clipboard history
hl.bind(mod .. " + period",        hl.dsp.exec_cmd(coquille("lanceur", "emojis")))               -- aide: Insert an emoji
hl.bind(mod .. " + semicolon",     hl.dsp.exec_cmd(coquille("lanceur", "emojis")))               -- aide: Insert an emoji
hl.bind(mod .. " + N",             hl.dsp.exec_cmd(coquille("notifications", "historique")))     -- aide: Notification centre
hl.bind(mod .. " + SHIFT + N",     hl.dsp.exec_cmd(coquille("notifications", "ne-pas-deranger"))) -- aide: Do not disturb
hl.bind(mod .. " + A",             hl.dsp.exec_cmd(coquille("tableau", "")))                     -- aide: Quick settings
hl.bind(mod .. " + G",             hl.dsp.exec_cmd(coquille("tableau", "")))                     -- aide: Dashboard
hl.bind(mod .. " + ALT + R",       hl.dsp.exec_cmd(coquille("tableau", "enregistrer")))          -- aide: Start or stop screen recording
hl.bind("CTRL + SHIFT + Escape",   hl.dsp.exec_cmd(coquille("tableau", "processus")))            -- aide: Task manager
hl.bind(mod .. " + I",             hl.dsp.exec_cmd(coquille("reglages", "son")))                 -- aide: Open settings
hl.bind(mod .. " + P",             hl.dsp.exec_cmd(coquille("reglages", "ecrans")))              -- aide: Display settings
hl.bind(mod .. " + K",             hl.dsp.exec_cmd(coquille("reglages", "ecrans")))              -- aide: Display settings
hl.bind(mod .. " + T",             hl.dsp.workspace.toggle_special("terminal")) -- aide: Drop-down terminal
hl.bind("ALT + Tab",               hl.dsp.window.cycle_next())                  -- aide: Switch to the next window
hl.bind(mod .. " + L",             hl.dsp.exec_cmd("/usr/lib/coquille/verrou.sh")) -- aide: Lock the screen
-- Capture (the coquille's capture piece, Windows' gestures): area on a frozen screen, whole screen, active window.
hl.bind(mod .. " + SHIFT + S",     hl.dsp.exec_cmd(coquille("capture", "zone")))                 -- aide: Capture an area, a window or the screen
hl.bind(mod .. " + SHIFT + T",     hl.dsp.exec_cmd(coquille("capture", "texte")))                -- aide: Copy the text of a screen area
hl.bind("Print",                   hl.dsp.exec_cmd(coquille("capture", "ecran")))                -- aide: Capture the whole screen
hl.bind(mod .. " + ALT + Print",   hl.dsp.exec_cmd(coquille("capture", "fenetre-active")))       -- aide: Capture the active window
hl.bind(mod .. " + H",             hl.dsp.exec_cmd(coquille("dictee", "")))                      -- aide: Dictate text (Esc stops)
-- Volume and music: the coquille's gauge (osd piece) changes the sound AND shows it; playerctl drives the player.
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd(coquille("osd", "volume:+5")), { locked = true, repeating = true }) -- aide: Volume up
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd(coquille("osd", "volume:-5")), { locked = true, repeating = true }) -- aide: Volume down
hl.bind("XF86AudioMute",        hl.dsp.exec_cmd(coquille("osd", "volume:muet")), { locked = true })                 -- aide: Mute
hl.bind("XF86MonBrightnessUp",   hl.dsp.exec_cmd(coquille("osd", "luminosite:+5")), { locked = true, repeating = true }) -- aide: Brightness up
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd(coquille("osd", "luminosite:-5")), { locked = true, repeating = true }) -- aide: Brightness down
hl.bind("XF86AudioPlay",        hl.dsp.exec_cmd("playerctl play-pause"),                      { locked = true }) -- aide: Play or pause
hl.bind("XF86AudioNext",        hl.dsp.exec_cmd("playerctl next"),                            { locked = true }) -- aide: Next track
hl.bind("XF86AudioPrev",        hl.dsp.exec_cmd("playerctl previous"),                        { locked = true }) -- aide: Previous track
hl.bind(mod .. " + mouse:272", hl.dsp.window.drag(),   { mouse = true })       -- aide: Move with the mouse (Super + left click)
hl.bind(mod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })       -- aide: Resize with the mouse (Super + right click)

-- The desktop stays when the graphics card restarts (official plugin, coquille/hyprland-gpu-survival.cpp; settings:
-- coquille/reprise.sh, handed over by hyprland-lancer.sh). `io.open` first: a missing plugin shows an error box. Guard 241.
do
  local f = "/usr/lib/coquille/hyprland-gpu-survival.so"
  local o = os.getenv("REPRISE_CARTE") == "1" and io.open(f)
  if o then o:close(); hl.plugin.load(f) end
end

-- 🛑 USER SETTINGS (mouse, keyboard, screens...): written by the COQUILLE alone (Settings, the socle's door
-- `reglages_hypr`) in ~/.config/coquille/hyprland.lua, loaded LAST to win over the defaults
-- above. NEVER write these settings here by hand: the coquille would not see them.
-- `io.open` BEFORE `require`: a missing file would make the whole config fail (measured on 29/11, --verify-config).
do
  local f = os.getenv("HOME") .. "/.config/coquille/hyprland.lua"
  local o = io.open(f)
  if o then o:close(); require(f) end
end
