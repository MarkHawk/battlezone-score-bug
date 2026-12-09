#!/usr/bin/env python3
"""pick3.py SEED: mode, ROM set and settings for one run-3 chunk (jobs 1-3), from its seed alone.
Prints "MODE SET SCRIPT|ENV=VALUE ..." ('_' for spaces in values; lua reads them back).

Modes (weights from the run-3 plan):
  startrace 20  lua/startrace.lua: Start pressed on every NMI tick that interrupts a TEMP1
                window (REPORT 12); inputs only, rewinds by save state
  fault     45  lua/fault.lua: FAULT-INJECTED RAM read faults, symptom census; never a
                reproduction, never stops the run. Model pokeyvar (g) runs lua/startrace.lua
                with BZ_PV=1: ROBCHK's two RANDOM reads replaced (REPORT 12.4)
  gaps      15  lua/nmi.lua BZ_GAPS=1: two thirds inputs only (no score parking: single-tread
                stick combinations, Language/Coinage/Bonus Coins DIPs), one third with the
                score parked high (RAM POKED, mode name gapspoke)
  nmi       10  lua/nmi.lua: coins and Start at random sub-frame times
  longplay  10  lua/nmi.lua BZ_LONGPLAY=1: natural play, initials entered with letter
                changes that wrap (BZ_INITIALS_WRAP=1), long attract periods (attract logo)
ROM sets: bzone 45%, bzonea 45%, bzonec 10% (gapspoke pokes bzone/bzonea addresses only).
DIPs: lives 2-5; bonus 15k/100k, 50k/100k 35% each, 25k/100k and none 15% each; missile at
5000/10000/20000/30000; Language/Coinage/Bonus Coins random in 40% of the other chunks.
Fault: model x rate x range from the seed: models random, bit, chiplo, chiphi, slow, nmiwin,
vgwin, warmup, stored; p 1e-9..1e-6 (stored: per-hour cell flips); range zero page + stack
($0000-$01FF) or all RAM ($0000-$03FF).
"""
import hashlib, random, sys

r = random.Random(hashlib.sha256(f'run3-{int(sys.argv[1])}'.encode()).digest())
x = r.random()
mode = ('startrace' if x < 0.20 else 'fault' if x < 0.65 else 'gaps' if x < 0.80
        else 'nmi' if x < 0.90 else 'longplay')
if mode == 'gaps' and r.random() < 1 / 3:
    mode = 'gapspoke'
y = r.random()
romset = 'bzone' if y < 0.45 else 'bzonea' if y < 0.90 else 'bzonec'
if mode == 'gapspoke' and romset == 'bzonec':
    romset = 'bzonea'
script = {'startrace': 'startrace.lua', 'fault': 'fault.lua'}.get(mode, 'nmi.lua')
z = r.random()
bonus = '15k_and_100k' if z < 0.35 else '50k_and_100k' if z < 0.70 else '25k_and_100k' if z < 0.85 else 'None'
env = [f'BZ_LIVES={r.choice("2345")}', f'BZ_BONUS={bonus}',
       f'BZ_MISSILE_AT={r.choice(["5000", "10000", "20000", "30000"])}']
dips = r.random() < 0.40
if mode == 'startrace':
    env.append('BZ_ST_WARM=900')
    if dips: env.append('BZ_ST_DIPS=1')
elif mode == 'fault':
    model = r.choice(['random', 'bit', 'chiplo', 'chiphi', 'slow', 'nmiwin', 'vgwin', 'warmup', 'stored', 'pokeyvar'])
    p = r.choice(['1e-9', '1e-8', '1e-7', '1e-6'])
    hi = r.choice(['01FF', '03FF'])
    if model == 'pokeyvar':
        script = 'startrace.lua'
        env += ['BZ_FAULT_MODEL=pokeyvar', 'BZ_FAULT_P=-', 'BZ_FAULT_HI=-', 'BZ_PV=1', 'BZ_ST_WARM=900']
    else:
        env += [f'BZ_FAULT_MODEL={model}', f'BZ_FAULT_P={p}', 'BZ_FAULT_LO=0x0000', f'BZ_FAULT_HI=0x{hi}',
                'BZ_LONGPLAY=1', 'BZ_ATTRACT_MIN=2', 'BZ_ATTRACT_MAX=600']
elif mode in ('gaps', 'gapspoke'):
    env += ['BZ_GAPS=1', f'BZ_PARK_P={"0.5" if mode == "gapspoke" else "0"}']
elif mode == 'longplay':
    env += ['BZ_LONGPLAY=1', 'BZ_INITIALS_WRAP=1', 'BZ_ATTRACT_MIN=2', 'BZ_ATTRACT_MAX=300']
if mode in ('nmi', 'longplay') and dips:
    env.append('BZ_RANDOM_DIPS=1')
print(f'{mode} {romset} {script}|' + ' '.join(env))
