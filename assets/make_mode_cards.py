"""Build the menu mode-card screenshots (AI-assisted; cite per course policy).

Input: the simulated frames sim/xsim_work/renderer_frame_tb/thumb_{practice,2p,cpu,chaos}.ppm
(640x480, 4 bits per channel, written by sim/renderer_frame_tb.sv), i.e. real screenshots of
each mode rendered by the RTL itself.
Each is box-filtered to 96x72 and reduced to 16 colours (k-means), giving
  assets/hud_thumb.mem      4 x 6912 texels, 4-bit palette index (card-major, row-major)
  assets/hud_thumb_pal.mem  4 x 16 colours, 12-bit RGB
  sim/mode_cards.png        preview
"""
from pathlib import Path
import random, struct, zlib

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "sim" / "xsim_work" / "renderer_frame_tb"
NAMES = ["practice", "2p", "cpu", "chaos"]
W, H = 96, 72


def read_ppm(p):
    d = p.read_text().split()
    w, h = int(d[1]), int(d[2])
    v = list(map(int, d[4:]))
    return w, h, [tuple(v[3 * i:3 * i + 3]) for i in range(w * h)]


def shrink(w, h, px):
    out = []
    for ty in range(H):
        y0, y1 = ty * h // H, (ty + 1) * h // H
        for tx in range(W):
            x0, x1 = tx * w // W, (tx + 1) * w // W
            acc = [0, 0, 0]
            n = 0
            for y in range(y0, y1):
                for x in range(x0, x1):
                    c = px[y * w + x]
                    acc[0] += c[0]; acc[1] += c[1]; acc[2] += c[2]
                    n += 1
            out.append(tuple(a / n for a in acc))
    return out


def kmeans(px, k=16, iters=12):
    rng = random.Random(385)
    cent = [px[i] for i in rng.sample(range(len(px)), k)]
    for _ in range(iters):
        groups = [[] for _ in range(k)]
        for p in px:
            j = min(range(k), key=lambda c: sum((p[t] - cent[c][t]) ** 2 for t in range(3)))
            groups[j].append(p)
        cent = [tuple(sum(q[t] for q in g) / len(g) for t in range(3)) if g else cent[i]
                for i, g in enumerate(groups)]
    pal = [tuple(max(0, min(15, round(c))) for c in cc) for cc in cent]
    idx = [min(range(k), key=lambda c: sum((p[t] - pal[c][t]) ** 2 for t in range(3))) for p in px]
    return pal, idx


pals, idxs = [], []
for n in NAMES:
    w, h, px = read_ppm(SRC / f"thumb_{n}.ppm")
    pal, idx = kmeans(shrink(w, h, px))
    pals.append(pal); idxs.append(idx)
    print(n, "ok")

with open(ROOT / "assets" / "hud_thumb.mem", "w") as f:
    for idx in idxs:
        f.write("\n".join("%x" % i for i in idx) + "\n")
with open(ROOT / "assets" / "hud_thumb_pal.mem", "w") as f:
    for pal in pals:
        f.write("\n".join("%x%x%x" % c for c in pal) + "\n")

rows = []
for y in range(H * 2):
    line = []
    for pal, idx in zip(pals, idxs):
        line += [tuple(v * 17 for v in pal[idx[(y // 2) * W + x // 2]]) for x in range(W * 2)] + [(0, 0, 0)] * 6
    rows.append(line)
raw = b"".join(b"\x00" + bytes(v for p in r for v in p) for r in rows)
def chunk(t, d):
    return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
(ROOT / "sim" / "mode_cards.png").write_bytes(
    b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", len(rows[0]), len(rows), 8, 2, 0, 0, 0)) +
    chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))
