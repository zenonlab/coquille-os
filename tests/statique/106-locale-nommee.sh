# The OS never assumes a language: no NAMED locale (`xx_YY`) written in the coquille's code outside its tests.
# Paid on 05/12/2026: the launcher typed emojis under `LC_ALL=fr_FR.UTF-8` (exists only if locale-gen made it: an
# English system lost the typing) and apps.rs forced French names on a session without locale. A program that needs
# a UTF-8 locale takes C.UTF-8 (shipped inside the glibc package); a language comes from the session (i18n.rs).
# couvre: coquille/src
# sabotage: the launcher types under LC_ALL=fr_FR.UTF-8 again ; a fallback `vec!["fr_FR".into()]` comes back
. "$(dirname "$0")/commun.sh"
juger() {   # juger <files...> : one line per fault; comments and the final test module skipped
  awk '
    FNR == 1 { tests = 0; pend = 0 }
    pend && /[^[:space:]]/ { pend = 0; if ($0 ~ /^[[:space:]]*(pub(\([a-z]+\))? )?mod [a-z_0-9]+ *\{/) tests = 1 }
    /^[[:space:]]*#\[cfg\(test\)\][[:space:]]*$/ { pend = 1 }
    tests || /^[[:space:]]*\/\// { next }
    /"[^"]*[a-z][a-z]_[A-Z][A-Z]([.@][^"]*)?"/ { print FILENAME ":" FNR ": named locale in the code: " $0 }
  ' "$@"
}
f=$(find "$racine/coquille/src" -name '*.rs' ! -name 'i18n*.rs' | sans_tests "$racine/coquille/src")
r=$(juger $f)
[ -z "$r" ] && ok "no named locale in the coquille's code (C.UTF-8 or the session's language)" || ko "$r"
d=$(mktemp -d)
sed 's/LC_ALL=C\.UTF-8/LC_ALL=fr_FR.UTF-8/' "$racine/coquille/src/launcher/mod.rs" > "$d/a.rs"
printf 'fn f() -> Vec<String> {\n    vec!["fr_FR".into(), "fr".into()]\n}\n' > "$d/b.rs"
[ -n "$(juger "$d/a.rs")" ] && [ -n "$(juger "$d/b.rs")" ] \
  && ok "named locale judge: launcher fr_FR typing and fr_FR fallback seen RED" || ko "named locale judge BLIND"
rm -rf "$d"
exit $rouge
