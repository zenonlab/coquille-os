# Pareto law: no blur, no shadow, no transparency, anywhere.
# couvre: hyprland.lua hyprlock.conf *.css *.conf
# sabotage: blur re-enabled in a copy of hyprland.lua
. "$(dirname "$0")/commun.sh"
pareto() { d=$1
  grep -Eq 'blur *= *\{ *enabled *= *false' "$d/hyprland.lua" || return 1
  grep -Eq 'shadow *= *\{ *enabled *= *false' "$d/hyprland.lua" || return 1
  grep -Eq '(active|inactive)_opacity *= *0' "$d/hyprland.lua" && return 1
  grep -Eq 'blur_passes *= *[1-9]' "$d/hyprlock.conf" && return 1
  grep -Eiq 'rgba\(|opacity *:|alpha' "$d"/*.css && return 1
  return 0; }
pareto "$racine" && ok "Pareto law: no blur, no shadow, no transparency" || ko "Pareto law broken (blur, shadow or transparency)"
t=$(mktemp -d); cp "$racine"/*.lua "$racine"/*.conf "$racine"/*.css "$t"/
sed -i 's/blur = { enabled = false }/blur = { enabled = true }/' "$t/hyprland.lua"
pareto "$t" && ko "Pareto guard BLIND: a re-enabled blur passes" || ok "Pareto guard seen red on a re-enabled blur"
rm -rf "$t"
exit $rouge
