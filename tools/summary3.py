#!/usr/bin/env python3
"""summary3.py RUNROOT: write RUNROOT/SUMMARY.md for run 3 and append one row to RUNS.md.
Read-only on the chunks. Sections: totals and mix; hits (confirmed, poked, long-session
flags); startrace (trials, TEMP1 values, stray stores); the fault symptom census per model,
rate and range (FAULT-INJECTED: never a reproduction); natural 100,000 crossings; job 0.
"""
import collections, glob, gzip, os, re, subprocess, sys, time

root = os.path.abspath(sys.argv[1])
here = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
name = os.environ.get('BZ_RUN_NAME') or os.path.basename(root)

def kv(path):
    d = {}
    try:
        for ln in open(path):
            for m in re.finditer(r'(\w+)=([^\s]+)', ln):
                d.setdefault(m.group(1), m.group(2))
    except OSError:
        pass
    return d

def num(x, default=0.0):
    try: return float(x)
    except (TypeError, ValueError): return default

chunks = []
for meta in sorted(glob.glob(f'{root}/w*/c*[0-9].env.meta')):
    d = meta[:-len('.env.meta')]
    m = kv(meta)
    env = dict(ln.strip().split('=', 1) for ln in open(d + '.env') if '=' in ln)
    s = kv(d + '/summary.txt')
    chunks.append({'dir': d, 'mode': m.get('MODE'), 'set': m.get('SET'), 'seed': m.get('SEED'), 'env': env, 'sum': s,
                   'emu': num(s.get('emu_seconds')), 'games': int(num(s.get('games'))), 'flags': int(num(s.get('flags')))})
long_dir = f'{root}/w0/long'
lsum = kv(long_dir + '/summary.txt')
t0, t1 = (open(f'{root}/WINDOW').read().split() + ['0', '0'])[:2]
state = open(f'{root}/STATE').read().strip() if os.path.exists(f'{root}/STATE') else '?'
commit = subprocess.run(['git', '-C', here, 'rev-parse', '--short', 'HEAD'], capture_output=True, text=True).stdout.strip()

emu_h = sum(c['emu'] for c in chunks) / 3600 + num(lsum.get('emu_seconds')) / 3600
games = sum(c['games'] for c in chunks) + int(num(lsum.get('games')))
flags = sum(c['flags'] for c in chunks) + int(num(lsum.get('flags')))
mix = collections.Counter(f"{c['mode']}-{c['set']}" for c in chunks)
by_mode = collections.defaultdict(lambda: [0, 0.0, 0])
for c in chunks:
    b = by_mode[c['mode']]; b[0] += 1; b[1] += c['emu'] / 3600; b[2] += c['games']

out = []
w = out.append
w(f'# {name}: summary\n')
w(f"- Window: {time.strftime('%Y-%m-%d %H:%M', time.localtime(int(t0)))} to {time.strftime('%Y-%m-%d %H:%M')} "
  f"(planned end {time.strftime('%Y-%m-%d %H:%M', time.localtime(int(t1)))}); state: {state}")
w(f'- MAME 0.285, commit {commit}. Emulated time {emu_h:.1f} h (job 0 {num(lsum.get("emu_seconds"))/3600:.1f} h), '
  f'{len(chunks)} chunks plus job 0; games {games}; flags {flags} (all modes, fault-injected included)')
w('')
w('| Mode | Chunks | Emulated h | Games | Note |')
w('|---|---|---|---|---|')
notes = {'startrace': 'inputs only (Start presses, save-state rewinds)', 'fault': 'FAULT-INJECTED',
         'gaps': 'inputs only', 'gapspoke': 'RAM POKED (score parked)', 'nmi': 'inputs only', 'longplay': 'inputs only'}
for mode, (n, h, g) in sorted(by_mode.items()):
    w(f'| {mode} | {n} | {h:.1f} | {g} | {notes.get(mode, "")} |')
w(f'| long (job 0) | 1 | {num(lsum.get("emu_seconds"))/3600:.1f} | {int(num(lsum.get("games")))} | inputs only, one MAME process |')
w('')
w('Chunks by mode and ROM set: ' + ', '.join(f'{k} {v}' for k, v in sorted(mix.items())))
w('')
w('## Hits\n')
for f, label in (('CONFIRMED', 'Confirmed (inputs only, replayed)'), ('POKED_HITS.txt', 'RAM-poked chunks (not reproductions)'),
                 ('LONG_FLAGS.txt', 'Job 0 long session (not confirmed inside the run)')):
    p = f'{root}/{f}'
    w(f'**{label}:** ' + ('see below' if os.path.exists(p) else 'none'))
    if os.path.exists(p):
        w('```'); w(open(p).read().strip()); w('```')
    w('')

# startrace
st = [c for c in chunks if c['mode'] == 'startrace']
hist, strays = collections.Counter(), collections.Counter()
tot = collections.Counter()
for c in st:
    for k in ('trials', 'trials_started', 'trials_in_window', 'frames_scanned', 'load_not_seen'):
        tot[k] += int(num(c['sum'].get(k)))
    try:
        for ln in open(c['dir'] + '/summary.txt'):
            if ln.startswith('temp1_hist='):
                for kvp in ln.split('=', 1)[1].split():
                    a, b = kvp.split(':'); hist[a] += int(b)
            m = re.match(r'stray_x_([0-9A-F]{2})=(\d+)', ln)
            if m: strays[m.group(1)] += int(m.group(2))
    except OSError:
        pass
w('## startrace (REPORT 12)\n')
w(f"{len(st)} chunks, {tot['frames_scanned']} attract frames scanned, {tot['trials']} Start presses on window ticks "
  f"({tot['trials_started']} started a game), load errors {tot['load_not_seen']}.")
w('')
w('TEMP1 after the start NMI (count): ' + ', '.join(f'${k} {v}' for k, v in hist.most_common()))
w('')
w('Stray motion stores by X (count of stores): ' + ', '.join(f'${k} {v}' for k, v in strays.most_common()))
w('')
w(f"X=$88 (TPOSY store on HITS+1): {strays.get('88', 0)} stores; TEMP1=$88: {hist.get('88', 0)}.")
w('')

# fault census
w('## Fault symptom census (FAULT-INJECTED, never a software reproduction)\n')
SYM = ['reset', 'stall', 'logic', 'lowbyte', 'topbyte', 'topclean', 'hex', 'table',
       'stored_hits', 'stored_hits_hex', 'stored_table', 'stored_table_hex']
cen = collections.defaultdict(lambda: collections.Counter())
for c in chunks:
    if c['mode'] != 'fault' or c['env'].get('BZ_FAULT_MODEL') == 'pokeyvar': continue
    k = (c['env'].get('BZ_FAULT_MODEL'), c['env'].get('BZ_FAULT_P'), c['env'].get('BZ_FAULT_HI'))
    cs = kv(c['dir'] + '/census.txt')
    cen[k]['chunks'] += 1
    cen[k]['emu_s'] += num(cs.get('emu_seconds'), c['emu'])
    cen[k]['games'] += c['games']
    cen[k]['faults'] += int(num(cs.get('faults')))
    for s in SYM: cen[k][s] += int(num(cs.get(s)))
w('Counts per emulated hour (raw count in brackets). Range 01FF = zero page and stack, 03FF = all work RAM.')
w('')
w('| Model | p | Range | Chunks | Emu h | Games | ' + ' | '.join(SYM) + ' |')
w('|' + '---|' * (6 + len(SYM)))
for (model, p, hi), cc in sorted(cen.items(), key=lambda x: (x[0][0] or '', num(x[0][1]), x[0][2] or '')):
    h = cc['emu_s'] / 3600 or 1e-9
    cells = [f"{cc[s]/h:.2f} ({cc[s]})" if cc[s] else '0' for s in SYM]
    w(f"| {model} | {p} | {hi} | {cc['chunks']} | {h:.1f} | {cc['games']} | " + ' | '.join(cells) + ' |')
w('')
nkits = open(f'{root}/FAULT_KITS.txt').read().count('\n') if os.path.exists(f'{root}/FAULT_KITS.txt') else 0
w('topclean = wrong top byte with a legal low-byte add, valid BCD, game carried on: the symptom that matches the '
  'field reports. Kits kept: ' + (f'{nkits} (FAULT_KITS.txt)' if nkits else 'none'))
w('')

# fault model (g): POKEY variance (startrace with ROBCHK's RANDOM reads replaced)
pv = collections.Counter(); pvh = collections.Counter(); pvc = 0
for c in chunks:
    if c['mode'] != 'fault' or c['env'].get('BZ_FAULT_MODEL') != 'pokeyvar': continue
    pvc += 1
    for k, v in kv(c['dir'] + '/census.txt').items():
        if k.startswith('pv_'): pv[k] += int(num(v))
    if os.path.exists(c['dir'] + '/pv_hits.csv'):
        for ln in open(c['dir'] + '/pv_hits.csv'):
            f = ln.strip().split(',')
            if len(f) >= 9 and f[4] == 'B9': pvh[(f[5], f[6], f[8])] += 1
w('## Fault model (g): POKEY variance (FAULT-INJECTED, REPORT 12.4)\n')
w(f"{pvc} chunks; window starts with INTCT bit 6 set: {pv['pv_trials']}; TEMP1=$88 {pv['pv_x88']}, $8D {pv['pv_x8d']}; "
  f"stores to HITS+1 {pv['pv_b9_store']} ({pv['pv_b9_bcd']} BCD, {pv['pv_b9_hex']} hex); HITS+1 non-zero three frames "
  f"into the game {pv['pv_b9_final']} ({pv['pv_b9_final_bcd']} BCD, {pv['pv_b9_final_hex']} hex).")
if pvh:
    w('')
    w('| Store PC | Value | BCD | Count |')
    w('|---|---|---|---|')
    for (pc, v, b), n in sorted(pvh.items()): w(f'| ${pc} | ${v} | {b} | {n} |')
w('')

# crossings
cross = collections.Counter()
for p in glob.glob(f'{root}/w*/c*[0-9]/crossings.csv') + [long_dir + '/crossings.csv']:
    if not os.path.exists(p): continue
    mode = 'long' if p.startswith(long_dir) else os.path.basename(os.path.dirname(p)).split('-')[1]
    for ln in open(p):
        f = ln.strip().split(',')
        if len(f) >= 10:        # gframe,sframe,time,set,old,new,B8,BB,pc,natural|parked
            cross[(mode, f[9], f[4], f[5])] += 1
w('## 100,000 crossings (HITS+1 before -> after, from a score add)\n')
if cross:
    w('| Mode | Natural/parked | HITS+1 before | after | Count |'); w('|---|---|---|---|---|')
    for (mode, kind, a, b), n in sorted(cross.items()):
        w(f'| {mode} | {kind} | {a} | {b} | {n} |')
else:
    w('None.')
w('')

# job 0
w('## Job 0: long session\n')
w(f"Emulated {num(lsum.get('emu_seconds'))/3600:.1f} h in one MAME process, games {int(num(lsum.get('games')))}, flags {int(num(lsum.get('flags')))}.")
wr = {k: v for k, v in kv(long_dir + '/wrap_counts.txt').items() if k.startswith('wrap_')}
w('Counter wraps: ' + (', '.join(f'${k[5:]} {v}' for k, v in sorted(wr.items())) or 'none recorded'))
w('')
open(f'{root}/SUMMARY.md', 'w').write('\n'.join(out) + '\n')

hits = 'confirmed' if os.path.exists(f'{root}/CONFIRMED') else 'none'
row = (f"| {name} | {time.strftime('%Y-%m-%d %H:%M', time.localtime(int(t0)))} to {time.strftime('%Y-%m-%d %H:%M')} | "
       f"{emu_h:.1f} | {games} | {flags} (fault-injected chunks included) | {hits} | {state}; {len(chunks)} chunks + job 0 long "
       f"session; startrace {tot['trials']} window presses, TEMP1 " + ', '.join(f'${k} {v}' for k, v in hist.most_common(4)) +
       f"; fault census in {name}/SUMMARY.md; chunks: " + ', '.join(f'{k} {v}' for k, v in sorted(mix.items())) + ' |')
if os.environ.get('BZ_NO_RUNS_ROW'):           # dry runs and tests
    print(f'wrote {root}/SUMMARY.md (no RUNS.md row: BZ_NO_RUNS_ROW)\n' + row)
else:
    with open(os.path.join(here, 'RUNS.md'), 'a') as f:
        f.write(row + '\n')
    print(f'wrote {root}/SUMMARY.md and a RUNS.md row')
