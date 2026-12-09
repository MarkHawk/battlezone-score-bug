#!/usr/bin/env python3
"""srcmap.py IMAGE.code IMAGE.dis > srcmap.txt

Map each decoded ROM instruction of bzonea/bzone to a source file, line and routine
(the last global label before it), by aligning the source's 6502 mnemonic stream with
the disassembly's (difflib, matching blocks of 3 or more). Unmatched instructions inherit
the routine of the nearest matched instruction before them and are marked '~'.

Source order follows BZONE.MAP: BZONE (with TC65 = COIN65 included at line 1237),
BZSOUN, VGUT, BZSTST (with MBDIAG at line 380).
Output: ADDR FILE:LINE ROUTINE [~]
"""
import difflib, os, re, sys

SRC = os.path.join(os.path.dirname(__file__), '..', 'ext', 'norm')
OPS = set('adc and asl bcc bcs beq bit bmi bne bpl brk bvc bvs clc cld cli clv cmp cpx cpy dec dex dey '
          'eor inc inx iny jmp jsr lda ldx ldy lsr nop ora pha php pla plp rol ror rti rts sbc sec sed '
          'sei sta stx sty tax tay tsx txa txs tya'.split())

def read(name):
    return open(os.path.join(SRC, name), errors='replace').read().replace('\r\n', '\n').replace('\r', '\n').split('\n')

def tokens(name, include_at=None, out=None, routine=['?']):
    out = [] if out is None else out
    lines = read(name)
    for i, l in enumerate(lines, 1):
        if include_at and i in include_at:
            tokens(include_at[i], None, out, routine)
            continue
        code = l.split(';', 1)[0]
        m = re.match(r'^([A-Z.$][A-Z0-9.$]*):', code)
        if m and not m.group(1)[0].isdigit():
            routine[0] = m.group(1)
            code = code[m.end():]
        else:
            code = re.sub(r'^\s*\d+\$:', '', code)
        w = code.split()
        if w and w[0].lower() in OPS:
            out.append((w[0].lower(), name, i, routine[0]))
    return out

def main():
    code = [int(l.split()[0], 16) for l in open(sys.argv[1])]
    dis = {}
    for l in open(sys.argv[2]):
        m = re.match(r'^([0-9a-f]{4}): (?:[0-9a-f]{2} )+\s*(\S+)', l)
        if m: dis[int(m.group(1), 16)] = m.group(2)
    stream = [(a, dis.get(a, '?')) for a in code]
    src = tokens('BZONE.MAC', {1237: 'COIN65.MAC'})
    src += tokens('BZSOUN.MAC') + tokens('VGUT.MAC') + tokens('BZSTST.MAC', {380: 'MBDIAG.MAC'})
    sm = difflib.SequenceMatcher(None, [s[0] for s in src], [d[1] for d in stream], autojunk=False)
    where = {}
    for i, j, n in sm.get_matching_blocks():
        if n >= 3:
            for k in range(n):
                where[stream[j + k][0]] = src[i + k]
    # global code symbols from the link map anchor unmatched stretches (e.g. COIN65's
    # conditional assembly, which the token stream cannot follow)
    syms = {}
    for l in read('BZONE.MAP'):
        for n, v in re.findall(r'(\S+)\s+([0-9A-F]{4})', l):
            if 0x5000 <= int(v, 16) < 0x8000: syms[int(v, 16)] = n
    last, last_a = ('?', '?', 0, '?'), -1
    for a, mn in stream:
        if a in where:
            s = where[a]; last, last_a = s, a
            print(f'{a:04X} {s[1]}:{s[2]} {s[3]}')
        else:
            anchor = max((x for x in syms if last_a < x <= a), default=None)
            if anchor is not None:
                last, last_a = ('?', 'MAP', anchor, syms[anchor]), anchor
                print(f'{a:04X} MAP:{anchor:04X} {syms[anchor]} ~')
            else:
                print(f'{a:04X} {last[1]}:{last[2]} {last[3]} ~')
    print(f'# matched {len(where)} of {len(stream)}', file=sys.stderr)

if __name__ == '__main__':
    main()
