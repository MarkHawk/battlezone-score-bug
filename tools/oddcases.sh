#!/usr/bin/env bash
# oddcases.sh OUTDIR SEED... : after out/soak stops, replay fuzz chunks (deterministic per seed)
# and list every award_odd (now award_wrap) case: a SHRTCK add at $601B whose delta was not 1-3 (only a
# legal 9999k -> 0 wrap gets past the score_jump flag). Waits so the soak keeps its 4 jobs.
# Start detached: setsid nohup tools/oddcases.sh out/oddcases 1003 4000 4004 >/dev/null 2>&1 &
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd); out=$1; shift
mkdir -p "$out"
while [ "$(cat "$here/out/soak/STATE" 2>/dev/null)" = running ]; do sleep 60; done
for s in "$@"; do BZ_SEED=$s "$here/tools/run.sh" fuzz.lua "$out/fuzz-$s" 10800 & done
wait
for s in "$@"; do
  f="$out/fuzz-$s/hits_writes.csv"
  echo "== seed $s: $(grep -hE '^award_(odd|wrap)' "$out/fuzz-$s/summary.txt")"
  # B8 row then B9 row of the same add; print pairs where HITS+1 went from $99 down
  awk -F, 'NR>1 && $4=="B8" && $7=="6014" {b8=$0}
           NR>1 && $4=="B9" && $7=="601B" && $5=="99" && $6!="99" {print "  " b8; print "  " $0}' "$f"
done > "$out/CASES.txt"
echo done > "$out/STATE"
