# NO COMMIT BREAKS A CHECK, AND A CHECK SEES WHAT THE BENCH SEES (operator, 07/12/2026: « regressions must be made
# impossible »). Paid on 07/12: a bare $HOME green in a shell, dead in the bench (a systemd unit, no HOME) for 5 h;
# the pre-commit ran only the stack's gates. Locks, all required:
#  1. .githooks/pre-commit runs tests/banc/avant-commit.sh (checks covering the staged files, refused on a red);
#  2. avant-commit.sh selects through `assay select statique` (the bench's own selector) and runs tests/verifier.sh;
#  3. verifier.sh plays every check under `env -i` (PATH and locale only), the environment of a systemd service;
#  4. a staged file changed again after `git add` is refused by name: the checks read the working tree, the commit
#     takes the index (07/12: 32171d4 committed a route bash refused while its fixed copy passed). Played for real.
#  5. the checks' PATH holds no Windows folder (19/12: each absent command searched ~70 drvfs folders). Executed.
# couvre: .githooks/pre-commit tests/banc/avant-commit.sh tests/verifier.sh
# sabotage: the pre-commit without avant-commit ; avant-commit without the selector ; verifier without env -i ; Windows' folders kept in the checks' PATH ; a staged file changed again judged anyway
. "$(dirname "$0")/commun.sh"
juger() {   # juger <root>: empty = compliant
  appelle "$1/.githooks/pre-commit" 'sh tests/banc/avant-commit[.]sh *[|][|] *exit 1' || echo "the pre-commit does not run avant-commit.sh"
  appelle "$1/tests/banc/avant-commit.sh" 'assay select statique' || echo "avant-commit.sh does not select through the bench's own selector (assay select)"
  grep -v '^[[:space:]]*#' "$1/tests/banc/avant-commit.sh" | grep -q 'tests/verifier\.sh' || echo "avant-commit.sh does not run verifier.sh"
  grep -v '^[[:space:]]*#' "$1/tests/verifier.sh" | grep -q 'env -i PATH="\$PATH" LANG=C.UTF-8 GIT_TRACE2_EVENT="[^ ]*" GIT_TRACE2_EVENT_BRIEF=1 sh "\$1/@.sh"' || echo "verifier.sh plays the checks in the caller's environment, not a service's"
  # Lock 5 (19/12/2026), EXECUTED: verifier.sh's own ^PATH= line, given WSL's PATH, keeps the Linux folders only.
  _p=$(grep '^PATH=' "$1/tests/verifier.sh" | head -1)
  [ -n "$_p" ] && [ "$(PATH='/usr/bin:/mnt/c/Windows/system32:/bin' sh -c "$_p; printf %s \"\$PATH\"" 2>/dev/null)" = /usr/bin:/bin ] \
    || echo "verifier.sh hands Windows' folders to the checks (each absent command searched through drvfs)"
}
r=$(juger "$racine")
[ -z "$r" ] && ok "commit gate: staged files' checks run at commit, in a systemd service's environment" || ko "commit gate: $(echo "$r" | tr '\n' ';')"
t=$(mktemp -d)
for x in a b c e; do mkdir -p "$t/$x/.githooks" "$t/$x/tests/banc"; cp "$racine/.githooks/pre-commit" "$t/$x/.githooks/"; cp "$racine/tests/banc/avant-commit.sh" "$t/$x/tests/banc/"; cp "$racine/tests/verifier.sh" "$t/$x/tests/"; done
sed -i '/avant-commit/d' "$t/a/.githooks/pre-commit"
sed -i 's|assay select statique|echo tout|' "$t/b/tests/banc/avant-commit.sh"
sed -i 's|env -i PATH="$PATH" LANG=C.UTF-8 GIT_TRACE2_EVENT="$2/@.git" GIT_TRACE2_EVENT_BRIEF=1 sh|sh|' "$t/c/tests/verifier.sh"
sed -i "s|grep -v '^/mnt/'|cat|" "$t/e/tests/verifier.sh"
a=$(juger "$t/a"); b=$(juger "$t/b"); c=$(juger "$t/c"); e=$(juger "$t/e"); rm -rf "$t"
case "$a|$b|$c|$e" in *"does not run avant-commit"*"|"*"own selector"*"|"*"caller's environment"*"|"*"Windows' folders"*) ok "commit gate guard seen red on its four sabotages" ;;
  *) ko "commit gate guard BLIND ($a|$b|$c|$e)" ;; esac
# For real: a check that reads a bare $HOME is RED under verifier.sh's environment (the class of 07/12).
d=$(mktemp -d); printf 'set -u\necho "$HOME" > /dev/null\n' > "$d/x.sh"
env -i PATH="$PATH" LANG=C.UTF-8 sh "$d/x.sh" > /dev/null 2>&1 && ko "a bare \$HOME passes in the service environment (env -i blind)" || ok "a bare \$HOME is red in the service environment"
rm -rf "$d"
# Lock 4, for real: a throwaway repository, a file staged then changed again; avant-commit must refuse it BY NAME.
index_ecart() {   # index_ecart <avant-commit.sh>: the refusal printed, empty when the stale index is let through
  d=$(mktemp -d); git init -q "$d" && mkdir -p "$d/tests/banc" && cp "$1" "$d/tests/banc/avant-commit.sh"
  echo a > "$d/f"; git -C "$d" add f; echo b > "$d/f"
  (cd "$d" && sh tests/banc/avant-commit.sh 2>&1) | grep 'changed again'; rm -rf "$d"
}
[ -n "$(index_ecart "$racine/tests/banc/avant-commit.sh")" ] && ok "commit gate: a staged file changed again is refused by name" || ko "commit gate: a staged file changed again after git add is judged on another content"
t=$(mktemp); grep -v '^\[ -z "\$ecart" \]' "$racine/tests/banc/avant-commit.sh" > "$t"
[ -z "$(index_ecart "$t")" ] && ok "stale index lock seen red on its sabotage" || ko "stale index lock BLIND"; rm -f "$t"
exit $rouge
