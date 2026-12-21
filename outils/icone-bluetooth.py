# Inserts the Bluetooth icons (Material Design U+F00AF on, U+F00B2 off): the writing tool does not pass them through.
import sys
p = sys.argv[1]
t = open(p, encoding='utf-8').read().replace('BT_ON', chr(0xF00AF)).replace('BT_OFF', chr(0xF00B2))
open(p, 'w', encoding='utf-8', newline='\n').write(t)
