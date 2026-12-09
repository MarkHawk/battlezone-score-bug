"""Cycle count of the M.SET TEMP1 window (bzone/bzonea $6310): from the first cycle after
STX TEMP1 ($6312) to the LDX TEMP1 at $634E, for every object angle. NMOS 6502 timings."""
def sincyc(a):                      # $5E4E for A = a
    body = lambda: 2 + (3 if (a & 0x7F if a & 0x80 else a) < 0x41 else 2 + 2 + 2) + 2 + 2 + 4 + 3 + 4 + 2 + 4 + 6
    if a < 0x80: return 3 + body()            # BPL taken
    return 2 + 2 + 6 + body() + 2 + 2 + 2 + 3 + 2 + 2 + 2 + 2 + 4 + 6
def tail(h):                        # TXA..STA Y1+1 / X1+1, h = high byte returned in X
    return 2 + 2 + 2 + 3 + 2 + 2 + 2 + 3 + 3 + ((2 + 2 + 3) if h else (3 + 2)) + 3
import sys
img = open('ext/derived/bzonea.bin', 'rb').read()
def sinhi(a):
    a &= 0xFF; q = a & 0x7F
    if q >= 0x41: q = (q ^ 0x7F) + 1
    v = img[0x5E77 + 2*q] | img[0x5E78 + 2*q] << 8
    if a & 0x80: v = (-v) & 0xFFFF
    return v >> 8
res = []
for ang in range(256):
    # part 1: JSR SIN(ang) + tail; LDX TEMP1 ($632F); LDA ZX,TANGLE; JSR COS = CLC, ADC #$40, SIN(ang+$40) + tail
    neg1 = (sinhi(ang) & 0x80) != 0
    c1 = 6 + sincyc(ang) + tail(neg1)
    c2 = 3 + 4 + 6 + 2 + 2 + sincyc((ang + 0x40) & 0xFF) + tail((sinhi(ang + 0x40) & 0x80) != 0)
    res.append((c1 + c2, c1, ang))
w = [r[0] for r in res]
print('window (cycles, 1.512 MHz): min %d  max %d  mean %.1f' % (min(w), max(w), sum(w) / len(w)))
print('  part before LDX at $632F (X then wrong for LDA TANGLE,X and COS too): %d-%d cycles' % (min(r[1] for r in res), max(r[1] for r in res)))
print('  NMI period 6048 cycles (3 kHz / 12); window = %.1f%%-%.1f%% of one NMI period per M.SET call' % (100*min(w)/6048, 100*max(w)/6048))
