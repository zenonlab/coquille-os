# VM routes: a trial account (`useradd`) belongs to ONE route only. Two routes that create the same account
# hinder each other through the background queue (01/12: 48-comptes and 51-connexion both created « essai »; the cleanup of one,
# session still alive, could leave the account to the other).
# couvre: tests/vm
# sabotage: two routes that create the same account
. "$(dirname "$0")/commun.sh"
doublons() {   # doublons <folder>: accounts created by more than one route (comments excluded)
  for f in "$1"/*.sh; do
    # useradd AND userdel: an account created by the PAGE (48) appears only in the cleanup.
    grep -oE 'user(add|del)[^;&|>]*' "$f" 2>/dev/null | grep -v '^[[:space:]]*#' | awk '{print $NF}' | sort -u | sed "s|\$| $(basename "$f")|"
  done | awk '{n[$1]++; p[$1] = p[$1] " " $2} END {for (c in n) if (n[c] > 1) print c ":" p[c]}'
}
d=$(doublons "$racine/tests/vm")
[ -z "$d" ] && ok "trial accounts: one route per account" || ko "trial account created by several routes: $d"
# Sabotage = the EXACT shape of the defect of 01/12: one creates through the page and names the account only at cleanup.
t=$(mktemp -d); printf 'menage() { sudo -n userdel -r double >/dev/null 2>&1; }\n' > "$t/01-a.sh"; printf 'sudo -n useradd -m double && echo x\n' > "$t/02-b.sh"
[ -n "$(doublons "$t")" ] && ok "trial accounts guard seen red on sabotage" || ko "trial accounts guard BLIND"
rm -rf "$t"
exit $rouge
