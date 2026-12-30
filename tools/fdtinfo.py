import struct, sys

MAGIC = b'\xd0\x0d\xfe\xed'

def find_fdts(buf):
    res = []
    i = 0
    while True:
        i = buf.find(MAGIC, i)
        if i < 0:
            break
        if i + 40 <= len(buf):
            total = struct.unpack('>I', buf[i + 4:i + 8])[0]
            if 40 <= total <= 2 * 1024 * 1024 and i + total <= len(buf):
                res.append((i, total))
                i += total
                continue
        i += 4
    return res

def parse(blob, base):
    hdr = struct.unpack('>10I', blob[:40])
    (magic, total, off_struct, off_strings, off_rsv, ver, last_comp, boot_cpu, size_strings, size_struct) = hdr
    strings = blob[off_strings:off_strings + size_strings]
    s = blob[off_struct:off_struct + size_struct]
    p = 0
    path = []
    nodes = {}
    while p < len(s):
        tok = struct.unpack('>I', s[p:p + 4])[0]
        p += 4
        if tok == 1:  # BEGIN_NODE
            end = s.index(b'\0', p)
            name = s[p:end].decode('utf-8', 'replace')
            p = end + 1
            p = (p + 3) & ~3
            path.append(name)
        elif tok == 2:  # END_NODE
            if path:
                path.pop()
        elif tok == 3:  # PROP
            ln, nameoff = struct.unpack('>II', s[p:p + 8])
            p += 8
            val = s[p:p + ln]
            p = (p + ln + 3) & ~3
            name = strings[nameoff:strings.index(b'\0', nameoff)].decode()
            full = '/' + '/'.join([x for x in path if x])
            nodes.setdefault(full, {})[name] = val
        elif tok == 4:  # NOP
            pass
        elif tok == 9:  # END
            break
        else:
            break
    return nodes, off_rsv

def main():
    path = sys.argv[1]
    buf = open(path, 'rb').read()
    fdts = find_fdts(buf)
    print(path, 'size', len(buf), 'found fdts', len(fdts), [hex(o) for o, t in fdts][:12])
    for idx, (off, total) in enumerate(fdts):
        if len(fdts) > 8:
            break
        nodes, off_rsv = parse(buf[off:off + total], off)
        print(f'--- FDT #{idx} at {hex(off)} total {total}')
        for k in sorted(nodes):
            if 'reserved-memory' in k:
                d = nodes[k]
                reg = d.get('reg')
                if reg and len(reg) >= 8:
                    if len(reg) == 8:
                        a, sz = struct.unpack('>II', reg)
                    else:
                        a, sz = struct.unpack('>QQ', reg[:16])
                    name = k.split('/')[-1]
                    comp = d.get('compatible', b'').split(b'\0')[0].decode('utf-8', 'replace')
                    print(f'  {name:28s} base=0x{a:08x} size=0x{sz:08x} ({comp})')
        # memory node
        for k in sorted(nodes):
            if k.startswith('/memory'):
                reg = nodes[k].get('reg')
                if reg:
                    a, sz = struct.unpack('>II', reg[:8]) if len(reg) == 8 else struct.unpack('>QQ', reg[:16])
                    print(f'  {k} base=0x{a:x} size=0x{sz:x}')

main()
