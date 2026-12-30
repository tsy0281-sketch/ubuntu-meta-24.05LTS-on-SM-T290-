import struct, sys
path = sys.argv[1] if len(sys.argv) > 1 else '/lib/firmware/wcnss.mdt'
d = open(path, 'rb').read()
h = struct.unpack('<16sHHIIIIIHHHHHH', d[:52])
entry, phoff, phentsize, phnum = h[4], h[5], h[9], h[10]
print('size', len(d), 'entry', hex(entry), 'phoff', phoff, 'phentsize', phentsize, 'phnum', phnum)
for i in range(phnum):
    t, off, va, pa, fs, ms, fl, al = struct.unpack('<8I', d[phoff + i * phentsize: phoff + i * phentsize + 32])
    print(i, 'type', t, 'off', off, 'vaddr', hex(va), 'paddr', hex(pa), 'filesz', fs, 'memsz', ms)
