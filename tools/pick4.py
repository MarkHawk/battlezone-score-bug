#!/usr/bin/env python3
"""pick4.py SEED: mode, ROM set and settings for one run-4 chunk (jobs 1-3), from its seed alone.
Prints "MODE SET SCRIPT|ENV=VALUE ..." (as pick3.py).

Modes:
  llstart   30  lua/startrace.lua with a lifelike POKEY (BZ_LL, MODEL-INJECTED): Start only
                on in-window NMI ticks, save-state rewinds; behaviour from the seed
  llnat     20  lua/nmi.lua with a lifelike POKEY: natural play, nmi-style Start timing,
                games.csv for side effects
  fault     25  lua/fault.lua: FAULT-INJECTED RAM faults (no pokeyvar: superseded by llstart)
  nmi       10  lua/nmi.lua, stock POKEY (games.csv: the baseline for llnat)
  gaps      10  lua/nmi.lua BZ_GAPS=1, stock POKEY; a third with the score parked (gapspoke,
                RAM POKED)
  longplay   5  lua/nmi.lua BZ_LONGPLAY=1, stock POKEY
Lifelike behaviours (REPORT 12.5), one per chunk from the seed:
  b    offset -2 clocks                        c1  start state dangerous on every start
  c5   start state dangerous on about half     d1, d3, d10  offset -3, each read 1 clock
  a    free-running poly (random phase)             late with p = 1%, 3%, 10%
ROM sets: llstart bzone/bzonea 50/50 (bzonec rewrites HITS+1 after the start, and its reads
come at other clocks); the rest bzone 45, bzonea 45, bzonec 10.
DIPs as run 3; nmi and llnat share the same DIP draw so they compare like for like.
"""
import hashlib, os, random, sys

r = random.Random(hashlib.sha256(f'run4-{int(sys.argv[1])}'.encode()).digest())
x = r.random()
mode = ('llstart' if x < 0.30 else 'llnat' if x < 0.50 else 'fault' if x < 0.75 else 'nmi' if x < 0.85
        else 'gaps' if x < 0.95 else 'longplay')
if mode == 'gaps' and r.random() < 1 / 3:
    mode = 'gapspoke'
y = r.random()
if mode == 'llstart':
    romset = 'bzone' if y < 0.5 else 'bzonea'
else:
    romset = 'bzone' if y < 0.45 else 'bzonea' if y < 0.90 else 'bzonec'
if mode == 'gapspoke' and romset == 'bzonec':
    romset = 'bzonea'
script = {'llstart': 'startrace.lua', 'fault': 'fault.lua'}.get(mode, 'nmi.lua')
z = r.random()
bonus = '15k_and_100k' if z < 0.35 else '50k_and_100k' if z < 0.70 else '25k_and_100k' if z < 0.85 else 'None'
env = [f'BZ_LIVES={r.choice("2345")}', f'BZ_BONUS={bonus}',
       f'BZ_MISSILE_AT={r.choice(["5000", "10000", "20000", "30000"])}']
dips = r.random() < 0.40
beh = r.choice(['b', 'c1', 'c5', 'd1', 'd3', 'd10', 'a'])
q = r.randrange(1 << 30)


def ll_env(b):
    if b == 'b':
        return ['BZ_LL=b', 'BZ_LL_D=-2', 'BZ_LL_BEH=b']
    if b in ('c1', 'c5'):
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import io, contextlib
        argv, sys.argv = sys.argv, [sys.argv[0]]
        with contextlib.redirect_stdout(io.StringIO()):
            import pokeymodel as m
        sys.argv = argv
        d1 = lambda s, c3: m.danger(m.rnd(s + 96), m.rnd(s + c3))
        if b == 'c1':
            states = [s for s in range(m.N17) if d1(s, 219) and d1(s, 221)]
        else:
            states = [s for s in range(m.N17) if d1(s, 219) != d1(s, 221)]
        return ['BZ_LL=c', f'BZ_LL_Q={states[q % len(states)]}', f'BZ_LL_BEH={b}']
    if b.startswith('d'):
        e = {'d1': '0.01', 'd3': '0.03', 'd10': '0.1'}[b]
        return ['BZ_LL=d', 'BZ_LL_D=-3', f'BZ_LL_E={e}', f'BZ_LL_BEH={b}']
    return ['BZ_LL=a', f'BZ_LL_Q={q % 131071}', 'BZ_LL_BEH=a']


if mode == 'llstart':
    env += ['BZ_ST_WARM=900'] + ll_env(beh)
    if dips: env.append('BZ_ST_DIPS=1')
elif mode == 'llnat':
    env += ['BZ_GAMESTATS=1'] + ll_env(beh)
elif mode == 'fault':
    model = r.choice(['random', 'bit', 'chiplo', 'chiphi', 'slow', 'nmiwin', 'vgwin', 'warmup', 'stored'])
    p = r.choice(['1e-9', '1e-8', '1e-7', '1e-6'])
    hi = r.choice(['01FF', '03FF'])
    env += [f'BZ_FAULT_MODEL={model}', f'BZ_FAULT_P={p}', 'BZ_FAULT_LO=0x0000', f'BZ_FAULT_HI=0x{hi}',
            'BZ_LONGPLAY=1', 'BZ_ATTRACT_MIN=2', 'BZ_ATTRACT_MAX=600']
elif mode in ('gaps', 'gapspoke'):
    env += ['BZ_GAPS=1', f'BZ_PARK_P={"0.5" if mode == "gapspoke" else "0"}']
elif mode == 'longplay':
    env += ['BZ_LONGPLAY=1', 'BZ_INITIALS_WRAP=1', 'BZ_ATTRACT_MIN=2', 'BZ_ATTRACT_MAX=300', 'BZ_GAMESTATS=1']
if mode == 'nmi':
    env.append('BZ_GAMESTATS=1')
if mode in ('nmi', 'llnat', 'longplay') and dips:
    env.append('BZ_RANDOM_DIPS=1')
print(f'{mode} {romset} {script}|' + ' '.join(env))
