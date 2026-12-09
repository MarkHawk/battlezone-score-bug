#!/usr/bin/env python3
"""writeset.py IMAGE.dis START_HEX [STOP_HEX ...] [--src IMAGE.src]

List every RAM write reachable from START (following branches and JSRs, stopping at RTI,
at RTS of the top level, and at any STOP address), with the subroutine it is in.
Indexed/indirect writes are listed with their base. Used for the NMI game-start path:
  writeset.py ext/derived/bzonea.dis 5643 5697   (start accepted .. 40$)
"""
import re, sys
from collections import defaultdict

LINE = re.compile(r'^([0-9a-f]{4}): ((?:[0-9a-f]{2} )+)\s*(\S+)\s*(.*)$')
args = sys.argv[1:]
src = {}
if '--src' in args:
    i = args.index('--src')
    for l in open(args[i + 1]):
        if l.startswith('#'): continue
        p = l.split()
        src[int(p[0], 16)] = (p[1], p[2])
    del args[i:i + 2]
dis = {}
for l in open(args[0]):
    m = LINE.match(l)
    if m:
        dis[int(m.group(1), 16)] = (len(m.group(2).split()), m.group(3), m.group(4).strip())
start = int(args[1], 16)
stops = {int(a, 16) for a in args[2:]}
WR = {'sta', 'stx', 'sty', 'inc', 'dec', 'asl', 'lsr', 'rol', 'ror'}
BR = {'bpl', 'bmi', 'bvc', 'bvs', 'bcc', 'bcs', 'bne', 'beq'}

writes = defaultdict(set)   # operand text -> {(pc, routine)}
seen = set()
calls = set()
def walk(a, depth):
    work = [a]
    while work:
        a = work.pop()
        while a in dis and a not in seen and a not in stops:
            seen.add(a)
            n, mn, arg = dis[a]
            rout = src.get(a, ('?', '?'))[1]
            if mn in WR and arg and not arg.startswith('#') and arg != 'a':
                v = re.search(r'\$([0-9a-f]+)', arg)
                if v and int(v.group(1), 16) < 0x1800:   # RAM (I/O and VG RAM listed separately below)
                    writes[arg].add((a, rout))
                elif v:
                    writes['io/vg ' + arg].add((a, rout))
            if mn in BR:
                t = int(re.search(r'\$([0-9a-f]+)', arg).group(1), 16)
                work.append(t)
            if mn == 'jsr':
                t = int(re.search(r'\$([0-9a-f]+)', arg).group(1), 16)
                calls.add((t, src.get(t, ('?', '?'))[1]))
                walk(t, depth + 1)
            if mn == 'jmp':
                if arg.startswith('('): break
                a = int(re.search(r'\$([0-9a-f]+)', arg).group(1), 16)
                continue
            if mn in ('rts', 'rti', 'brk'):
                break
            a += n
walk(start, 0)
print(f'# from ${start:04X}: {len(seen)} instructions, calls: ' +
      ', '.join(f'{r}(${t:04X})' for t, r in sorted(calls)))
for op in sorted(writes, key=lambda o: (o.startswith('io'), o)):
    w = sorted(writes[op])
    print(f'{op:16s} ' + ', '.join(f'${pc:04X} {r}' for pc, r in w))
