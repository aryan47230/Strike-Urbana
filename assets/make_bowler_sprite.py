"""Generate the translucent bowler sprite (original art, AI-assisted; cite per course policy).

A generic, chunky humanoid seen from behind (rounded head, barrel torso, thick limbs, big shoes),
modelled as a union of 3D capsules / ellipsoids in world inches and lit with a simple Lambert +
rim model, so the see-through figure reads as a solid, rounded body rather than a flat outline.

8 poses x 128 rows x 64 cols, 4 bits per texel:
    0 = transparent, 1..14 = shade (dark -> light), 15 = rim highlight
Texel = 48/128 in (square). Column 32 = body centre line, row 127 = floor, row 0 = 48 in.
Short proportions keep the head below the 60 in camera so the pins stay visible.
Even indices: stance, backswing, slide/release, follow-through.
Odd indices: relit geometric interpolations between those key poses.
Hand positions match where bowling_renderer draws the held ball (seen from the setup camera).

Writes assets/bowler_sprite.mem (one hex digit per texel) and sim/bowler_sprite.png (preview).
"""
from pathlib import Path
import math, struct, zlib

W, H, S = 64, 128, 48.0 / 128
ROOT = Path(__file__).resolve().parents[1]
LIGHT = (-0.45, 0.55, 0.70)                   # from upper left, toward the viewer
_n = math.sqrt(sum(v * v for v in LIGHT)); LIGHT = tuple(v / _n for v in LIGHT)


def seg_d(px, pz, a, b):
    (ax, az), (bx, bz) = a, b
    vx, vz = bx - ax, bz - az
    t = max(0.0, min(1.0, ((px - ax) * vx + (pz - az) * vz) / (vx * vx + vz * vz + 1e-9)))
    return math.hypot(px - ax - t * vx, pz - az - t * vz)


def pose(hip_z, sh_z, head_z, lean, r_arm, l_arm, l_leg, r_leg):
    """Shapes as (kind, params, depth_bias). Bias orders overlapping parts (higher = nearer)."""
    s = []
    hx = lean
    s.append(("ell", (hx * 1.1, head_z, 5.3, 5.7), 1.0))                   # head
    s.append(("cap", ((hx * 0.9, head_z - 3.0), (hx * 0.6, sh_z + 1.0), 2.6), 0.2))   # neck
    # barrel torso: one superellipsoid (smooth, no banding), shoulders slightly wider than waist
    s.append(("box", (hx * 0.5, (sh_z + hip_z) / 2 + 0.6, 7.0, (sh_z - hip_z) / 2 + 2.4, 3.2), 0.0))
    s.append(("cap", ((-2.6, hip_z), (2.6, hip_z), 3.7), -0.2))            # hips / shorts
    for chain, r0, r1, bias in ((r_arm, 1.9, 1.5, 0.6), (l_arm, 1.9, 1.5, 0.6),
                                (l_leg, 2.5, 2.0, -0.4), (r_leg, 2.5, 2.0, -0.4)):
        n = len(chain) - 1
        for i, (a, b) in enumerate(zip(chain, chain[1:])):
            s.append(("cap", (a, b, r0 + (r1 - r0) * i / max(1, n - 1)), bias))
    hxp, hzp = r_arm[-1]
    s.append(("ell", (hxp, hzp, 1.9, 2.1), 0.8))                           # right hand
    for foot in (l_leg[-1], r_leg[-1]):                                     # chunky shoes (heel toward us)
        s.append(("ell", (foot[0], foot[1] + 0.5, 2.9, 1.9), 0.2))
    return s


POSES = [
    pose(18, 30, 39.5, 0,
         r_arm=[(6.4, 29.5), (7.4, 24.0), (4.6, 29.0)],
         l_arm=[(-6.4, 29.5), (-6.8, 24.0), (0.5, 28.5)],
         l_leg=[(-2.7, 17), (-2.9, 9), (-3.1, 1.6)],
         r_leg=[(2.7, 17), (2.9, 9), (3.1, 1.6)]),
    pose(17, 28.5, 38, -0.8,
         r_arm=[(6.2, 28), (6.6, 23.0), (4.6, 23.5)],
         l_arm=[(-6.4, 28), (-9.4, 26.0), (-11.6, 24.0)],
         l_leg=[(-2.7, 16), (-2.4, 8), (-2.2, 1.6)],
         r_leg=[(2.7, 16), (4.0, 8), (4.6, 2.6)]),
    pose(14, 25, 34, -1.2,
         r_arm=[(5.8, 24.5), (5.4, 18.5), (4.4, 16.8)],
         l_arm=[(-6.2, 24.5), (-9.2, 23.0), (-11.6, 22.0)],
         l_leg=[(-2.7, 13.5), (-3.6, 7), (-3.4, 1.6)],
         r_leg=[(2.7, 13.5), (6.5, 7), (10.0, 2.4)]),
    pose(16, 27.5, 37, -0.8,
         r_arm=[(6.0, 27), (7.2, 33.0), (6.2, 40.0)],
         l_arm=[(-6.2, 27), (-9.2, 25.0), (-11.6, 24.0)],
         l_leg=[(-2.7, 15), (-3.4, 8), (-3.4, 1.6)],
         r_leg=[(2.7, 15), (6.0, 8), (9.6, 2.8)]),
]


def interpolate(a,b,t):
    if isinstance(a,tuple): return tuple(interpolate(x,y,t) for x,y in zip(a,b))
    return a+(b-a)*t

# Interpolate the modeled limbs, then relight; this is not a blended duplicate bitmap.
keyframes=POSES
POSES=[]
for i,a in enumerate(keyframes):
    b=keyframes[min(i+1,3)] if i<3 else keyframes[0]
    POSES.append(a)
    POSES.append([(ka,interpolate(pa,pb,0.5),ba+(bb-ba)*0.5)
                  for (ka,pa,ba),(kb,pb,bb) in zip(a,b)])


def height(shapes, x, z):
    """Height of the body surface toward the viewer (None = empty)."""
    best = None
    for kind, p, bias in shapes:
        if kind == "cap":
            a, b, r = p
            d = seg_d(x, z, a, b)
            if d < r:
                h = math.sqrt(r * r - d * d) + bias
                best = h if best is None or h > best else best
        elif kind == "box":
            cx, cz, rx, rz, pw = p
            taper = 1.0 - 0.10 * max(0.0, (cz - z) / rz)          # narrower toward the waist
            q = abs((x - cx) / (rx * taper)) ** pw + abs((z - cz) / rz) ** pw
            if q < 1:
                h = 5.5 * (1 - q) ** (1 / pw) + bias
                best = h if best is None or h > best else best
        else:
            cx, cz, rx, rz = p
            q = ((x - cx) / rx) ** 2 + ((z - cz) / rz) ** 2
            if q < 1:
                h = min(rx, rz) * math.sqrt(1 - q) + bias
                best = h if best is None or h > best else best
    return best


def render(shapes):
    hf = [[height(shapes, (c - W / 2 + 0.5) * S, (H - 1 - r + 0.5) * S) for c in range(W)] for r in range(H)]
    out = [[0] * W for _ in range(H)]
    for r in range(H):
        for c in range(W):
            h = hf[r][c]
            if h is None:
                continue
            edge = any(not (0 <= r + dr < H and 0 <= c + dc < W) or hf[r + dr][c + dc] is None
                       for dr, dc in ((1, 0), (-1, 0), (0, 1), (0, -1)))
            if edge:
                out[r][c] = 15
                continue
            def g(rr, cc):
                v = hf[rr][cc] if 0 <= rr < H and 0 <= cc < W else None
                return h - 0.6 if v is None else v
            dx = (g(r, c + 1) - g(r, c - 1)) / (2 * S)
            dz = (g(r - 1, c) - g(r + 1, c)) / (2 * S)
            n = (-dx, -dz, 1.0)
            ln = math.sqrt(sum(v * v for v in n))
            lam = max(0.0, sum(a * b / ln for a, b in zip(n, LIGHT)))
            inten = 0.22 + 0.78 * lam
            out[r][c] = max(1, min(14, int(round(1 + inten * 13))))
    return out


def png(path, rows):
    raw = b"".join(b"\x00" + bytes(v for px in row for v in px) for row in rows)
    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
    data = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", len(rows[0]), len(rows), 8, 2, 0, 0, 0))
    data += chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b"")
    Path(path).write_bytes(data)


if __name__ == "__main__":
    sprites = [render(p) for p in POSES]
    with open(ROOT / "assets" / "bowler_sprite.mem", "w") as f:
        for sp in sprites:
            for row in sp:
                f.write("\n".join("%x" % v for v in row) + "\n")
    bg = (200, 160, 100)                                   # preview over lane wood, same blend as RTL
    def px(v):
        if v == 0:
            return bg
        i = 15 if v == 15 else v
        g = (i * 17, i * 17, min(255, i * 17 + 17))
        return tuple((3 * a + 5 * b) // 8 for a, b in zip(bg, g))
    rows = []
    for r in range(H):
        line = []
        for sp in sprites:
            line += [px(v) for v in sp[r]] + [(0, 0, 0)] * 4
        rows.append(line)
    png(ROOT / "sim" / "bowler_sprite.png", [[p for p in row for _ in (0, 1)] for row in rows for _ in (0, 1)])
    print("wrote", len(POSES) * H * W, "texels")
