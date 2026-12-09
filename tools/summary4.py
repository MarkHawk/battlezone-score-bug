#!/usr/bin/env python3
"""summary4.py RUNROOT: write RUNROOT/SUMMARY.md for run 4 and append one row to RUNS.md.
As summary3.py, plus the lifelike-POKEY sections (MODEL-INJECTED): llstart glitches per
window start per behaviour, converted to odds per real game start and an interval for a
cabinet playing 300 games a week; llnat side effects against stock nmi chunks.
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
         'gaps': 'inputs only', 'gapspoke': 'RAM POKED (score parked)', 'nmi': 'inputs only, stock POKEY',
         'longplay': 'inputs only, stock POKEY',
         'llstart': 'MODEL-INJECTED (lifelike POKEY), Start on window ticks, save-state rewinds',
         'llnat': 'MODEL-INJECTED (lifelike POKEY), natural play'}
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

# lifelike POKEY (MODEL-INJECTED)
BEHS = ['b', 'c1', 'c5', 'd1', 'd3', 'd10', 'a']
BDESC = {'b': 'offset -2 clocks', 'c1': 'other start state, dangerous every start', 'c5': 'other start state, dangerous on about half',
         'd1': 'offset -3, 1% of reads 1 clock late', 'd3': 'offset -3, 3% late', 'd10': 'offset -3, 10% late', 'a': 'free-running poly'}
llg = collections.defaultdict(collections.Counter); llvals = collections.defaultdict(collections.Counter)
for c in chunks:
    if c['mode'] != 'llstart': continue
    b = c['env'].get('BZ_LL_BEH', '?')
    cs = kv(c['dir'] + '/census.txt')
    g = llg[b]; g['chunks'] += 1; g['emu_s'] += c['emu']
    for k in ('pv_trials', 'pv_x88', 'pv_b9_final', 'pv_b9_final_bcd', 'pv_b9_final_hex', 'pass_ticks', 'pass_win'):
        g[k] += int(num(cs.get(k)))
    for p in (c['dir'] + '/trials.csv', c['dir'] + '/trials.csv.gz'):
        if not os.path.exists(p): continue
        op = gzip.open if p.endswith('.gz') else open
        for ln in op(p, 'rt'):
            f = ln.rstrip('\n').split(',')
            if len(f) >= 11 and f[5] == '1' and len(f[10].split()) == 4 and f[10].split()[1] != '00':
                llvals[b][f[10].split()[1]] += 1
w('## Lifelike POKEY, Start on window ticks (llstart, MODEL-INJECTED, REPORT 12.5)\n')
w('Each chunk replaces every RANDOM read with the model of one real-chip behaviour and presses Start only on NMI ticks '
  'that land in a TEMP1 window (bzone/bzonea). Glitch = HITS+1 non-zero three frames into the game. '
  'Window rate = window ticks / all ticks of the scanned attract timeline (measured in these chunks). '
  'Odds per real game start = glitches per window start x window rate; interval for a cabinet at 300 games a week.')
w('')
tw = sum(g['pass_win'] for g in llg.values()); tt = sum(g['pass_ticks'] for g in llg.values())
wr_all = tw / tt if tt else 0
w(f'Window rate, all llstart chunks: {tw} / {tt} ticks = {100*wr_all:.2f}%.')
w('')
w('| Behaviour | Chunks | Emu h | Window starts | TEMP1 $88 | Glitches (BCD/hex) | Per window start | Odds per real start | Interval (300/week) | HITS+1 values |')
w('|---|---|---|---|---|---|---|---|---|---|')
def interval(o):
    if o <= 0: return '-'
    wk = 1 / (o * 300)
    return f'{wk*7:.1f} days' if wk < 1 else f'{wk:.0f} weeks' if wk < 104 else f'{wk/52:.0f} years'
for b in BEHS:
    g = llg.get(b)
    if not g: continue
    n = g['pv_trials']; gl = g['pv_b9_final']
    pw = gl / n if n else 0
    wr = g['pass_win'] / g['pass_ticks'] if g['pass_ticks'] else wr_all
    odds = pw * wr
    ub = '' if gl else f' (<{3/n:.1e} at 95%)' if n else ''
    vals = ', '.join(f'${k} x{v}' for k, v in llvals[b].most_common(10))
    w(f"| {b}: {BDESC[b]} | {g['chunks']} | {g['emu_s']/3600:.1f} | {n} | {g['pv_x88']} | {gl} ({g['pv_b9_final_bcd']}/{g['pv_b9_final_hex']}) | "
      f"{pw:.2e}{ub} | {odds:.2e} | {interval(odds)} | {vals} |")
w('')
if os.path.exists(f'{root}/LL_GLITCHES.txt'):
    w('Replays (LL_GLITCHES.txt):'); w('```'); w(open(f'{root}/LL_GLITCHES.txt').read().strip()); w('```'); w('')
vids = sorted(os.path.basename(p)[9:] for p in glob.glob(f'{root}/LL_VIDEO_*'))
w('Video kits (first replayed glitch per behaviour): ' + (', '.join(vids) or 'none'))
w('')

# llnat vs stock nmi: per-game statistics (games.csv)
def gstats(cs):
    t = collections.Counter(); t['chunks'] = len(cs)
    for c in cs:
        t['emu_s'] += c['emu']
        p = c['dir'] + '/games.csv'
        if not os.path.exists(p): continue
        for ln in list(open(p))[1:]:
            f = ln.strip().split(',')
            if len(f) < 11: continue
            t['games'] += 1; t['secs'] += num(f[1]); t['score'] += num(f[2])
            for i, k in enumerate(('tank', 'missile', 'super', 'saucer', 'other', 'deaths', 'saucers_seen'), 3):
                t[k] += num(f[i])
            if f[10] != '00': t['glitch'] += 1
        sp = c['dir'] + '/ll_sites.csv'
        if os.path.exists(sp):
            for ln in list(open(sp))[1:]:
                pc, rd, ch = ln.strip().split(','); t['reads'] += int(rd); t['changed'] += int(ch)
    return t
w('## Lifelike POKEY, natural play (llnat, MODEL-INJECTED) against stock nmi\n')
w('Same bot, Start timing and DIP draw. Per game: score (thousands), length (s); per hour of play: kills by '
  'score step, deaths, saucers seen. Glitch = HITS+1 non-zero three frames into a game.')
w('')
w('| Chunks | Emu h | Games | Score/game | Game length s | Tanks/h | Missiles/h | Super tanks/h | Saucer kills/h | Deaths/h | Saucers seen/h | Glitches | RANDOM reads changed |')
w('|---|---|---|---|---|---|---|---|---|---|---|---|---|')
rows = [('stock nmi', [c for c in chunks if c['mode'] == 'nmi'])] + \
       [(f'llnat {b}', [c for c in chunks if c['mode'] == 'llnat' and c['env'].get('BZ_LL_BEH') == b]) for b in BEHS]
for label, cs in rows:
    if not cs: continue
    t = gstats(cs); g = t['games'] or 1; ph = (t['secs'] / 3600) or 1e-9
    ch = f"{100*t['changed']/t['reads']:.1f}%" if t['reads'] else '-'
    w(f"| {label} | {t['chunks']} | {t['emu_s']/3600:.1f} | {t['games']} | {t['score']/g:.2f} | {t['secs']/g:.0f} | "
      f"{t['tank']/ph:.1f} | {t['missile']/ph:.1f} | {t['super']/ph:.1f} | {t['saucer']/ph:.1f} | {t['deaths']/ph:.1f} | "
      f"{t['saucers_seen']/ph:.1f} | {t['glitch']} | {ch} |")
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
       f"; lifelike glitches (llstart window starts): " + (', '.join(f"{b} {llg[b]['pv_b9_final']}/{llg[b]['pv_trials']}" for b in BEHS if b in llg) or 'none') +
       f"; fault census in {name}/SUMMARY.md; chunks: " + ', '.join(f'{k} {v}' for k, v in sorted(mix.items())) + ' |')
if os.environ.get('BZ_NO_RUNS_ROW'):           # dry runs and tests
    print(f'wrote {root}/SUMMARY.md (no RUNS.md row: BZ_NO_RUNS_ROW)\n' + row)
else:
    with open(os.path.join(here, 'RUNS.md'), 'a') as f:
        f.write(row + '\n')
    print(f'wrote {root}/SUMMARY.md and a RUNS.md row')
