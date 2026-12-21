#!/bin/sh
# RUST TEST MODULES ONLY AT THE END OF A FILE (13/12/2026). The text guards (100, 106, 107, 62, 77) stop reading a
# file at its first `#[cfg(test)] mod x {`: real code placed AFTER a test module is read by none of them, silently
# (core.rs: start(), the restart and the stop path sat after tests_compositor). Rule that makes their skip TRUE by
# construction: once a test module closed (`}` at column 0), the next item at column 0 is another
# `#[cfg(test)]` module, nothing else.
# couvre: *.rs
# sabotage: a function after the final test module ; a second test module after it stays green
. "$(dirname "$0")/commun.sh"
fautes() {   # fautes <files...>: code after a test module, one per line
  LC_ALL=C awk '
    FNR == 1 { pend = 0; intest = 0; after = 0 }
    /^[[:space:]]*$/ || /^[[:space:]]*\/\// { next }
    pend { pend = 0; if ($0 ~ /^(pub(\([a-z]+\))? )?mod [a-z_0-9]+ *\{/) { intest = 1; next } }
    intest { if ($0 ~ /^\}/) { intest = 0; after = 1 } next }
    /^#\[cfg\(test\)\][[:space:]]*$/ { pend = 1; next }
    after && /^[^[:space:]}]/ { print FILENAME ":" FNR ": " $0; after = 0 }' "$@"
}
fichiers=$(cd "$racine" && git ls-files 'coquille/*.rs' | sed "s|^|$racine/|")
d=$(fautes $fichiers)
[ -z "$d" ] && ok "Rust: test modules only at the end of their file (the text guards read all the real code)" \
  || ko "code after a test module (the text guards never read it): $(echo "$d" | tr '\n' ';')"
t=$(mktemp -d)
printf 'fn a() {}\n#[cfg(test)]\nmod tests {\n    fn t() {}\n}\n\nfn hidden() {}\n' > "$t/a.rs"
[ -n "$(fautes "$t/a.rs")" ] && ok "seen red: a function after the test module" || ko "guard BLIND: function after the test module"
printf 'fn a() {}\n#[cfg(test)]\nmod tests {\n    fn t() {}\n}\n\n#[cfg(test)]\nmod more {\n}\n' > "$t/b.rs"
[ -z "$(fautes "$t/b.rs")" ] && ok "two test modules at the end stay green" || ko "false red: two test modules at the end"
rm -rf "$t"
exit $rouge
