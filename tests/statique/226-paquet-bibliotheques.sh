# THE INSTALLED PACKAGE NEVER RECOMPILES A LIBRARY THAT DID NOT CHANGE (28/12/2026, operator: « a build takes seconds »).
# Its target folder lived in /dev/shm under uid 1000: logind empties that ~10 s after the build, so each package redid
# every library, 3 min 53. Known since 23/12, written in a note, held by nothing. chantier.sh is PLAYED on a small tree:
# (1) third-party libraries come back, ours never do (they are always compiled from the sources judged);
# (2) a copy whose fingerprint changed is not put back; an unchanged one is not written again (SSD);
# (3) paquet.sh puts them back before makepkg, copies them after, compiles outside /dev/shm, leaves nothing in RAM.
# couvre: coquille/outils/chantier.sh coquille/outils/paquet.sh coquille/outils/lieux.sh coquille/outils/chantier.json
# sabotage: our crates carried ; changed libraries put back ; copy written each time ; build back in /dev/shm ; libraries never put back ; target left in RAM
. "$(dirname "$0")/commun.sh"
c=$racine/coquille/outils/chantier.sh; p=$racine/coquille/outils/paquet.sh; d=$(mktemp -d); a=""
joue() {   # joue <chantier.sh>: what is wrong with it
  rm -rf "$d/w"; mkdir -p "$d/w/outils" "$d/w/crates/x" "$d/bin" "$d/w/t/release/build/serde-1" "$d/w/t/release/build/coquille-core-1" "$d/w/D"
  cp "$1" "$d/w/outils/chantier.sh"; cp "$racine/coquille/outils/lieux.sh" "$racine/coquille/outils/chantier.json" "$d/w/outils/"
  printf '#!/bin/sh\necho rustc 1\n' > "$d/bin/rustc"; chmod +x "$d/bin/rustc"
  echo 'export RUSTFLAGS=x' > "$d/w/PKGBUILD"; printf '[dependencies]\nserde = "1"\n' | tee "$d/w/Cargo.toml" > "$d/w/crates/x/Cargo.toml"
  printf '[[package]]\nname = "serde"\nsource = "r"\n' > "$d/w/Cargo.lock"
  echo lib > "$d/w/t/release/build/serde-1/l"; echo ours > "$d/w/t/release/build/coquille-core-1/l"
  ch() { PATH="$d/bin:$PATH" BIBLIOTHEQUES="$d/w/D" sh "$d/w/outils/chantier.sh" "$@" 2>&1; }
  ch paquet-garder "$d/w/t" release > /dev/null
  ch paquet-monter "$d/w/u" release > /dev/null
  [ -f "$d/w/u/release/build/serde-1/l" ] || echo "the libraries do not come back"
  [ ! -e "$d/w/u/release/build/coquille-core-1" ] || echo "our own crates are carried"
  v=$(ch paquet-garder "$d/w/t" release); has "$v" 'copy up to date' || echo "an unchanged copy is written again"
  printf '[[package]]\nname = "serde"\nsource = "r2"\n' > "$d/w/Cargo.lock"
  ch paquet-monter "$d/w/v" release > /dev/null
  [ ! -e "$d/w/v/release" ] || echo "libraries that changed are put back"
}
texte() {   # texte <paquet.sh>
  avant "$1" 'chantier[.]sh. paquet-monter' 'makepkg -f' && avant "$1" 'makepkg -f' 'chantier[.]sh. paquet-garder' || echo "the libraries are not put back before the build and copied after"
  appelle "$1" 'M=/run/coquille-paquet; copie=[$]BIBLIOTHEQUES_MACHINE' || echo "the package compiles in a folder logind empties"
  appelle "$1" '^ *trap .*rm -rf .[$]M/cible.*EXIT' || echo "the target folder stays in RAM after the build"
}
v=$(joue "$c"); [ -z "$v" ] && ok "package libraries: kept, only those that did not change, never ours" || ko "chantier.sh: $(echo "$v" | tr '\n' ';')"
v=$(texte "$p"); [ -z "$v" ] && ok "package build: libraries put back before, copied after, no RAM left" || ko "paquet.sh: $(echo "$v" | tr '\n' ';')"
sab() { sed "$3" "$2" > "$d/s"; [ "$(cat "$d/s")" != "$(cat "$2")" ] || a="$a [$1: nothing changed]"; }
sab "our crates carried" "$c" 's/^EXCLUS="--exclude=debug.build.coquille[*]/EXCLUS="/'; [ -n "$(joue "$d/s")" ] || a="$a [our crates carried]"
sab "changed libraries put back" "$c" '/changed since the copy, compiled/d'; [ -n "$(joue "$d/s")" ] || a="$a [changed libraries put back]"
sab "copy written each time" "$c" '/package libraries: copy up to date/d'; [ -n "$(joue "$d/s")" ] || a="$a [copy written each time]"
sab "build back in /dev/shm" "$p" 's#M=/run/coquille-paquet;#M=/dev/shm/coquille-paquet;#'; [ -n "$(texte "$d/s")" ] || a="$a [build back in /dev/shm]"
sab "libraries never put back" "$p" '/paquet-monter [$]M/d'; [ -n "$(texte "$d/s")" ] || a="$a [libraries never put back]"
sab "target left in RAM" "$p" '/^ *trap .*EXIT$/d'; [ -n "$(texte "$d/s")" ] || a="$a [target left in RAM]"
rm -rf "$d"
[ -z "$a" ] && ok "package libraries guard seen red on its sabotages" || ko "package libraries guard BLIND:$a"
exit $rouge
