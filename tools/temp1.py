"""Static model of the Start-in-attract TEMP1 race (REPORT 12).

Game start (NMI $5643, bzonea) clears HITS, then ROBCHK leaves TEMP1 ($08) =
low byte of 3/4*sin16(angle) (optionally halved), angle = +-(POKEY random & $0F),
sign from bit 6 of $INTCT ($3A). If the NMI interrupted M.SET ($6310) between
STX TEMP1 and LDX TEMP1, the motion code then stores with X = that value:
TPOSX $2D,X / $2E,X and TPOSY $31,X / $32,X.
Prints every TEMP1 value, which land in HITS ($B8-$BB), and what lands in HITS+1.
"""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from adcmodel import REPORTED

img = open(sys.argv[1] if len(sys.argv) > 1 else 'ext/derived/bzonea.bin', 'rb').read()
SIN = img.find(bytes.fromhex('0000240347066a09'))   # quarter-wave table, (lo,hi) words

def sin16(a):
    a &= 0xFF
    def q(a):
        if a >= 0x41: a = (a ^ 0x7F) + 1
        return img[SIN + 2*a] | img[SIN + 2*a + 1] << 8
    return q(a) if a < 0x80 else (-q(a & 0x7F)) & 0xFFFF

asr16 = lambda v: ((v >> 1) | (v & 0x8000)) & 0xFFFF
asr8 = lambda v: ((v >> 1) | (v & 0x80)) & 0xFF

temp1 = {}
for v6 in (0, 1):
    for r in range(16):
        for half in (0, 1):
            ang = r if v6 else (~r) & 0xFF
            s = sin16(ang); v = (s - asr16(asr16(s))) & 0xFFFF
            if half: v = asr16(v)
            temp1.setdefault(v & 0xFF, []).append((v6, ang, half))

print('sine table at $%04X' % SIN)
print('TEMP1 values after game start (%d):' % len(temp1), ' '.join('%02X' % k for k in sorted(temp1)))
STORES = {'TPOSX': 0x2D, 'TPOSX+1': 0x2E, 'TPOSY': 0x31, 'TPOSY+1': 0x32}
for x in sorted(temp1):
    hit = [(n, b + x) for n, b in STORES.items() if 0xB8 <= b + x <= 0xBB]
    if hit:
        print('X=%02X  needs (INTCT bit6, angle, halved) in %s  ->  %s' % (x, temp1[x],
              ', '.join('%s,X = $%02X' % h for h in hit)))
print('X=$8C (TPOSX -> $B9) reachable:', 0x8C in temp1)

# Y1 = 3/4 of the sine high byte of the object's real angle (M.SET)
def y1(ang):
    h = (sin16(ang) >> 8) & 0xFF
    a = asr8(h); return (a + asr8(a)) & 0xFF
fwd = sorted({y1(a) for a in range(256)})
rev = sorted({(-y1(a)) & 0xFF for a in range(256)})
bcd = lambda b: (b >> 4) < 10 and (b & 15) < 10
for name, vals in (('M.FOR1 (HITS+1 = Y1)', fwd), ('M.REV (HITS+1 = -Y1)', rev)):
    print('%s: %d values, %d valid BCD' % (name, len(vals), sum(map(bcd, vals))))
    print('   ', ' '.join('%02X' % v for v in vals))
both = set(fwd) | set(rev)
print('reported top bytes reachable by M.FOR1/M.REV (before any later +1 carry):',
      ' '.join('%02X' % r for r in REPORTED if r in both) or 'none')
print('BAKOUT ($63C4): HITS+1 = low byte of OTPOSY, the saved Y position: any of 256 values')

# Later 100,000 crossings each do HITS+1 = ADC(HITS+1, 0, C=1) in decimal mode (NMOS).
from adcmodel import clark as adc
print('reported top byte  <- stray value + k crossings (M.FOR1/M.REV only; k <= 3)')
for r in REPORTED:
    ways = []
    for s in sorted(both):
        v = s
        for k in range(4):
            if v == r: ways.append('%02X%s' % (s, '' if k == 0 else '+%d' % k)); break
            v = adc(v, 0, 1)[0]
    print('  %02X: %s' % (r, ', '.join(ways) if ways else 'not reachable (BAKOUT path only)'))
