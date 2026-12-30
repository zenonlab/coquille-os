# SINGLE LIBRARY of the static checks (tests/statique/NN-*.sh), read on the first line by each one:
#   . "$(dirname "$0")/commun.sh"      then the checks, then      exit $rouge
# One check = ONE file: a really possible fault + its SABOTAGE replayed at each run (a guard never seen
# red protects nothing). Header: `# couvre: <paths or patterns>` (what makes it replay, `tout` = every time),
# `# sabotage: <what is broken on purpose>`. Guard of these rules: 00-controles.sh. Runner: tests/verifier.sh.
# ⚠️ NEVER remove a check to make a red pass: fix the faulty file.
set -u
racine=$(cd "$(dirname "$0")/../.." && pwd)
export LC_ALL=C.UTF-8
# 🛑 git reads THIS repository whoever owns it (17/12/2026, fake PC: the bench clones as the user and runs the checks as
# root; git refuses a repository owned by another user — safe.directory, git 2.35.2 — so `git ls-files` printed
# nothing and guard 163 judged an EMPTY sample, blind). Environment form (git-config doc, GIT_CONFIG_COUNT): no file
# written, every git of every check. Guard 163 (floor on its sample).
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.directory GIT_CONFIG_VALUE_0="$racine"
# TEXT files of the repository (images are excluded: a PNG holds CR bytes and « private area » bytes).
textes=$(ls "$racine"/*.lua "$racine"/*.conf "$racine"/*.ini "$racine"/*.css "$racine"/*.jsonc "$racine"/*.config "$racine"/*.sh "$racine"/*.md "$racine"/*.txt \
  "$racine"/tests/*.sh "$racine"/tests/statique/*.sh "$racine"/tests/vm/*.sh "$racine"/tests/banc/*.sh \
  "$racine"/coquille/*.sh "$racine"/coquille/outils/*.sh "$racine"/coquille/theme/* "$racine"/coquille/PKGBUILD "$racine"/coquille/coquille.service 2>/dev/null)
# KEPT RESULTS: a check whose verdict is a PURE function of files (fixed seeds, no clock, no network) keeps it in
# memory, keyed by the sha256 of every file it reads, its own text and this library included: same bytes ⇒ same verdict,
# never recomputed (measured 2026-12-05: the former parity check 95, 12.0 s and 90-copies 8.6 s of CPU out of 52.9 s for the whole
# suite, the static step RED over its 5 s budget). User cache dir, NEVER /dev/shm (07/12/2026: emptied at every WSL
# restart, idle stop after 1 h, so 95 and 90 recomputed after each pause; the key is content, valid across restarts;
# guard 108); ONE entry per name (the old one removed: bounded). 🛑 Keep only a GREEN or a measure, never a red; a missing file is part of the key (its error).
#   k=$(memo_cle <files...>) ; memo_lire <name> "$k" (prints the value, code 1 if none) ; memo_garder <name> "$k" <value>
# Guard: tests/statique/108-memo.sh (key moves with any byte of any input, hit, miss, the last four entries per name: a tree left and found again is not replayed).
# 🛑 NEVER a bare $HOME (guard 93): the detached bench is a systemd unit without HOME (07/12/2026: every check died on
# « HOME: unbound variable », statique RED); the home folder is READ from the accounts database.
MEMO=${MEMO:-${XDG_CACHE_HOME:-${HOME:-$(getent passwd "$(id -u)" | cut -d: -f6)}/.cache}/arch-config/memo}
# Names relative to the root (the same check run from the mirror, the repository or by a relative path = the same key).
# 🛑 A temporary file (mktemp: tmp.<random>) is named by its CONTENT only, never its random name: else the key moves
# at every run and the verdict is never kept (08/12/2026: 66 and 122 recomputed each time; guard 108).
# memo_commun <commun.sh> <check>: the part of commun.sh that can change THIS check's verdict, the way Bazel keys an
# action on its exact inputs (18/12/2026: the whole file was in every key, one comment moved 173 checks cold, 108 s of
# CPU, the commit cut at 9 s). Kept: every non-comment line outside a function, every function the check names, and
# every function those name (to a fixed point). Dropped: comments, functions the check never reaches.
# 🛑 A name is matched as a substring of the text: it may only OVER-include (a key moves for nothing), never miss.
# Guard 108 (comment, unused function: same key; used function, called-by-used function, top line: key moves).
memo_commun() { G=$(cat "$2") awk '
  /^[[:space:]]*#/ { next }
  match($0, /^[A-Za-z_][A-Za-z0-9_]*\(\)/) { n = substr($0, 1, RLENGTH - 2); def[n] = $0; ord[++k] = n; next }
  { top[++t] = $0 }
  END { g = ENVIRON["G"]; for (i = 1; i <= k; i++) if (index(g, ord[i])) use[ord[i]] = 1
    do { ch = 0; for (i = 1; i <= k; i++) if (!use[ord[i]]) for (j = 1; j <= k; j++) if (use[ord[j]] && index(def[ord[j]], ord[i])) { use[ord[i]] = 1; ch = 1; break } } while (ch)
    for (i = 1; i <= t; i++) print top[i]; for (i = 1; i <= k; i++) if (use[ord[i]]) print def[ord[i]] }' "$1"; }
memo_cle() { { sha256sum < "$0"; memo_commun "$racine/tests/statique/commun.sh" "$0" | sha256sum; sha256sum "$@" 2>&1 | sed -e "s|$racine/||g" -e 's|[^ ]*/tmp\.[A-Za-z0-9]*|TMP|g'; } | sha256sum | cut -c1-16; }
memo_lire() { [ -f "$MEMO/$1-$2" ] && cat "$MEMO/$1-$2"; }
memo_garder() { mkdir -p "$MEMO" 2>/dev/null && echo "$3" > "$MEMO/$1-$2" && ls -t "$MEMO/$1"-* | sed 1,4d | xargs -r rm -f; }
rouge=0
ko() { echo "ROUGE  $1"; rouge=1; }
ok() { echo "vert   $1"; }
# has <text> <fixed string>: true when the text holds the string, by a shell `case`, NO process (18/12: ~450
# `echo "$x" | grep -q 'fixed'` forks made guard 92 one of the three heaviest cold checks). A regex (`.*`,
# anchors) keeps grep. ONE copy here: a guard never redefines it.
has() { case "$1" in *"$2"*) return 0 ;; esac; return 1; }
# depot_declare <folder>: a scratch repository holding ONLY the files this check's `# couvre:` names, its tree id printed.
# 🛑 A check that asks git about THE JUDGED TREE asks this one, never the project's repository: git then says it reads the
# history, and every commit replays it (27/12/2026: guards 14 and 173, 2.4 s each in a step of 4920 ms for 4500). A file it
# needs and does not name is missing here: the check goes red instead of keeping an old green.
depot_declare() {
  # shellcheck disable=SC2046 # one pattern per argument, as the runner reads them
  ( set -f; mkdir -p "$1" && cd "$racine" && git ls-files -co -- $(sed -n 's/^# couvre: //p' "$0") | tar -cf - -T - ) | tar -xf - -C "$1"
  git -C "$1" init -q && git -C "$1" -c core.autocrlf=false add -A -f && git -C "$1" write-tree
}
# appelle <file> <ERE>: a CODE line (comments left out) matches: a CALL is named by its command words, never by its
# whole line (guard 186). avant <file> <ERE a> <ERE b>: the first code line matching a comes BEFORE the first matching
# b (an order of calls). A lock around the call is judged by `assay locks` (guard 185), never here.
appelle() { awk -v a="$2" '/^[[:space:]]*#/ { next } $0 ~ a { f = 1; exit } END { exit !f }' "$1"; }
avant() { awk -v a="$2" -v b="$3" '/^[[:space:]]*#/ { next } !x && $0 ~ a { x = NR } !y && $0 ~ b { y = NR }
  END { exit !(x && y && x < y) }' "$1"; }
# tests_seuls <src>: the files declared by a `#[cfg(test)] mod x;` (test-only modules: tests, previews, proofs). The text
# guards judge SHIPPED code: they skip these the way they skip a final inline test module, by the compiler's own mark, never
# by a file name. `mod x;` of `a/mod.rs` = `a/x.rs`; of `a.rs` = `a/x.rs`, or `x.rs` beside it when `a.rs` is a crate root.
# sans_tests <src>: filter, the file names on stdin without those. Seen red: guard 100 (declared file skipped, others kept).
tests_seuls() {
  grep -rn -A1 '^[[:space:]]*#\[cfg(\(test\|any(test, feature = "essais")\))\][[:space:]]*$' "$1" --include='*.rs' \
    | sed -n 's/^\(.*\.rs\)-[0-9]*-[[:space:]]*\(pub \|pub([a-z]*) \)\{0,1\}mod \([a-z_0-9]*\);.*/\1 \3/p' \
    | while read -r f m; do
        case $f in */mod.rs) d=${f%/*} ;; *) d=${f%.rs} ;; esac
        if [ -f "$d/$m.rs" ]; then echo "$d/$m.rs"; elif [ -f "$d/$m/mod.rs" ]; then echo "$d/$m/mod.rs"
        elif [ -f "${f%/*}/$m.rs" ]; then echo "${f%/*}/$m.rs"; fi
      done
}
sans_tests() { _ts=$(tests_seuls "$1"); grep -vxF "$_ts" || true; }
# TYPED EXCEPTIONS of a check that judges files (guards 187, 188), one copy. exceptions_typees <dir> <lines> "<types>"
# <judge-function>: each line « file|type|reason » ⇒ « EXCL <dir>/<file> » (live: the judge still finds something in
# it) or « KO <why> » (unknown type, no reason, dead). ko_exceptions "<that output>" reports the KO lines (call it in
# the check's own shell, never in $(...): `ko` must reach $rouge). sans_exceptions "<that output>" <file>...: the
# files left to judge.
exceptions_typees() {
  printf '%s\n' "$2" | while IFS='|' read -r f ty raison; do
    [ -z "$f" ] && continue
    has "$3" " $ty " || { echo "KO exception of an unknown type « $ty » ($f): types are$3"; continue; }
    [ -n "$raison" ] || { echo "KO exception without its reason: $f"; continue; }
    if [ -f "$1/$f" ] && [ -n "$("$4" "$1/$f")" ]; then echo "EXCL $1/$f"
    else echo "KO dead exception (nothing left to except, or file gone): $f"; fi
  done
}
ko_exceptions() {
  for k in $(printf '%s\n' "$1" | grep -n '^KO' | cut -d: -f1); do ko "$(printf '%s\n' "$1" | sed -n "${k}p" | cut -c4-)"; done
}
sans_exceptions() {
  excl=" $(printf '%s\n' "$1" | sed -n 's/^EXCL //p' | tr '\n' ' ')"; shift
  for f in "$@"; do has "$excl" " $f " || echo "$f"; done
}
# juger_fichiers <dir> "<exception lines>" "<types>" <judge-function> <file>...: reports the refused exceptions (ko) and
# leaves in $juges what the judge finds in the files that are not excepted. Called in the check's own shell.
juger_fichiers() {
  _ex=$(exceptions_typees "$1" "$2" "$3" "$4"); _j=$4; shift 4
  ko_exceptions "$_ex"
  _f=$(sans_exceptions "$_ex" "$@")
  juges=''; [ -n "$_f" ] && juges=$("$_j" $_f)
  return 0
}
