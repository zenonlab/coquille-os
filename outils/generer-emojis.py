# Generates emojis-<code>.txt (data of the emoji picker, one per language: English + each translations/<code>.po,
# guard 08): one emoji per line, official CLDR name in that language + keywords for search.
# Official Unicode sources (to download again to update, then run this script again):
#   - order and list: https://unicode.org/Public/emoji/latest/emoji-test.txt  (« fully-qualified » lines)
#   - names         : https://raw.githubusercontent.com/unicode-org/cldr-json/main/cldr-json/cldr-annotations-full/annotations/<code>/annotations.json
#                      + annotationsDerived/<code>/annotations.json (skin tones, flags, combinations)
# Usage: python generer-emojis.py emoji-test.txt <code>.json <code>-derived.json > ../emojis-<code>.txt
# An emoji without a name in that language keeps its English name (never lost).
import json, sys
sys.stdout.reconfigure(encoding='utf-8', newline='\n')   # ⚠️ on Windows, otherwise CRLF line ends (broken on Linux)

def load(path):
    j = json.load(open(path, encoding='utf-8'))
    root = j.get('annotations') or j.get('annotationsDerived')   # base file or derived file
    return root['annotations']

test, fr, derived = sys.argv[1], load(sys.argv[2]), load(sys.argv[3]) if len(sys.argv) > 3 else {}
names = {**derived, **fr}
for line in open(test, encoding='utf-8'):
    if '; fully-qualified' not in line:
        continue
    after = line.split('#', 1)[1].strip()          # « 😀 E1.0 grinning face »
    emoji, _, rest = after.partition(' ')
    if any(0x1F3FB <= ord(c) <= 0x1F3FF for c in emoji):
        continue                                    # skin tone variants: the list goes from ~3,900 to ~1,900, readable

    english = rest.split(' ', 1)[1] if ' ' in rest else rest
    a = names.get(emoji) or names.get(emoji.replace('️', '')) or {}
    name = (a.get('tts') or [english])[0]
    words = [m for m in a.get('default', []) if m != name][:4]   # 4 keywords: enough to search, readable line
    sys.stdout.write(f"{emoji}  {name}" + (f"  · {', '.join(words)}" if words else '') + '\n')
