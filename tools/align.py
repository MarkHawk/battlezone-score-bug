#!/usr/bin/env python3
"""align.py A.dis B.dis [--ram] [--pcs HEX,HEX,...]

Align two unidasm listings of related Battlezone builds (e.g. bzonea vs bzonec) by
instruction stream (difflib on mnemonic+addressing-mode tokens), then report:
  --pcs   for each given A address, the matching B address (or '-' if in a changed block)
  --ram   operand map: A zero-page/RAM operand -> B operand, from aligned instruction pairs
          whose operands differ (votes; the most common pairing wins)
Listings are ROM-derived (ext/derived, gitignored); this script only reads them.
"""
import difflib, re, sys
from collections import Counter, defaultdict

LINE = re.compile(r'^([0-9a-f]{4}): ((?:[0-9a-f]{2} )+)\s*(\S+)\s*(.*)$')

def load(p):
    out = []
    for l in open(p):
        m = LINE.match(l.rstrip('\n'))
        if not m: continue
        a, mn, arg = int(m.group(1), 16), m.group(3), m.group(4).strip()
        # token: mnemonic + operand shape; keep immediates and ROM targets out of the shape
        shape = re.sub(r'\$[0-9a-f]+', 'N', arg)
        out.append((a, mn, arg, f'{mn} {shape}'))
    return out

def operand(arg):
    m = re.search(r'\$([0-9a-f]+)', arg)
    return int(m.group(1), 16) if m else None

def align(A, B):
    sm = difflib.SequenceMatcher(None, [x[3] for x in A], [x[3] for x in B], autojunk=False)
    pairs = []
    for i, j, n in sm.get_matching_blocks():
        if n >= 4:  # ignore tiny coincidental matches
            pairs += [(A[i + k], B[j + k]) for k in range(n)]
    return pairs

def main():
    A, B = load(sys.argv[1]), load(sys.argv[2])
    pairs = align(A, B)
    pcmap = {a[0]: b[0] for a, b in pairs}
    args = sys.argv[3:]
    if '--pcs' in args:
        for h in args[args.index('--pcs') + 1].split(','):
            a = int(h, 16)
            print(f'{a:04X} -> ' + (f'{pcmap[a]:04X}' if a in pcmap else '-'))
    if '--ram' in args:
        votes = defaultdict(Counter)
        for a, b in pairs:
            oa, ob = operand(a[2]), operand(b[2])
            if oa is None or ob is None or a[2].startswith('#'): continue
            if oa < 0x0400 and ob < 0x0400:   # RAM only (zero page and pages 1-3)
                votes[oa][ob] += 1
        for oa in sorted(votes):
            ob, n = votes[oa].most_common(1)[0]
            tot = sum(votes[oa].values())
            mark = '' if ob == oa else '  *moved'
            print(f'${oa:03X} -> ${ob:03X}  ({n}/{tot}){mark}')
    print(f'# aligned {len(pairs)} of {len(A)} / {len(B)} instructions', file=sys.stderr)

if __name__ == '__main__':
    main()
