# couvre: coquille/src/settings/users.rs coquille/src/settings/users_piece.rs coquille/comptes.sh coquille/fr.coquille.comptes.policy coquille/src/settings/keys.rs coquille/src/settings/keys_piece.rs
# plafond: 45
# --- Automatic login BY ITS KEY (OS gap 15/21, code of 07/12, doc coquille-polices-connexion.md): `automatic-login on`
# runs `comptes.sh connexion-auto <me> 1` through pkexec (administrator password asked, typed by mdp_admin) ⇒
# /etc/coquille/greetd-auto.toml (greetd.toml + [initial_session] for MY account) and the drop-in
# greetd.service.d/zz-connexion-auto.conf, loaded by systemd (daemon-reload: listed in greetd's DropInPaths);
# `off` removes both. Delivered state = OFF (checked at the start, put back at the end). greetd is never restarted:
# the files apply at the next start only.
auto=/etc/coquille/greetd-auto.toml; drop=/etc/systemd/system/greetd.service.d/zz-connexion-auto.conf; sortie=/tmp/essai-connexion-auto.out
moi=$(id -un)
dropins() { systemctl show greetd.service -p DropInPaths --value 2>/dev/null; }
eteindre() { sudo -n rm -f "$auto" "$drop"; sudo -n systemctl daemon-reload; }
# cle <on|off>: the key asked in the background (its answer waits for comptes.sh), the password typed by name.
cle() { rm -f "$sortie"; timeout 40 coquille reglage automatic-login "$1" > "$sortie" 2>&1 & _p=$!
  mdp_admin "automatic login ($1)"; wait $_p; [ "$(cat "$sortie")" = "$1" ]; }
pkill -USR1 hyprlock
fermer_fenetre coquille-reglages
if [ -e "$auto" ] || [ -e "$drop" ]; then ko "automatic login: left ON by an earlier run ($({ ls "$auto" "$drop" 2>/dev/null | tr '\n' ' '; } 2>&1 | extrait '' 3))"; eteindre; fi
[ "$(coquille reglage lire automatic-login)" = off ] || ko "automatic login: not off at the start ($({ coquille reglage lire automatic-login 2>&1; } 2>&1 | extrait '' 3))"
cle on || ko "automatic login: key on not applied ($(extrait_fichier "$sortie" '' 3))"
grep -qx '\[initial_session\]' "$auto" 2>/dev/null && grep -qxF "user = \"$moi\"" "$auto" \
  && grep -qxF "ExecStart=/usr/bin/greetd --config $auto" "$drop" 2>/dev/null \
  && vert "automatic login: key on ⇒ greetd-auto.toml ([initial_session] for $moi) and its drop-in written" \
  || ko "automatic login: files after on ($(sudo -n cat "$auto" "$drop" 2>&1 | extrait '' 10))"
case "$(dropins)" in *zz-connexion-auto.conf*) vert "automatic login: drop-in loaded by systemd (daemon-reload)" ;;
  *) ko "automatic login: drop-in not loaded by systemd (DropInPaths: $({ dropins; } 2>&1 | extrait '' 3))" ;; esac
cle off || ko "automatic login: key off not applied ($(extrait_fichier "$sortie" '' 3))"
[ ! -e "$auto" ] && [ ! -e "$drop" ] && case "$(dropins)" in *zz-connexion-auto.conf*) false ;; *) true ;; esac \
  && vert "automatic login: key off ⇒ both files removed, drop-in unloaded (delivered state)" \
  || { ko "automatic login: still on after off ($({ ls "$auto" "$drop" 2>&1 | tr '\n' ' '; } 2>&1 | extrait '' 3); DropInPaths: $({ dropins; } 2>&1 | extrait '' 3))"; eteindre; }
fermer_fenetre coquille-reglages
rm -f "$sortie"
exit $rouge
