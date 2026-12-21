# Closing a window by its class, « Escape if it is active » and the journal since a marker = `fermer_fenetre` / `echap_si` / `journal_repere` of tests/vm/commun.sh
# ONLY (30/11/2026: 34 and 11 copies in the routes, anti-copy audit). A copy in a route = RED; a helper
# called in an `attendre` string = RED (sh -c does not know the route's functions: test always false).
# couvre: tests/vm
# sabotage: the closing copied into a route ; the conditional Escape copied ; a helper in attendre ; the journal copied ; the screen field copied
. "$(dirname "$0")/commun.sh"
# ⚡ ONE grep per pattern on ALL the routes (04/12: 14 greps PER route ≈ 1,700 processes, the static step over
# budget). trouve <grep option> <pattern> <message> <routes…>: « route: message », once per file, outside comments.
trouve() { o=$1 m=$2 x=$3; shift 3
  grep -H"$o" -e "$m" "$@" 2>/dev/null | grep -v '^[^:]*:[[:space:]]*#' | cut -d: -f1 | sort -u | sed "s|^.*/||; s|\$| : $x|"; }
fautes() {   # fautes <routes folder>
  set -- "$1"/[0-9]*.sh
  trouve G 'hl\.dsp\.window\.close' "closing copied (fermer_fenetre)" "$@"
  trouve G 'activewindow | grep -q "class: [^"]*" && wtype -k Escape' "conditional Escape copied (echap_si)" "$@"
  trouve E 'journalctl --user -u coquille(\.service)? --since "?@|^journal\(\) \{|_debut=' "journal reading copied (journal_repere)" "$@"
  for g in 'exec_cmd("thunar /home/arch/Images")=thunar_images' 'smaps_rollup=awww_pss' "grep -c '\"type\": \"pre\"'=instantanes_avant" \
    'grep -q "config ok"=config_hypr_ok' "grep -qx Essai-Coquille' 100=wifi_reglages" 'awww kill=awww_arret' 'champ() { hyprctl monitors=ecran_champ'; do
    trouve F "${g%=*}" "gesture copied (${g##*=})" "$@"; done
  trouve E "attendre ['\"][^'\"]*(fermer_fenetre|echap_si)" "helper in an attendre string" "$@"
}
v="$racine/tests/vm"
f=$(fautes "$v")
[ -z "$f" ] && ok "routes: closing and conditional Escape through the helpers of commun.sh only" || ko "$(echo "$f" | tr '\n' ';')"
grep -q '^fermer_fenetre()' "$v/commun.sh" && grep -q '^echap_si()' "$v/commun.sh" && ok "commun.sh provides fermer_fenetre and echap_si" || ko "fermer_fenetre or echap_si missing from commun.sh"
t=$(mktemp -d)
printf "hyprctl dispatch 'hl.dsp.window.close({ window = \"class:thunar\" })' >/dev/null\n" > "$t/97-a.sh"
printf 'hyprctl activewindow | grep -q "class: coquille-reglages" && wtype -k Escape\n' > "$t/98-b.sh"
printf "attendre 'echap_si coquille-lanceur'\n" > "$t/99-c.sh"
printf 'J="journalctl --user -u coquille --since @$(date +%%s) --no-pager -o cat"\n' > "$t/96-d.sh"
printf 'pss=$(awk "/^Pss:/" /proc/1/smaps_rollup)\n' > "$t/95-e.sh"
printf 'champ() { hyprctl monitors | awk 1; }\n' > "$t/94-f.sh"
[ "$(fautes "$t" | wc -l)" -eq 6 ] && ok "guard seen red on its 6 sabotages (closing, Escape, helper in attendre, journal, pair gesture, screen field)" || ko "guard BLIND: $(fautes "$t" | wc -l) sabotage(s) out of 6"
rm -rf "$t"
exit $rouge
