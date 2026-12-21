# AUTOMATIC UPDATE, SAFE BY CONSTRUCTION (operator 07/12/2026: « sûr et certain, sinon ça passe pas »; doc
# coquille-maj-auto.md). Three structural invariants no unit test sees:
#  1. NEVER a reboot in the update path (root scripts, initramfs trial, the pass): kernel, mesa, Hyprland act at the
#     user's next startup, said once; a reboot/poweroff/kexec/shutdown or a `systemctl restart|reboot|isolate` there = RED.
#  2. Hyprland HELD: the IgnorePkg line of the installer and of the VM are the SAME, and cover every name maj-auto.sh
#     requires (its `for p in …` list, single source) — otherwise the automatic update refuses (code 7) or, worse, a
#     system installed without the hold would move Hyprland unguarded.
#  3. maj-auto.sh never reads another pacman.conf (`--config`): only maj-hyprland.sh drops IgnorePkg, after the check.
# couvre: coquille/maj-auto.sh coquille/maj-auto-retour.sh coquille/maj-hyprland.sh coquille/maj-demarrage-ok.sh coquille/essai-demarrage.sh coquille/src/settings/updates_auto.rs outils/installer.sh vm_theme.sh
# sabotage: a reboot added to maj-auto.sh ; the VM's IgnorePkg line without hypr* ; --config added to maj-auto.sh
. "$(dirname "$0")/commun.sh"
c=$racine/coquille
chemin="$c/maj-auto.sh $c/maj-auto-retour.sh $c/maj-hyprland.sh $c/maj-demarrage-ok.sh $c/essai-demarrage.sh $c/src/settings/updates_auto.rs"
km=$(memo_cle $chemin "$racine/outils/installer.sh" "$racine/vm_theme.sh")
if memo_lire 132-maj-gardee "$km" >/dev/null; then ok "automatic update guarded (kept verdict)"; exit 0; fi
redemarre() {   # redemarre <files>...: « file:line » of a code line (comments skipped) that restarts the machine or the session
  awk '{ l = $0; if (l ~ /^[[:space:]]*(#|\/\/)/) next
         if (l ~ /(^|[^A-Za-z_-])(reboot|poweroff|kexec|shutdown)([^A-Za-z_]|$)/ || l ~ /systemctl[^"]*[[:space:]](restart|reboot|isolate)/) print FILENAME ":" FNR }' "$@"
}
retenus() { grep -o "IgnorePkg = [^/']*" "$1" | head -1 | sed 's/^IgnorePkg = //; s/[[:space:]]*$//'; }
exiges() { sed -n 's/^for p in \(.*\); do$/\1/p' "$1" | head -1; }
couvre() {   # couvre <entries> <names>: every name matches one entry (pacman.conf globs)
  set -f
  for _n in $2; do
    _h=no
    for _p in $1; do case $_n in $_p) _h=yes ;; esac; done
    if [ "$_h" = no ]; then set +f; return 1; fi
  done
  set +f
}
autre_conf() { grep -v '^[[:space:]]*#' "$1" | grep -n -- '--config'; }
# shellcheck disable=SC2086
r=$(redemarre $chemin)
[ -z "$r" ] && ok "automatic update: no reboot anywhere in its path" || ko "automatic update path restarts something: $(echo "$r" | sed "s|$racine/||" | tr '\n' ' ')"
i=$(retenus "$racine/outils/installer.sh"); v=$(retenus "$racine/vm_theme.sh"); e=$(exiges "$c/maj-auto.sh")
[ -n "$i" ] && [ "$i" = "$v" ] && [ -n "$e" ] && couvre "$i" "$e" \
  && ok "Hyprland held: installer and VM write « IgnorePkg = $i », it covers « $e » (maj-auto.sh)" \
  || ko "Hyprland hold: installer « $i », VM « $v », required by maj-auto.sh « $e »"
[ -z "$(autre_conf "$c/maj-auto.sh")" ] && ok "maj-auto.sh reads the real pacman.conf only" \
  || ko "maj-auto.sh passes --config (IgnorePkg could be dropped): $(autre_conf "$c/maj-auto.sh" | tr '\n' ' ')"
t=$(mktemp -d)
{ cat "$c/maj-auto.sh"; echo 'systemctl reboot'; } > "$t/a.sh"
sed 's/hypr\* //' "$racine/vm_theme.sh" > "$t/v.sh"
{ cat "$c/maj-auto.sh"; echo 'pacman --config /tmp/x.conf -Syu'; } > "$t/c.sh"
[ -n "$(redemarre "$t/a.sh")" ] && ! couvre "$(retenus "$t/v.sh")" "$e" && [ -n "$(autre_conf "$t/c.sh")" ] \
  && ok "guard 132 seen red on its three sabotages" || ko "guard 132 blind on a sabotage (reboot, hold, --config)"
rm -rf "$t"
[ "$rouge" -eq 0 ] && memo_garder 132-maj-gardee "$km" vert
exit $rouge
