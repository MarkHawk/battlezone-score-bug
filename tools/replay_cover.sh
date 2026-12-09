#!/usr/bin/env bash
# replay_cover.sh OUTROOT MAXSECS RUNROOT : replay every chunk of a soak run (same seed, mode
# and ROM set; runs are deterministic) with BZ_COVER=1 for min(chunk length, MAXSECS) emulated
# seconds. Never more than 4 MAME processes on the machine in total (a lock serialises starts).
# Chunks whose replay already finished (states.txt written, summary at the target length) are
# skipped, so the script can be restarted. No job starts with less than 3 GB free on disk.
# Start detached: setsid nohup tools/replay_cover.sh out/cover1 2700 out/soak >/dev/null 2>&1 &
# Stop:           kill -KILL -- -$(cat out/cover1/PGID)
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
out=$1; max=$2; run=$3
mkdir -p "$out"; out=$(cd "$out" && pwd)
echo "$$" > "$out/PID"; ps -o pgid= $$ | tr -d ' ' > "$out/PGID"; echo running > "$out/STATE"
lock="$out/.lock"
job() {  # chunkdir
  local d=$1 name mode seed secs set env=()
  name=$(basename "$d"); mode=$(echo "$name" | cut -d- -f2); seed=${name##*-}
  set=$(grep -o 'set=[a-z]*' "$d/run.txt" 2>/dev/null | cut -d= -f2); set=${set:-bzonea}
  secs=$(awk -F'[ =]' '/^game_frames=/{printf "%d", $6}' "$d/summary.txt")
  (( secs > max )) && secs=$max
  (( secs < 10 )) && return
  if [ -s "$out/$name/states.txt" ] && grep -q "emu_seconds=$secs\.0" "$out/$name/summary.txt" 2>/dev/null; then return; fi
  rm -rf "$out/$name"
  case $mode in missile) env=(BZ_MISSILE=1) ;; super) env=(BZ_SUPERTANK=1) ;; esac
  script=soak.lua; [ "$mode" = fuzz ] && script=fuzz.lua
  case $mode in nmi) script=nmi.lua ;; esac
  {
    flock 9
    while (( $(pgrep -c -x mame) >= 4 )) || (( $(df --output=avail -k "$out" | tail -1) < 3000000 )); do sleep 15; done
    env "${env[@]}" BZ_COVER=1 BZ_SEED="$seed" "$here/tools/run.sh" "$script" "$out/$name" "$secs" "$set" 9>&- &
    sleep 3
  } 9>"$lock"
  wait
  echo "$(date '+%F %T') done $name secs=$secs" >> "$out/replay.log"
}
export -f job; export here out max lock
ls -d "$run"/w*/c*[0-9] | xargs -P 4 -I{} bash -c 'job {}'
echo finished > "$out/STATE"
