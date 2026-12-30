import fcntl, struct, sys

FBIOGET_VSCREENINFO = 0x4600
FBIOPUT_VSCREENINFO = 0x4601

path = '/dev/fb0'
f = open(path, 'rb+')
buf = bytearray(160)
fcntl.ioctl(f, FBIOGET_VSCREENINFO, buf, 1)
names = ['xres','yres','xres_virtual','yres_virtual','xoffset','yoffset','bits_per_pixel']
print('BEFORE', dict(zip(names, struct.unpack('<7I', buf[:28]))))

want = sys.argv[1:] if len(sys.argv) > 1 else ['800','1280','1280','1280','0','0']
vals = [int(v) for v in want]
new = bytearray(buf)
struct.pack_into('<6I', new, 0, *vals)
# keep the rest (bpp, red/green/blue fields, timings) untouched
try:
    r = fcntl.ioctl(f, FBIOPUT_VSCREENINFO, new, 1)
    print('PUT ret', r)
except OSError as e:
    print('PUT failed:', e)

chk = bytearray(160)
fcntl.ioctl(f, FBIOGET_VSCREENINFO, chk, 1)
print('AFTER ', dict(zip(names, struct.unpack('<7I', chk[:28]))))