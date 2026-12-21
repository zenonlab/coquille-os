# TRANSLATIONS (coquille/src/i18n.rs; operator 2026-12-05: "the OS in English, multilingual, the most professional
# and scalable way"). ONE catalogue per language for the whole OS, `coquille/translations/<code>.po`, beside the
# template `coquille.pot`; the texts are extracted by coquille/outils/traductions.sh (the ONE extraction: Rust
# `tr!`/`trf!`/`trn!` by xgettext, Slint `@tr` by slint-tr-extractor at the Slint version of Cargo.lock):
#   - the committed template is exactly what the sources give (stale = RED: `sh coquille/outils/traductions.sh
#     mettre-a-jour`);
#   - EVERY shipped language passes `msgfmt --check` and has every text, none untranslated, none unused (msgcmp);
#   - a .slint string literal holding a letter is inside `@tr(…)`, an `import … from`, an `@image-url(…)`, or is the
#     right operand of `==`/`!=` (a key or a value compared, never shown; an assignment `x = "…"` still counts);
#   - no French literal in non-test Rust outside tr!/trf!/trn!/n_! (`francais_rs`), save the TYPED exceptions of
#     `coquille/translations/non-traduits.txt` (`contrat` = a name another program defines: D-Bus member, PAM prompt,
#     NetworkManager id; `dossier` = an on-disk folder or file name; spoken commands live in data files,
#     coquille/src/dictation/voice/<code>.txt). A dead
#     exception is RED.
# 🛑 EVERY line msgcmp prints is RED (untranslated, used but not defined, not used): never filter one out to pass.
# couvre: coquille/src coquille/theme/components.slint coquille/translations coquille/crates coquille/Cargo.lock coquille/.cargo coquille/outils/traductions.sh
# sabotage: an English text without its entry; a French entry nobody uses; an untranslated entry; a displayed literal outside @tr; a long comment wrapped above an @tr not refused; a literal inside @tr, an import, an image path or a comparison taken for a displayed one; a French Rust literal (word, phrase, accent, hand-glued percentage) missed, or tr!, a log, an identifier, a sign, a comment or test code taken for one; an exception of unknown type or dead; a test-only module file missed an n_! constant shown untranslated; the extraction cache put back in /dev/shm
. "$(dirname "$0")/commun.sh"
. "$racine/coquille/outils/lieux.sh"
c="$racine/coquille"
w=$(mktemp -d /dev/shm/traductions.XXXXXX); trap 'rm -rf "$w"' EXIT

# juger <po> <pot>: msgfmt --check, then msgcmp; a pot line is turned into the source line of its text (`#:`).
juger() {
  msgfmt --check -o /dev/null "$1" 2>&1
  msgcmp "$1" "$2" 2>&1 | grep -v 'found [0-9]* fatal error' | while IFS= read -r l; do
    case "$l" in
      "$2":*) n=${l#"$2":}; n=${n%%:*}
              echo "$(awk -v n="$n" 'NR < n && /^#: / { r = $2 } NR == n { print r; exit }' "$2"): ${l#*: }" ;;
      # A catalogue line: name the text (its msgid), not only the line.
      "$1":*) n=${l#"$1":}; n=${n%%:*}
              echo "$1: $(awk -v n="$n" 'NR >= n && /^msgctxt / { sub(/^msgctxt /, ""); c = $0 " " }
                NR >= n && /^msgid / { sub(/^msgid /, ""); print c $0; exit }' "$1") ${l#*: }" ;;
      *) echo "$l" ;;
    esac
  done
}

# litteraux <file.slint>...: every string literal holding a letter OUTSIDE @tr(…), `import … from` and @image-url(…).
# A lexer, not a line regex: comments, escapes (\u{…}, \"), interpolation (\{…}) and nested parentheses are read.
# Read in BYTES (LC_ALL=C): a text in any Latin language holds an ASCII letter; a glyph alone ("‹") is not a text.
litteraux() {
  LC_ALL=C awk '
    function report(s) { t = s; gsub(/\\u\{[0-9a-fA-F]+\}|\\./, "", t)
      if (t ~ /[A-Za-z]/ && depth == 0 && last != "from" && !(last == "=" && (prev == "=" || prev == "!"))) printf "%s:%d: %s\n", FILENAME, sline, "\"" s "\"" }
    FNR == 1 { state = 0; depth = 0; last = ""; prev = "" }
    { line = $0 "\n"; i = 1; L = length(line)
      while (i <= L) { ch = substr(line, i, 1); two = substr(line, i, 2)
        if (state == 1) { if (two == "*/") { state = 0; i += 2; continue } i++; continue }
        if (state == 2) {
          if (two == "\\{") { state = 3; braces = 1; i += 2; continue }
          if (ch == "\\") { buf = buf two; i += 2; continue }
          if (ch == "\"") { report(buf); state = 0; prev = last; last = "\""; i++; continue }
          buf = buf ch; i++; continue }
        if (state == 3) { if (ch == "{") braces++; if (ch == "}") { braces--; if (braces == 0) state = 2 } i++; continue }
        if (two == "//") break
        if (two == "/*") { state = 1; i += 2; continue }
        if (ch == "\"") { state = 2; buf = ""; sline = FNR; i++; continue }
        if (substr(line, i, 4) == "@tr(" || substr(line, i, 11) == "@image-url(") {
          if (depth == 0) { depth = 1; i = index(substr(line, i), "(") + i; continue } }
        if (depth > 0) { if (ch == "(") depth++; if (ch == ")") depth--; i++; continue }
        if (ch ~ /[A-Za-z_-]/) { w = ""; while (i <= L && substr(line, i, 1) ~ /[A-Za-z0-9_-]/) { w = w substr(line, i, 1); i++ } prev = last; last = w; continue }
        if (ch !~ /[ \t\n]/) { prev = last; last = ch }
        i++ } }' "$@"
}

# francais_rs <fr.po> <files.rs>...: string literals of NON-TEST Rust that are French text, outside tr!/trf!/trn!/n_!
# and the developer channels (eprintln!, panic!, assertions, expect). A lexer like `litteraux` (comments, raw strings,
# char literals, nesting read). French = a French accented letter (never × ÷), or two words of the French catalogue
# that the English never uses (« vocabulary »: msgstr words absent from every msgid) in a phrase, or one such word
# capitalised alone (« Disponible »), or a percentage glued by hand (`"{} %"`: the space before « % » is French, the
# ONE percentage is `crate::sizes::percent` or a whole `trf!` template). Placeholders `{…}` and identifier-like tokens (`a_b`, `a-b`, `a.b`, `a::b`,
# `a/b`) are not words. Test code is skipped: `#[cfg(test)] mod x { … }` to the end of the file (our layout), and the
# files of a `#[cfg(test)] mod x;` (given by the caller).
# 🛑 Known limit (declared): a French word the catalogue never holds is not in the vocabulary; it grows with fr.po.
# n_bruts <files.rs>...: a constant marked by n_! (extracted, NOT translated) used outside crate::i18n::translate(…).
# 2026-12-05: BUTTON_SEND reached the file chooser as « Send » in the French session (route 31). Asserts skipped.
n_bruts() {
  _n=$(grep -hoE "(const|static) [A-Z_0-9]+: &('static )?str = n_!" "$@" | awk '{ sub(/:$/, "", $2); print $2 }' | paste -sd'|')
  [ -n "$_n" ] || return 0
  grep -HnwE "$_n" "$@" | grep -vE '= n_!|assert' | LC_ALL=C awk -v noms="$_n" '
    { l = $0; sub(/^[^:]*:[0-9]+:/, "", l); t = l; k = split(noms, a, "|")
      for (i = 1; i <= k; i++) { gsub("translate\\(" a[i] "\\)", "", t)
        if (t ~ ("(^|[^A-Za-z0-9_])" a[i] "([^A-Za-z0-9_]|$)")) { split($0, p, ":"); print p[1] ":" p[2] ": " a[i] " shown untranslated (n_! only marks it: crate::i18n::translate(" a[i] "))" } } }'
}
# The first argument is the catalogue (.po) or its vocabulary already built (.voc, one word per line, from
# `vocabulaire <po>`: built ONCE when the reader runs in slices, never parsed again per slice).
vocabulaire() {
  LC_ALL=C awk '
    function mots(s, tab,   n, i, a) { n = split(tolower(s), a, /[^a-z\200-\377\047]+/); for (i = 1; i <= n; i++) if (length(a[i]) >= 3) tab[a[i]] = 1 }
    { if ($0 ~ /^msgid/) { k = "id" } else if ($0 ~ /^msgstr/) { k = "str" } else if ($0 !~ /^"/) { k = "" }
      if (k != "") { t = $0; sub(/^[^"]*"/, "", t); sub(/"$/, "", t); if (k == "id") mots(t, EN); else mots(t, FR) } }
    # ⚠️ The first line is a sentinel (never a word): an EMPTY .voc would be skipped by awk and the first Rust file
    # read as the vocabulary.
    BEGIN { print "# vocabulary" }
    END { for (w in FR) if (!(w in EN)) print w }' "$1"
}
francais_rs() {
  po=$1; shift
  LC_ALL=C awk '
    function mots(s, tab,   n, i, a) { n = split(tolower(s), a, /[^a-z\200-\377\047]+/); for (i = 1; i <= n; i++) if (length(a[i]) >= 3) tab[a[i]] = 1 }
    FNR == NR && FILENAME ~ /\.voc$/ { VOC[$0] = 1; fini = 1; next }
    FNR == NR {
      if ($0 ~ /^msgid/) { k = "id" } else if ($0 ~ /^msgstr/) { k = "str" } else if ($0 !~ /^"/) { k = "" }
      if (k != "") { t = $0; sub(/^[^"]*"/, "", t); sub(/"$/, "", t); if (k == "id") mots(t, EN); else mots(t, FR) }
      next }
    FNR == 1 { if (!fini) { for (w in FR) if (!(w in EN)) VOC[w] = 1; fini = 1 } state = 0; test = 0; pend = 0; sp = 0; last = "" }
    test { next }
    pend && /[^[:space:]]/ { pend = 0; if ($0 ~ /^[[:space:]]*(pub(\([a-z]+\))? )?mod [a-z_0-9]+ *\{/) { test = 1; next } }
    /^[[:space:]]*#\[cfg\(test\)\][[:space:]]*$/ { pend = 1; next }
    # Token jumps by match(), never a character at a time (05/12/2026: 0.9 s for 2 MB of Rust, the static step over
    # its 5 s budget). Between two interesting characters only punctuation lies: its last one becomes `last`.
    function passe(s) { sub(/[ \t]+$/, "", s); if (s != "") last = substr(s, length(s), 1) }
    { line = $0; i = 1; L = length(line)
      while (i <= L) {
        if (state == 1) { p = index(substr(line, i), "*/"); if (!p) break; state = 0; i += p + 1; continue }
        if (state == 2) {
          r = substr(line, i); if (!match(r, /[\\"]/)) { buf = buf r " "; break }
          buf = buf substr(r, 1, RSTART - 1); i += RSTART - 1
          if (substr(line, i, 1) == "\\") { buf = buf " "; i += 2; continue }
          if (substr(line, i + 1, hashes) == substr("##########", 1, hashes)) { juge(buf); state = 0; i += 1 + hashes; last = "\""; continue }
          buf = buf "\""; i++; continue }
        r = substr(line, i)
        if (!match(r, /["\/(){}\[\]\047A-Za-z_]/)) { passe(r); break }
        if (RSTART > 1) passe(substr(r, 1, RSTART - 1))
        i += RSTART - 1; ch = substr(line, i, 1); two = substr(line, i, 2)
        if (two == "//") break
        if (two == "/*") { state = 1; i += 2; continue }
        if (ch == "/") { last = ch; i++; continue }
        if (ch == "r" && substr(line, i + 1) ~ /^#*"/) { hashes = 0; i++; while (substr(line, i, 1) == "#") { hashes++; i++ } state = 2; buf = ""; sline = FNR; i++; continue }
        if (ch == "\"") { state = 2; hashes = 0; buf = ""; sline = FNR; i++; continue }
        if (ch == "\047") { if (substr(line, i + 2, 1) == "\047") { i += 3; continue } if (substr(line, i, 3) == "\047\\\\") { i = index(substr(line, i + 2), "\047") + i + 2; continue } last = ch; i++; continue }
        if (ch == "(" || ch == "[" || ch == "{") { sp++; ctx[sp] = (ch == "(" ? last : ""); i++; last = ch; continue }
        if (ch == ")" || ch == "]" || ch == "}") { if (sp > 0) sp--; i++; last = ch; continue }
        match(substr(line, i), /^[A-Za-z0-9_!]+/); last = substr(line, i, RLENGTH); i += RLENGTH } }
    function juge(s,   k, n, a, j, t, nb) {
      for (k = sp; k >= 1; k--) if (ctx[k] ~ /^(tr!|trf!|trn!|trc!|n_!|eprintln!|println!|eprint!|print!|panic!|unreachable!|assert!|assert_eq!|assert_ne!|debug_assert!|expect)$/) return
      if (s ~ /\}( |\{202F\})%/) { dit(s); return }
      t = s; gsub(/\{[^{}]*\}/, " ", t)
      if (t ~ /\303[\200-\226\230-\266\270-\277]|\305[\222\223]/) { dit(s); return }
      n = split(t, a, /[^A-Za-z\200-\377\047_.:\/-]+/); nb = 0
      for (j = 1; j <= n; j++) if (tolower(a[j]) in VOC) nb++
      if ((nb >= 2 && t ~ /[a-z] [a-z]/) || (nb == 1 && t ~ /^[A-Z][a-z]+$/)) dit(s) }
    function dit(s) { printf "%s:%d:%s\n", FILENAME, sline, s }
  ' "$po" "$@"
}

# tests_seuls: the files of a `#[cfg(test)] mod x;` under src (test-only modules: previews, proofs).
tests_seuls() {
  grep -rn -A1 '^[[:space:]]*#\[cfg(test)\][[:space:]]*$' src --include='*.rs' \
    | sed -n 's/^\(.*\.rs\)-[0-9]*-[[:space:]]*\(pub([a-z]*) \)\{0,1\}mod \([a-z_0-9]*\);.*/\1 \3/p' \
    | while read -r f m; do
        case $f in */mod.rs) d=${f%/*} ;; *) d=${f%.rs} ;; esac
        echo "$d/$m.rs"; echo "$d/$m/mod.rs"
      done
}

# francais_hors_exceptions <exceptions> <hits>: a hit listed as `<type>|<file>|<literal>` (closed types) is accepted;
# an exception of another type, or that matches nothing (dead), is RED.
francais_hors_exceptions() {
  awk -F'|' -v hits="$2" '
    FNR == NR { if ($0 ~ /^#/ || $0 == "") next
      if ($1 !~ /^(contrat|dossier)$/) { print "exception of unknown type: " $0; next }
      E[$2 "|" $3] = $1; vu[$2 "|" $3] = 0; next }
    { f = $0; sub(/:.*/, "", f); l = $0; sub(/^[^:]*:[0-9]*:/, "", l)
      if ((f "|" l) in E) { vu[f "|" l] = 1; next } print $0 " (French outside tr!)" }
    END { for (k in vu) if (!vu[k]) print "dead exception: " k }
  ' "$1" "$2"
}

# 🛑 The three readers are INDEPENDENT and run AT ONCE (measured 2026-12-05: extraction 0.61 s + Rust reader 0.50 s
# + Slint reader 0.19 s in series became 5.6 s under the bench's load: the longest check, the static step RED over its
# 5 s budget). Each writes its own file; the verdict below reads them in the same order as before.
( cd "$c" && litteraux $(find src -name '*.slint' | sort) theme/components.slint | sed 's/$/ shown outside @tr/' > "$w/litteraux" ) &
( cd "$c" && tests_seuls | sort -u > "$w/tests-seuls"
  rs=$(find src -name '*.rs' ! -name 'i18n*.rs' | sort | grep -vxFf "$w/tests-seuls")
  # The Rust reader judges each file ALONE (state reset per file): CONTIGUOUS slices on every core, joined in slice
  # order = the same output byte for byte (2026-12-06: 524 ms in one awk, the check's critical path).
  n_bruts $rs > "$w/n-bruts"
  # shellcheck disable=SC2086 # file names hold no blank (garde 00)
  vocabulaire translations/fr.po > "$w/fr.voc"
  set -- $rs; per=$(( ($# + $(nproc 2>/dev/null || echo 4) - 1) / $(nproc 2>/dev/null || echo 4) )); i=0
  while [ $# -gt 0 ]; do
    g=""; k=0; while [ "$k" -lt "$per" ] && [ $# -gt 0 ]; do g="$g $1"; shift; k=$((k + 1)); done
    # shellcheck disable=SC2086
    francais_rs "$w/fr.voc" $g > "$w/francais.$i" & i=$((i + 1))
  done; wait
  j=0; while [ "$j" -lt "$i" ]; do cat "$w/francais.$j"; j=$((j + 1)); done > "$w/francais" ) &
sh "$c/outils/traductions.sh" modele "$w/modele.pot" "$w/lieux.pot" > "$w/outil" 2>&1; x=$?; wait
[ "$x" = 0 ] || { ko "translations: extraction failed: $(head -3 "$w/outil" | tr '\n' ' ')"; exit $rouge; }
d=$(
  cd "$c" && [ "$(cat "$w/modele.pot")" = "$(cat translations/coquille.pot 2>/dev/null)" ] || echo "translations/coquille.pot stale: sh coquille/outils/traductions.sh mettre-a-jour"
  n=0
  for po in translations/*.po; do [ -f "$po" ] && n=$((n + 1)) && juger "$po" "$w/lieux.pot"; done
  [ "$n" -gt 0 ] || echo "no catalogue translations/<code>.po"
  echo "$n" > "$w/langues"
  cat "$w/litteraux"
  [ -f "$w/francais" ] && [ -f "$w/n-bruts" ] || echo "Rust reader wrote nothing (fail-closed)"
  francais_hors_exceptions translations/non-traduits.txt "$w/francais"
  cat "$w/n-bruts"
)
n=$(cat "$w/langues" 2>/dev/null || echo 0)
[ -z "$d" ] && ok "translations: template current, $n language(s) with every text, none unused, no text outside @tr" \
  || ko "translations: $(echo "$d" | head -12 | tr '\n' ';') ($(echo "$d" | grep -c .) defect(s))"

# INCREMENTAL EXTRACTION (traductions.sh rust_pot, 2026-12-06): per-file xgettext results joined by msgcat MUST equal
# one xgettext over the same files (entries, order, EVERY location; header date and plural lines aside), cold and warm,
# and the cache keeps only the files of the run. fusion <traductions.sh>: empty = right, else the defect.
fusion() {
  _f=$(mktemp -d /dev/shm/traductions-fusion.XXXXXX); mkdir -p "$_f/src" "$_f/cache"
  printf 'fn a() { tr!("Shared"); trn!("{} file", "{} files", 2); }\n' > "$_f/src/a.rs"
  printf 'fn b() {\n    tr!("Only b");\n    tr!("Shared");\n}\n' > "$_f/src/b.rs"; printf 'fn c() {}\n' > "$_f/src/c.rs"
  : > "$_f/cache/stale.pot"; printf 'src/a.rs\nsrc/b.rs\nsrc/c.rs\n' > "$_f/rs"
  ( cd "$_f" && xgettext -L Rust --from-code=UTF-8 --force-po --keyword=tr! --keyword=trf! --keyword=trn!:1,2 --keyword=trc!:1c,2 \
      --keyword=n_! -f rs -o one.pot 2>/dev/null )
  for passe in cold warm; do
    ( cd "$_f" && XG_CACHE="$_f/cache" sh "$1" rust "$_f" > /dev/null 2>&1 )
    [ "$(grep -v -e POT-Creation -e Plural-Forms "$_f/one.pot")" = "$(grep -v -e POT-Creation -e Plural-Forms "$_f/rust.pot" 2>/dev/null)" ] \
      || echo "incremental extraction differs from one xgettext ($passe)"
  done
  [ -f "$_f/cache/stale.pot" ] && echo "cache keeps an entry of no file (unbounded)"
  rm -rf "$_f"
}
# The extraction cache MUST outlive a WSL restart (07/12: in /dev/shm, the first run after a pause was red, 12 s).
cache_vit() { awk '/^XG_CACHE=/ { v = $0 } END { exit !(v != "" && v !~ /\/dev\/shm|\/run\/|\/tmp/) }' "$1"; }
sed 's|^XG_CACHE=.*|XG_CACHE=${XG_CACHE:-/dev/shm/traductions-xgettext}|' "$c/outils/traductions.sh" > "$w/cache-sab.sh"
cache_vit "$c/outils/traductions.sh" && ! cache_vit "$w/cache-sab.sh" \
  && ok "translations: extraction cache outlives a restart (a /dev/shm cache seen red)" \
  || ko "translations: extraction cache lost at every WSL restart, or its guard blind"
r=$(fusion "$c/outils/traductions.sh")
# The sabotaged copy needs its neighbours (lieux.sh, Cargo.lock): linked, never copied.
mkdir -p "$w/sab-c/outils"; ln -s "$c/outils/lieux.sh" "$w/sab-c/outils/lieux.sh"; ln -s "$c/Cargo.lock" "$w/sab-c/Cargo.lock"
sed 's/msgcat --force-po -o "\$1\/rust.pot"/msgcat --use-first --force-po -o "$1\/rust.pot"/' "$c/outils/traductions.sh" > "$w/sab-c/outils/traductions.sh"
s=$(fusion "$w/sab-c/outils/traductions.sh")
[ -z "$r" ] && ok "translations: incremental extraction equal to one xgettext, cold and warm, cache bounded" || ko "translations: $r"
case "$s" in *differs*) ok "translations: extraction guard seen red when locations are dropped (--use-first)" ;;
  *) ko "translations: extraction guard BLIND (--use-first not seen: $s)" ;; esac

# Sabotages, in memory: each defect class must be seen RED.
s="$w/sab"; mkdir -p "$s"
printf 'msgid ""\nmsgstr ""\n"Content-Type: text/plain; charset=UTF-8\\n"\n\nmsgid "Kept"\nmsgstr "Garde"\n\nmsgid "Empty"\nmsgstr ""\n\nmsgid "Unused"\nmsgstr "Inutile"\n' > "$s/fr.po"
printf 'fn f() { tr!("Kept"); tr!("Empty"); tr!("Missing"); }\n' > "$s/a.rs"
xgettext -L Rust --from-code=UTF-8 --force-po --keyword=tr! -o "$s/a.pot" "$s/a.rs" 2>/dev/null
r=$(juger "$s/fr.po" "$s/a.pot")
echo "$r" | grep -q 'Missing\|used but not defined' && has "$r" 'untranslated' && has "$r" 'not used' \
  && ok "translations: missing, untranslated and unused entries seen RED" || ko "translations: msgcmp judge BLIND ($r)"
printf 'export component A {\n  Text { text: "Shown"; }\n  Text { text: @tr("Ok {}", "inner"); }\n  Image { source: @image-url("icon.svg"); }\n  // "comment"\n  Text { text: "\\u{F0141}"; }\n  Text { text: @tr("Menu" => "Open"); }\n  Text { text: "x \\{root.name} y"; }\n  if (k == "p" || k != "q") { x = "Set"; }\n}\n' > "$s/a.slint"
printf 'import { B } from "b.slint";\n' > "$s/b.slint"
r=$(litteraux "$s/a.slint" "$s/b.slint")
[ "$(echo "$r" | grep -c .)" = 3 ] && has "$r" '"Shown"' && has "$r" '"x  y"' && has "$r" '"Set"' \
  && ok "translations: displayed literals seen RED, @tr, import, image, icon, comparison and comment left alone" || ko "translations: literal reader wrong ($r)"
printf 'msgid "Available"\nmsgstr "Disponible"\n\nmsgid "Free space"\nmsgstr "Espace libre"\n' > "$s/v.po"
cat > "$s/a.rs" <<'FIN'
fn f() -> &'static str {
    let a = "Disponible"; // capitalised word of the vocabulary
    let b = format!("{} espace libre", 3); // two words in a phrase
    let c = r#"Téléchargement"#; // accent in a raw string
    let d = "Libre"; // excepted by its type
    tr!("Available"); eprintln!("journal é"); let e = "espace-libre"; let g = "1 × 2"; let h = 'é';
    // "Disponible" in a comment
    let p = format!("{p:+} %"); let q = trf!("{}%", 3);
    "ok"
}
#[cfg(test)]
mod tests { fn t() { let x = "Disponible"; } }
FIN
r=$(francais_rs "$s/v.po" "$s/a.rs")
[ "$(echo "$r" | grep -c .)" = 5 ] && echo "$r" | grep -q ':2:Disponible$' && echo "$r" | grep -q ':3:{} espace libre$' \
  && echo "$r" | grep -q ':4:Téléchargement$' && echo "$r" | grep -q ':5:Libre$' && echo "$r" | grep -q ':8:{p:+} %$' \
  && ok "translations: French Rust literals seen RED (word, phrase, accent, hand-glued percentage), tr!, journal, identifier, sign, comment and test left alone" \
  || ko "translations: Rust French judge wrong ($r)"
printf 'contrat|%s|Libre\nlibre|%s|Disponible\ndossier|%s|Absent\n' "$s/a.rs" "$s/a.rs" "$s/a.rs" > "$s/exc"
echo "$r" > "$s/hits"; r=$(francais_hors_exceptions "$s/exc" "$s/hits")
has "$r" 'unknown type' && has "$r" 'dead exception' && has "$r" ':2:Disponible (French' \
  && ! has "$r" 'Libre (French' && ok "translations: typed exception honoured, unknown type and dead exception seen RED" \
  || ko "translations: exception reader wrong ($r)"
mkdir -p "$s/src/p"; printf '#[cfg(test)]\nmod apercu;\n' > "$s/src/p/mod.rs"; printf '#[cfg(test)]\npub(crate) mod preuve;\n' > "$s/src/q.rs"
r=$(cd "$s" && tests_seuls | sort | tr '\n' ' ')
[ "$r" = "src/p/apercu.rs src/p/apercu/mod.rs src/q/preuve.rs src/q/preuve/mod.rs " ] \
  && ok "translations: test-only module files found" || ko "translations: test-only module files wrong ($r)"
printf 'pub const B: &str = n_!("Send");\nfn f() { let a = crate::i18n::translate(B); let b = B.into(); }\nfn g() { h(B) }\nfn t() { assert_eq!(x, B); let c = crate::i18n::translate(B); }\n' > "$s/n.rs"
r=$(n_bruts "$s/n.rs")
[ "$(echo "$r" | grep -c .)" = 2 ] && has "$r" ':2: B shown' && has "$r" ':3: B shown' \
  && ok "translations: n_! constant shown untranslated seen RED, translate(…) and assert left alone" || ko "translations: n_! judge wrong ($r)"

# A long `//` comment just above an @tr: the REAL extractor wraps it into a broken note (07/12, msgcat « keyword
# unknown » naming no file). notes_vues <traductions.sh>: empty = the long one refused BY ITS PLACE, the short one kept.
notes_vues() {
  _n=$(mktemp -d /dev/shm/traductions-notes.XXXXXX)
  for l in court:"// Counted like Windows." long:"// Scanners found by SANE (\`x.rs\`), counted like the device list of Windows « Printers & scanners »."; do
    printf 'export component A inherits Window {\n    in property <int> n;\n    %s\n    Text { text: @tr("{n} scan" | "{n} scans" %% root.n); }\n}\n' "${l#*:}" > "$_n/${l%%:*}.slint"
    "$OUTILS_RUST/bin/slint-tr-extractor" -o "$_n/${l%%:*}.pot" "$_n/${l%%:*}.slint" 2>/dev/null
  done
  sh "$1" notes "$_n/court.pot" 2>/dev/null || echo "short comment refused"
  sh "$1" notes "$_n/long.pot" 2> "$_n/err" && echo "long comment wrapped by the extractor not refused"
  grep -q "long.slint:4" "$_n/err" || [ ! -s "$_n/err" ] || echo "refusal names no .slint place ($(cat "$_n/err"))"
  rm -rf "$_n"
}
r=$(notes_vues "$c/outils/traductions.sh")
[ -z "$r" ] && ok "translations: a // comment wrapped by the extractor above an @tr refused by its place" || ko "translations: $r"
sed '/^  casse=\$(awk/s/print \$2; //' "$c/outils/traductions.sh" > "$w/sab-c/outils/traductions.sh"
[ -n "$(notes_vues "$w/sab-c/outils/traductions.sh")" ] && ok "translations: wrapped-note guard seen RED on its sabotage" || ko "translations: wrapped-note guard BLIND"
exit $rouge
