#!/bin/sh
# ENGLISH NAMES in the coquille's code (05/12/2026: 4 160 French identifiers renamed in one pass). Every word of
# every identifier of the Rust and Slint code (comments and strings excluded: a string can be a contract, a comment
# is prose) is judged by two dictionaries: unknown to hunspell en_US AND known to hunspell fr_FR = a French word =
# RED. French words that en_US also accepts (« appel », « socle »…) are caught by the closed list PIEGES.
# TYPED exceptions (closed list, dead = RED): technique (term of the trade unknown to en_US), abreviation, anglais
# (an English word fr_FR also knows).
# couvre: coquille/src coquille/crates coquille/theme coquille/proto-slint coquille/proto-gtk4 coquille/commun
# sabotage: a French function name (a color code beside it is no name) ; a trap word (appel) ; a dead exception
. "$(dirname "$0")/commun.sh"
EXCEPTIONS="alloc:technique api:technique chrono:technique conf:technique config:technique ascii:technique
configs:technique dyn:technique env:technique http:technique perf:technique tesseract:technique vad:technique
sortable:technique bluetooth:technique cpu:technique css:technique ctrl:technique dns:technique ethernet:technique
gio:technique json:technique rfc:technique ssd:technique unix:technique uri:technique url:technique usb:technique
vpn:technique revents:technique fff:technique datas:abreviation infos:abreviation seps:abreviation vis:abreviation
dirs:abreviation envs:abreviation metas:abreviation millis:abreviation probs:abreviation uris:abreviation
vpns:abreviation ejectable:anglais globals:anglais schemas:anglais
french:anglais latin:anglais"
PIEGES="appel appels socle clique lieu lieux tache taches police corps pile cote repos taper brut cadre rayon tri precedent
trier valider unite unites ranger"
command -v hunspell > /dev/null && [ -f /usr/share/hunspell/fr_FR.dic ] && [ -f /usr/share/hunspell/en_US.dic ] \
  || { ko "English names: hunspell with en_US and fr_FR missing (pacman -S hunspell hunspell-en_us hunspell-fr)"; exit $rouge; }
# Kept verdict (guard 108): EVERY file read is in the key, by name and content (the .rs/.slint code, both
# dictionaries), hunspell's version by content. A file added or removed moves the key (names are hashed).
q="$racine/coquille"
k=$(memo_cle /usr/share/hunspell/fr_FR.dic /usr/share/hunspell/en_US.dic $(find "$q/src" "$q/crates" "$q/theme" "$q/proto-slint" \
  "$q/proto-gtk4" "$q/commun" \( -name target -prune \) -o \( -name '*.rs' -o -name '*.slint' \) -type f -print 2>/dev/null | sort))-$(
  hunspell -v 2>&1 | head -n 1 | sha256sum | cut -c1-16)
if memo_lire 110-noms "$k" > /dev/null; then ok "English names: kept verdict (same code, dictionaries and hunspell)"; exit $rouge; fi

DIC_FR=$(mktemp); trap 'rm -f "$DIC_FR"' EXIT
tail -n +2 /usr/share/hunspell/fr_FR.dic | iconv -f UTF-8 -t ASCII//TRANSLIT 2>/dev/null | sed 's|/.*||' | tr 'A-Z' 'a-z' > "$DIC_FR"
[ -s "$DIC_FR" ] || { ko "English names: fr_FR dictionary unreadable without accents (iconv)"; exit $rouge; }
mots() {   # mots <folder…>: the words of every identifier of the .rs/.slint code, lowercase, one per line, sorted
  # ONE perl for every file (a process per file cost the static budget, 05/12): `-` joins identifiers in .slint only.
  find "$@" \( -name target -prune \) -o \( -name '*.rs' -o -name '*.slint' \) -type f -print0 | xargs -0 -r perl -0777 -ne '
      my $id = $ARGV =~ /\.slint$/ ? qr/[A-Za-z_][A-Za-z0-9_-]*/ : qr/[A-Za-z_][A-Za-z0-9_]*/; my %v;
      while (m{(//[^\n]*|\#[0-9A-Fa-f]{3,8}\b|/\*.*?\*/|r(#*)".*?"\2|b?"(?:[^"\\]|\\.)*"|b?\x27(?:[^\x27\\]|\\.)\x27|$id)}gs) {
        my $t = $1; next if $t =~ m{^(//|\#|/\*|r#*"|b?"|b?\x27)}; next if $v{$t}++;
        $t =~ s/([a-z0-9])([A-Z])/$1 $2/g; $t =~ s/([A-Z]+)([A-Z][a-z])/$1 $2/g;
        for my $w (split /[_\s-]+/, lc $t) { print "$w\n" if $w =~ /^[a-z]{3,}$/ } }' | sort -u
}
juger() {   # juger <exceptions> <folder…>: one line per French word, then the dead exceptions
  ex=$1; shift
  m=$(mots "$@")
  # Identifiers are ASCII (« fenetre »): fr_FR is read WITHOUT accents, a word or its base (plural, feminine,
  # participle, verb ending) found there = French. hunspell -G alone misses every accented word (measured).
  # The dictionary is never loaded into awk (151 ms a load, 4 loads: the static budget, 05/12): each unknown word
  # gives its candidate keys « word key », ONE grep -F keeps the keys fr_FR holds, a small awk joins.
  paires=$(printf '%s\n' "$m" | hunspell -d en_US -l | sort -u | awk '{ w = $0; print w, w
      n = split("ees ee es s x e ent ait ons ez", suf, " ")
      for (i = 1; i <= n; i++) { k = length(suf[i]); if (length(w) > k + 2 && substr(w, length(w) - k + 1) == suf[i]) {
        b = substr(w, 1, length(w) - k); print w, b; print w, b "e"; print w, b "er" } } }')
  fr=$(printf '%s\n' "$paires" | cut -d' ' -f2 | sort -u | grep -Fx -f - "$DIC_FR" \
    | { cat; echo; printf '%s\n' "$paires"; } | awk 'NF == 0 { p = 1; next } !p { k[$1] = 1; next } ($2 in k) { print $1 }' | sort -u)
  pieges=$(printf '%s\n' "$m" | grep -Fx "$(printf '%s\n' $PIEGES)")
  # ONE awk joins words and exceptions (a grep per word and per exception cost the static budget, 05/12).
  { printf 'E %s\n' $ex; printf 'F %s\n' $fr; printf 'P %s\n' $pieges; } | awk '
    NF < 2 { next }
    $1 == "E" { split($2, p, ":"); ex[p[1]] = $2; ty[p[1]] = p[2]; next }
    $1 == "F" { fr[$2] = 1 } { mot[$2] = 1 }
    END { for (w in mot) if (!(w in ex)) print "French word in an identifier: " w
          for (w in ex) { if (ty[w] !~ /^(technique|abreviation|anglais)$/) print "unknown exception type: " ex[w]
                          if (!(w in fr)) print "dead exception: " ex[w] } }' | sort
}
r=$(juger "$EXCEPTIONS" "$q/src" "$q/crates" "$q/theme" "$q/proto-slint" "$q/proto-gtk4" "$q/commun" 2>/dev/null)
[ -z "$r" ] && ok "English names: no French word in the identifiers of the coquille (hunspell en_US + fr_FR)" \
  || ko "English names: $(echo "$r" | sed 's/^French word in an identifier: //' | tr '\n' ' ' | head -c 3000)"
t=$(mktemp -d)
printf 'fn afficher_fenetre() {}\n// fn commentaire_libre() {}\nconst X: &str = "texte libre";\n' > "$t/a.rs"
s=$(juger "" "$t")
has "$s" ': afficher' && has "$s" ': fenetre' && ! echo "$s" | grep -q 'commentaire\|libre' \
  && ok "English names guard seen red on a French function name (comment and string free)" || ko "English names guard BLIND"
# A color is data (23/12/2026: « #761bec » read as the French word bec); the name beside it is still judged.
printf 'c: #761bec; fenetre: #fff;\n' > "$t/b.slint"; s=$(juger "" "$t"); rm -f "$t/b.slint"
has "$s" ': fenetre' && ! has "$s" ': bec' && ok "English names: a color code is no name, the name beside it is" || ko "English names: a color code read as a name (or its line skipped)"
printf 'let appel = 1;\n' > "$t/a.rs"
juger "" "$t" | grep -q ': appel' && ok "English names guard seen red on a trap word (appel)" || ko "English names guard BLIND (trap word)"
juger "zzz:technique" "$t" | grep -q 'dead exception: zzz' && ok "English names guard: dead exception RED" || ko "English names guard BLIND (dead exception)"
rm -rf "$t"
[ "$rouge" = 0 ] && memo_garder 110-noms "$k" vert
exit $rouge
