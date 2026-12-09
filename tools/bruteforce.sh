#!/usr/bin/env bash
# bruteforce.sh OUTROOT SECONDS SEED...  : one fuzz.lua job per seed, in parallel (max 4).
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
root=$1; secs=$2; shift 2
for s in "$@"; do
  BZ_SEED=$s "$here/tools/run.sh" fuzz.lua "$root/seed$s" "$secs" &
  while [ "$(jobs -rp | wc -l)" -ge 4 ]; do wait -n; done
done
wait
