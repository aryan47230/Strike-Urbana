"""Encode one crossfaded 8 kHz mono music loop for the BRAM mixer."""
from pathlib import Path
import struct
import subprocess

ROOT = Path(__file__).resolve().parent
FFMPEG = Path(r'C:\Program Files\CapCut\Apps\3.7.0.1379\ffmpeg.exe')
SOURCE = Path(r'C:\Users\aryan\Downloads\bensound-waveofsummer.mp3')
RATE = 8000
LENGTH = 96 * 1024
FADE = RATE // 2

raw = subprocess.check_output([
    str(FFMPEG), '-v', 'error', '-ss', '12', '-i', str(SOURCE),
    '-t', str((LENGTH + FADE) / RATE), '-ac', '1', '-ar', str(RATE),
    '-f', 's16le', '-',
])
assert len(raw) == 2 * (LENGTH + FADE)
frames = struct.unpack(f'<{LENGTH + FADE}h', raw)
loop = list(frames[FADE:LENGTH])
for index in range(FADE):
    head_gain = (index + 1) / FADE
    loop.append(frames[LENGTH + index] * (1 - head_gain) + frames[index] * head_gain)
mean = sum(loop) / LENGTH
peak = max(abs(sample - mean) for sample in loop)
encoded = [128 + round((sample - mean) * 110 / peak) for sample in loop]
assert len(encoded) == LENGTH and min(encoded) >= 0 and max(encoded) <= 255
(ROOT / 'bowling_music.mem').write_text(''.join(f'{value:02x}\n' for value in encoded), encoding='ascii')
print(f'{LENGTH / RATE:.3f} s at {RATE} Hz, {min(encoded)}..{max(encoded)}')
