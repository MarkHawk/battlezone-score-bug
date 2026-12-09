#!/usr/bin/env bash
# adc_video.sh [G...] : clean and debug recordings of the crossing injection cases x-69 and
# x-95 (lua/adcglitch.lua, bzonea, seed 5151; HITS set to $95 at 20.4 s: RAM POKED; HITS+1
# read forced on the add that crosses 100,000). Each ends with ZIG on the high-score table.
#   out/adc-video/x-G/clean/clean.mng   MAME recording from 15 s to the end (no overlay)
#   out/adc-video/x-G/clean.gif         the same window from snapshots, no caption
#   out/adc-video/x-G/debug.gif         snapshots with a caption strip of HITS bytes, score, state
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd); cd "$here"
for g in "${@:-69 95}"; do
  for g1 in $g; do
    d=out/adc-video/x-$g1; rm -rf "$d"; mkdir -p "$d"
    common=(BZ_LONGPLAY=1 BZ_SEED=5151 BZ_INITIALS=ZIG BZ_FINISH_AT=1200 BZ_ADC_CARRY=1 BZ_ADC_PARK=95 BZ_ADC_G=$g1)
    env "${common[@]}" BZ_RECORD="$here/$d/clean/clean.mng" BZ_RECORD_FROM=15 BZ_RECORD_MAX=600 \
      BZ_SNAP_FROM=36 BZ_SNAP_TO=200 nice -n 19 tools/run.sh adcglitch.lua "$d/clean" 1500 bzonea
    python3 tools/mkgif.py "$d/clean" "$d/clean.gif" --every 3
    env "${common[@]}" BZ_OVERLAY=1 BZ_SNAP_FROM=36 BZ_SNAP_TO=200 nice -n 19 tools/run.sh adcglitch.lua "$d/debug" 1500 bzonea
    python3 tools/mkgif.py "$d/debug" "$d/debug.gif" --caption --every 3 \
      --title "x-$g1: bzonea seed 5151, HITS poked to 95 (RAM POKED), HITS+1 read forced to \$$g1 at the 100,000 crossing"
    rm -f "$d"/clean/snap/f*.png "$d"/debug/snap/f*.png
  done
done
