"""Bake original alley art and transparent sprite ROMs for the FPGA renderer."""
import math
import random
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

OUT = Path(__file__).parent / 'bowling_art'
OUT.mkdir(exist_ok=True)
rng = random.Random(385)
font_path = 'C:/Windows/Fonts/bahnschrift.ttf'


def font(size):
    return ImageFont.truetype(font_path, size)


def write_mem(name, data, width=2):
    (OUT / (name + '.mem')).write_text(''.join(f'{v:0{width}x}\n' for v in data))


alley = Image.new('RGB', (320, 240))
grain = [rng.uniform(-12, 12) for _ in range(180)]
for y in range(240):
    for x in range(320):
        dx = x - 160
        if y < 75:
            light = max(0, 1 - abs(dx) / 175)
            val = int(13 + 20 * light + 9 * math.sin(y / 18) ** 2)
            rgb = (val // 2, val, val + 13)
        else:
            # Center-lane edge follows the rendered ball's 78-unit lane
            # boundary at its floor contact, with a highlighted trough outside.
            width = 53 + (y - 75) * .17
            gutter_width = max(6, width * .36)
            pitch = 2 * width + 2 * gutter_width
            offset = (dx + pitch / 2) % pitch - pitch / 2
            if abs(offset) > width:
                edge = abs(offset) - width
                ratio = edge / gutter_width
                if edge < 1.5:
                    rgb = (104, 114, 121)
                else:
                    val = int(19 + 22 * (2 * ratio - 1) ** 2)
                    rgb = (val - 5, val, val + 9)
            else:
                board = (offset / width + 1) * 12
                strip = int(board)
                shine = 18 * math.exp(-((offset / width + .24) * 2.8) ** 2)
                fiber = 3 * math.sin(board * 26 + y * .07) + 3 * math.sin(board * 103 + y * .19)
                shadow = (max(0, 109 - y) * .94) + (13 if abs(dx) > width else 0)
                seam = 18 if board % 1 < .065 else 0
                val = grain[strip % len(grain)] + shine + fiber - shadow - seam + rng.randrange(-3, 4)
                rgb = tuple(max(0, min(255, int(base + val))) for base in (187, 127, 65))
        alley.putpixel((x, y), rgb)

d = ImageDraw.Draw(alley)
for x in (-22, 108, 212):
    d.rounded_rectangle((x, 27, x + 130, 74), radius=5, fill='#09121e', outline='#617184', width=2)
    d.rounded_rectangle((x + 5, 31, x + 125, 47), radius=3, fill='#173247', outline='#365669')
    d.line((x + 7, 51, x + 123, 51), fill='#b06b32', width=2)
d.rectangle((0, 0, 319, 22), fill='#0a1420')
d.line((0, 22, 319, 22), fill='#375e71')
d.text((160, 11), 'S T R I K E   U R B A N A', font=font(13), anchor='mm', fill='#eddfb4')
d.text((173, 39), 'LANE  01', font=font(10), anchor='mm', fill='#c0e5e8')
for i in range(-3, 4):
    x, y = 160 + i * 13, 152 + abs(i) * 3
    d.polygon([(x, y - 3), (x - 2, y + 2), (x + 2, y + 2)], fill='#704a2c')
d.line((82, 224, 238, 224), fill='#573923', width=1)

# The HUD is baked into the alley; live markers and digits are drawn over it.
d.rounded_rectangle((5, 26, 89, 94), radius=5, fill='#0c1926', outline='#587581')
d.text((47, 33), 'PIN DECK', anchor='mm', font=font(8), fill='#a8c7d0')
d.rounded_rectangle((228, 26, 314, 85), radius=5, fill='#0c1926', outline='#587581')
for y, label in [(36, 'FRAME'), (53, 'BALL'), (70, 'SCORE')]:
    d.text((237, y), label, anchor='lm', font=font(9), fill='#a8c7d0')
d.rounded_rectangle((7, 119, 84, 183), radius=5, fill='#0c1926', outline='#587581')
for i, label in enumerate(('NO HOOK', 'HOLD Z', 'SWING RELEASE', 'LEFT HOOK', 'RIGHT HOOK')):
    d.text((24, 128 + i * 11), label, anchor='lm', font=font(8), fill='#e2ddc2')
d.rounded_rectangle((286, 104, 313, 202), radius=5, fill='#0c1926', outline='#587581')
d.text((299, 112), 'PWR', anchor='mm', font=font(8), fill='#e2ddc2')
d.rectangle((0, 226, 319, 239), fill='#0a1420')
for x, label in [(27, 'POSITION'), (98, 'ANGLE'), (160, 'READY'), (225, 'SWING'), (291, 'ROLL')]:
    d.text((x, 234), label, anchor='mm', font=font(9), fill='#e2ddc2')

# A shared 256-entry palette preserves warm wood tones with a single-byte bitmap.
indexed = alley.quantize(colors=256, method=Image.Quantize.MEDIANCUT)
palette = indexed.getpalette()
write_mem('alley', indexed.getdata())
write_mem('alley_palette', ((palette[i] >> 4) * 256 + (palette[i+1] >> 4) * 16 + (palette[i+2] >> 4) for i in range(0, 768, 3)), 3)
alley.save(OUT / 'alley_preview.png')

# Ball atlas. Each image occupies 32 x 32; the four depth bands change its size.
ball = []
for band, radius in enumerate((15, 12, 9, 6)):
    for phase in range(4):
        for y in range(32):
            for x in range(32):
                a, b = (x - 15.5) / radius, (y - 15.5) / radius
                rr = a*a + b*b
                if rr > 1:
                    ball.append(0)
                    continue
                z = math.sqrt(1-rr)
                sheen = max(0, -.36*a - .47*b + .8*z)
                stripe = math.sin(a * 7 + b * 4 + z * 3 + phase * math.pi / 2)
                shine = max(0, 1 - ((a+.34)**2 + (b+.42)**2)*10)
                r = int(1 + 4*sheen + 3*max(stripe,0) + 6*shine)
                g = int(2 + 6*sheen + 3*max(stripe,0) + 4*shine)
                blue = int(5 + 8*sheen + 2*max(stripe,0))
                if any((a-hx)**2 + (b-hy)**2 < .017 for hx, hy in ((.18,-.3),(.43,-.13),(.18,.04))) and phase in (0,1):
                    r, g, blue = 1, 2, 4
                ball.append((r << 8) | (g << 4) | blue)
write_mem('ball', ball, 3)

# Pin atlas, upright followed by three falling poses. Each cell is 32 x 32.
pin = []
for angle in (0, 28, 57, 86):
    tilt = math.radians(angle)
    for y in range(32):
        for x in range(32):
            dx, dy = x-15.5, y-16
            across = dx*math.cos(tilt)+dy*math.sin(tilt)
            along = -dx*math.sin(tilt)+dy*math.cos(tilt)
            body = max(4.6*math.sqrt(max(0, 1-((along-5)/9)**2)),
                       2.8*math.sqrt(max(0, 1-((along+9)/4.3)**2)),
                       1.7 if -8 <= along < 2 else 0)
            if body == 0 or abs(across) > body:
                pin.append(0)
            else:
                bright = int(12 + 3*math.cos((across/body+.28)*1.1))
                if -6 < along < -3 or -2.6 < along < -1:
                    pin.append((bright << 8) | 0x32)
                else:
                    pin.append((bright << 8) | ((bright-1) << 4) | (bright-2))
write_mem('pin', pin, 3)

# A small glyph atlas is used for pin numbers, scores and the live shot prompt.
chars = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ -!'
glyphs = []
for char in chars:
    glyph = Image.new('1', (8, 12))
    ImageDraw.Draw(glyph).text((4, 6), char, anchor='mm', fill=1, font=font(11))
    for y in range(12):
        glyphs.append(sum(int(bool(glyph.getpixel((x,y)))) << (7-x) for x in range(8)))
write_mem('glyph', glyphs)
