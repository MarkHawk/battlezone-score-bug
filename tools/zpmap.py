#!/usr/bin/env python3
"""Compute the RAM layout (zero page, page 2, page 3) of BZONE.MAC's first .BSECT by counting .BLKB sizes.

Usage: zpmap.py path/to/BZONE.MAC   (raw file; CR/CRLF handled here)
"""
import re, sys

src = open(sys.argv[1], 'rb').read().decode('latin-1')
lines = src.replace('\r\n', '\n').replace('\r', '\n').split('\n')

consts = {}
def ev(expr):
    expr = expr.strip().strip('<>')
    def num(t):
        t = t.strip()
        if t in consts: return consts[t]
        if t.endswith('.'): return int(t[:-1], 10)
        return int(t, 16)          # .RADIX 16
    m = re.fullmatch(r'(\w+\.?)\s*\*\s*(\w+\.?)(?:\s*-\s*(\w+\.?))?', expr)
    if m:
        v = num(m.group(1)) * num(m.group(2))
        return v - num(m.group(3)) if m.group(3) else v
    return num(expr)

pc, active, out = 0, False, []
for n, l in enumerate(lines, 1):
    code = l.split(';')[0]
    m = re.match(r'^(\$?\$?\w+)\s*=\s*([^;]+)', code)
    if m and not code.lstrip().startswith('.'):
        try: consts[m.group(1)] = ev(m.group(2))
        except Exception: pass
    if re.match(r'^\s*\.BSECT', code):
        active = True; continue
    if not active: continue
    m = re.match(r'^\s*\.=\s*(\w+)', code)
    if m:
        pc = int(m.group(1), 16); continue
    m = re.match(r'^(?:(\$?\$?\w+):)?\s*\.BLKB\s+(.+)', code)
    if m:
        size = ev(m.group(2))
        if m.group(1): out.append((pc, size, m.group(1), n))
        pc += size
        continue
    if re.match(r'^EOZP\s*=', code):
        out.append((pc, 0, 'EOZP', n))
    if re.match(r'^\s*\.(PSECT|CSECT)', code) or pc > 0x400:
        break   # .ASECT (absolute RAM at 200/300) is part of the RAM map

for addr, size, name, n in out:
    print(f'{addr:04X}  {size:3d}  {name:8s} line {n}')
