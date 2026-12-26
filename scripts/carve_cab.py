"""Pull the files out of an MSI (OLE container) without running it: rebuild each stream, keep the CAB ones."""
import struct, sys, pathlib
d = pathlib.Path(sys.argv[1]).read_bytes()
ss = 1 << struct.unpack_from('<H', d, 30)[0]
sec = lambda n: d[(n + 1) * ss:(n + 2) * ss]
u32 = lambda b: list(struct.unpack('<%dI' % (len(b) // 4), b))
difat = u32(d[76:512]); n = struct.unpack_from('<I', d, 68)[0]
while n < 0xFFFFFFFA:
    x = u32(sec(n)); difat += x[:-1]; n = x[-1]
fat = [v for s in difat if s < 0xFFFFFFFA for v in u32(sec(s))]
def chain(n):
    out, seen = [], set()
    while n < 0xFFFFFFFA and n not in seen:
        seen.add(n); out.append(sec(n)); n = fat[n]
    return b''.join(out)
dirs = chain(struct.unpack_from('<I', d, 48)[0])
k = 0
for i in range(0, len(dirs), 128):
    e = dirs[i:i + 128]
    if e[66] != 2: continue
    start, size = struct.unpack_from('<II', e, 116)
    if size < 4096: continue
    s = chain(start)[:size]
    if s[:4] == b'MSCF':
        pathlib.Path(sys.argv[2], f'payload{k}.cab').write_bytes(s); k += 1
print(k, 'cab(s)')
