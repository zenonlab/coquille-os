# SHARED GATES (goal of 05/12/2026, step 4): ONE gate crate for every project, `assay gates` (crate assay-gates of
# assay): English text, no machine path, no personal data (e-mail, fleet IP, account name, private word). It replaced
# the Node personal-data-guard scanner. Exceptions TYPED in .assay-gates (translation, fixture, covered, oracle);
# a dead exception is RED. Exit 2 of assay = « could not measure », never read as clean.
# Private words and the account name are judged when PERSONAL_DATA_GUARD_TERMS_FILE and the account are set
# (generic mode otherwise, said by assay on its first line).
# couvre: tout
# sabotage: a machine path and a dead exception in a scratch repository
. "$(dirname "$0")/commun.sh"
command -v assay > /dev/null || { ko "assay missing from PATH (cargo install --git https://github.com/zenonlab/assay assay)"; exit $rouge; }
# 🛑 Under WSL (bench, commit, verifier.sh under `env -i` as root) the private list and the account live in WINDOWS'
# environment: without them `private-word` and `identity` measured NOTHING (task 49, 08/12). Read once through
# cmd.exe, passed to assay only, never written nor printed. Unreadable under WSL = RED, never a silent generic mode.
# Native Linux: the session's own environment (generic mode said by assay when unset).
SYSTEM32=/mnt/c/Windows/System32; w_cmd="$SYSTEM32/cmd.exe"
if [ -z "${PERSONAL_DATA_GUARD_TERMS_FILE:-}" ] && [ -x "$w_cmd" ]; then
  w=$(cd /mnt/c 2>/dev/null && "$w_cmd" /d /c 'echo %PERSONAL_DATA_GUARD_TERMS_FILE%^|%USERNAME%' 2>/dev/null | tr -d '\r')
  w_file=${w%%|*}; w_user=${w#*|}
  case "$w_file$w_user" in
    *%*|'') ko "shared gates: under WSL, Windows gives no PERSONAL_DATA_GUARD_TERMS_FILE or USERNAME: private words and identity NOT judged" ;;
    *) PERSONAL_DATA_GUARD_TERMS_FILE=$(wslpath -u "$w_file" 2>/dev/null); USER=$w_user; export PERSONAL_DATA_GUARD_TERMS_FILE USER ;;
  esac
fi
r=$(cd "$racine" && assay gates 2>&1); c=$?
case "$r" in *"generic mode"*) [ -x "$w_cmd" ] && ko "shared gates ran in generic mode under WSL (private words not judged)" ;; esac
case $c in
  0) ok "shared gates: $(echo "$r" | tail -1 | sed 's/^assay gates: //')" ;;
  1) ko "shared gates: $(echo "$r" | grep -v '^assay gates:' | head -20 | tr '\n' ';')" ;;
  *) ko "shared gates could not measure (exit $c): $(echo "$r" | tail -1)" ;;
esac
t=$(mktemp -d); git -C "$t" init -q
printf 'cache in /%s/someone/x\n' home > "$t/a.txt"
printf 'english b.txt fixture nothing to excuse\n' > "$t/.assay-gates"
git -C "$t" add a.txt
s=$(cd "$t" && assay gates 2>&1); sc=$?; rm -rf "$t"
[ $sc -eq 1 ] && echo "$s" | grep -q '^a.txt:1: machine-path$' && echo "$s" | grep -q '^dead exception: english b.txt' \
  && ok "shared gates seen red on a machine path and a dead exception" || ko "shared gates BLIND on their sabotage (exit $sc): $s"
# Planted word and planted account: a list and an account INVENTED here (the real ones are never copied anywhere).
t=$(mktemp -d); git -C "$t" init -q
printf '{"terms":["zzplantedwordzz"]}\n' > "$t/terms.json"
printf 'a note naming zzplantedwordzz\nand zzplantedaccountzz\n' > "$t/a.txt"
git -C "$t" add a.txt
s=$(cd "$t" && PERSONAL_DATA_GUARD_TERMS_FILE="$t/terms.json" USER=zzplantedaccountzz assay gates 2>&1); rm -rf "$t"
has "$s" 'private-word' && has "$s" 'identity' \
  && ok "shared gates seen red on a planted private word and a planted account" || ko "shared gates BLIND on a planted word or account: $(echo "$s" | tr '\n' ';')"
exit $rouge
