#!/usr/bin/env python3
"""Builds assets/sounds/piano.sf3 from the FreePats YDP Grand Piano SF2.

Keeps three of its five velocity layers, trims each sample with a fade-out
and stores them as Ogg Vorbis (SF3). Needs ffmpeg with libvorbis.

  build_piano_sf3.py YDP-GrandPiano-20160804.sf2 ../assets/sounds/piano.sf3
"""

import struct
import subprocess
import sys

import numpy as np

# Source instrument index -> preset velocity range.
LAYERS = [(4, 0, 79), (2, 80, 103), (0, 104, 127)]
CAP_S = 9.0
FADE_S = 3.0
QUALITY = '5'
# Address offsets and sampleModes would point past or loop the trimmed samples.
LOOP_OPS = {2, 3, 4, 12, 45, 50, 54}


def chunks(data, off, end):
    while off < end:
        tag, size = data[off:off + 4], struct.unpack('<I', data[off + 4:off + 8])[0]
        yield tag, off + 8, size
        off += 8 + size + (size & 1)


def riff(tag, body):
    # TinySoundFont ignores RIFF pad bytes, so keep every chunk even.
    if len(body) & 1:
        body += b'\0'
    return tag + struct.pack('<I', len(body)) + body


def lst(kind, parts):
    return riff(b'LIST', kind + b''.join(parts))


def records(raw, size, fmt):
    return [struct.unpack(fmt, raw[k:k + size]) for k in range(0, len(raw), size)]


def encode(pcm, rate):
    p = subprocess.run(
        ['ffmpeg', '-v', 'error', '-f', 's16le', '-ar', str(rate), '-ac', '1', '-i', '-',
         '-c:a', 'libvorbis', '-q:a', QUALITY, '-f', 'ogg', '-'],
        input=pcm.astype('<i2').tobytes(), capture_output=True, check=True)
    return p.stdout


def main(src, dst):
    data = open(src, 'rb').read()
    top = {}
    for tag, off, size in chunks(data, 12, len(data)):
        top[data[off:off + 4]] = (off + 4, off + size)
    info = {t: data[o:o + s] for t, o, s in chunks(data, *top[b'INFO'])}
    smpl = next(data[o:o + s] for t, o, s in chunks(data, *top[b'sdta']) if t == b'smpl')
    pdta = {t: data[o:o + s] for t, o, s in chunks(data, *top[b'pdta'])}

    inst = records(pdta[b'inst'], 22, '<20sH')
    ibag = records(pdta[b'ibag'], 4, '<HH')
    igen = records(pdta[b'igen'], 4, '<HH')
    shdr = records(pdta[b'shdr'], 46, '<20sIIIIIBbHH')
    pcm = np.frombuffer(smpl, '<i2')

    new_inst, new_ibag, new_igen, new_shdr, blobs = [], [], [], [], []
    sample_map = {}
    for li, _, _ in LAYERS:
        new_inst.append(struct.pack('<20sH', inst[li][0], len(new_ibag)))
        for b in range(inst[li][1], inst[li + 1][1]):
            new_ibag.append(struct.pack('<HH', len(new_igen), 0))
            for op, amt in igen[ibag[b][0]:ibag[b + 1][0]]:
                if op == 53:
                    if amt not in sample_map:
                        sample_map[amt] = len(new_shdr)
                        name, s, e, ls, le, rate, pitch, corr, _, _ = shdr[amt]
                        n = min(e - s, int(CAP_S * rate))
                        x = pcm[s:s + n].astype(np.float64)
                        fade = min(n, int(FADE_S * rate))
                        x[n - fade:] *= np.cos(np.linspace(0, np.pi / 2, fade)) ** 2
                        blob = encode(np.round(x).astype(np.int16), rate)
                        off = sum(len(b) for b in blobs)
                        blobs.append(blob)
                        # SF3: start/end are byte offsets, loops relative to start.
                        new_shdr.append(struct.pack('<20sIIIIIBbHH', name, off, off + len(blob),
                                                    0, n, rate, pitch, corr, 0, 0x11))
                    amt = sample_map[amt]
                elif op in LOOP_OPS:
                    continue
                new_igen.append(struct.pack('<HH', op, amt))
    new_inst.append(struct.pack('<20sH', b'EOI', len(new_ibag)))
    new_ibag.append(struct.pack('<HH', len(new_igen), 0))
    new_igen.append(struct.pack('<HH', 0, 0))
    total = sum(len(b) for b in blobs)
    new_shdr.append(struct.pack('<20sIIIIIBbHH', b'EOS', total, total, 0, 0, 0, 0, 0, 0, 0))

    pbag, pgen = [], []
    for k, (_, lo, hi) in enumerate(LAYERS):
        pbag.append(struct.pack('<HH', len(pgen), 0))
        pgen.append(struct.pack('<HH', 44, lo | hi << 8))
        pgen.append(struct.pack('<HH', 41, k))
    pbag.append(struct.pack('<HH', len(pgen), 0))
    pgen.append(struct.pack('<HH', 0, 0))
    phdr = [struct.pack('<20sHHHIII', b'Grand Piano', 0, 0, 0, 0, 0, 0),
            struct.pack('<20sHHHIII', b'EOP', 0, 0, len(LAYERS), 0, 0, 0)]
    mod = b'\0' * 10

    info[b'ifil'] = struct.pack('<HH', 3, 1)
    info[b'ICMT'] = b'Three velocity layers of the FreePats YDP Grand Piano (CC BY 3.0), trimmed, Ogg Vorbis.\0'
    out = b'sfbk' + lst(b'INFO', [riff(t, v) for t, v in info.items()]) \
        + lst(b'sdta', [riff(b'smpl', b''.join(blobs))]) \
        + lst(b'pdta', [riff(b'phdr', b''.join(phdr)), riff(b'pbag', b''.join(pbag)), riff(b'pmod', mod),
                        riff(b'pgen', b''.join(pgen)), riff(b'inst', b''.join(new_inst)),
                        riff(b'ibag', b''.join(new_ibag)), riff(b'imod', mod),
                        riff(b'igen', b''.join(new_igen)), riff(b'shdr', b''.join(new_shdr))])
    open(dst, 'wb').write(b'RIFF' + struct.pack('<I', len(out)) + out)
    print(f'{len(new_shdr) - 1} samples, {total / 1e6:.1f} MB of Vorbis')


if __name__ == '__main__':
    main(*sys.argv[1:3])
