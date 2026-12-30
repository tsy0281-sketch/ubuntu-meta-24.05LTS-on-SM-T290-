import gzip
import sys

SRC = 'boot-v4-fixed.img'
OUT = 'boot-v7-splash.img'
NEW_INIT = 'init-v7'
PART = 64 * 1024 * 1024


def pad4(n):
    return (4 - (n % 4)) % 4


def parse_newc(data):
    p = 0
    out = []
    while p + 110 <= len(data):
        if data[p:p + 6] != b'070701':
            break
        f = [int(data[p + 6 + 8 * i:p + 14 + 8 * i], 16) for i in range(13)]
        filesize = f[6]
        namesize = f[11]
        name = data[p + 110:p + 110 + namesize - 1].decode('utf-8', 'replace')
        dstart = p + 110 + namesize
        dstart += pad4(dstart)
        content = data[dstart:dstart + filesize]
        nxt = dstart + filesize
        nxt += pad4(nxt)
        out.append((name, f, content))
        p = nxt
        if name == 'TRAILER!!!':
            break
    return out


def build_newc(entries):
    buf = bytearray()
    for name, f, content in entries:
        nb = name.encode() + b'\x00'
        hdr = bytearray(b'070701')
        vals = list(f)
        vals[6] = len(content)
        vals[11] = len(nb)
        for v in vals:
            hdr += ('%08X' % v).encode()
        buf += hdr
        buf += nb
        buf += b'\x00' * pad4(len(buf))
        buf += content
        buf += b'\x00' * pad4(len(buf))
    return bytes(buf)


def main():
    img = open(SRC, 'rb').read()
    assert img[:8] == b'ANDROID!', 'no ANDROID magic'

    foot = img[-64:]
    assert foot[:4] == b'AVBf', 'no AVB footer'
    orig_size = int.from_bytes(foot[12:20], 'big')
    print('footer: orig_size=%d' % orig_size)
    raw = bytearray(img[:orig_size - 512])

    page = int.from_bytes(raw[36:40], 'little')
    ksize = int.from_bytes(raw[8:12], 'little')
    rsize = int.from_bytes(raw[16:20], 'little')
    ssize = int.from_bytes(raw[24:28], 'little')
    print('page=%d kernel=%d ramdisk=%d second=%d raw=%d' % (page, ksize, rsize, ssize, len(raw)))

    kstart = page
    kend = kstart + ((ksize + page - 1) // page) * page
    rstart = kend
    sstart = rstart + ((rsize + page - 1) // page) * page
    send = sstart + ((ssize + page - 1) // page) * page

    old_cpio = gzip.decompress(bytes(raw[rstart:rstart + rsize]))
    entries = parse_newc(old_cpio)
    names = [e[0] for e in entries]
    print('cpio entries=%d %s' % (len(entries), names))

    new_init = open(NEW_INIT, 'rb').read()
    replaced = 0
    for i, (name, f, content) in enumerate(entries):
        if name in ('init', './init'):
            f[6] = len(new_init)
            entries[i] = (name, f, new_init)
            replaced += 1
    print('replaced init x%d' % replaced)
    if not replaced:
        return 1

    new_cpio = build_newc(entries)
    new_gz = gzip.compress(new_cpio, 9)
    print('new cpio=%d gz=%d' % (len(new_cpio), len(new_gz)))

    head = bytearray(raw[:page])
    head[16:20] = len(new_gz).to_bytes(4, 'little')

    body = bytes(head) + bytes(raw[kstart:kend]) + new_gz
    body += b'\x00' * ((page - (len(new_gz) % page)) % page)
    body += bytes(raw[sstart:send])

    out = bytearray(body)
    out += b'SignerVer02'
    out += b'\x00' * (512 - len(b'SignerVer02'))
    orig = len(out)
    out += b'\x00' * (PART - len(out) - 64)
    out += b'AVBf'
    out += (1).to_bytes(4, 'big')
    out += (0).to_bytes(4, 'big')
    out += orig.to_bytes(8, 'big')
    out += b'\x00' * (64 - 20)

    if len(out) != PART:
        print('ERR size %d' % len(out))
        return 1
    open(OUT, 'wb').write(out)
    print('OK out=%s size=%d orig=%d' % (OUT, len(out), orig))
    return 0


sys.exit(main())
