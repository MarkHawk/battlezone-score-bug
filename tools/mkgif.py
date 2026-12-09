#!/usr/bin/env python3
"""mkgif.py RUNDIR OUT.gif [--caption] [--every N] [--title TEXT]

GIF from the PNG snapshots a run saved with BZ_SNAP_FROM/BZ_SNAP_TO (RUNDIR/snap/fNNNNNN.png,
logged in RUNDIR/snaps.csv: frame,time,hits0..3,score,atract,gover,lives). With --caption a
strip under each picture shows the HITS bytes, the score and the game state (the debug
version); without it the pictures are shown as captured (the clean version). The last
frame is held for 3 s. Needs Pillow.
"""
import csv, os, sys
from PIL import Image, ImageDraw, ImageFont

run, out = sys.argv[1], sys.argv[2]
caption = '--caption' in sys.argv
every = int(sys.argv[sys.argv.index('--every') + 1]) if '--every' in sys.argv else 1
title = sys.argv[sys.argv.index('--title') + 1] if '--title' in sys.argv else ''

def font(size):
    for name in ('DejaVuSansMono.ttf', 'DejaVuSans.ttf'):
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            pass
    return ImageFont.load_default()

F = font(14)
rows = list(csv.reader(open(os.path.join(run, 'snaps.csv'))))
frames = []
for i, r in enumerate(rows):
    if i % every:
        continue
    n, t, h0, h1, h2, h3, score, atr, gov, lives = r
    p = os.path.join(run, 'snap', f'f{int(n):06d}.png')
    if not os.path.exists(p):
        continue
    pic = Image.open(p).convert('RGB')
    if caption:
        canvas = Image.new('RGB', (pic.width, pic.height + 44), (24, 24, 24))
        canvas.paste(pic, (0, 0))
        d = ImageDraw.Draw(canvas)
        d.text((6, pic.height + 4), f'HITS {h0} {h1} {h2} {h3}   score {int(score):,}000   t={float(t):.3f}s frame {n}', fill=(255, 255, 0), font=F)
        d.text((6, pic.height + 24), f'ATRACT {atr}  GOVER {gov}  LIVES {lives}   {title}', fill=(200, 200, 200), font=F)
        pic = canvas
    frames.append(pic.quantize(64))
final = os.path.join(run, 'snap', 'final_table.png')
if os.path.exists(final):
    frames.append(Image.open(final).convert('RGB').quantize(64))
if not frames:
    sys.exit('no snapshots')
dur = [50] * (len(frames) - 1) + [3000]
frames[0].save(out, save_all=True, append_images=frames[1:], duration=dur, loop=0, optimize=True)
print(f'{out}: {len(frames)} frames')
