"""RAM symbol table of bzone/bzonea from BZONE.MAC: walks the .BLKB/.BLKW layout
(zero page from 0, then .=200 and .=300) and prints ADDR NAME SIZE."""
import re, sys
src = open(sys.argv[1] if len(sys.argv) > 1 else 'ext/norm/BZONE.MAC', errors='replace').read().splitlines()
eq = {}
for ln in src:                                   # NAME =value (hex, RADIX 16), e.g. NPTS
    m = re.match(r'^([A-Z$.0-9]+)\s*=\s*([0-9A-F]+)(\.?)\s*(;|$)', ln)
    if m: eq[m.group(1)] = int(m.group(2), 10 if m.group(3) else 16)
def val(e):
    e = e.strip().strip('<>')
    try: return eval(re.sub(r'[A-Z$.][A-Z0-9$.]*', lambda m: str(eq.get(m.group(0), 0)), re.sub(r'\b([0-9]+)\.|\b([0-9A-F]+)\b', lambda m: str(int(m.group(1))) if m.group(1) else str(int(m.group(2), 16)), e)))
    except Exception: return 1
loc, started = 0, False
for ln in src:
    m = re.match(r'^\s*\.=\s*([0-9A-F]+)\s*$', ln)
    if m and int(m.group(1), 16) < 0x400: loc = int(m.group(1), 16); started = True; continue
    if m: break
    m = re.match(r'^([A-Z$.0-9]+):?\s*\.BLK([BW])\s+(.+?)\s*(;.*)?$', ln) or re.match(r'^()\s*\.BLK([BW])\s+(.+?)\s*(;.*)?$', ln)
    if m:
        n = val(m.group(3)) * (2 if m.group(2) == 'W' else 1)
        if m.group(1): print('%04X %-8s %d %s' % (loc, m.group(1), n, (m.group(4) or '').lstrip('; ')))
        loc += n
