#!/bin/sh
# Accounts of the computer (Settings > Accounts, function 12, 30/11/2026). Run as ROOT by
# `pkexec /usr/lib/coquille/comptes.sh …` (polkit action fr.coquille.comptes, auth_admin). Tools = shadow (useradd,
# userdel, gpasswd, chpasswd; man pages read on 30/11). Administrator = member of the `wheel` group (Arch's sudo and polkit).
#   ajouter <login> <full name> <0|1 admin>     account + home folder; password = 1 line on standard input
#   supprimer <login>                            account AND home folder removed
#   admin <login> <0|1>                          gives or removes the administrator role
#   connexion-auto <login> <0|1>                 automatic login on (greetd `[initial_session]`, gap 15/21) or off
#     ON = /etc/coquille/greetd-auto.toml (copy of /etc/coquille/greetd.toml + `[initial_session]`, greetd(5): run ONCE
#     at start-up, the welcome screen after a logout) + drop-in zz-connexion-auto.conf giving it to greetd (sorted
#     after the package's coquille.conf, systemd.unit(5): its ExecStart wins). OFF = both removed. Next start-up.
#     🛑 The caller's OWN account only (another person's session opened without them = refused, code 3). Paths read
#     by coquille/src/settings/users.rs (AUTOLOGIN_*; test `autologin_paths_same_as_the_script`).
# 🛑 ROOT script called with ARGUMENTS: each one VALIDATED here. Refused: system account (uid < 1000), oneself for
#    deleting or losing the administrator role (the computer would be left without an administrator), invalid name.
# Codes: 0 done · 2 argument refused · 3 forbidden action (oneself, system account) · 4 account existing or missing
#        · 5 no Hyprland session file to open automatically.
set -eu
appelant=$(getent passwd "${PKEXEC_UID:?call outside pkexec refused}" | cut -d: -f1)
login_ok() { printf '%s' "$1" | grep -Eqx '[a-z_][a-z0-9_-]{0,31}'; }
humain() { u=$(getent passwd "$1" | cut -d: -f3); [ -n "$u" ] && [ "$u" -ge 1000 ] && [ "$u" -lt 60000 ]; }
c=${1:-}; l=${2:-}
login_ok "$l" || { echo "account name refused: $l" >&2; exit 2; }
case "$c" in
  ajouter)
    nom=${3:-}; a=${4:-0}
    case "$nom" in *:*|*,*) echo "full name refused" >&2; exit 2 ;; esac
    case "$a" in 0|1) ;; *) exit 2 ;; esac
    getent passwd "$l" >/dev/null && { echo "account exists: $l" >&2; exit 4; }
    IFS= read -r mdp || true
    case "$mdp" in ''|*:*) echo "password refused" >&2; exit 2 ;; esac
    if [ "$a" = 1 ]; then useradd -m -c "$nom" -G wheel "$l"; else useradd -m -c "$nom" "$l"; fi
    printf '%s:%s\n' "$l" "$mdp" | chpasswd ;;
  supprimer)
    humain "$l" || { echo "system or missing account: $l" >&2; exit 3; }
    [ "$l" != "$appelant" ] || { echo "cannot delete one's own account" >&2; exit 3; }
    userdel -r "$l" ;;
  admin)
    a=${3:-}
    humain "$l" || { echo "system or missing account: $l" >&2; exit 3; }
    case "$a" in
      1) gpasswd -a "$l" wheel >/dev/null ;;
      0) [ "$l" != "$appelant" ] || { echo "cannot remove one's own administrator role" >&2; exit 3; }
         gpasswd -d "$l" wheel >/dev/null ;;
      *) exit 2 ;;
    esac ;;
  connexion-auto)
    a=${3:-}
    humain "$l" || { echo "system or missing account: $l" >&2; exit 3; }
    [ "$l" = "$appelant" ] || { echo "automatic login only for one's own account" >&2; exit 3; }
    auto=/etc/coquille/greetd-auto.toml
    d=/etc/systemd/system/greetd.service.d
    case "$a" in
      1)
        cmd=$(sed -n 's/^Exec=//p' /usr/share/wayland-sessions/hyprland-coquille.desktop 2>/dev/null | head -n 1 | sed 's/ %[A-Za-z]//g')
        case "$cmd" in ''|*'"'*|*'\'*) echo "no usable Hyprland session file" >&2; exit 5 ;; esac
        mkdir -p "$d"
        { cat /etc/coquille/greetd.toml; printf '\n[initial_session]\ncommand = "%s"\nuser = "%s"\n' "$cmd" "$l"; } > "$auto.tmp"
        mv "$auto.tmp" "$auto"
        printf '[Service]\nExecStart=\nExecStart=/usr/bin/greetd --config %s\n' "$auto" > "$d/zz-connexion-auto.conf.tmp"
        mv "$d/zz-connexion-auto.conf.tmp" "$d/zz-connexion-auto.conf" ;;
      0) rm -f "$d/zz-connexion-auto.conf" "$auto" ;;
      *) exit 2 ;;
    esac
    systemctl daemon-reload ;;
  *) echo "usage: comptes.sh ajouter <login> <nom> <0|1> | supprimer <login> | admin <login> <0|1> | connexion-auto <login> <0|1>" >&2; exit 2 ;;
esac
