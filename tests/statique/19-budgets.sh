# Time budgets of the bench (operator, 29/11/2026: « make it impossible by design for it to take so much
# time »): SINGLE SOURCE assay.conf (`budget`, `exceptions`, `after-budget` of each step; since 04/12, values
# taken IDENTICALLY from the old tests/banc/budgets.txt) + `# plafond:` of each VM route. Here:
# 1. RATCHET: no budget nor route ceiling HIGHER than at the last commit (shorten, never raise);
# 2. HARD CEILING: no step beyond 20 s, outside the CLOSED list below; never a package built;
# 3. the « fresh zone » exception is elected ONLY on the measured restoration of the zone.
# Each step measured and judged on its budget (alarm, never stop): assay itself (CONTRACT.md C13).
# couvre: assay.conf tests/banc tests/vm vm_coquille.sh vm_emballage.sh vm_theme.sh coquille/outils/chantier.sh .gitattributes tests/banc.sh
# sabotage: a raised budget, the proof of the last raise reused, a raised route ceiling, a slow step outside the list, a built package, the fresh zone taken by default, the restoration word no longer written by chantier.sh
. "$(dirname "$0")/commun.sh"
# budgets <assay.conf>: « name ms » per budget (step, typed exceptions, and `after-budget` named <step>-apres).
budgets() { awk '/^step / {s = $2} /^budget / {print s, $2} /^after-budget / {print s "-apres", $2}
  /^exceptions / {for (i = 2; i < NF; i += 2) print $i, $(i + 1)}' "$1"; }
# preuves <assay.conf>: « step<TAB>proof » per `budget-revised` line.
preuves() { awk '/^step / {s = $2} /^budget-revised / {sub(/^budget-revised +/, ""); print s "\t" $0}' "$1"; }
releves() {   # releves <assay.conf> <assay.conf before> <vm folder> <vm folder before>
  # A raise passes ONLY with a NEW `budget-revised '<Pareto proof>'` on its step (assay C13, 18/12: « a requirement can
  # be revised », never silently): no proof, or the proof of the last raise, is a raise refused.
  budgets "$2" > "$t/b-avant"; preuves "$2" > "$t/p-avant"; preuves "$1" > "$t/p-apres"
  budgets "$1" | awk -v PA="$t/p-avant" -v PN="$t/p-apres" 'BEGIN {
      while ((getline l < PA) > 0) { i = index(l, "\t"); pa[substr(l, 1, i - 1)] = substr(l, i + 1) }
      while ((getline l < PN) > 0) { i = index(l, "\t"); pn[substr(l, 1, i - 1)] = substr(l, i + 1) } }
    NR == FNR {a[$1] = $2; next}
    ($1 in a) && $2 > a[$1] && (pn[$1] == "" || pn[$1] == pa[$1]) {print "budget raised without a new budget-revised proof: " $1 " " a[$1] " -> " $2 " ms"}' "$t/b-avant" -
  (cd "$4" 2>/dev/null && grep -H '^# plafond:' [0-9]*-*.sh) > "$t/plafonds-avant" || : > "$t/plafonds-avant"
  (cd "$3" && grep -H '^# plafond:' [0-9]*-*.sh) | awk -F'[: ]+' 'NR == FNR {a[$1] = $4; next} ($1 in a) && $4 > a[$1] {print "ceiling raised: " $1 " " a[$1] " -> " $4 " s"}' "$t/plafonds-avant" -
}
# CLOSED list beyond 20 s: bureau-paquets (network: pacman downloads), vm (SUM of the foreground routes,
# each under its `# plafond:`), programme-zone-neuve (WSL restarted, empty zone: operator's agreement on 01/12) and
# rust-dependances (a changed Cargo.* redoes all our crates).
lourds() { budgets "$1" | awk '$2 > 20000 && $1 != "bureau-paquets" && $1 != "vm" && $1 != "programme-zone-neuve" && $1 != "rust-dependances" { print "slow step: " $1 " " $2 " ms (ceiling 20000)" }'; }
paquet_construit() { grep -nE 'makepkg|-Paquet' "$@" 2>/dev/null | grep -vE '^[^:]*:[0-9]+:[[:space:]]*#' | sed 's/^/package built by the bench: /'; }
# The fresh zone exception is elected ONLY on the measured restoration (never by default: it would cover any
# slow build): ONE election line in rust.sh (the bench's only build since 08/12), behind the grep of « libraries
# restored », a word that chantier.sh MUST write when restoring (05/12: message translated on one side only, dead).
zone_neuve() { [ "$(grep -c 'assay-budget programme-zone-neuve' "$1")" = 1 ] \
  && grep -q "^  grep -q 'libraries restored' /tmp/banc-rust-construction.txt && echo \"assay-budget programme-zone-neuve\"; }$" "$1" \
  && grep -v '^[[:space:]]*#' "$2" | grep -q 'echo "libraries restored from D: in' \
  || echo "programme-zone-neuve elected without the zone's restoration (or chantier.sh no longer writes it)"; }
t=$(mktemp -d); mkdir -p "$t/avant/vm" "$t/sab/vm"
# ⚡ The last commit's state through `git show` + `git grep` (34 + 128 ms), NEVER `git archive`: .git is on /mnt/c,
# each archive cost ~1 s there (measured on 04/12: check 2.4 s ⇒ the static step over budget). assay.conf missing from
# the last commit (introduction) ⇒ compared with itself. Ceilings before: ONE file per route, reduced to its line
# `# plafond:` (the only one read by releves).
G() { git -c safe.directory='*' -C "$racine" "$@"; }
G show HEAD:assay.conf > "$t/avant/assay.conf" 2>/dev/null || cp "$racine/assay.conf" "$t/avant/assay.conf"
G grep -e '^# plafond:' HEAD -- 'tests/vm/[0-9]*-*.sh' 2>/dev/null | sed 's|^HEAD:tests/vm/||' > "$t/plafonds-git"
[ -s "$t/plafonds-git" ] || ko "budgets: routes of the last commit unreadable (ceilings ratchet not measured)"
while IFS= read -r l; do printf '%s\n' "${l#*.sh:}" > "$t/avant/vm/${l%%.sh:*}.sh"; done < "$t/plafonds-git"
P="$racine/tests/banc/assay/rust.sh"; C="$racine/coquille/outils/chantier.sh"
d=$(releves "$racine/assay.conf" "$t/avant/assay.conf" "$racine/tests/vm" "$t/avant/vm"; lourds "$racine/assay.conf"; zone_neuve "$P" "$C"
  paquet_construit "$racine/assay.conf" "$racine"/tests/banc.sh "$racine"/tests/banc/*.sh "$racine"/tests/banc/assay/*.sh "$racine"/tests/vm/*.sh "$racine/vm_coquille.sh" "$racine/vm_emballage.sh" "$racine/vm_theme.sh")
[ -z "$d" ] && ok "time budgets: no budget nor ceiling raised, no step beyond 20 s outside the list, no package built" || ko "time budgets: $(echo "$d" | tr '\n' ';')"
# Sabotages: raised budget; raised ceiling; slow step outside the list; built package; fresh zone taken by default.
sed -E '/^step programme/,/^step /s/^budget [0-9]+/budget 19999/' "$racine/assay.conf" > "$t/releve.conf"
cp "$racine"/tests/vm/[0-9]*-*.sh "$t/sab/vm/"; sed -i -E 's/^# plafond: *[0-9]+/# plafond: 59/' "$t/sab/vm/00-services.sh"
sed -E '/^step statique/,/^step /s/^budget [0-9]+/budget 25000/' "$racine/assay.conf" > "$t/lourd.conf"
printf 'x=1\n  "$ps" -File c.ps1 -Paquet\n' > "$t/paquet.sh"
sed "s/^  grep -q 'libraries restored' \/tmp\/banc-rust-construction.txt && echo/  echo/" "$P" > "$t/zone.sh"
sed 's/echo "libraries restored from D: in/echo "bibliotheques restaurees depuis D: en/' "$C" > "$t/chantier.sh"
s=""; case "$(releves "$t/releve.conf" "$racine/assay.conf" "$racine/tests/vm" "$racine/tests/vm")" in *"budget raised without a new budget-revised proof: programme"*) ;; *) s="$s [raised budget]" ;; esac
sed -E "/^step programme/,/^step /s/^budget [0-9]+/budget 19999\nbudget-revised 'cause measured; gain tried: 1 s'/" "$racine/assay.conf" > "$t/prouve.conf"
[ -z "$(releves "$t/prouve.conf" "$racine/assay.conf" "$racine/tests/vm" "$racine/tests/vm" | grep programme)" ] || ko "budgets: a raise WITH its new proof was refused"
cp "$t/prouve.conf" "$t/prouve-avant.conf"; sed -i -E '/^step programme/,/^step /s/^budget 19999/budget 19998/' "$t/prouve-avant.conf"
case "$(releves "$t/prouve.conf" "$t/prouve-avant.conf" "$racine/tests/vm" "$racine/tests/vm")" in *"proof: programme"*) ;; *) s="$s [old proof reused]" ;; esac
case "$(releves "$racine/assay.conf" "$racine/assay.conf" "$t/sab/vm" "$racine/tests/vm")" in *"ceiling raised"*) ;; *) s="$s [raised ceiling]" ;; esac
case "$(lourds "$t/lourd.conf")" in *"slow step: statique"*) ;; *) s="$s [slow step]" ;; esac
[ -n "$(paquet_construit "$t/paquet.sh")" ] || s="$s [package built]"
[ -n "$(zone_neuve "$t/zone.sh" "$C")" ] || s="$s [zone neuve d'office]"
[ -n "$(zone_neuve "$P" "$t/chantier.sh")" ] || s="$s [restoration no longer written]"
[ -z "$s" ] && ok "budgets guard seen red on its seven sabotages" || ko "budgets guard BLIND:$s"
rm -rf "$t"
exit $rouge
