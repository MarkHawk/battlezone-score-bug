#!/usr/bin/env python3
"""pick2.py SEED: the mode, ROM set and DIP switches for one run-2 chunk, from its seed alone.
Prints "MODE SET SCRIPT|ENV=VALUE ..." (values use '_' for spaces; lua reads them back).
Weights: nmi 50, longplay 30, gaps 15, fuzz 5. ROM sets: bzone, bzonea, bzonec equally for
nmi and longplay; gaps and fuzz poke bzonea/bzone addresses, so they use those two only.
DIPs: lives 2-5; bonus 15k/100k and 50k/100k (both seen on field photos) 35% each, 25k/100k
and none 15% each; missile at 5000/10000/20000/30000 equally.
"""
import hashlib, random, sys

# seeded through SHA-256: Random(int) gave identical picks for seeds 1000 apart
r = random.Random(hashlib.sha256(f'run2-{int(sys.argv[1])}'.encode()).digest())
x = r.random()
mode = 'nmi' if x < 0.50 else 'longplay' if x < 0.80 else 'gaps' if x < 0.95 else 'fuzz'
romset = r.choice(['bzone', 'bzonea', 'bzonec'] if mode in ('nmi', 'longplay') else ['bzone', 'bzonea'])
script = {'nmi': 'nmi.lua', 'longplay': 'nmi.lua', 'gaps': 'nmi.lua', 'fuzz': 'fuzz.lua'}[mode]
y = r.random()
bonus = '15k_and_100k' if y < 0.35 else '50k_and_100k' if y < 0.70 else '25k_and_100k' if y < 0.85 else 'None'
env = [f'BZ_LIVES={r.choice("2345")}', f'BZ_BONUS={bonus}',
       f'BZ_MISSILE_AT={r.choice(["5000", "10000", "20000", "30000"])}']
if mode == 'longplay':
    env.append('BZ_LONGPLAY=1')
if mode == 'gaps':
    env.append('BZ_GAPS=1')
print(f'{mode} {romset} {script}|' + ' '.join(env))
