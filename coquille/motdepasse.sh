#!/bin/sh
# Changes the password of the user WHO CALLS (Settings > Accounts, function 12, 30/11/2026). Run as ROOT by
# `pkexec /usr/lib/coquille/motdepasse.sh` (polkit action fr.coquille.motdepasse, auth_self: polkit requires the
# user's CURRENT password). New password = ONE line on standard input (in-memory file on the coquille's
# side, never on disk nor as an argument: `ps` would show it). Tool = chpasswd (man chpasswd(8) read on 30/11).
# 🛑 The account is NEVER an argument: it is PKEXEC_UID's (man pkexec(1)); impossible to change someone
#    else's through this script. Codes: 0 done · 2 refused (account, empty password or one with « : »/newline).
set -eu
uid=${PKEXEC_UID:?call outside pkexec refused}
login=$(getent passwd "$uid" | cut -d: -f1)
[ -n "$login" ] || { echo "account not found: $uid" >&2; exit 2; }
IFS= read -r mdp || true
case "$mdp" in ''|*:*) echo "password refused" >&2; exit 2 ;; esac
printf '%s:%s\n' "$login" "$mdp" | chpasswd
