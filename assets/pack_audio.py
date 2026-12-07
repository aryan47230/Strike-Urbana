"""Pack the four effect clips of bowling_audio.mem back to back (AI-assisted; cite per course policy).

bowling_audio.mem keeps each clip in its own 16K slot (clip << 14), so 18,736 of its 65,536
bytes are padding. This writes bowling_audio_packed.mem (46,800 bytes, identical samples) and
prints the base offsets used by rtl/bowling_audio.sv. 46,800 bytes fit in 12 RAMB36 (32K + 14K ROMs) instead of 16.
"""
from pathlib import Path
ROOT = Path(__file__).resolve().parent
LEN = [15360, 11520, 8400, 11520]            # end_offset + 1 for clips 0..3 (see bowling_audio.sv)
v = []
for line in open(ROOT / "bowling_audio.mem"):
    line = line.split("//")[0].strip()
    if line and not line.startswith("@"):
        v += [int(t, 16) for t in line.split()]
out, base = [], []
for c, n in enumerate(LEN):
    base.append(len(out))
    out += v[c << 14:(c << 14) + n]
    assert all(x in (0, 128) for x in v[(c << 14) + n:(c + 1) << 14]), "clip tail not silent"

print("bases", base, "total", len(out))
# explicit 32K + 14K split: Vivado maps a single 46,800-deep ROM as 64K (16 RAMB36);
# two ROMs map to 8 + 4 RAMB36 (rtl/bowling_audio.sv reads both and selects on address bit 15)
(ROOT / "bowling_audio_lo.mem").write_text("\n".join("%02x" % x for x in out[:32768]) + "\n")
(ROOT / "bowling_audio_hi.mem").write_text("\n".join("%02x" % x for x in out[32768:]) + "\n")
