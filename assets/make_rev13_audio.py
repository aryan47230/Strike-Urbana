"""Deterministic, lossless Rice effects and an original FM score (AI-assisted).

Run from any directory. Decodes every generated sample before writing the ROMs.
No audio library or downloaded content is needed; original sample credits still apply.
"""
from pathlib import Path
import math
import json

ROOT = Path(__file__).resolve().parent
lengths = [15360, 11520, 8400, 11520]
samples = [int(x, 16) for name in ('bowling_audio_lo.mem', 'bowling_audio_hi.mem')
           for x in (ROOT / name).read_text().split()]
packed, meta, offset = [], [], 0
for n, k in zip(lengths, [0, 2, 2, 0]):
    clip = samples[offset:offset+n]
    bits = []
    for a, b in zip(clip, clip[1:]):
        d = b-a
        z = 2*d if d >= 0 else -2*d-1
        bits.extend([0]*(z >> k) + [1])
        bits.extend((z >> j) & 1 for j in reversed(range(k)))
    # First sample is metadata; subsequent samples share one MSB-first bitstream.
    cursor, decoded = 0, [clip[0]]
    while len(decoded) < n:
        q = 0
        while bits[cursor] == 0:
            q += 1
            cursor += 1
        cursor += 1
        z = q << k
        for j in reversed(range(k)):
            z |= bits[cursor] << j
            cursor += 1
        decoded.append(decoded[-1] + (-(z+1)//2 if z & 1 else z//2))
    assert decoded == clip
    meta.append(dict(base=len(packed), length=n, k=k, first=clip[0]))
    bits.extend([0]*((-len(bits)) % 8))
    packed.extend(sum(bits[i+j] << (7-j) for j in range(8)) for i in range(0, len(bits), 8))
    offset += n
assert len(packed) <= 20480
for name, data, size in [('effects_rice_lo.mem', packed[:16384], 16384),
                         ('effects_rice_hi.mem', packed[16384:], 4096)]:
    data += [0]*(size-len(data))
    (ROOT / name).write_text(''.join(f'{b:02x}\n' for b in data))
(ROOT / 'effects_rice.json').write_text(json.dumps(meta, indent=2)+'\n')
# Signed 8-bit sine wave shared by the FM carrier and modulator.
(ROOT / 'fm_sine.mem').write_text(''.join(f'{round(127*math.sin(2*math.pi*i/256)) & 255:02x}\n' for i in range(256)))
# Four-bar original arpeggio, C major / A minor / F major / G major.
notes = [60,64,67,72,67,64,67,64, 57,60,64,69,64,60,64,60,
         53,57,60,65,60,57,60,57, 55,59,62,67,62,59,62,59]
(ROOT / 'fm_notes.mem').write_text(''.join(f'{round(440*2**((n-69)/12)*65536/12000):04x}\n' for n in notes))
print(f'PASS: {len(samples)} samples round-trip exactly; {len(packed)} encoded bytes; metadata {meta}')
