#!/usr/bin/env python3
"""covreport.py SRCMAP RUNDIR... : merge coverage from BZ_COVER=1 runs (bzonea/bzone only).

- never-executed decoded instructions, grouped into contiguous stretches by source routine
  (from tools/srcmap.py), with file:line
- index ranges seen at every store that can reach HITS+1 (ranges.txt), with the value that
  would hit $B9 and whether it ever occurred
- game-state counters (states.txt) summed, and the NMI-start interrupted-PC histogram
  grouped by routine
Markdown on stdout.
"""
import collections, os, sys

srcmap = {}
for l in open(sys.argv[1]):
    if l.startswith('#'): continue
    p = l.split()
    srcmap[int(p[0], 16)] = (p[1], p[2], len(p) > 3)
runs = [d for d in sys.argv[2:] if os.path.exists(os.path.join(d, 'states.txt'))]

seen = set()
states = collections.Counter()
nmiret = collections.Counter()
ranges = {}
for d in runs:
    for l in open(os.path.join(d, 'cover.txt')):
        seen.add(int(l.split()[0], 16))
    for l in open(os.path.join(d, 'states.txt')):
        l = l.strip()
        if l.startswith('nmi_start_ret'):
            k, v = l.split()[1].split('=')
            nmiret[int(k, 16)] += int(v)
        elif '=' in l and not l.startswith('covered'):
            k, v = l.split('=')
            states[k] += int(v)
    rows = open(os.path.join(d, 'ranges.txt')).read().splitlines()[1:]
    for r in rows:
        f = r.split(',')
        pc = int(f[0], 16)
        e = ranges.setdefault(pc, {'mn': f[1], 'mode': f[2], 'base': f[3], 'expr': f[4], 'danger': int(f[5], 16),
                                   'hits': 0, 'lo': None, 'hi': None, 'exact': []})
        e['hits'] += int(f[6])
        if f[7]:
            lo, hi = int(f[7], 16), int(f[8], 16)
            e['lo'] = lo if e['lo'] is None else min(e['lo'], lo)
            e['hi'] = hi if e['hi'] is None else max(e['hi'], hi)
        if f[9]:
            e['exact'].append(os.path.basename(d) + ' ' + f[9])

code = sorted(srcmap)
print(f'Runs merged: {len(runs)}. Decoded instructions: {len(code)}; executed: {len(seen & set(code))} '
      f'({100 * len(seen & set(code)) / len(code):.1f}%).\n')

print('### Never executed, by routine\n')
print('| Routine | Source | Instructions never run | Address ranges |')
print('|---|---|---|---|')
by = collections.OrderedDict()
for a in code:
    if a in seen: continue
    f, r, approx = srcmap[a]
    by.setdefault(r, []).append((a, f))
for r, items in by.items():
    spans, start, prev = [], None, None
    for a, f in items:
        i = code.index(a)
        if start is None or code[i - 1] != prev:
            if start is not None: spans.append((start, prev))
            start = a
        prev = a
    spans.append((start, prev))
    srcs = sorted({f for _, f in items}, key=lambda x: (x.split(':')[0], int(x.split(':')[1]) if x.split(':')[1].isdigit() else 0))
    src = srcs[0] if len(srcs) == 1 else f'{srcs[0]} .. {srcs[-1].split(":")[1]}'
    print(f'| {r} | {src} | {len(items)} | ' + ', '.join(f'${s:04X}' + (f'-${e:04X}' if e != s else '') for s, e in spans[:6])
          + (' ...' if len(spans) > 6 else '') + ' |')

print('\n### Game states\n')
for k in sorted(states):
    print(f'- {k}: {states[k]}')

print('\n### NMI that started a game: interrupted main-loop code\n')
grp = collections.Counter()
for a, n in nmiret.items():
    grp[srcmap.get(a, ('?', f'${a:04X}', False))[1]] += n
for r, n in grp.most_common():
    print(f'- {r}: {n}')

print('\n### Stores that can reach HITS+1 ($B9): index seen\n')
print('| PC | Routine | Store | Tracked | Needs | Seen min..max | Executions (range bp) | Needed value seen |')
print('|---|---|---|---|---|---|---|---|')
for pc in sorted(ranges):
    e = ranges[pc]
    r = srcmap.get(pc, ('?', '?', False))
    need = f"${e['danger']:02X}" if e['mode'] not in ('indy', 'indx') else '$00B9'
    seenr = 'never executed' if e['lo'] is None else (f"${e['lo']:02X}..${e['hi']:02X}" if e['mode'] not in ('indy', 'indx') else f"${e['lo']:04X}..${e['hi']:04X}")
    ex = 'yes: ' + '; '.join(e['exact'])[:80] if e['exact'] else 'no'
    print(f"| ${pc:04X} | {r[1]} | {e['mn']} {e['mode']} ${e['base']} | {e['expr'].replace('|', '/')} | {need} | {seenr} | {e['hits']} | {ex} |")
