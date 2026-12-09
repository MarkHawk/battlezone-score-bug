#!/usr/bin/env python3
"""crossings.py RUNROOT... : how many times did play carry into HITS+1 (score crossing a
multiple of 100,000), and was the score poked first?

Per chunk (a directory with summary.txt):
  - natural: neither fuzz nor gaps mode and no pokes.csv. Gaps and fuzz chunks are RAM POKED.
  - crossings: hits_writes.csv rows that change HITS+1 ($B9) from a score add (writer
    "SHRTCK carry" / "SAUCHK carry"). Chunks without hits_writes.csv are bounded by the
    best score in progress.txt / summary.txt: below 100 (thousand) means no crossing.
Read-only: safe to run on a live run root (unfinished chunks are skipped).
"""
import csv, glob, os, re, sys

def best(d):
    m = 0
    for f in ('progress.txt', 'summary.txt'):
        p = os.path.join(d, f)
        if os.path.exists(p):
            for v in re.findall(r'max(?:_score)?=(\d+)', open(p).read()):
                m = max(m, int(v))
    return m

def main(roots):
    tot = {}
    for root in roots:
        print(f'## {root}\n')
        print('| chunk | state | best (k) | HITS+1 carries | values |')
        print('|---|---|---|---|---|')
        for d in sorted(glob.glob(os.path.join(root, 'w*', 'c*/'))):
            if not os.path.exists(os.path.join(d, 'summary.txt')):
                continue
            name = os.path.basename(d.rstrip('/'))
            poked = 'fuzz' in name or 'gaps' in name or os.path.exists(os.path.join(d, 'pokes.csv'))
            state = 'RAM POKED' if poked else 'natural'
            hw = os.path.join(d, 'hits_writes.csv')
            b = best(d)
            if os.path.exists(hw):
                rows = [r for r in csv.DictReader(open(hw))
                        if r['addr'] == 'B9' and r['old'] != r['new'] and r['writer'] in ('SHRTCK carry', 'SAUCHK carry')]
                n = len(rows)
                vals = ' '.join(f"{r['old']}>{r['new']}" for r in rows[:12]) + (' ...' if n > 12 else '')
            else:
                n = 0 if b < 100 else None
                vals = 'no hits_writes.csv' + ('' if n == 0 else '; best >= 100, count unknown')
            k = (root, state)
            t = tot.setdefault(k, [0, 0, 0, 0])
            t[0] += 1; t[1] += (n or 0); t[2] = max(t[2], b); t[3] += n is None
            print(f'| {name} | {state} | {b} | {"?" if n is None else n} | {vals} |')
        print()
    print('| run | state | chunks | HITS+1 carries | best (k) |')
    print('|---|---|---|---|---|')
    for (root, state), (c, n, b, u) in sorted(tot.items()):
        print(f'| {root} | {state} | {c} | {n}{f" + unknown in {u} chunks" if u else ""} | {b} |')

if __name__ == '__main__':
    main(sys.argv[1:] or ['out/soak', 'out/run2'])
