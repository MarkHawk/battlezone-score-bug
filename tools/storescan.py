#!/usr/bin/env python3
"""storescan.py IMAGE.bin [TARGET_HEX] [--code-out FILE] [--cand-out FILE]

Find every instruction in the Battlezone program ROM that can write a given RAM byte
(default $B9 = HITS+1), using a recursive-descent code/data split.

- Opcode table: generated from MAME's unidasm (must be on PATH), so the decoding matches MAME.
- Code roots: NMI/RESET/IRQ vectors, plus RTS-dispatch tables found in code
  (LDA tbl+1,i / PHA / LDA tbl,i / PHA / RTS, either order). Their entries are followed
  while they point into ROM.
- For each write-capable instruction in code (STA/STX/STY/INC/DEC/ASL/LSR/ROL/ROR in memory
  modes), report the index that would make the effective address equal TARGET, and the
  instruction that loaded the stored register (when it is right before).

--code-out writes one decoded instruction address per line (hex); --cand-out writes the
candidate writers as CSV (pc,mnemonic,mode,operand,need) for the MAME coverage script.

IMAGE is a 32K CPU image from tools/mkimages.sh (ROM-derived: do not commit it).
"""
import os, re, subprocess, sys, tempfile

argv = sys.argv[1:]
opts = {}
for k in ('--code-out', '--cand-out'):
    if k in argv:
        i = argv.index(k); opts[k] = argv[i + 1]; del argv[i:i + 2]
img = open(argv[0], 'rb').read()
TARGET = int(argv[1], 16) if len(argv) > 1 else 0xB9
ROM_LO, ROM_HI = 0x5000, 0x8000
if os.path.basename(argv[0]).startswith('bzonec'):
    ROM_LO = 0x4800

# ---- opcode table from unidasm ------------------------------------------------
def optable():
    ops = {}
    with tempfile.TemporaryDirectory() as d:
        p = os.path.join(d, 'ops.bin')
        blob = bytearray()
        for op in range(256):
            blob += bytes([op, 0x34, 0x12, 0xEA, 0xEA, 0xEA, 0xEA, 0xEA])
        open(p, 'wb').write(blob)
        lines = subprocess.run(['unidasm', p, '-arch', 'm6502', '-basepc', '0'],
                               capture_output=True, text=True, check=True).stdout.splitlines()
    by_addr = {}
    for l in lines:
        m = re.match(r'^([0-9a-f]+): ((?:[0-9a-f]{2} )+)\s*(\S+)\s*(.*)$', l)
        if m:
            by_addr[int(m.group(1), 16)] = (len(m.group(2).split()), m.group(3), m.group(4).strip())
    for op in range(256):
        n, mn, arg = by_addr[op * 8]
        if arg in ('', 'a'): mode = 'imp'
        elif arg.startswith('#'): mode = 'imm'
        elif arg.startswith('('):
            mode = 'indx' if arg.endswith(', x)') else 'indy' if arg.endswith('), y') else 'ind'
        elif mn in ('bpl', 'bmi', 'bvc', 'bvs', 'bcc', 'bcs', 'bne', 'beq'): mode = 'rel'
        else:
            base = 'zp' if n == 2 else 'abs'
            mode = base + ('x' if arg.endswith(', x') else 'y' if arg.endswith(', y') else '')
        ops[op] = (n, mn, mode)
    return ops

OPS = optable()
WRITES = {'sta', 'stx', 'sty', 'inc', 'dec', 'asl', 'lsr', 'rol', 'ror'}
STOP = {'rts', 'rti', 'brk', 'kil', 'jmp'}

def rd16(a): return img[a] | (img[a + 1] << 8)

def decode(a):
    op = img[a]
    n, mn, mode = OPS[op]
    v = img[a + 1] if n == 2 else rd16(a + 1) if n == 3 else None
    return n, mn, mode, v

# ---- recursive descent ---------------------------------------------------------
code = {}            # addr -> (n, mn, mode, v)
tables = []
def walk(start):
    work = [start]
    while work:
        a = work.pop()
        while ROM_LO <= a < ROM_HI and a not in code:
            n, mn, mode, v = decode(a)
            code[a] = (n, mn, mode, v)
            if mn == 'kil':
                break
            if mode == 'rel':
                work.append((a + 2 + (v - 256 if v >= 128 else v)) & 0xFFFF)
            if mn == 'jsr':
                work.append(v)
            if mn == 'jmp':
                if mode == 'abs': work.append(v)
                elif mode == 'ind' and ROM_LO <= v < ROM_HI: work.append(rd16(v))
                break
            if mn in STOP:
                break
            a += n

roots = [rd16(0xFFFA & 0x7FFF), rd16(0xFFFC & 0x7FFF), rd16(0xFFFE & 0x7FFF)]
for r in roots: walk(r)

# RTS-dispatch tables: iterate until no new code appears
def find_tables():
    found = []
    addrs = sorted(code)
    for i in range(len(addrs) - 4):
        seq = [code[addrs[i + k]] for k in range(5)]
        mns = [s[1] for s in seq]
        if mns == ['lda', 'pha', 'lda', 'pha', 'rts'] and seq[0][2] in ('absx', 'absy') and seq[2][2] == seq[0][2]:
            hi_base, lo_base = seq[0][3], seq[2][3]
            if hi_base == lo_base + 1:
                found.append((addrs[i], lo_base))
    return found

# Tables whose index does not start at 0 (from the source): MOTION's pot dispatch at
# $6215 is CMP #5 / BCC / ASL / TAY, so entries 0-4 are not part of the table.
KNOWN_FIRST = {0x6214: 5}
seen_tables = set()
while True:
    new = [t for t in find_tables() if t not in seen_tables]
    if not new: break
    for at, base in new:
        seen_tables.add((at, base))
        ents, k = [], KNOWN_FIRST.get(base, 0)
        while k < 64:
            t = rd16(base + 2 * k) + 1
            if not (ROM_LO <= t < ROM_HI): break
            ents.append(t); k += 1
        tables.append((at, base, ents))
        for t in ents: walk(t)

# ---- candidate writers ----------------------------------------------------------
def prev_load(a, reg):
    """Find the closest preceding instruction in straight-line code that set reg."""
    k = a
    for _ in range(6):
        cands = [p for p in range(k - 3, k) if p in code and p + code[p][0] == k]
        if not cands: return None
        k = cands[-1]
        n, mn, mode, v = code[k]
        if reg == 'a':
            sets = mn in ('lda', 'pla', 'txa', 'tya', 'adc', 'sbc', 'and', 'ora', 'eor') or \
                   (mn in ('asl', 'lsr', 'rol', 'ror') and mode == 'imp')
        else:
            sets = mn in ('ld' + reg, 'ta' + reg, 'in' + reg, 'de' + reg, 'tsx' if reg == 'x' else '')
        if sets:
            return fmt(k)
    return None

def fmt(a):
    n, mn, mode, v = code[a]
    if mode in ('imp',): arg = ''
    elif mode == 'rel': arg = f'${(a + 2 + (v - 256 if v >= 128 else v)) & 0xFFFF:04x}'
    else:
        arg = {'imm': '#${:02x}', 'zp': '${:02x}', 'zpx': '${:02x},x', 'zpy': '${:02x},y', 'abs': '${:04x}',
               'absx': '${:04x},x', 'absy': '${:04x},y', 'indx': '(${:02x},x)', 'indy': '(${:02x}),y',
               'ind': '(${:04x})'}[mode].format(v)
    return f'{a:04X}: {mn} {arg}'.rstrip()

rows = []
for a in sorted(code):
    n, mn, mode, v = code[a]
    if mn not in WRITES or mode in ('imp', 'imm'):
        continue
    need = None
    if mode in ('zp', 'abs'):
        need = 'direct' if v == TARGET else None
    elif mode in ('zpx', 'zpy'):
        need = f"{mode[-1].upper()}=${(TARGET - v) & 0xFF:02X}"
    elif mode in ('absx', 'absy'):
        if v <= TARGET <= v + 0xFF:
            need = f"{mode[-1].upper()}=${TARGET - v:02X}"
    elif mode == 'indy':
        need = f"pointer(${v:02X})+Y = ${TARGET:04X}"
    elif mode == 'indx':
        need = f"pointer at (${v:02X}+X) = ${TARGET:04X}"
    if need:
        reg = {'sta': 'a', 'stx': 'x', 'sty': 'y'}.get(mn)
        src = prev_load(a, reg) if reg else '(read-modify-write)'
        rows.append((a, fmt(a), need, src or '', mn, mode, v))

print(f"# target ${TARGET:04X}; code bytes decoded: {sum(c[0] for c in code.values())} in {len(code)} instructions")
print(f"# RTS-dispatch tables: " + "; ".join(f"{at:04X}->tbl ${b:04X} ({len(e)} entries)" for at, b, e in tables))
for a, ins, need, src, *_ in rows:
    print(f"{ins:22s} needs {need:28s} value from: {src}")
if '--code-out' in opts:
    with open(opts['--code-out'], 'w') as f:
        for a in sorted(code): f.write(f"{a:04X} {code[a][0]}\n")
if '--cand-out' in opts:
    with open(opts['--cand-out'], 'w') as f:
        for a, ins, need, src, mn, mode, v in rows:
            f.write(f"{a:04X},{mn},{mode},{v:X},{need}\n")
