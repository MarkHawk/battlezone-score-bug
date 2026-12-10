#!/usr/bin/env python3
"""pokeymodel.py [trials.csv ...]: a POKEY "what-if" model for the game-start TEMP1 race (REPORT 12.5).

MODEL, not a measurement of hardware. Part 1 reimplements RANDOM as MAME 0.285 does
(src/devices/sound/pokey.cpp, tag mame0285) and checks it against startrace logs. Part 2
asks what a real chip might do instead, and what that would mean for the odds of the
dangerous pair (TEMP1 = $88 with INTCT bit 6 set) per game start.

MAME 0.285 facts used (read from the source):
- POKEY is clocked at BZONE_MASTER_CLOCK/8 = 1.512 MHz, the same as the CPU (bzone_a.cpp).
- AUDCTL is 0 in Battlezone (the only write, $7A12, stores ROM byte $7884 = $00), so RANDOM
  is (poly17[p17] >> 8) & $FF, never the 9-bit poly.
- poly17 is built from an all-ones LFSR (poly_init_9_17); p17 counts POKEY clocks since the
  reset was released and is held at 0 while SKCTL bits 0-1 are 0.
- write() is deferred through scheduler().synchronize(callback); read() calls synchronize()
  but returns the state POKEY has run to so far, i.e. the last scheduler sync point before
  the read. So each read in MAME returns poly17 at the previous sync, not at the read.
"""
import csv, glob, gzip, os, sys, collections
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

# ---------- MAME's poly17 (pokey.cpp poly_init_9_17, size 17) ----------
def make_poly17():
    lfsr, out = 0x1FFFF, []
    for _ in range(0x1FFFF):
        in8 = ((lfsr >> 8) ^ (lfsr >> 13)) & 1
        in0 = lfsr & 1
        lfsr >>= 1
        lfsr = (lfsr & 0xFF7F) | (in8 << 7)
        lfsr = (in0 << 16) | lfsr
        out.append(lfsr)
    return out
P17 = make_poly17()
N17 = len(P17)                       # 131071
def rnd(p): return (P17[p % N17] >> 8) & 0xFF

# ---------- ROBCHK: TEMP1 from the angle read and the halving read (as tools/temp1.py) ----------
_T = None
def temp1_of(v6, r1, r2):
    global _T
    if _T is None:
        import io, contextlib
        argv, sys.argv = sys.argv, [sys.argv[0]]       # temp1.py reads argv at import
        with contextlib.redirect_stdout(io.StringIO()):
            import temp1 as T
        sys.argv = argv
        _T = T
    ang = (r1 & 0x0F) if v6 else (~(r1 & 0x0F)) & 0xFF
    s = _T.sin16(ang); v = (s - _T.asr16(_T.asr16(s))) & 0xFFFF
    if r2 & 1: v = _T.asr16(v)
    return v & 0xFF
def danger(r1, r2): return (r1 & 0x0F) == 3 and (r2 & 1) == 1      # TEMP1 = $88 when bit 6 set

READS = {'bzone': ('69E8', '6A47', '6A7D'), 'bzonea': ('69E8', '6A47', '6A7D'), 'bzonec': ('640B', '646A', '64A0')}

# ---------- Part 1: MAME check against logs ----------
def load(paths):
    out = []
    for p in paths:
        op = gzip.open if p.endswith('.gz') else open
        try:
            rows = list(csv.DictReader(op(p, 'rt')))
        except (OSError, EOFError, csv.Error):
            continue
        for r in rows:
            if r.get('started') != '1' or '/' not in (r.get('rnd') or ''): continue
            reads = []
            for e in r['rnd'].split():
                pc, rest = e.split(':', 1)
                val, cyc = rest.split('/')
                val = int(val.split('>')[0], 16)          # value POKEY gave (before any injection)
                reads.append((pc, val, int(cyc)))
            if len(reads) == 3: out.append((p, int(r['intct'], 16), reads))
    return out

def mame_check(trials):
    print('=== Part 1: MAME 0.285 RANDOM model vs logged reads ===')
    exact = near = other = 0
    gap_hist = collections.Counter(); cyc = collections.Counter()
    for _, _, reads in trials:
        prev = 0
        cyc[tuple(c for _, _, c in reads)] += 1
        for k, (pc, v, c) in enumerate(reads):
            if rnd(prev) == v:
                exact += 1
            else:
                ps = [p for p in range(prev + 1, c + 1) if rnd(p) == v]
                if ps: near += 1; gap_hist[k] += 1
                else: other += 1
            prev = c
    n = exact + near + other
    print(f'{len(trials)} starts, {n} reads. Read cycles after SKCTL=7 (count): '
          + ', '.join(f'{k}: {v}' for k, v in cyc.most_common(6)))
    print(f'  value = poly at the previous read (no other sync between): {exact} ({100*exact/max(n,1):.2f}%)')
    print(f'  value = poly at some clock between the previous read and this one (an extra scheduler '
          f'sync, e.g. a timer): {near} ({100*near/max(n,1):.2f}%) by read {dict(sorted(gap_hist.items()))}')
    print(f'  not explained: {other}')
    return cyc

# ---------- Part 2: real-chip what-ifs ----------
OFFSET_RANGE = 20                     # fixed offsets checked in scenario (b)

def scenario_report(c2, c3s, w_lo, w_hi, f_store, games_week=300):
    """c2: angle read cycle; c3s: {halving read cycle: share}. Real chip: value at the read's own clock."""
    res = []
    def odds(pp):  # per game start: window x bit 6 x pair x store reaches the score
        return w_lo * 0.5 * pp * f_store, w_hi * 0.5 * pp * f_store
    def add(name, pp, note=''):
        lo, hi = odds(pp)
        res.append((name, pp, lo, hi, note))
    # baseline: exact sampling at the read clock
    p0 = sum(s for c3, s in c3s.items() if danger(rnd(c2), rnd(c3)))
    vals = ', '.join(f'${rnd(c2):02X}/${rnd(c3):02X} (c3={c3})' for c3 in c3s)
    add('real, exact (value at the read clock)', p0, vals)
    # (b) release or read timing off by d clocks (fixed per board), both reads shifted alike,
    #     or the two reads shifted independently
    # every offset in -OFFSET_RANGE..+OFFSET_RANGE is checked; rows for -4..+4 and for every
    # offset that gives the pair at either halving clock (Altirra 4.40 behaves as +7: see
    # docs/altirra-check.md); the rest are summarised in one line
    harmless = []
    for d in range(-OFFSET_RANGE, OFFSET_RANGE + 1):
        if d == 0: continue
        pp = sum(s for c3, s in c3s.items() if danger(rnd(c2 + d), rnd(c3 + d)))
        if pp == 0 and abs(d) > 4:
            harmless.append(d); continue
        add(f'(b) release/read offset {d:+d} clocks, both reads', pp,
            ', '.join(f'${rnd(c2+d):02X}/${rnd(c3+d):02X}' for c3 in c3s))
    add(f'(b) every other offset from {-OFFSET_RANGE:+d} to {OFFSET_RANGE:+d} ({len(harmless)} offsets)', 0)
    ind = [(da, dh) for da in range(-4, 5) for dh in range(-4, 5)
           if any(danger(rnd(c2 + da), rnd(c3 + dh)) for c3 in c3s)]
    # (a) poly keeps running through SKCTL=0: phase at release uniform over the 131071 states
    pa = sum(s * sum(1 for q in range(N17) if danger(rnd(q + c2), rnd(q + c3))) / N17 for c3, s in c3s.items())
    add('(a) reset ineffective, poly free-running', pa)
    # (c) poly starts from another fixed state q (per chip): fraction of states that are dangerous
    perq = collections.Counter()
    for q in range(N17):
        perq[sum(s for c3, s in c3s.items() if danger(rnd(q + c2), rnd(q + c3)))] += 1
    dq = {k: v for k, v in perq.items() if k > 0}
    # (d) CPU/POKEY clock phase: each read samples the poly one clock late with probability e
    #     (edge sampling); per-board phase is (b) with d in {0, +1}
    #     around every base offset d0 in -4..+3; rows only where the pair can occur
    for d0 in range(-4, 4):
        for e in (0.001, 0.01, 0.1, 0.5):
            pp = 0.0
            for c3, s in c3s.items():
                for da, pa_ in ((d0, 1 - e), (d0 + 1, e)):
                    for dh, ph in ((d0, 1 - e), (d0 + 1, e)):
                        if danger(rnd(c2 + da), rnd(c3 + dh)): pp += s * pa_ * ph
            if pp > 0 and d0 != -2:
                add(f'(d) base offset {d0:+d}, each read 1 clock late with p={e}', pp)
    # (c) as odds: a dangerous chip (P(pair) 0.5 or 1), and the fleet average (5.47% of chips)
    frac = sum(perq[k] * k for k in perq) / N17
    add('(c) other start state, fleet average over all states', frac)
    add('(c) other start state, one of the dangerous chips (P(pair) 0.5)', 0.5)
    add('(c) other start state, one of the dangerous chips (P(pair) 1)', 1.0)
    return res, ind, dq, perq

def fmt_interval(o, games_week):
    if o <= 0: return 'never'
    weeks = 1 / (o * games_week)
    if weeks < 1: return f'{weeks*7:.1f} days'
    if weeks < 104: return f'{weeks:.0f} weeks'
    return f'{weeks/52:.0f} years'

def main():
    # --window RATE: share of game starts whose Start NMI lands in a window (default: run 4's
    # measurement over its llstart chunks, 1.39%; earlier attract measurements gave 0.49-0.9%)
    w = 0.0139
    if '--window' in sys.argv:
        i = sys.argv.index('--window'); w = float(sys.argv[i + 1]); del sys.argv[i:i + 2]
    paths = sys.argv[1:] or (glob.glob('out/run3/w*/c*-startrace-*/trials.csv*') + glob.glob('out/pv/*/trials.csv'))
    trials = load(paths)
    by_set = collections.defaultdict(list)
    for t in trials:
        s = 'bzonec' if t[2][0][0] == '640B' else 'bzone/bzonea'
        by_set[s].append(t)
    cycs = {}
    for s, ts in sorted(by_set.items()):
        print(f'--- {s}')
        cycs[s] = mame_check(ts)
    # sample of the MAME sequence after reset
    print('\nMAME RANDOM after reset, clocks 0-100: ' + ' '.join(f'{rnd(p):02X}' for p in range(101)))

    print('\n=== Part 2: real-chip what-ifs (MODEL) ===')
    W_LO = W_HI = w                     # share of game starts whose Start NMI lands in a window (measured)
    F_STORE = 32 / 211                  # bzonea, injected: TEMP1=$88 window starts that left HITS+1 non-zero
    GW = 300
    print(f'Odds per game start = window ({W_LO:.2%}-{W_HI:.2%}) x INTCT bit 6 (1/2) x P(pair) x '
          f'store reaches the score ({F_STORE:.0%}, bzonea injected; bzonec 0: it rewrites HITS+1). '
          f'Interval at {GW} games a week.')
    c2 = 96
    # The halving read's clock is set by ROBCHK's path, not by chance: the sign branch at $6A4C
    # (BIT INTCT / BVS) and the SIN call at $6A57 put it at 221 when INTCT bit 6 is set (218 for
    # angle nibble 0) and at 219 when it is clear (run 4, 921,000 logged starts, no exception).
    # The pair needs bit 6 set and angle nibble 3, so the read that matters is always at 221.
    # (Earlier versions weighted 219 and 221 half each, from logs that mixed bit-6 states.)
    c3s = {221: 1.0}
    print('halving read clock for the dangerous case: 221 (INTCT bit 6 set; 219 only when it is clear)')
    res, ind, dq, perq = scenario_report(c2, c3s, W_LO, W_HI, F_STORE)
    import math
    NT = 2000   # assumed game starts in Atari's testing (assumption, for the "never seen" column)
    print(f"\n| Behaviour | P(pair given bit 6) | Odds per start | Interval at {GW}/week | P(seen in {NT} test starts) | Reads (angle/halving) |")
    print('|---|---|---|---|---|---|')
    for name, pp, lo, hi, note in res:
        seen = 1 - math.exp(-NT * hi)
        print(f'| {name} | {pp:.4g} | {lo:.2g}-{hi:.2g} | {fmt_interval(hi, GW)} to {fmt_interval(lo, GW)} | {seen:.1%} | {note} |')
    print(f'\n(b) with the two reads shifted independently (angle d_a, halving d_h in -4..+4): '
          f'dangerous combinations: {ind or "none"}')
    n_d = sum(dq.values())
    print(f'(c) fixed start state per chip: {n_d} of {N17} states ({100*n_d/N17:.2f}%) give the pair on some starts; '
          f'per-start P(pair) for those: ' + ', '.join(f'{k:.2f}: {v}' for k, v in sorted(dq.items())))
    stuck = temp1_of(1, 0, 0), temp1_of(0, 0, 0)
    print(f'(c) stuck all-zero state (RANDOM always $00): TEMP1 ${stuck[0]:02X} (bit 6 set) / ${stuck[1]:02X}: never $88')

def identify(vals, cycles=(42, 96, 221)):
    """Which behaviour fits three RANDOM reads captured on real hardware after a game start
    (read at $69E8, $6A47, $6A7D; cycles after the SKCTL=7 write)."""
    print(f'reads {" ".join(f"${v:02X}" for v in vals)} at clocks {cycles}:')
    if list(vals) == [rnd(0), rnd(cycles[0]), rnd(cycles[1])]:
        print('  = MAME (each read returns the poly at the previous read): emulation lag, not a real chip')
    lag = list(vals) == [rnd(0), rnd(cycles[0]), rnd(cycles[1])]
    found = False
    for d in range(-8, 9):
        if all(rnd(c + d) == v for c, v in zip(cycles, vals)):
            print(f'  = poly from the MAME reset state, offset {d:+d} clocks: (b)' + (' exact' if d == 0 else '')); found = True
    qs = [q for q in range(N17) if all(rnd(q + c) == v for c, v in zip(cycles, vals))]
    if qs and not found:
        print(f'  = poly from another start state, index {qs[:5]}: (c) if the same every game start, (a) if it changes')
    if not qs and not lag:
        print('  no single poly position fits all three: reads not from one poly run (check the capture)')
    r1, r2 = vals[1], vals[2]
    print(f'  TEMP1 with INTCT bit 6 set: ${temp1_of(1, r1, r2):02X}' + ('  << DANGEROUS ($88)' if danger(r1, r2) else ''))

if __name__ == '__main__':
    if len(sys.argv) > 1 and sys.argv[1] == '--identify':
        v = [int(x, 16) for x in sys.argv[2:5]]
        cyc = tuple(int(x) for x in sys.argv[5:8]) if len(sys.argv) >= 8 else (42, 96, 221)
        identify(v, cyc)
    else:
        main()
