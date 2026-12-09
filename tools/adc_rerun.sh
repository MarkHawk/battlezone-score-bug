#!/usr/bin/env bash
# adc_rerun.sh : rerun the nine adcglitch.lua cases of tools/adc_inject.sh with the finish
# started 2 s after the injected (or control) add, so the injected game itself runs out and
# its score goes into the high-score table with initials ZIG. One job at a time, nice 19;
# waits while 4 MAME jobs are running. Output: out/adc-rerun/<case>/, RESULT.md, rerun.log.
# Start detached: setsid nohup tools/adc_rerun.sh >/dev/null 2>&1 < /dev/null &
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd); cd "$here"
root=out/adc-rerun; mkdir -p "$root"; echo $$ > "$root/PID"
log() { echo "$(date '+%F %T') $*" >> "$root/rerun.log"; }
run() {  # run CASE SECONDS ENV...
  local c=$1 secs=$2; shift 2
  local d=$root/$c; rm -rf "$d"
  while [ "$(pgrep -c -x mame)" -gt 3 ]; do sleep 30; done
  log "$c start"
  env "$@" nice -n 19 tools/run.sh adcglitch.lua "$d" "$secs" bzonea
  log "$c done rc=$?: $(tail -1 "$d/run.txt" 2>/dev/null)"
}
for g in control 6A B9 FF 3F AA; do
  run "$g" 900 BZ_LONGPLAY=1 BZ_SEED=5150 BZ_INITIALS=ZIG BZ_FINISH_AT=600 BZ_ADC_AFTER=2 $([ $g = control ] || echo "BZ_ADC_G=$g")
done
for g in control 69 95; do
  run "x-$g" 1500 BZ_LONGPLAY=1 BZ_SEED=5151 BZ_INITIALS=ZIG BZ_FINISH_AT=1200 BZ_ADC_CARRY=1 BZ_ADC_PARK=95 $([ $g = control ] || echo "BZ_ADC_G=$g")
done
python3 -I - "$root" > "$root/RESULT.md" <<'PY'
import csv, os, sys
root = sys.argv[1]
print('# HITS+1 read-glitch injection, rerun with the finish on the injected game (bzonea, initials ZIG)\n')
print('| case | injected add (time, pc, HITS old>new, HITS+1 old, read forced, carry, HITS+1 written, model) | final score of that game | run end | table snapshot |')
print('|---|---|---|---|---|')
for g in ['control', '6A', 'B9', 'FF', '3F', 'AA', 'x-control', 'x-69', 'x-95']:
    d = os.path.join(root, g)
    try: rows = list(csv.DictReader(open(os.path.join(d, 'adc.csv'))))
    except OSError: print(f'| {g} | no adc.csv | | | |'); continue
    inj = next((r for r in rows if r['event'] in ('INJECTED', 'control_crossing')), None) or next((r for r in rows if r['event'] == 'control'), None)
    t = float(inj['time']) if inj else 0
    fin = '?'
    sm = os.path.join(d, 'summary.txt')
    if os.path.exists(sm):
        import re
        m = re.findall(r'max_score=(\d+)', open(sm).read())
        if m: fin = f"{int(m[-1]) * 1000:,} (best score of the run, i.e. the injected game)"
    i = (f"{inj['time']}, {inj['pc']}, {inj['hits_old']}>{inj['hits_new']}, {inj['hi_old']}, {inj['read_forced'] or '-'}, "
         f"{inj['carry_in']}, {inj['hi_written']}, {inj['note']}") if inj else 'none'
    end = open(os.path.join(d, 'run.txt')).read().splitlines()[-1] if os.path.exists(os.path.join(d, 'run.txt')) else '?'
    snap = 'snap/final_table.png' if os.path.exists(os.path.join(d, 'snap', 'final_table.png')) else 'none'
    print(f'| {g} | {i} | {fin} | {end} | {snap} |')
PY
log "done: $root/RESULT.md"
