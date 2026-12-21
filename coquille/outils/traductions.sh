#!/bin/sh
# The ONE extraction of the texts to translate (src/i18n.rs): every Rust `tr!`/`trf!`/`trn!`/`n_!` (xgettext, gettext's own
# Rust support), every Slint `@tr` (slint-tr-extractor at the Slint version of Cargo.lock) and every shortcut help
# `-- aide:` of hyprland.lua (awk, below), merged into ONE
# template. Used by the translation guard (tests/statique/100-traductions.sh) and by whoever changes a text.
#
#   traductions.sh modele <out.pot> [<lieux.pot>]  the template; also the same texts WITH source locations (messages)
#   traductions.sh mettre-a-jour                 writes translations/coquille.pot, then msgmerge into every <code>.po
#
# 🛑 The committed template has NO source locations and NO creation date: it changes only when a TEXT changes (no
# churn for translators, Weblate merges it as is). Fuzzy guesses are never made (--no-fuzzy-matching): a wrong
# translation shown is worse than an English one, and the guard reports the missing entry.
set -eu
c=$(cd "$(dirname "$0")/.." && pwd)
. "$c/outils/lieux.sh"
x="$OUTILS_RUST/bin/slint-tr-extractor"
v=$(awk '/^name = "slint"$/ { getline; gsub(/version = |"/, ""); print }' "$c/Cargo.lock")
[ -x "$x" ] && [ "$(cat "$OUTILS_RUST/.slint" 2>/dev/null)" = "$v" ] \
  || { echo "slint-tr-extractor absent or not Slint $v: sh tests/outils/installer.sh" >&2; exit 2; }

# rust_pot <work dir>: the Rust texts of the files listed in <w>/rs, into <w>/rust.pot. INCREMENTAL (2026-12-06:
# xgettext over the 2.1 MB of Rust = 0.58 s, the translation guard's whole cost, 5.5 s under the full static run):
# xgettext runs PER FILE and each result is kept in $XG_CACHE under the sha256 of (xgettext version, keywords, file
# name, file bytes); only a changed file is extracted again (in parallel), then msgcat joins the per-file results in
# the same order: the same entries, locations and order as one xgettext over the list (proven 2026-12-06: template
# and located template equal to one xgettext, cold, warm and after a file changed; header lines aside).
# Space: the cache holds exactly the files of the last run (every other entry removed). An entry gone under a parallel
# run = msgcat fails = ONE xgettext over the whole list (never a partial template).
# 🛑 PERSISTENT cache (07/12/2026): in /dev/shm it died with every WSL restart (idle stop after 1 h, sleep), and the
#    first static run after a pause was RED (guard 100 cold 12 229 ms against 535 warm, ceiling 10 000). The user's
#    cache directory survives a restart on WSL and on the real OS. NEVER /dev/shm, /run or /tmp here (guard 100).
XG_CACHE=${XG_CACHE:-${XDG_CACHE_HOME:-${HOME:-$(getent passwd "$(id -u)" | cut -d: -f6)}/.cache}/arch-config/traductions-xgettext}   # home read, never assumed: guard 93
XG_MOTS='--keyword=tr! --keyword=trf! --keyword=trn!:1,2 --keyword=trc!:1c,2 --keyword=n_!'
rust_pot() {
  id=$({ xgettext --version | head -1; echo "$XG_MOTS"; } | sha256sum | cut -c1-16)
  mkdir -p "$XG_CACHE"
  # shellcheck disable=SC2046 # file names hold no blank (garde 00)
  sha256sum $(cat "$1/rs") | awk -v c="$XG_CACHE" -v id="$id" '{ n = $2; gsub("/", "%", n); print $2, c "/" id "-" substr($1, 1, 24) "-" n ".pot" }' > "$1/entrees"
  while read -r f e; do [ -f "$e" ] || echo "$f $e"; done < "$1/entrees" \
    | xargs -r -P "$(nproc 2>/dev/null || echo 4)" -n2 sh -c 'xgettext -L Rust --from-code=UTF-8 --force-po '"$XG_MOTS"' -o "$2.$$" "$1" \
        && sed -i "/^\"POT-Creation-Date: /d; /^\"Plural-Forms: /d" "$2.$$" && mv "$2.$$" "$2"' _
  cut -d' ' -f2 "$1/entrees" | sed 's|.*/||' > "$1/gardees"
  ls "$XG_CACHE" | grep -vxFf "$1/gardees" | sed "s|^|$XG_CACHE/|" | xargs -r rm -f
  # shellcheck disable=SC2046,SC2086 # file names hold no blank; XG_MOTS is a list of options
  # ⚠️ NEVER --use-first here: it keeps the locations of a text's FIRST file only (measured: « {} of {} » lost 3 of 4).
  # Headers are made identical when an entry is kept (date and plural lines removed), so nothing conflicts.
  msgcat --force-po -o "$1/rust.pot" $(cut -d' ' -f2 "$1/entrees") 2>/dev/null \
    || xgettext -L Rust --from-code=UTF-8 --force-po $XG_MOTS -f "$1/rs" -o "$1/rust.pot"
}

# notes <slint.pot>: ⚠️ the extractor turns a `//` comment just above an @tr into a `#.` note and WRAPS a long one
# without repeating `#.` (Slint 1.19.1, measured 07/12): msgcat then fails with « keyword "…" unknown », naming no
# source. Refused here by the .slint place. Guard 100 (`notes_vues`) runs the real extractor on a long comment.
notes() {
  casse=$(awk '!/^(#|msg|"|$)/ { m = 1; next } m && /^#: / { print $2; m = 0 }' "$1")
  [ -z "$casse" ] && return 0
  echo "slint-tr-extractor wrapped a // comment just above an @tr into a broken note, at: $(echo $casse). Shorten that comment (one line under 80 characters) or move it away from the @tr." >&2
  return 1
}

modele() {
  w=$(mktemp -d /dev/shm/traductions-modele.XXXXXX)
  (
    cd "$c"
    find src -name '*.rs' | sort > "$w/rs"
    rust_pot "$w"
    # shellcheck disable=SC2046 # file names hold no blank (garde 00)
    "$x" -o "$w/slint.pot" $(find src theme -name '*.slint' | sort)
    notes "$w/slint.pot" || exit 1
    # Shortcut help (Super+F1): the `-- aide:` texts of hyprland.lua, ENGLISH, shown through the catalogue by
    # src/bus/hypr_help.rs. Same cut as there: the LAST « -- aide: », a final « (Super ...) » / « (digit ...) » removed.
    awk 'BEGIN { print "msgid \"\""; print "msgstr \"\""; print "\"Content-Type: text/plain; charset=UTF-8\\n\""; print "" }
      /hl\.bind\(.*-- aide: / {
        t = $0; sub(/.*-- aide: /, "", t); sub(/ \((Super|digit)[^)]*\)$/, "", t)
        gsub(/\\/, "\\\\", t); gsub(/"/, "\\\"", t)
        if (!(t in vu)) { vu[t] = 1; print "msgid \"" t "\""; print "msgstr \"\""; print "" }
      }' ../hyprland.lua > "$w/aide.pot"
    [ -z "${2:-}" ] || msgcat --use-first --force-po -o "$2" "$w/rust.pot" "$w/slint.pot" "$w/aide.pot"
    msgcat --use-first --force-po --no-location --sort-output -o "$w/tout.pot" "$w/rust.pot" "$w/slint.pot" "$w/aide.pot"
  ) || { rm -rf "$w"; exit 1; }
  # Our own header (the tools' placeholders and dates are noise), then every entry after theirs.
  {
    printf '%s\n' \
      '# Template of EVERY text of the coquille (src/i18n.rs): generated by coquille/outils/traductions.sh, never' \
      '# edited by hand. A language = translations/<code>.po made from it (msginit), kept in step by mettre-a-jour.' \
      'msgid ""' 'msgstr ""' '"Project-Id-Version: coquille\n"' '"Content-Type: text/plain; charset=UTF-8\n"' \
      '"Content-Transfer-Encoding: 8bit\n"' ''
    awk 'corps; /^$/ && !corps { corps = 1 }' "$w/tout.pot"
  } > "$1"
  rm -rf "$w"
}

case "${1:-}" in
  modele) modele "$2" "${3:-}" ;;
  # rust <work dir>: rust_pot alone on <dir>/rs, paths relative to the current folder (the guard's proof of equality).
  rust) rust_pot "$2" ;;
  notes) notes "$2" ;;
  mettre-a-jour)
    modele "$c/translations/coquille.pot"
    for po in "$c"/translations/*.po; do
      msgmerge --quiet --update --backup=none --no-fuzzy-matching --no-location "$po" "$c/translations/coquille.pot"
    done ;;
  *) echo "usage: traductions.sh modele <out.pot> [<lieux.pot>] | mettre-a-jour" >&2; exit 2 ;;
esac
