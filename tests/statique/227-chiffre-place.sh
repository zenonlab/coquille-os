# A KEY THAT CHOOSES IS KNOWN BY ITS PLACE, NEVER BY THE CHARACTER IT TYPES (28/12/2026). « 1 to 4: choose » of the power
# menu did nothing on a French keyboard, whose key 4 types « ' »: the window compared `ev.text` with "4". The digits go
# through `digit-of` (bridge::keyboard::digit_key); no window compares a key with a written character.
# couvre: *.slint
# sabotage: a key compared with a digit ; with a letter, the other way round ; a digit read from the text
. "$(dirname "$0")/commun.sh"
juge() {   # juge <file.slint>...: one « file:line » per key known by its character
  awk '{ l = $0; sub(/^[ \t]*\/\/.*$/, "", l) }
    l ~ /ev[.]text[ \t]*[!=]=[ \t]*"/ || l ~ /"[ \t]*[!=]=[ \t]*ev[.]text/ || l ~ /ev[.]text[.]to-float/ { print FILENAME ":" FNR }' "$@"
}
d=$(juge $(find "$racine/coquille/src" "$racine/coquille/theme" -name '*.slint' | sort))
[ -z "$d" ] && ok "keys: no window knows a key by the character it types" \
  || ko "key known by its character, mute on another keyboard (use digit-of): $(echo "$d" | sed "s|$racine/||" | tr '\n' ' ')"
t=$(mktemp -d)
printf 'if (ev.text == Key.Escape) { return accept; }\nlet n = root.digit-of(ev.text, ev.modifiers.shift);\n// ev.text == "1" (old)\n' > "$t/bon.slint"
printf 'if (ev.text == "1") { return accept; }\n' > "$t/a.slint"
printf 'if ("q" == ev.text) { return accept; }\n' > "$t/b.slint"
printf 'root.digit(ev.text.to-float());\n' > "$t/c.slint"
[ -z "$(juge "$t/bon.slint")" ] && [ -n "$(juge "$t/a.slint")" ] && [ -n "$(juge "$t/b.slint")" ] && [ -n "$(juge "$t/c.slint")" ] \
  && ok "guard 227 seen red on its sabotages" || ko "guard 227 blind"
rm -rf "$t"
exit $rouge
