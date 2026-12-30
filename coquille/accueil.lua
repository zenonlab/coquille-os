-- Login screen (function 15, 30/11/2026): compositor of the WELCOME screen started by greetd under the `greeter` account
-- (`/etc/coquille/greetd.toml`, command `Hyprland --config /etc/coquille/accueil.lua`). It shows ONLY the coquille
-- in `accueil` mode (a single piece, Slint on the processor), then closes once it has opened the session: greetd
-- then starts the user's REAL session. Nothing stays in memory after login.
-- 🛑 No blur, no shadow, no animation: the login screen costs nothing to the graphics card.
-- Keyboard and language of THIS PC (coquille/pc.lua, placed by the package): `io.open` first, a missing file would fail
-- the whole configuration; without it, Hyprland's own default. NEVER a layout written here (guard 201).
local pc = { layout = "", variant = "", options = "", lang = "C.UTF-8", ecrans = {} }
do
  local f = "/usr/lib/coquille/pc.lua"
  local o = io.open(f)
  if o then o:close(); pc = dofile(f) end
end
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1 })
for _, e in ipairs(pc.ecrans) do hl.monitor(e) end   -- each screen where Windows had it (pc.lua)
hl.env("LANG", pc.lang)
hl.env("XCURSOR_THEME", "capitaine-cursors")

hl.config({
  general = { border_size = 1, col = { active_border = "rgb(7dcfff)", inactive_border = "rgb(2a2e42)" } },
  decoration = { rounding = 12, shadow = { enabled = false }, blur = { enabled = false } },
  animations = { enabled = false },
  misc = { force_default_wallpaper = 0, disable_hyprland_logo = true, disable_splash_rendering = true, background_color = "rgb(16161e)",
    disable_watchdog_warning = true },  -- started bare on purpose (accueil.sh judges its end): no red line on the login screen,
  ecosystem = { no_update_news = true, no_donation_nag = true },
  input = { kb_layout = pc.layout, kb_variant = pc.variant, kb_options = pc.options },
})

hl.window_rule({ name = "accueil-coquille", match = { class = "^coquille-accueil$" }, float = true, center = true })

-- The coquille ends (session opened, or failure) ⇒ the welcome compositor closes: greetd takes over again.
-- 🛑 Its log (refused logins, AT-SPI actions, failures) MUST go to the system journal: `systemd-cat -t
-- coquille-accueil` (systemd-cat(1)). Started bare, its output was LOST (30/11/2026: red of route 51 without a trace).
-- Lire : `journalctl -t coquille-accueil`. Garde : tests/statique/44-accueil-journal.sh.
hl.on("hyprland.start", function ()
  hl.exec_cmd("sh -c 'systemd-cat -t coquille-accueil coquille accueil; hyprctl dispatch \"hl.dsp.exit()\"'")
end)
