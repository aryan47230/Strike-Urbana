import sys, zlib, struct
def conv(src, dst):
    d = open(src).read().split()
    w, h = int(d[1]), int(d[2]); v = list(map(int, d[4:]))
    maximum = int(d[3])
    raw = b''.join(b'\x00' + bytes(min(255, c * 255 // maximum) for c in v[y*w*3:(y+1)*w*3]) for y in range(h))
    def chunk(t, b): return struct.pack('>I', len(b)) + t + b + struct.pack('>I', zlib.crc32(t + b) & 0xffffffff)
    open(dst, 'wb').write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(raw)) + chunk(b'IEND', b''))
for a in sys.argv[1:]: conv(a, a.replace('.ppm', '.png'))
