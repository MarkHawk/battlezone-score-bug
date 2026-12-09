#!/usr/bin/env bash
# soak.sh [OUTROOT] [HOURS] [JOBS] [CHUNK_EMU_SECONDS] [SEED_BASE]
#
# Long unattended soak. Runs JOBS (max 4) workers in parallel until HOURS of wall-clock
# time have passed (hard cap: 8). Each worker runs a sequence of chunks, each a fresh MAME
# process with a new seed, rotating through four modes:
#   soak      aimed bot, natural play
#   missile   aimed bot, missiles forced in (BZ_MISSILE=1)
#   super     aimed bot, super-tank counter range forced (BZ_SUPERTANK=1)
#   fuzz      forced-collision brute force (lua/fuzz.lua)
# A chunk that writes flags.csv is replayed with the same seed and mode (MAME + seeded bot
# are deterministic). If the replay raises the same first flag at the same game frame, the
# hit counts as confirmed: OUTROOT/CONFIRMED is written and the whole soak stops.
#
# Seeds are SEED_BASE + 1000*(worker+1) + chunk. Runs are deterministic per seed, so a
# second run must use a different SEED_BASE (e.g. 100000, 200000) or it repeats the first.
#
# Start detached:  setsid nohup tools/soak.sh out/soak 8 4 >/dev/null 2>&1 &
# Progress:        tools/soak_status.sh out/soak [out/soak2 ...]
# Stop early:      kill -- -$(cat out/soak/PGID)
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
root=${1:-out/soak}; hours=${2:-8}; jobs=${3:-4}; chunk=${4:-10800}; seedbase=${5:-0}
(( hours > 8 )) && hours=8
(( jobs > 4 )) && jobs=4
mkdir -p "$root"; root=$(cd "$root" && pwd)
start=$(date +%s); deadline=$(( start + hours * 3600 ))
echo "$(ps -o pgid= $$ | tr -d ' ')" > "$root/PGID"
echo "$$" > "$root/PID"
log() { echo "$(date '+%F %T') $*" >> "$root/soak.log"; }
log "start hours=$hours jobs=$jobs chunk=${chunk}s seedbase=$seedbase deadline=$(date -d @$deadline '+%F %T')"
echo "running" > "$root/STATE"
modes=(soak missile super fuzz)

run_chunk() {  # mode seed dir secs
  local mode=$1 seed=$2 dir=$3 secs=$4 left script env=()
  left=$(( deadline - $(date +%s) ))
  (( left <= 30 )) && return 124
  case $mode in
    soak) script=soak.lua ;;
    missile) script=soak.lua; env=(BZ_MISSILE=1) ;;
    super) script=soak.lua; env=(BZ_SUPERTANK=1) ;;
    fuzz) script=fuzz.lua ;;
  esac
  env "${env[@]}" BZ_SEED="$seed" timeout "$left" "$here/tools/run.sh" "$script" "$dir" "$secs"
}

first_flag() { grep -v '^$' "$1/flags.csv" 2>/dev/null | head -1 | awk -F, '{print $1","$4}'; }

worker() {
  local w=$1 n=0
  while [ ! -e "$root/CONFIRMED" ] && (( $(date +%s) < deadline - 60 )); do
    local mode=${modes[$(( (n + w) % 4 ))]} seed=$(( seedbase + 1000 * (w + 1) + n ))
    local dir="$root/w$w/c$(printf %03d $n)-$mode-$seed"
    log "w$w start $mode seed=$seed"
    run_chunk "$mode" "$seed" "$dir" "$chunk"; rc=$?
    log "w$w end $mode seed=$seed rc=$rc $(head -1 "$dir/summary.txt" 2>/dev/null)"
    if [ -s "$dir/flags.csv" ]; then
      local f t secs
      f=$(first_flag "$dir")
      t=$(grep -v '^$' "$dir/flags.csv" | head -1 | cut -d, -f3)
      secs=$(awk -v t="$t" 'BEGIN{printf "%d", t + 5}')
      log "w$w FLAG $mode seed=$seed first=$f at ${t}s: replaying ${secs}s"
      run_chunk "$mode" "$seed" "$dir.verify" "$secs"
      if [ "$(first_flag "$dir.verify")" = "$f" ]; then
        { echo "mode=$mode seed=$seed first_flag=$f emu_time=${t}s"; echo "run: $dir"; echo "replay: $dir.verify";
          head -5 "$dir/flags.csv"; } > "$root/CONFIRMED"
        log "w$w CONFIRMED $mode seed=$seed $f: stopping soak"
        echo "confirmed" > "$root/STATE"
        kill -- -"$(cat "$root/PGID")" 2>/dev/null
        return
      fi
      log "w$w flag did not replay ($(first_flag "$dir.verify")): continuing"
    else
      # keep summaries; drop the bulky per-write logs of clean chunks
      rm -f "$dir"/hits_writes.csv "$dir"/bp.csv "$dir"/trials.csv
    fi
    n=$(( n + 1 ))
  done
}

for (( w = 0; w < jobs; w++ )); do worker "$w" & done
wait
[ -e "$root/CONFIRMED" ] || echo "finished" > "$root/STATE"
log "stop $(cat "$root/STATE")"
