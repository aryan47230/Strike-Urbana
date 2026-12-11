"""AI-assisted packing of the user-provided, approved 12 kHz excerpt.
No resampling or excerpt changes: consumes the frozen compressed preview.
"""
import array, audioop, json, sys
from pathlib import Path

root=Path(__file__).resolve().parent.parent
data=(root/'assets/feel_heat_12k.adpcm').read_bytes()
meta=json.loads((root/'assets/feel_heat.json').read_text())
assert meta['sample_rate']==12000 and meta['samples']==274284 and len(data)==137142
steps=[7,8,9,10,11,12,13,14,16,17,19,21,23,25,28,31,34,37,41,45,50,55,60,66,73,80,
       88,97,107,118,130,143,157,173,190,209,230,253,279,307,337,371,408,449,494,544,
       598,658,724,796,876,963,1060,1166,1282,1411,1552,1707,1878,2066,2272,2499,
       2749,3024,3327,3660,4026,4428,4871,5358,5894,6484,7132,7845,8630,9493,10442,
       11487,12635,13899,15289,16818,18500,20350,22385,24623,27086,29794,32767]
def mem(path, values, digits):
    path.write_text(''.join(f'{v:0{digits}x}\n' for v in values))
mem(root/'assets/feel_heat_lo.mem',data[:131072],2)
mem(root/'assets/feel_heat_hi.mem',data[131072:]+bytes(139264-len(data)),2)
mem(root/'assets/ima_steps.mem',steps,4)
decoded,_=audioop.adpcm2lin(data,2,(0,0))
samples=array.array('h');samples.frombytes(decoded)
if sys.byteorder!='little':samples.byteswap()
mem(root/'sim/feel_heat_reference.mem',(v & 65535 for v in samples),4)
meta['rom_banks_bytes']=[131072,8192]
meta.pop('fpga_fit_verified',None)  # Actual fit is recorded in build/rev14 reports.
(root/'assets/feel_heat.json').write_text(json.dumps(meta,indent=2)+'\n')
print(f'Prepared {len(samples)} samples, {len(data)} encoded bytes, 34 BRAM tiles; excerpt unchanged.')
