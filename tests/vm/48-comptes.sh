# couvre: coquille/src/settings/users.rs coquille/src/settings/users_piece.rs coquille/motdepasse.sh coquille/comptes.sh coquille/fr.coquille.motdepasse.policy coquille/fr.coquille.comptes.policy coquille/theme/components.slint coquille/src/settings/people coquille/src/settings/common.slint
# plafond: 50
# --- Settings > Accounts (feature 12), like a user, BY NAME. Add « Essai Coquille » (account name
# suggested, password hidden) ⇒ administrator password ⇒ account created; « Rendre administrateur » ⇒ group
# wheel; « Supprimer » ⇒ account and folder removed. My password: changed after the CURRENT password
# (auth_self), then put back to « arch » by the clean-up (the other routes type it). The password NEVER goes as
# an argument: no process shows it (`ps`).
menage() { sudo -n userdel -r essai >/dev/null 2>&1; echo 'arch:arch' | sudo -n chpasswd; }
menage
pkill -USR1 hyprlock
fermer_fenetre coquille-reglages
ouvrir reglages comptes
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "« Nom complet »"' \
  && vert "accounts: page open, adding offered to the administrator" || ko "accounts: page or adding missing"
# Account name left EMPTY: the page derives it from the full name (« essai »), proof = the account created under this name.
cliquer_nom coquille-reglages "Nom complet"; wtype "Essai Coquille"
# 🛑 Password MADE at run time, never written in clear: the route arrives as the text of a `bash -c` by SSH, so
# ALL its text is in the arguments of a process; written in clear, the `ps` check below found itself
# (red at each run on 30/11, account created nonetheless).
MDP="essai-coquille-$((0 + 1))"
cliquer_nom coquille-reglages "Mot de passe du compte"; wtype "$MDP"
journal_repere
cliquer_nom coquille-reglages "Ajouter"
mdp_admin "comptes (ajout)"
# 🛑 We wait for the end EVENT (« Ajout du compte (code … ) » line of the journal, written when comptes.sh gives back
# control), never a guessed delay: 5 s were not enough on a cold VM (red of 01/12, account AND folder present
# right after). Then account and folder checked TOGETHER (useradd writes passwd before creating the folder).
attendre "$J | grep -q 'Adding the account (code'" 200
getent passwd essai >/dev/null && [ -d /home/essai ] \
  && vert "accounts: account created with its home folder" || ko "accounts: account missing ($({ getent passwd essai || echo 'no passwd'; } 2>&1 | extrait '' 3), $({ ls -d /home/essai 2>&1; } 2>&1 | extrait '' 3), $(journalctl --user -u coquille -o cat -n 30 --no-pager 2>&1 | extrait -i 'compte\|motdepasse' 2))"
_fuite=$(ps -eo pid,args | grep -F "$MDP" | grep -v grep)
[ -z "$_fuite" ] && vert "accounts: password never in a process argument" || ko "accounts: password SEEN as an argument: $({ echo "$_fuite" | cut -c1-160; } 2>&1 | extrait '' 3)"
attendre 'coquille ordi liste coquille-reglages 2>/dev/null | grep -q "Rendre administrateur : essai"' || ko "accounts: account not shown"
cliquer_nom coquille-reglages "Rendre administrateur : essai"
mdp_admin "comptes (admin)"
attendre 'id -nG essai | grep -qw wheel' 50 && vert "accounts: administrator role given (wheel)" || ko "accounts: role not given"
cliquer_nom coquille-reglages "Supprimer : essai"
mdp_admin "comptes (suppression)"
attendre '! getent passwd essai >/dev/null' 50 && [ ! -d /home/essai ] && vert "accounts: account and folder deleted" || ko "accounts: account left"
avant=$(sudo -n getent shadow arch | cut -d: -f2)
cliquer_nom coquille-reglages "Nouveau mot de passe"; wtype "nouveau-mdp-1"
cliquer_nom coquille-reglages "Confirmer le mot de passe"; wtype "nouveau-mdp-1"
cliquer_nom coquille-reglages "Changer le mot de passe"
mdp_admin "comptes (mon mot de passe)"
attendre "[ \"\$(sudo -n getent shadow arch | cut -d: -f2)\" != '$avant' ]" 50 \
  && vert "accounts: my password changed (after the current password)" || ko "accounts: password unchanged"
menage
fermer_ouverte coquille-reglages
exit $rouge
