#!/usr/bin/env bash
# adc_inject.sh [WAIT_FOR_RUNROOT] : MAME tests of the "bad read of HITS+1 in the score add"
# hypothesis, one job at a time, nice 19.
# With WAIT_FOR_RUNROOT (e.g. out/run2) it first waits until that controller's PID has exited
# and at most 3 MAME processes are running, so the 4-job cap is never exceeded.
#   1. lua/adcglitch.lua, bzonea, seed 5150, inputs only: control, then the HITS+1 read
#      forced to 6A, B9, FF, 3F, AA on the 2nd score add.
#   2. lua/adcglitch.lua crossing mode: HITS set to $95 3 s into the game (RAM POKED, HITS+1
#      untouched), then the read forced on the add that crosses 100,000: control, 69, 95.
#   3. lua/climb.lua, natural (inputs only, rewound): no injection (counts crossings), then
#      69 and 95 forced on the first natural crossing.
#   4. tools/crossings.py over run 1, run 2 and the climb runs.
# Results: out/adc-inject/<case>/, RESULT.md, inject.log.
# Start detached: setsid nohup tools/adc_inject.sh out/run2 >/dev/null 2>&1 < /dev/null &
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd); cd "$here"
root=out/adc-inject; mkdir -p "$root"; echo $$ > "$root/PID"
log() { echo "$(date '+%F %T') $*" >> "$root/inject.log"; }
if [ -n "${1:-}" ]; then
  log "waiting for $1 to finish"
  while kill -0 "$(cat "$1/PID" 2>/dev/null)" 2>/dev/null || [ "$(pgrep -c -x mame)" -gt 3 ]; do sleep 60; done
  log "$1 finished; starting"
fi
run() {  # run CASE SCRIPT SECONDS ENV...
  local c=$1 s=$2 secs=$3; shift 3
  local d=$root/$c; rm -rf "$d"
  log "$c start"
  env "$@" nice -n 19 tools/run.sh "$s" "$d" "$secs" bzonea
  log "$c done rc=$?: $(tail -1 "$d/run.txt" 2>/dev/null)"
}
for g in control 6A B9 FF 3F AA; do
  run "$g" adcglitch.lua 900 BZ_LONGPLAY=1 BZ_SEED=5150 BZ_INITIALS=ADC BZ_FINISH_AT=150 BZ_ADC_AFTER=2 \
      $([ $g = control ] || echo "BZ_ADC_G=$g")
done
for g in control 69 95; do
  run "x-$g" adcglitch.lua 1500 BZ_LONGPLAY=1 BZ_SEED=5151 BZ_INITIALS=ADC BZ_FINISH_AT=600 BZ_ADC_CARRY=1 BZ_ADC_PARK=95 \
      $([ $g = control ] || echo "BZ_ADC_G=$g")
done
run climb climb.lua 14400 BZ_SEED=6100
for g in 69 95; do
  run "climb-$g" climb.lua 7200 BZ_SEED=6100 BZ_ADC_G=$g BZ_ADC_CROSS=1
done
python3 -I tools/crossings.py out/soak out/run2 > "$root/crossings_runs.md" 2>&1
python3 -I - "$root" > "$root/RESULT.md" <<'PY'
import csv, os, sys
root = sys.argv[1]
def tail(p, n=1):
    return open(p).read().splitlines()[-n:] if os.path.exists(p) else ['?']
def rows(p):
    try: return list(csv.reader(open(p)))
    except OSError: return None
print('# HITS+1 read-glitch tests (bzonea)\n')
print('Cases 6A..AA: seed 5150, natural play (inputs only), read forced on the 2nd score add.')
print('Cases x-*: seed 5151, HITS set to $95 (RAM POKED, HITS+1 untouched), read forced on the add that crosses 100,000.')
print('Cases climb*: seed 6100, natural (inputs only, rewound on hits), read forced on the first natural crossing.\n')
for g in ['control', '6A', 'B9', 'FF', '3F', 'AA', 'x-control', 'x-69', 'x-95']:
    d = os.path.join(root, g)
    print(f'## {g}\n')
    r = rows(os.path.join(d, 'adc.csv'))
    if r is None:
        print('no adc.csv\n'); continue
    for x in r[:16]:
        print('    ' + ','.join(x))
    fl = os.path.join(d, 'flags.csv')
    print('\nflags: ' + (open(fl).read().splitlines()[0] if os.path.exists(fl) and os.path.getsize(fl) else 'none'))
    print('pokes: ' + (' | '.join(tail(os.path.join(d, 'pokes.csv'), 3)) if os.path.exists(os.path.join(d, 'pokes.csv')) else 'none'))
    print('run: ' + ' | '.join(tail(os.path.join(d, 'run.txt'), 2)))
    s = os.path.join(d, 'summary.txt')
    if os.path.exists(s):
        print('summary: ' + ' '.join(l.strip() for l in open(s) if l.startswith(('games=', 'game_frames', 'flag_', 'score_event'))))
    print('final table: ' + ('snap/final_table.png' if os.path.exists(os.path.join(d, 'snap', 'final_table.png')) else 'none') + '\n')
for g in ['climb', 'climb-69', 'climb-95']:
    d = os.path.join(root, g)
    print(f'## {g}\n')
    r = rows(os.path.join(d, 'crossings.csv'))
    if r is None:
        print('no crossings.csv\n'); continue
    print(f'{len(r) - 1} crossing lines')
    for x in r[:40]:
        print('    ' + ','.join(x))
    a = rows(os.path.join(d, 'adc.csv'))
    if a and len(a) > 1:
        print('\nafter injection:')
        for x in a[:40]:
            print('    ' + ','.join(x))
    rw = rows(os.path.join(d, 'rewinds.csv'))
    print(f'\nrewinds: {len(rw) if rw else 0}')
    print('progress: ' + ' | '.join(tail(os.path.join(d, 'progress.txt'), 1)))
    print('run: ' + ' | '.join(tail(os.path.join(d, 'run.txt'), 2)))
    if os.path.exists(os.path.join(d, 'errors.txt')):
        print('errors.txt: ' + ' | '.join(tail(os.path.join(d, 'errors.txt'), 3)))
    snaps = sorted(os.listdir(os.path.join(d, 'snap'))) if os.path.isdir(os.path.join(d, 'snap')) else []
    print('snapshots: ' + (', '.join(snaps) or 'none') + '\n')
print('## Crossings in run 1 and run 2\n')
print(open(os.path.join(root, 'crossings_runs.md')).read())
PY
log "done: $root/RESULT.md"
