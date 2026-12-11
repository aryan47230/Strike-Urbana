"""AI-assisted preview of a user-supplied BWAV; does not alter active FPGA assets.
BWAV/DSP format reference: https://github.com/vgmstream/vgmstream/blob/master/src/meta/bwav.c
Decoder arithmetic reference: https://github.com/vgmstream/vgmstream/blob/master/src/coding/ngc_dsp_decoder.c
Uses Python 3.10's IMA ADPCM codec, with a windowed-sinc anti-alias filter.
"""
import argparse, array, audioop, hashlib, json, math, struct, sys, wave
from pathlib import Path


def decode_bwav(path):
    data = path.read_bytes()
    if data[:6] != b'BWAV\xff\xfe':
        raise ValueError('Expected little-endian Nintendo BWAV')
    channels = struct.unpack_from('<H', data, 14)[0]
    decoded, info = [], []
    for ch in range(channels):
        h = 16 + 76 * ch
        codec, layout, rate, full_count, count = struct.unpack_from('<HHIII', data, h)
        if codec != 1 or full_count != count:
            raise ValueError('Expected a complete DSP ADPCM BWAV')
        coefs = struct.unpack_from('<16h', data, h + 16)
        offset = struct.unpack_from('<I', data, h + 52)[0]
        end, start = struct.unpack_from('<ii', data, h + 60)
        hist1, hist2 = struct.unpack_from('<hh', data, h + 70)
        samples = array.array('h')
        while len(samples) < count:
            frame = data[offset:offset+8]
            pred, scale = frame[0] >> 4, 1 << (frame[0] & 15)
            if pred > 7:
                raise ValueError('Invalid DSP predictor')
            c1, c2 = coefs[2*pred:2*pred+2]
            for i in range(min(14, count-len(samples))):
                code = (frame[1+i//2] >> (4 if i % 2 == 0 else 0)) & 15
                if code >= 8:
                    code -= 16
                value = max(-32768, min(32767, ((code*scale << 11) + 1024 + c1*hist1 + c2*hist2) >> 11))
                samples.append(value)
                hist2, hist1 = hist1, value
            offset += 8
        decoded.append(samples)
        info.append((rate, count, start, end))
    if len(set(info)) != 1:
        raise ValueError('Channel format mismatch')
    mono = array.array('h', (sum(values)//channels for values in zip(*decoded)))
    rate, count, start, end = info[0]
    return mono, {'source_rate': rate, 'channels': channels, 'source_samples': count,
                  'source_duration_seconds': count/rate, 'native_loop_start': start,
                  'native_loop_end': end, 'source_sha256': hashlib.sha256(data).hexdigest()}


def resample_sinc(source, source_rate, target_rate):
    # Rational polyphase FIR. 96 taps; cutoff below the target Nyquist limit.
    gcd = math.gcd(source_rate, target_rate)
    up, down = target_rate//gcd, source_rate//gcd
    cutoff = 0.94 * target_rate/source_rate
    half = 48
    offsets = list(range(-half+1, half+1))
    kernels = []
    for phase in range(up):
        coeffs = []
        for k in offsets:
            x = k - phase/up
            z = cutoff*x
            sinc = 1.0 if abs(z) < 1e-12 else math.sin(math.pi*z)/(math.pi*z)
            window = 0.42 + 0.5*math.cos(math.pi*x/half) + 0.08*math.cos(2*math.pi*x/half)
            coeffs.append(cutoff*sinc*window)
        norm = sum(coeffs)
        kernels.append([v/norm for v in coeffs])
    count = len(source)*up//down
    count -= count % 2  # two IMA samples per byte
    padded = [source[0]]*half + list(source) + [source[-1]]*half
    result = array.array('h')
    for n in range(count):
        center, phase = divmod(n*down, up)
        base = center+1
        value = round(sum(padded[base+j]*c for j,c in enumerate(kernels[phase])))
        result.append(max(-32768, min(32767, value)))
    return result


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('source', type=Path)
    ap.add_argument('--out', type=Path, default=Path('build/audio_preview'))
    args = ap.parse_args()
    mono, meta = decode_bwav(args.source)
    start = meta['native_loop_start']
    end = start + (meta['native_loop_end']-start)//2
    if not (0 <= start < end <= len(mono)):
        raise ValueError('Invalid loop boundaries')
    pcm = resample_sinc(mono[start:end], meta['source_rate'], 12000)
    # Five-millisecond tapers remove a hard edge at the selected half-loop cut.
    fade = 60
    peak = max(abs(x) for x in pcm)
    gain = min(1.0, 30000/max(1,peak))
    for i in range(len(pcm)):
        edge = min(1.0, i/fade, (len(pcm)-1-i)/fade)
        pcm[i] = round(pcm[i]*gain*edge)
    raw = pcm.tobytes()
    if sys.byteorder != 'little':
        raw = audioop.byteswap(raw, 2)
    initial_state = (0,0)
    encoded, final_state = audioop.lin2adpcm(raw, 2, initial_state)
    reconstructed, decoded_state = audioop.adpcm2lin(encoded, 2, initial_state)
    assert len(reconstructed) == len(raw) and decoded_state == final_state
    rec = array.array('h'); rec.frombytes(reconstructed)
    if sys.byteorder != 'little': rec.byteswap()
    # Matches the precision and sample rate of the current PWM audio output.
    output = bytes(max(0,min(255,(x >> 8)+128)) for x in rec)
    args.out.mkdir(parents=True, exist_ok=True)
    wav = args.out/'feel_the_heat_12k_preview.wav'
    with wave.open(str(wav),'wb') as w:
        w.setnchannels(1);w.setsampwidth(1);w.setframerate(12000);w.writeframes(output)
    (args.out/'feel_the_heat_12k.adpcm').write_bytes(encoded)
    signal = sum(x*x for x in pcm)
    error = sum((x-y)**2 for x,y in zip(pcm,rec))
    tiles = math.ceil(len(encoded)/4096)
    meta.update({'source_file':args.source.name,'excerpt_start_seconds':start/meta['source_rate'],
        'excerpt_end_seconds':end/meta['source_rate'],'duration_seconds':len(pcm)/12000,
        'sample_rate':12000,'channels_out':1,'codec':'IMA ADPCM, high nibble first',
        'initial_predictor':0,'initial_step_index':0,'samples':len(pcm),
        'encoded_bytes':len(encoded),'rom_capacity_bytes':tiles*4096,
        'additional_bram_tiles_estimate':tiles,'total_bram_tiles_estimate':31.5+tiles,
        'bram_capacity_tiles':75,'codec_snr_db':round(10*math.log10(signal/max(1,error)),2),
        'preview_bits':8,'edge_fade_ms':5,'fpga_fit_verified':False})
    (args.out/'feel_the_heat_12k.json').write_text(json.dumps(meta,indent=2)+'\n')
    print(json.dumps({k:meta[k] for k in ['duration_seconds','encoded_bytes','additional_bram_tiles_estimate','total_bram_tiles_estimate','codec_snr_db']}))
    print('Preview:',wav)

if __name__ == '__main__': main()
