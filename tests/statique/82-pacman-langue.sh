# PACMAN OUTPUT READ = LC_ALL=C (02/12/2026). The VM speaks French: pacman translates its messages there. 58-depot-local
# searched « invalid or corrupted package » and read « Des erreurs se sont produites… »: altered package properly REFUSED,
# route wrongly RED. Same trap already paid in vm_theme.sh (`LC_ALL=C pacman -Qoq`). Any output of
# `pacman -S/-U/-R` CAPTURED (`$(…)`) in a route or a VM script MUST go through LC_ALL=C. No exception.
# couvre: tests/vm vm_theme.sh vm_emballage.sh vm_coquille.sh
# sabotage: an output of pacman -S captured without LC_ALL=C ; « pacman -Ss » quoted in a text = not a command
. "$(dirname "$0")/commun.sh"
defauts() {   # defauts <files...>: pacman captures in the machine's language, one line each
  grep -nE '\$\(([A-Za-z_]+=[^ ]+ )*(sudo -[nS] )?(env ([A-Z_]+=[^ ]+ )+)?pacman [^)]*-[SUR]' "$@" | grep -vE '^[^:]*:[0-9]+:[[:space:]]*#' | grep -v 'LC_ALL=C' || true
}
d=$(defauts "$racine"/tests/vm/*.sh "$racine"/vm_theme.sh "$racine"/vm_emballage.sh "$racine"/vm_coquille.sh)
[ -z "$d" ] && ok "pacman output read with LC_ALL=C (messages never translated)" \
  || ko "pacman output read in the machine's language: $(echo "$d" | cut -c1-160 | tr '\n' ';')"
t=$(mktemp)
printf 'r=$(sudo -n pacman -Swdd --noconfirm coquille 2>&1)\n' > "$t"
[ -n "$(defauts "$t")" ] && ok "pacman language guard seen red on a translated capture" || ko "pacman language guard BLIND"
printf 'x=$(sh -c "$J" | grep "pacman -Ss")\n' > "$t"
[ -z "$(defauts "$t")" ] && ok "pacman language guard silent on a text that quotes pacman" || ko "pacman language guard: false positive on a text"
rm -f "$t"
exit $rouge
