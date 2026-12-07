"""Generate the lane wood-grain texture (original art, AI-assisted; cite per course policy).

64 x 256 texels, 4 bits (grain brightness, 8 = neutral). Across: 4 boards of 16 texels each
(the renderer samples it with the per-pixel board accumulator U). Along: 2 in per texel (512 in
before it repeats; the renderer also offsets each board group so the repeat is not visible).
Writes assets/wood_texture.mem and sim/wood_texture.png (preview).
"""
from pathlib import Path
import math, random, struct, zlib

W, H = 64, 256
ROOT = Path(__file__).resolve().parents[1]
rng = random.Random(385)


def smooth_noise(n, scale):
    pts = [rng.uniform(-1, 1) for _ in range(n // scale + 3)]
    out = []
    for i in range(n):
        f, k = (i % scale) / scale, i // scale
        t = f * f * (3 - 2 * f)
        out.append(pts[k] * (1 - t) + pts[k + 1] * t)
    return out


tex = [[8] * W for _ in range(H)]
for board in range(4):
    phase = rng.uniform(0, 6.28)
    freq = rng.uniform(0.55, 0.9)
    wob = smooth_noise(H, 24)
    wob2 = smooth_noise(H, 7)
    tone = rng.uniform(-0.6, 0.6)
    knots = [(rng.randrange(H), rng.uniform(4, 11)) for _ in range(rng.randrange(0, 2))]
    for y in range(H):
        for xx in range(16):
            x = board * 16 + xx
            g = math.sin((xx + 3.0 * wob[y] + 0.8 * wob2[y]) * freq + phase)
            v = 8 + tone + 2.2 * g + rng.uniform(-0.7, 0.7)
            for ky, kr in knots:
                d = math.hypot((y - ky) / 2.5, xx - 8)
                if d < kr / 3:
                    v -= 3.0 * (1 - d / (kr / 3))
            if xx == 0:
                v -= 2.5                                         # board joint
            tex[y][x] = max(0, min(15, int(round(v))))

with open(ROOT / "assets" / "wood_texture.mem", "w") as f:
    for row in tex:
        f.write("\n".join("%x" % v for v in row) + "\n")

base = (234, 170, 102)
rows = [[tuple(max(0, min(255, c + (v - 8) * 9)) for c in base) for v in row] for row in tex]
raw = b"".join(b"\x00" + bytes(c for px in row for p in (px, px, px) for c in p) for row in rows)
def chunk(t, d):
    return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", W * 3, H, 8, 2, 0, 0, 0))
png += chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b"")
(ROOT / "sim" / "wood_texture.png").write_bytes(png)
print("wrote", W * H, "texels")
