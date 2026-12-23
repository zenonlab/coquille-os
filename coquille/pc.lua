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
return {
  layout = c.XKBLAYOUT or (c.KEYMAP or ""):match("^%l+") or "",
  variant = c.XKBVARIANT or "",
  options = c.XKBOPTIONS or "",
  lang = l.LANG or "C.UTF-8",
}
