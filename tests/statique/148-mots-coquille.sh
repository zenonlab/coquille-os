#!/bin/sh
# EVERY `coquille <word>` ASKED BY A FILE IS A WORD OF THE BINARY (14/12/2026). coquille-sante.service asked
# `coquille sante` of an older program that lacked the word: it started a SECOND desktop that took the bus name, the
# real coquille never came back. The binary now refuses an unknown word (short::route, tested); this guard closes the
# other half: a unit, script, Lua file or Rust call asking a word missing from main.rs's `WORDS` table is RED, and
# main.rs holds no branch on an argument outside that table.
# Invocation forms read: an `Exec…=` line of a unit, `/usr/bin/coquille <w>` anywhere, `coquille <w>` at the head of a
# shell command (line start, after ; & | or `$(`), and Rust `[COQUILLE_BINARY, "<w>"`. Prose (« (coquille window) »,
# `ko "coquille not …"`) is no invocation. Comment lines are skipped.
# couvre: coquille/src/main.rs coquille/src/short.rs *.service *.timer *.lua *.sh *.desktop *.install *.rs coquille/PKGBUILD outils/zenonlab-outils/PKGBUILD coquille/marque-version.hook
# sabotage: a unit asking `coquille santee` ; a script `x=$(coquille inconnu)` ; an `if … == Some("x")` in main.rs
. "$(dirname "$0")/commun.sh"
mots() {   # mots <main.rs>: the words of the table, one per line
  sed -n 's/^[[:space:]]*("\([^"]*\)", Entry::.*/\1/p' "$1"
}
demandes() {   # demandes <files...>: file:line: word, for every invocation
  LC_ALL=C awk '/^[[:space:]]*(#|--|\/\/)/ { next }
    { l = $0; n = 0; avant = ""
      while (match(l, /(Exec[A-Za-z]*=[^ ]*|\/usr\/bin\/|^[[:space:]]*|[;&|][[:space:]]*|\$\([[:space:]]*)coquille[[:space:]]+-{0,2}[a-z][a-z-]*/)) {
        m = substr(l, RSTART, RLENGTH); debut = substr(avant substr(l, 1, RSTART - 1), 1)
        avant = avant substr(l, 1, RSTART + RLENGTH - 1); l = substr(l, RSTART + RLENGTH)
        # A command head (line start, ; & |) inside a "…" string is prose (« ; coquille pid … » of a ko message).
        q = debut; guillemets = gsub(/"/, "", q)
        if (m ~ /^[;&|[:space:]]/ && guillemets % 2 == 1) continue
        sub(/.*coquille[[:space:]]+/, "", m)
        print FILENAME ":" FNR ": " m; if (++n > 20) break }
      l = $0
      while (match(l, /COQUILLE_BINARY,[[:space:]]*"[^"]*"/)) {
        m = substr(l, RSTART, RLENGTH); sub(/.*,[[:space:]]*"/, "", m); sub(/"$/, "", m)
        print FILENAME ":" FNR ": " m; l = substr(l, RSTART + RLENGTH) } }' "$@"
}
inconnus() {   # inconnus <main.rs> <files...>: invocations whose word is not in the table
  t=$1; shift
  demandes "$@" | awk -v mots="$(mots "$t" | tr '\n' ' ')" 'BEGIN { n = split(mots, a, " "); for (i = 1; i <= n; i++) k[a[i]] = 1 }
    { w = $NF; if (!(w in k)) print }'
}
branches() {   # branches <main.rs>: a test on an argument outside the table
  grep -nE 'args\(\)\.nth\(|== Some\("' "$1"
}
main="$racine/coquille/src/main.rs"
[ -n "$(mots "$main")" ] && ok "word table read in main.rs ($(mots "$main" | wc -l) words)" || ko "no WORDS table in main.rs"
# tests/statique is left out: a guard's sabotage writes the very text it refuses.
fichiers=$(cd "$racine" && git ls-files '*.service' '*.timer' '*.lua' '*.sh' '*.desktop' '*.hook' '*.install' '*PKGBUILD' 'coquille/src/*.rs' ':!tests/statique' | sed "s|^|$racine/|")
d=$(inconnus "$main" $fichiers)
[ -z "$d" ] && ok "every coquille <word> asked by a file is a word of the binary" || ko "word missing from main.rs WORDS: $(echo "$d" | tr '\n' ';')"
b=$(branches "$main")
[ -z "$b" ] && ok "main.rs has no branch on an argument outside the table" || ko "branch on an argument in main.rs (add a WORDS line instead): $(echo "$b" | tr '\n' ';')"
t=$(mktemp -d)
printf '[Service]\nExecStart=/usr/bin/coquille santee\n' > "$t/a.service"
[ -n "$(inconnus "$main" "$t/a.service")" ] && ok "seen red: a unit asking an unknown word" || ko "guard BLIND: unit asking an unknown word"
printf 'x=$(coquille inconnu)\ncoquille reglage tout | grep -q x\n' > "$t/b.sh"
[ "$(inconnus "$main" "$t/b.sh" | wc -l)" = 1 ] && ok "seen red: a script asking an unknown word, a known one passes" || ko "guard BLIND or false red on a script"
printf 'echo "(coquille window)"\nko "coquille not restarted"\n# coquille inconnu\nko "x; coquille pid $(pgrep -x coquille)"\n' > "$t/c.sh"
[ -z "$(inconnus "$main" "$t/c.sh")" ] && ok "prose and comments are no invocation" || ko "false red on prose: $(inconnus "$main" "$t/c.sh")"
printf 'const COQUILLE_BINARY: &str = "x";\nrun(&[COQUILLE_BINARY, "bidon"]);\n' > "$t/d.rs"
[ -n "$(inconnus "$main" "$t/d.rs")" ] && ok "seen red: a Rust call asking an unknown word" || ko "guard BLIND: Rust call"
cp "$main" "$t/main.rs"; printf 'fn x() { if std::env::args().nth(1).as_deref() == Some("x") {} }\n' >> "$t/main.rs"
[ -n "$(branches "$t/main.rs")" ] && ok "seen red: a branch on an argument in main.rs" || ko "guard BLIND: branch in main.rs"
rm -rf "$t"
exit $rouge
