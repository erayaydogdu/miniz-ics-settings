"""Print selected methods from dexdump -d output, one compact line per instruction. Usage: dexm.py dex.txt CLASS [method-regex]"""
import re, sys
want_cls, want = sys.argv[2], re.compile(sys.argv[3] if len(sys.argv) > 3 else '.')
on = False
for line in open(sys.argv[1], errors='replace'):
    h = re.search(r'\|\[[0-9a-f]+\] (\S+?):\(', line)
    if h:
        cls, _, m = h.group(1).rpartition('.')
        on = cls.split('.')[-1] == want_cls and bool(want.search(m))
        if on: print('\n=== ' + h.group(1))
        continue
    if on:
        i = re.search(r'\|([0-9a-f]{4}): (.*)', line)
        if i and not re.search(r'Log;|StringBuilder|StringBuffer|ICSException', i.group(2)):
            s = re.sub(r' // \S+@\S+$', '', i.group(2))
            print(i.group(1), s.replace('Ljp/bagworm/evo2/ics/', '').replace('Ljp/ksksue/driver/serial/', ''))
