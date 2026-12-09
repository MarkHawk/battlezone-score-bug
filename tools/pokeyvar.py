"""Fault model (g) "POKEY variance", offline: ROBCHK's two RANDOM reads at game start
($6A47 -> angle, $6A7D bit 0 -> extra halving) replaced by every pair (256 x 256), for both
states of INTCT bit 6. Prints the pairs whose TEMP1 sends a motion store into HITS
($B8-$BB), and what would land in HITS+1. INJECTED: in MAME the reads are fixed by the POKEY
reset (REPORT 12.3)."""
import os, sys, collections
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import temp1 as T          # prints its own report on import; reuse its functions
from adcmodel import REPORTED

def temp1_of(v6, r1, r2):
    ang = (r1 & 0x0F) if v6 else (~(r1 & 0x0F)) & 0xFF
    s = T.sin16(ang); v = (s - T.asr16(T.asr16(s))) & 0xFFFF
    if r2 & 1: v = T.asr16(v)
    return v & 0xFF

# indexed zero-page stores that can run with X = TEMP1 after the race:
# M.FOR1 / M.REV / BAKOUT: TPOSX $2D,$2E  TPOSY $31,$32;  ITANGL/DTANGL: LANGLE $27, TANGLE $2A
BASES = {'TPOSX': 0x2D, 'TPOSX+1': 0x2E, 'TPOSY': 0x31, 'TPOSY+1': 0x32, 'LANGLE': 0x27, 'TANGLE': 0x2A}
print('\n=== POKEY variance sweep (INJECTED) ===')
reach = collections.defaultdict(list)
for v6 in (0, 1):
    for r1 in range(256):
        for r2 in range(256):
            x = temp1_of(v6, r1, r2)
            hit = [(n, b + x) for n, b in BASES.items() if 0xB8 <= ((b + x) & 0xFF) <= 0xBB]
            if hit: reach[(v6, x, tuple(hit))].append((r1, r2))
for (v6, x, hit), pairs in sorted(reach.items()):
    lo = sorted({r1 & 15 for r1, _ in pairs}); bit = sorted({r2 & 1 for _, r2 in pairs})
    print(f'INTCT bit6={v6}  X=${x:02X}  {len(pairs)} of 65536 pairs (RANDOM1 & $0F in {["%X" % l for l in lo]}, '
          f'RANDOM2 bit0 in {bit})  ->  ' + ', '.join(f'{n},X = ${a & 0xFF:02X}' for n, a in hit))
print('MAME (usual reads $FF,$EC): bit6=1 -> X=$%02X, bit6=0 -> X=$%02X' % (temp1_of(1, 0xFF, 0xEC), temp1_of(0, 0xFF, 0xEC)))

# What lands in HITS+1 with X=$88 (TPOSY low byte store; HITS+1 was just cleared to 0):
#   M.FOR1 (tank or robot): +Y1; the robot path ($64F0) doubles Y1 first when TR7CHK sets C
#   M.REV: -Y1;  BAKOUT: the saved Y position low byte (any value)
y1 = [T.y1(a) for a in range(256)]
sets = {'M.FOR1 +Y1': {v for v in y1}, 'robot +2*Y1': {(v << 1) & 0xFF for v in y1},
        'M.REV -Y1': {(-v) & 0xFF for v in y1}}
bcd = lambda b: (b >> 4) < 10 and (b & 15) < 10
from adcmodel import clark as adc
allv = set().union(*sets.values())
for n, s in sets.items():
    print(f'{n}: {len(s)} values, {sum(map(bcd, s))} valid BCD')
print('BAKOUT: any of 256')
print('reported top byte: direct / with k later 100,000 carries (any of the three sets; BAKOUT can give all)')
for r in REPORTED:
    ways = []
    for s0 in sorted(allv):
        v = s0
        for k in range(4):
            if v == r: ways.append('%02X%s' % (s0, '' if k == 0 else '+%d' % k)); break
            v = adc(v, 0, 1)[0]
    print(f'  {r:02X}: ' + (', '.join(ways[:8]) + (' ...' if len(ways) > 8 else '') if ways else 'BAKOUT only'))
