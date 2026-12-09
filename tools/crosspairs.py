#!/usr/bin/env python3
"""crosspairs.py : the reported (HITS+1, HITS) pairs (REPORT.md section 6, a rough
transcription) against "the read glitch happened on the add that crossed a multiple of
100,000, then the game went on a little".

At a crossing the low-byte add carries, so the HITS+1 read is normalised with carry-in 1, and
HITS is left at old + award - 100 = $00-$04 (awards: tank 1, missile 2, super tank 3, saucer
5, in thousands; old <= 99). Every later kill adds 1-5 to HITS. If HITS itself later carried
again, HITS+1 would have gone up by 1 from the glitched value; that case is not assumed here.
So, with no later crossing, the thousands scored after the glitch lie between
max(0, lo - 4) and lo, and the kills after it between ceil(max(0, lo - 4) / 5) and lo.
Arithmetic only, no statistics.
"""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from adcmodel import clark  # noqa: E402

PAIRS = [(0x96, 0x02), (0x96, 0x00), (0x52, 0x17), (0x62, 0x04), (0x45, 0x17), (0x45, 0x37),
         (0x35, 0x04), (0x12, 0x07), (0x10, 0x11), (0x70, 0x03), (0x70, 0x04), (0x70, 0x05),
         (0x70, 0x06), (0x31, 0x02), (0x04, 0x06), (0x01, 0x20), (0x84, 0x26), (0x84, 0x07),
         (0x55, 0x01), (0x17, 0x22), (0x44, 0x04), (0x23, 0x03), (0x21, 0x03)]

def pre(v, c):
    return [g for g in range(256) if clark(g, 0, c)[0] == v]

def dec(b):
    return (b >> 4) * 10 + (b & 15)

print('| shown | G with C=0 (not at a crossing) | G with C=1 (at a crossing) | low byte | after the glitch, if at a crossing |')
print('|---|---|---|---|---|')
for hi, lo in PAIRS:
    n = dec(lo)
    k_lo, k_hi = -(-max(0, n - 4) // 5), n
    if n <= 4:
        fit = "fits only with no further kill (the crossing add can leave 00)" if n == 0 else f"fits with no further kill (the crossing add can leave {lo:02X}), or up to {n} more"
    else:
        fit = f'{max(0, n - 4)}-{n} thousand more: {k_lo}-{k_hi} kills'
    shown = f'{dec(hi) * 100 + n:,},000'
    print(f'| {shown} | ' + ', '.join(f'${g:02X}' for g in pre(hi, 0)) + ' | '
          + ', '.join(f'${g:02X}' for g in pre(hi, 1)) + f' | {lo:02X} | {fit} |')
