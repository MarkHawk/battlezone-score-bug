#!/usr/bin/env python3
"""mng2gif.py IN.mng OUT.gif [--fps N] [--scale S]

Full-length GIF from a MAME MNG recording (the kit's clean/clean.mng). MAME writes each
frame as a complete PNG (IHDR..IEND) inside the MNG, at the MHDR ticks-per-second rate, so
the frames are cut out, given a PNG signature and decoded with Pillow. --fps (default 10)
keeps every n-th frame; --scale (default 0.5) shrinks them. The last frame is held for 3 s.
Needs Pillow; no ffmpeg.
"""
import io, struct, sys
from PIL import Image

src, out = sys.argv[1], sys.argv[2]
fps = float(sys.argv[sys.argv.index('--fps') + 1]) if '--fps' in sys.argv else 10.0
scale = float(sys.argv[sys.argv.index('--scale') + 1]) if '--scale' in sys.argv else 0.5

d = open(src, 'rb').read()
if d[:8] != b'\x8aMNG\r\n\x1a\n':
    sys.exit('not an MNG file')
pos, tps, pngs, cur = 8, 60, [], None
while pos + 8 <= len(d):
    n, typ = struct.unpack('>I4s', d[pos:pos + 8])
    chunk = d[pos:pos + 12 + n]
    if typ == b'MHDR':
        tps = struct.unpack('>I', d[pos + 16:pos + 20])[0] or 60
    elif typ == b'IHDR':
        cur = [b'\x89PNG\r\n\x1a\n', chunk]
    elif cur is not None:
        cur.append(chunk)
        if typ == b'IEND':
            pngs.append(b''.join(cur)); cur = None
    pos += 12 + n
step = max(1, round(tps / fps))
frames = []
for i in range(0, len(pngs), step):
    im = Image.open(io.BytesIO(pngs[i])).convert('RGB')
    if scale != 1:
        im = im.resize((int(im.width * scale), int(im.height * scale)), Image.BILINEAR)
    frames.append(im.quantize(32))
if not frames:
    sys.exit('no frames')
ms = int(round(1000 * step / tps))
frames[0].save(out, save_all=True, append_images=frames[1:], duration=[ms] * (len(frames) - 1) + [3000],
               loop=0, optimize=True)
print(f'{out}: {len(frames)} frames from {len(pngs)} ({len(pngs) / tps:.1f} s at {tps} fps, every {step})')
