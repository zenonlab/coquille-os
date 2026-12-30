-- WHAT THE PC SAYS OF ITSELF, read for both Hyprland configurations (hyprland.lua, the session; accueil.lua, the login
-- screen): keyboard and language. Written once by outils/installer.sh from what Windows had, then by the user.
-- 🛑 Paid on 23/12/2026: both files said kb_layout = "fr"; on anybody else's PC the password could not be typed.
-- NEVER a layout or a language in hyprland.lua or accueil.lua: read here (guard 200).
-- Sources: /etc/vconsole.conf (XKBLAYOUT, XKBVARIANT, XKBOPTIONS: vconsole.conf(5); a system installed before them has
-- KEYMAP alone, whose first word is the layout) and /etc/locale.conf (LANG). Nothing readable = Hyprland's own default.
local function lire(chemin)
  local t = {}
  local f = io.open(chemin)
  if not f then return t end
  for l in f:lines() do
    local k, v = l:match('^%s*([%u_]+)%s*=%s*"?([^"]*)"?%s*$')
    -- Only what a layout, an option or a locale is made of: a strange line gives nothing, never a broken configuration.
    if k and v:match("^[%w_,:.@-]*$") then t[k] = v end
  end
  f:close()
  return t
end

local c, l = lire("/etc/vconsole.conf"), lire("/etc/locale.conf")

-- WHERE THE SCREENS STAND, as Windows had them (30/12/2026: the second screen, on the left, was reached from the right).
-- /etc/coquille/ecrans, one line per screen: <bytes 8 to 15 of its EDID, in hex> <mode> <position>. The connector is ASKED to
-- the kernel (/sys/class/drm): a screen moved to another plug keeps its place. No file, no such screen = nothing, and the
-- `auto` rule of the configuration decides. Settings > Displays comes after and wins. Guard 234.
local function ecrans()
  local voulus, regles = {}, {}
  local f = io.open("/etc/coquille/ecrans")
  if not f then return regles end
  for ligne in f:lines() do
    local id, mode, place = ligne:match("^(%x+) (%d+x%d+@%d+) (%-?%d+x%-?%d+)$")
    if id and #id == 16 then voulus[id] = voulus[id] or {}; table.insert(voulus[id], { mode = mode, place = place }) end
  end
  f:close()
  local p = io.popen and io.popen("ls -d /sys/class/drm/card*-*/edid 2>/dev/null")
  if not p then return regles end
  for chemin in p:lines() do
    local e = io.open(chemin, "rb")
    local o = e and e:read(16)
    if e then e:close() end
    local memes = o and #o == 16 and voulus[(o:sub(9):gsub(".", function(x) return ("%02x"):format(x:byte()) end))]
    local v = memes and table.remove(memes, 1)   -- twin screens (same model, no serial number) share their bytes: ONE place each, never the same twice
    if v then
      regles[#regles + 1] = { output = chemin:match("/card%d+%-([^/]+)/edid$"), mode = v.mode .. ".5", position = v.place, scale = 1 }   -- .5: Windows cuts 59.94 to 59; the mode less than 1 Hz away is taken
    end
  end
  p:close()
  return regles
end

return {
  layout = c.XKBLAYOUT or (c.KEYMAP or ""):match("^%l+") or "",
  variant = c.XKBVARIANT or "",
  options = c.XKBOPTIONS or "",
  lang = l.LANG or "C.UTF-8",
  ecrans = ecrans(),
}
