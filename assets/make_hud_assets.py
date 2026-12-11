"""Generate the rev12 HUD ROMs (original art, AI-assisted; cite per course policy).

  hud_text.mem   64 lines x 64 columns of glyph ids (6 bit): every fixed HUD sentence lives in
                 one block RAM instead of LUT multiplexers (line numbers: T_* in bowling_hud.sv)
  hud_icons.mem  16 icons x 16 x 16 texels, 4-bit palette index (0 = transparent);
                 palette in bowling_hud.sv (ICON_PAL)
  glyph.mem      the 43 original glyphs plus '<' (43) and '+' (44)
  sim/hud_icons.png  preview
Run: python assets/make_hud_assets.py
"""
from pathlib import Path
import math, struct, zlib

ROOT = Path(__file__).resolve().parents[1]
A = ROOT / "assets"

# ------------------------------------------------------------------ glyphs
lines = (A / "glyph.mem").read_text().split()[:43 * 12]
gt = [int(v, 16) for v in lines[42 * 12:43 * 12]]            # '>'
lt = [int("{:08b}".format(v)[::-1], 2) for v in gt]          # mirror -> '<'
plus = [0, 0, 0, 0x18, 0x18, 0x7E, 0x7E, 0x18, 0x18, 0, 0, 0]
(A / "glyph.mem").write_text("\n".join(lines + ["%02x" % v for v in lt + plus]) + "\n")


def gid(c):
    if c.isdigit():
        return ord(c) - 48
    if "A" <= c <= "Z":
        return ord(c) - 55
    return {"-": 37, "!": 38, "/": 39, ".": 40, ":": 41, ">": 42, "<": 43, "+": 44}.get(c, 36)


def ctr(s, w):
    return s.center(w)


# ------------------------------------------------------------------ text lines
LEVELS = ["FIRST ROLL", "ICE RINK", "HOP OVER", "IRON PINS", "BANK SHOT", "TWIN PINS"]   # rev16
HINTS = ["KNOCK DOWN PINS. A STRIKE ADDS 10 MORE",
         "NO GRIP ON ICE: BALL SPEEDS UP NO HOOK",
         "PRESS C ON THE ORANGE PAD TO JUMP HIGH",
         "IRON PINS ONLY FALL TO THE HEAVY BALL",
         "AIM AT THE LEFT GUTTER. RAILS BOUNCE IT",
         "GRAB THE BIG BALL TO HIT BOTH PINS"]
PUS = ["", "BIG BALL", "GUARDRAILS", "HEAVY BALL", "SUPER SPIN", "SPLIT BALL"]   # index = pickup kind
T = [""] * 64
T[1] = " STICK L/R CHOOSE  UP/DN OPTION  Z START  C SETTINGS"
T[2] = "NO NUNCHUK  BTN1 STRAIGHT  BTN2 SPIN"
T[3] = "   SWING AND LET GO OF Z TO RELEASE"
T[4] = "STICK MOVE  C+STICK AIM  HOLD Z + SWING  TAP C TO QUIT"
T[5] = "     CPU IS THINKING..."
T[6] = "      STRIKE REPLAY  Z TO SKIP"
T[7] = "     GAME OVER   Z OR C FOR MENU"
T[8] = "   YOU DROPPED THE BALL  TRY AGAIN"
T[9] = ctr("Z TO START THE LEVEL", 40)
T[10] = ctr("Z TO CONTINUE", 40)
for i, n in enumerate(LEVELS):
    T[12 + i] = n                                   # panel (left aligned)
    T[54 + i] = ctr(n, 20)                          # level card (centred, 2x)
for i, h in enumerate(HINTS):
    T[22 + i] = ctr(h, 40)
for i, n in enumerate(PUS):
    T[32 + i] = n
T[38] = " SCORE ## IN # SHOTS"                       # digits: cols 7,8 and 13
T[39] = " CLEAR # OF # SPLITS"                       # cols 7, 12
for i, n in enumerate(["PRACTICE", "2 PLAYERS", "VS CPU", "CHAOS MODE"]):
    T[40 + i] = ctr(n, 20)
for i, d in enumerate(["TEN FRAMES ON YOUR OWN. LEARN THE SWING",
                       "TWO BOWLERS TAKE TURNS ON ONE LANE",
                       "TAKE ON THE CPU  EASY  MEDIUM OR HARD",
                       "6 LEVELS  WALLS  JUMPS  POWER-UPS"]):
    T[44 + i] = ctr(d, 40)
T[48] = ctr("<  CPU  EASY  >", 20)
T[49] = ctr("< CPU  MEDIUM >", 20)
T[50] = ctr("<  CPU  HARD  >", 20)
T[51] = "  < START LEVEL ## >"                       # digit cols 16, 17
T[52] = ctr("TEN FRAMES", 20)
# rev16b: settings and quit-popup footers, menu descriptions of each Chaos level
T[11] = " STICK UP/DN CHOOSE  L/R CHANGE  C BACK"
T[53] = " STICK L/R CHOOSE  Z CONFIRM  C CANCEL"
LDESC = ["WARM UP: PLAIN LANE  15 POINTS IN 3",
         "ICE SPEEDS THE BALL UP  IT HOOKS LATE",
         "JUMP THE WALL FROM THE ORANGE PAD",
         "FIND THE HEAVY BALL: IT MOVES EACH SHOT",
         "BANK OFF THE RAILS AROUND THE WALL",
         "CLEAR SPLITS WITH THE GIANT BALL"]
for i, d in enumerate(LDESC):
    T[(28 + i) if i < 4 else (56 + i)] = ctr(d, 40)
for i, t in enumerate(T):
    assert len(t) <= 64 and all(gid(c) != 36 or c in " #" for c in t), (i, t)
with open(A / "hud_text.mem", "w") as f:
    for t in T:
        f.write("\n".join("%02x" % gid(c) for c in t.ljust(64)) + "\n")

# ------------------------------------------------------------------ icons
PAL = [None, (1, 1, 1), (15, 15, 15), (11, 11, 12), (14, 2, 3), (9, 1, 2), (15, 13, 3), (15, 8, 2),
       (4, 8, 15), (2, 3, 5), (6, 14, 15), (4, 13, 6), (10, 5, 14), (5, 5, 6), (15, 9, 10), (15, 15, 11)]
glyph = [int(v, 16) for v in (A / "glyph.mem").read_text().split()]


def canvas():
    return [[0] * 16 for _ in range(16)]


def fill(ic, f):
    for y in range(16):
        for x in range(16):
            v = f(x + 0.5, y + 0.5)
            if v:
                ic[y][x] = v


def outline(ic, col=1):
    src = [r[:] for r in ic]
    for y in range(16):
        for x in range(16):
            if src[y][x] == 0 and any(0 <= y + dy < 16 and 0 <= x + dx < 16 and src[y + dy][x + dx] not in (0, col)
                                      for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1))):
                ic[y][x] = col


def heart(full):
    ic = canvas()
    def f(x, y):
        u, v = (x - 8) / 6.2, (8.5 - y) / 6.2
        inside = (u * u + v * v - 1) ** 3 - u * u * v ** 3 <= 0
        if not inside:
            return 0
        if not full:
            return 13
        return 14 if (x - 5.5) ** 2 + (y - 5.5) ** 2 < 3 else 4 if y < 11 else 5
    fill(ic, f)
    if not full:
        for y in range(16):
            for x in range(16):
                if ic[y][x] and all(0 <= y + dy < 16 and 0 <= x + dx < 16 and ic[y + dy][x + dx]
                                    for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1))):
                    ic[y][x] = 9
    outline(ic)
    return ic


def ball(r, col=8, holes=True):
    ic = canvas()
    def f(x, y):
        d = math.hypot(x - 8, y - 8)
        if d > r:
            return 0
        if holes and any(math.hypot(x - hx, y - hy) < 1.2 for hx, hy in ((6.5, 6), (9.5, 6), (8, 9))):
            return 1
        return 10 if math.hypot(x - 5.5, y - 5.5) < r * 0.35 else col
    fill(ic, f)
    outline(ic)
    return ic


def rails():
    ic = ball(4.2, 8, False)
    for y in range(1, 15):
        for x in (1, 2, 13, 14):
            ic[y][x] = 10 if x in (1, 14) else 2
    return ic


def heavy():
    ic = canvas()
    def f(x, y):
        if 6 <= y <= 14 and abs(x - 8) <= 3 + (y - 6) * 0.55:
            return 3 if abs(x - 6) < 1 else 13
        if 2 <= y <= 6 and 3.5 <= math.hypot(x - 8, (y - 6) * 1.2) <= 5:
            return 13
        return 0
    fill(ic, f)
    outline(ic)
    return ic


def spin():
    ic = ball(5, 12, False)
    for t in range(0, 300, 6):
        a = math.radians(t)
        rr = 7.0
        x, y = int(8 + rr * math.cos(a)), int(8 + rr * math.sin(a))
        if 0 <= x < 16 and 0 <= y < 16:
            ic[y][x] = 15
    for dx, dy in ((0, 0), (-1, -1), (-2, 0), (-1, 1)):       # arrow head at 300 deg
        x, y = int(8 + 7 * math.cos(math.radians(300))) + dx, int(8 + 7 * math.sin(math.radians(300))) + dy
        if 0 <= x < 16 and 0 <= y < 16:
            ic[y][x] = 15
    return ic


def coin(ch):
    ic = canvas()
    fill(ic, lambda x, y: (6 if math.hypot(x - 8, y - 8) < 6.2 else 7) if math.hypot(x - 8, y - 8) < 7.5 else 0)
    g = glyph[gid(ch) * 12: gid(ch) * 12 + 12]
    for r in range(12):
        for c in range(8):
            if g[r] >> (7 - c) & 1:
                ic[2 + r][4 + c] = 1
    outline(ic)
    return ic


def split():
    ic = canvas()
    def f(x, y):
        for cx, cy in ((4.6, 10.5), (11.4, 10.5)):
            if math.hypot(x - cx, y - cy) < 3.4:
                return 10 if math.hypot(x - cx + 1, y - cy + 1) < 1.2 else 12
        if 1 <= y <= 6 and abs(abs(x - 8) - (6 - y) * 0.6) < 0.8:
            return 15
        return 0
    fill(ic, f)
    outline(ic)
    return ic


def hourglass():
    ic = canvas()
    def f(x, y):
        if y < 2 or y > 13:
            return 3 if 3 <= x <= 13 else 0
        w = abs(y - 8) * 0.8 + 0.8
        if abs(x - 8) <= w:
            return 6 if (y > 9 or (y < 7 and y > 4)) else 15
        return 0
    fill(ic, f)
    outline(ic)
    return ic


def star(full):
    ic = canvas()
    pts = []
    for k in range(10):
        a = math.radians(-90 + 36 * k)
        rr = 7.4 if k % 2 == 0 else 3.0
        pts.append((8 + rr * math.cos(a), 8.6 + rr * math.sin(a)))
    def inside(x, y):
        c = False
        for i in range(10):
            (x1, y1), (x2, y2) = pts[i], pts[(i + 1) % 10]
            if (y1 > y) != (y2 > y) and x < (x2 - x1) * (y - y1) / (y2 - y1) + x1:
                c = not c
        return c
    fill(ic, lambda x, y: (15 if y < 7 else 6) if inside(x, y) and full else (13 if inside(x, y) else 0))
    outline(ic)
    return ic


ICONS = [heart(True), heart(False), ball(7.3), rails(), heavy(), spin(), split(), coin("2"),
         hourglass(), star(True), star(False)] + [canvas() for _ in range(5)]
with open(A / "hud_icons.mem", "w") as f:
    for ic in ICONS:
        for row in ic:
            f.write("\n".join("%x" % v for v in row) + "\n")


def png(path, rows):
    raw = b"".join(b"\x00" + bytes(v for px in row for v in px) for row in rows)
    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
    data = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", len(rows[0]), len(rows), 8, 2, 0, 0, 0))
    data += chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b"")
    Path(path).write_bytes(data)


rows = []
for y in range(16 * 4):
    line = []
    for ic in ICONS[:11]:
        for x in range(16 * 4):
            v = ic[y // 4][x // 4]
            line.append((40, 50, 70) if v == 0 else tuple(c * 17 for c in PAL[v]))
        line += [(0, 0, 0)] * 4
    rows.append(line)
png(ROOT / "sim" / "hud_icons.png", rows)
print("text lines", sum(1 for t in T if t), "icons", len(ICONS))
