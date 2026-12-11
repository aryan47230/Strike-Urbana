# Draws the final (rev21) block diagram in the proposal's layout style.
# Only modules that are in the bitstream are shown (no MicroBlaze, hex displays, telemetry, old audio).
# Output: strike_urbana_final_diagram.svg and .png (PNG needs ImageMagick "magick").
import os, subprocess

HERE = os.path.dirname(os.path.abspath(__file__))
W, H = 1620, 1150
C = {
    "gfx": ("#dbe8f7", "#5b7fa6"), "audio": ("#fbe3d2", "#c0784a"), "ai": ("#e7dcf3", "#8667a8"),
    "game": ("#e2f0d9", "#6f9a55"), "input": ("#d9ecee", "#5f9aa0"), "hw": ("#eeeeee", "#777777"),
}
out = []
def a(s): out.append(s)

def box(x, y, w, h, cat, title, lines=()):
    f, s = C[cat]
    a(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" fill="{f}" stroke="{s}" stroke-width="2"/>')
    n = 1 + len(lines)
    ty = y + h / 2 - (n - 1) * 9.5 + 5
    a(f'<text x="{x+w/2}" y="{ty}" class="t">{title}</text>')
    for i, l in enumerate(lines):
        a(f'<text x="{x+w/2}" y="{ty+19*(i+1)}" class="s">{l}</text>')

def arrow(d, label=None, lx=0, ly=0, both=False):
    start = ' marker-start="url(#m)"' if both else ''
    a(f'<path d="{d}" class="w"{start}/>')
    if label:
        a(f'<text x="{lx}" y="{ly}" class="l">{label}</text>')

a(f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}" font-family="Arial, Helvetica, sans-serif">')
a('''<defs>
 <pattern id="g" width="20" height="20" patternUnits="userSpaceOnUse"><path d="M20 0H0V20" fill="none" stroke="#e8e8e8" stroke-width="1"/></pattern>
 <marker id="m" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse"><path d="M0,0 L10,5 L0,10 z" fill="#222"/></marker>
 <style>
  .t{font-size:16px;font-weight:bold;fill:#111;text-anchor:middle}
  .s{font-size:14px;fill:#333;text-anchor:middle}
  .l{font-size:13px;fill:#222}
  .h{font-size:17px;fill:#111}
  .k{font-size:15px;fill:#222}
  .w{stroke:#222;stroke-width:1.8;fill:none;marker-end:url(#m)}
 </style>
</defs>''')
a(f'<rect width="{W}" height="{H}" fill="#fff"/><rect width="{W}" height="{H}" fill="url(#g)"/>')
a('<text x="40" y="42" class="h" font-size="22">STRIKE-Urbana: FPGA bowling system (final build)</text>')
a('<text x="40" y="70" class="h">Everything inside the dashed box is SystemVerilog on the FPGA. No processor.</text>')

# FPGA boundary
a('<rect x="260" y="110" width="1115" height="900" fill="none" stroke="#555" stroke-width="2" stroke-dasharray="12 7"/>')
a('<text x="280" y="138" class="h">URBANA BOARD FPGA (Spartan-7 xc7s50)</text>')

# external parts
box(30, 180, 200, 100, "hw", "Wii Nunchuk", ["accelerometer", "joystick, C/Z buttons"])
box(30, 345, 200, 70, "hw", "Board buttons", ["fallback controls"])
box(30, 900, 200, 70, "hw", "100 MHz oscillator")
box(1410, 630, 180, 80, "hw", "HDMI monitor")
box(1410, 875, 180, 80, "hw", "Speakers", ["audio jack"])

# input chain
box(290, 180, 220, 100, "input", "Nunchuk Reader", ["nunchuk_reader", "I²C, ~200 reads/s"])
box(550, 175, 220, 110, "input", "Swing Detector", ["nunchuk_swing", "acceleration peak → speed", "wrist roll → spin"])
box(290, 345, 220, 75, "input", "Button Sync", ["accel_display (debounce)"])

# game / physics / CPU
box(810, 155, 240, 150, "game", "Game Controller", ["bowling_game", "menus, stage machine,", "scoring, camera,", "Chaos levels, settings"])
box(1100, 155, 240, 150, "game", "Physics Engine", ["bowling_physics, 240 Hz", "ball hook, gutters,", "pin collisions and falls,", "Chaos walls, ice, jump"])
box(810, 335, 240, 100, "ai", "CPU Opponent", ["inside bowling_game", "tries throws in the", "physics engine first"])

# video
box(290, 630, 200, 80, "hw", "VGA Timing", ["VGA_controller", "640×480 @ 60 Hz"])
box(520, 620, 260, 110, "gfx", "HUD Overlay", ["bowling_hud", "scoreboard, banners,", "menus, meters, pin map"])
box(810, 620, 240, 110, "gfx", "3-D Lane Renderer", ["bowling_renderer", "draws each pixel as it is", "sent, no frame buffer"])
box(810, 770, 240, 70, "gfx", "Math Units", ["render_units: ellipse,", "divide, square root"])
box(1100, 630, 240, 80, "hw", "HDMI Encoder", ["hdmi_tx_0 (IP)"])

# clock
box(290, 900, 200, 80, "hw", "Clocking Wizard", ["clk_wiz_0 (IP)", "25.2 MHz → all logic", "126 MHz → HDMI"])

# audio
box(520, 870, 160, 90, "audio", "Sound Effects", ["rice_audio", "3 sampled voices"])
box(700, 870, 160, 90, "audio", "FM Music", ["fm_music", "original score"])
box(880, 870, 170, 90, "audio", "Recorded Song", ["adpcm_music", "ADPCM decoder"])
box(1100, 860, 240, 110, "audio", "Audio Mixer", ["dynamic_audio", "ducking, echo, volume", "→ PWM"])

# arrows: inputs
arrow("M230,230 H288", "I²C", 240, 222)
arrow("M510,230 H548", "accel", 513, 222)
arrow("M770,230 H808", "throw", 774, 222)
arrow("M400,280 V320 H870 V307", "stick, C/Z", 560, 314)
arrow("M230,380 H288")
arrow("M510,382 H790 V280 H808", "buttons", 560, 376)
# game <-> physics, CPU
arrow("M1050,205 H1098", "start/step", 1052, 197)
arrow("M1100,265 H1052", "pins, events", 1046, 285)
arrow("M930,305 V333", both=True)
arrow("M1050,385 H1080 V307", "test throws", 1054, 405)
# video
arrow("M1340,230 H1365 V585 H960 V618", "ball and pin positions", 1150, 579)
arrow("M880,435 V600 H650 V618", "score, stage, menus", 660, 594)
arrow("M490,670 H518", "x, y", 492, 662)
arrow("M780,675 H808", "HUD", 782, 667)
arrow("M930,770 V732", both=True)
arrow("M1050,670 H1098", "RGB", 1056, 662)
arrow("M1340,670 H1408", "TMDS", 1350, 662)
# audio
arrow("M1340,290 H1352 V840 H1300 V858", "impacts, ball speed, cues", 1150, 834)
arrow("M600,960 V990 H1220 V972")
arrow("M780,960 V990")
arrow("M965,960 V990")
a('<text x="1000" y="1004" class="l">music and effect samples</text>')
arrow("M1340,915 H1408", "PWM", 1350, 907)
# clock
arrow("M230,935 H288")

# key
a('<text x="40" y="1050" class="h" font-weight="bold">COLOUR KEY</text>')
keys = [("gfx", "Graphics"), ("game", "Gameplay / physics"), ("audio", "Audio"),
        ("input", "Input processing"), ("ai", "CPU opponent"), ("hw", "Hardware, IP, starter code")]
for i, (k, t) in enumerate(keys):
    x = 40 + (i % 3) * 300; y = 1068 + (i // 3) * 40
    f, s = C[k]
    a(f'<rect x="{x}" y="{y}" width="40" height="24" fill="{f}" stroke="{s}" stroke-width="2"/>')
    a(f'<text x="{x+52}" y="{y+17}" class="k">{t}</text>')
a('</svg>')

svg = os.path.join(HERE, "strike_urbana_final_diagram.svg")
with open(svg, "w", encoding="utf-8") as f:
    f.write("\n".join(out))
png = svg[:-4] + ".png"
try:
    subprocess.run(["magick", "-density", "144", svg, png], check=True)
    print("wrote", svg, "and", png)
except Exception as e:
    print("wrote", svg, "(PNG step failed:", e, ")")
