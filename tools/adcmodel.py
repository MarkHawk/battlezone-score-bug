#!/usr/bin/env python3
"""adcmodel.py : NMOS 6502 decimal-mode ADC, and what the score add writes to HITS+1 if its
read of HITS+1 returns a wrong byte G.

The score add (bzonea $6016-$601B SHRTCK, $612C-$6131 saucer path) is
    LDA HITS+1 / ADC #0 / CLD / STA HITS+1     (decimal flag set, carry = carry out of HITS)
so HITS+1 := adc_d(G, 0, C).

Two independent formulations of the NMOS decimal ADC (accumulator result and carry) are
implemented and checked against each other for every A, B and carry-in:
  clark()  Bruce Clark, "Decimal Mode" (6502.org tutorial), NMOS sequence 1 (1a-1g)
  mame()   the arithmetic of MAME's m6502_device::do_adc_d (src/devices/cpu/m6502/m6502.cpp)
Only the accumulator and carry are modelled; N, V and Z are irrelevant here because the
next instructions are CLD and STA.

Output (markdown on stdout):
  - agreement check, whether adc_d(G, 0, C) is valid BCD for every G and C
  - the full 16x16 table for C=0 and C=1
  - for each reported HITS+1 value, the input bytes G that produce it, annotated
"""
import sys

def clark(a, b, c):
    al = (a & 0x0F) + (b & 0x0F) + c                  # 1a
    if al >= 0x0A:                                    # 1b
        al = ((al + 0x06) & 0x0F) + 0x10
    s = (a & 0xF0) + (b & 0xF0) + al                  # 1c, 1d
    if s >= 0xA0:                                     # 1e
        s += 0x60
    return s & 0xFF, 1 if s >= 0x100 else 0           # 1f, 1g

def mame(a, b, c):
    al = (a & 15) + (b & 15) + c
    if al > 9:
        al += 6
    ah = (a >> 4) + (b >> 4) + (1 if al > 15 else 0)
    if ah > 9:
        ah += 6
    return ((ah << 4) | (al & 15)) & 0xFF, 1 if ah > 15 else 0

def bcd(v):
    return (v >> 4) <= 9 and (v & 15) <= 9

for a in range(256):
    for b in range(256):
        for c in (0, 1):
            assert clark(a, b, c) == mame(a, b, c), (a, b, c)

out = {c: [clark(g, 0, c)[0] for g in range(256)] for c in (0, 1)}
bad = [(g, c) for c in (0, 1) for g in range(256) if not bcd(out[c][g])]

# Reported HITS+1 values (REPORT.md section 6, rough transcription). 01 and 04 may be genuine.
REPORTED = [0x96, 0x52, 0x62, 0x45, 0x35, 0x12, 0x10, 0x70, 0x31, 0x04, 0x01, 0x84, 0x55,
            0x17, 0x44, 0x23, 0x21]

# Bytes with a meaning near the read. Annotation only; no claim that any is the cause.
NOTE = {}
def note(v, s):
    NOTE.setdefault(v, []).append(s)
# the score-add code itself (bzonea; same bytes in bzone and, moved, in bzonec)
for addr, byts, txt in [(0x6012, (0x75, 0xB8), 'ADC $B8,X'), (0x6014, (0x95, 0xB8), 'STA $B8,X'),
                        (0x6016, (0xB5, 0xB9), 'LDA $B9,X'), (0x6018, (0x69, 0x00), 'ADC #0'),
                        (0x601A, (0xD8,), 'CLD'), (0x601B, (0x95, 0xB9), 'STA $B9,X'),
                        (0x6128, (0x65, 0xB8), 'ADC $B8'), (0x612A, (0x85, 0xB8), 'STA $B8'),
                        (0x612C, (0xA5, 0xB9), 'LDA $B9'), (0x6131, (0x85, 0xB9), 'STA $B9')]:
    for i, v in enumerate(byts):
        note(v, f'{"opcode" if i == 0 else "operand"} of {txt} at ${addr + i:04X}')
note(0xF8, 'SED opcode ($6011, $6127)')
note(0x18, 'CLC opcode ($6010, $6126)')
note(0xB9, 'last byte driven on the bus before LDA $B9 reads HITS+1 (its operand): the open-bus value')
# high bytes of addresses (BZONE.MAC / BZSADG.MAC equates)
for v, s in [(0x00, 'page of HITS+1 (zero page)'), (0x08, 'HALT/IN0 $0800'), (0x0A, 'OPTION DIP $0A00'),
             (0x0C, 'OPTON2 DIP $0C00'), (0x10, 'EMCNT/output latch $1000'), (0x12, 'GOADD $1200'),
             (0x14, 'WTCHDG $1400'), (0x16, 'VSTOP $1600'),
             (0x18, 'MSTAT $1800, MOUTLO $1810, MOUTHI $1818, POKEY $1820, SOUND $1840, MBOXIN $1860'),
             (0x20, 'VECRAM $2000 (vector RAM $20-$2F)'), (0x30, 'VGROM $3000 (vector ROM $30-$3F)'),
             (0x50, 'program ROM $5000'), (0x60, 'page of the SHRTCK add ($6016)'), (0x61, 'page of the saucer add ($612C)')]:
    note(v, 'high byte: ' + s)
for v in range(0x21, 0x30):
    note(v, 'high byte: vector RAM page')
for v in range(0x31, 0x40):
    note(v, 'high byte: vector ROM page')
for v in range(0x51, 0x80):
    if v not in (0x60, 0x61):
        note(v, 'high byte: program ROM page')
# one address-line error on the zero-page read ($B9 with one bit flipped): what is read instead
for v, s in [(0xB8, 'HITS'), (0xBB, 'HITS+3'), (0xBD, 'SXPCNT'), (0xB1, 'SINCX+1'), (0xA9, 'SHELLX+1'),
             (0x99, 'PNTTBL+92'), (0xF9, '(zero page $F9)'), (0x39, 'SYNC')]:
    pass  # these name the byte that would be read, not the byte's value; reported separately

def h(v):
    return f'${v:02X}'

def main():
    print(f'NMOS decimal ADC: Clark and MAME formulations agree for all 131,072 (A, B, carry) inputs.\n')
    print(f'adc_d(G, 0, C) is valid BCD for {512 - len(bad)} of 512 (G, C) pairs.'
          + (' Exceptions: ' + ', '.join(f'{h(g)} C={c} -> {h(out[c][g])}' for g, c in bad) if bad else ' No exceptions.') + '\n')
    for c in (0, 1):
        print(f'### HITS+1 written for each read value G, carry-in {c}\n')
        print('| G | ' + ' | '.join(f'x{l:X}' for l in range(16)) + ' |')
        print('|---|' + '---|' * 16)
        for hi in range(16):
            print(f'| {hi:X}x | ' + ' | '.join(f'{out[c][hi * 16 + l]:02X}' for l in range(16)) + ' |')
        print()
    print('### Reported values and the read values that produce them\n')
    print('| Reported HITS+1 | G with carry 0 | G with carry 1 |')
    print('|---|---|---|')
    for t in REPORTED:
        g0 = [g for g in range(256) if out[0][g] == t]
        g1 = [g for g in range(256) if out[1][g] == t]
        print(f'| {h(t)} | {", ".join(map(h, g0))} | {", ".join(map(h, g1)) or "none"} |')
    print('\n### Annotated preimages\n')
    for t in REPORTED:
        for c in (0, 1):
            for g in range(256):
                if out[c][g] == t and g in NOTE:
                    print(f'- {h(t)} <- G={h(g)}, C={c}: ' + '; '.join(NOTE[g]))
    print('\n### Values the annotated bytes would produce\n')
    for g in sorted(NOTE):
        if any(s.startswith(('opcode', 'operand', 'last byte', 'SED', 'CLC')) for s in NOTE[g]):
            print(f'- G={h(g)}: C=0 -> {h(out[0][g])}, C=1 -> {h(out[1][g])} ({"; ".join(NOTE[g])})')


if __name__ == '__main__':
    main()
