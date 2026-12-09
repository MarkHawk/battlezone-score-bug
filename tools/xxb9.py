#!/usr/bin/env python3
"""xxb9.py [IMAGEDIR] : what a read of HITS+1 would return if the high address byte were
wrong, i.e. the byte at $xxB9 instead of $00B9, and what the score add's ADC #0 would turn it
into (carry-in 0 and 1).

Reads the 32K CPU images from tools/mkimages.sh (default ext/derived, ROM-derived and
gitignored). Prints markdown; it quotes single bytes for the analysis, not the ROM.

Sections:
  1. the bytes at $xxB9 for the program-ROM pages near the score code ($58-$63) and for
     every page a stale high address byte could give on the score adds' reads;
  2. every ROM page whose $xxB9 byte is $69 (ADC #imm) or $95 (STA zp,X), the two code
     bytes that give $70 / $96 with carry 1;
  3. every ROM page whose $xxB9 byte gives a reported HITS+1 value.
"""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from adcmodel import clark as adc, REPORTED  # noqa: E402

d = sys.argv[1] if len(sys.argv) > 1 else 'ext/derived'
img = {s: open(os.path.join(d, s + '.bin'), 'rb').read() for s in ('bzone', 'bzonea', 'bzonec')}
REP = set(REPORTED)

def region(page, s):
    lo = 0x48 if s == 'bzonec' else 0x50
    if page <= 0x03: return 'RAM'
    if 0x20 <= page <= 0x2F: return 'vector RAM'
    if 0x30 <= page <= 0x3F: return 'vector ROM'
    if lo <= page <= 0x7F: return 'program ROM'
    if page in (0x08, 0x0A, 0x0C): return 'switches'
    if page in (0x10, 0x12, 0x14, 0x16): return 'output (write only)'
    if page in (0x40, 0x41, 0x48, 0x49, 0x4A, 0x4B): return 'no device in MAME map'
    if page == 0x18: return 'math box / POKEY / sound'
    return 'unmapped'

def res(g):
    a, b = adc(g, 0, 0)[0], adc(g, 0, 1)[0]
    m = lambda v: f'**{v:02X}**' if v in REP else f'{v:02X}'
    return f'{m(a)} / {m(b)}'

def rom(page, s):
    return region(page, s) in ('program ROM', 'vector ROM')

def subsets(h):
    out, bits = [], [b for b in range(8) if h >> b & 1]
    for mask in range(1 << len(bits)):
        out.append(sum(1 << bits[i] for i in range(len(bits)) if mask >> i & 1))
    return sorted(set(out))

print('### Bytes at $xxB9 (C=0 / C=1 result of ADC #0; bold = a reported value)\n')
pages = sorted(set(range(0x58, 0x64)) | set(subsets(0x61)) | {p for p in subsets(0x5B) if rom(p, 'bzonec')})
print('| address | region in bzone and bzonea | bzone (rev 2) | bzonea (rev 1) | bzonec |')
print('|---|---|---|---|---|')
for p in pages:
    a = p * 256 + 0xB9
    cells = []
    for s in ('bzone', 'bzonea', 'bzonec'):
        if rom(p, s):
            g = img[s][a]
            cells.append(f'${g:02X} → {res(g)}')
        else:
            cells.append('not ROM')
    print(f'| ${a:04X} | {region(p, "bzonea")} | ' + ' | '.join(cells) + ' |')

print('\nPages a stale high address byte could give: the saucer add reads $00B9 straight after '
      'fetching its operand from $612D, so stuck-high lines from $61 give one of '
      + ', '.join(f'${p:02X}' for p in subsets(0x61)) + '. SHRTCK reads $00B9 twice (dummy, then '
      'real), so its real read follows a cycle at the same address. bzonec has the same code at '
      '$5A29 (SHRTCK) and $5B3F (saucer, operand at $5B40): stuck-high lines from $5B give '
      + ', '.join(f'${p:02X}' for p in subsets(0x5B)) + '; the ROM ones are in the table.\n')

for s in ('bzone', 'bzonea', 'bzonec'):
    hits69 = [p * 256 + 0xB9 for p in range(0x80) if rom(p, s) and img[s][p * 256 + 0xB9] == 0x69]
    hits95 = [p * 256 + 0xB9 for p in range(0x80) if rom(p, s) and img[s][p * 256 + 0xB9] == 0x95]
    rep = [p for p in range(0x80) if rom(p, s) and ({adc(img[s][p * 256 + 0xB9], 0, c)[0] for c in (0, 1)} & REP)]
    nrom = sum(rom(p, s) for p in range(0x80))
    print(f'- {s}: $69 at ' + (', '.join(f'${a:04X}' for a in hits69) or 'none')
          + '; $95 at ' + (', '.join(f'${a:04X}' for a in hits95) or 'none')
          + f'; {len(rep)} of {nrom} ROM pages have an $xxB9 byte that gives a reported value with C=0 or C=1.')
