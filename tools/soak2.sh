#!/usr/bin/env bash
# soak2.sh OUTROOT [END_HHMM] [JOBS] [SEED_BASE] [CHUNK_EMU_SECONDS]
#
# Run 2: unattended until END_HHMM wall-clock (default 08:00, the next one to come), at most
# JOBS (max 4) MAME processes. Each chunk is a fresh MAME with its own seed; the seed alone
# decides the chunk's mode, ROM set and DIP switches (tools/pick2.py), so any chunk can be
# replayed exactly. Mode weights:
#   nmi 50%       lua/nmi.lua: coins and Start at random sub-frame times (attract, play,
#                 deaths, explosions, score adds); no RAM writes
#   longplay 30%  lua/nmi.lua BZ_LONGPLAY=1: natural play to game over and initials entry
#   gaps 15%      lua/nmi.lua BZ_GAPS=1: what run 1 never reached (score parked high, RAM
#                 poked; stick combinations; language and coin DIPs)
#   fuzz 5%       lua/fuzz.lua (forced collisions, RAM poked)
# All chunks run with BZ_COVER=1 (coverage, index ranges, NMI-start histogram).
# Flags (flags.csv) are only HITS+1 values that no legal award or restore explains (see
# lua/bzlib.lua); everything else goes to notes.csv and never stops anything. A chunk that
# writes flags.csv is replayed with the same seed; if the same first flag comes back at the
# same game frame the hit is confirmed: every other job is stopped, a replay kit is built
# (tools/kit.sh), and the run ends. Hits in RAM-poked chunks (gaps, fuzz) are replayed and
# written to POKED_HITS.txt, marked as poked; they are not confirmed and the run goes on. At the end (deadline or hit) tools/morning.sh
# writes OUTROOT/MORNING.md and appends a row to RUNS.md.
# No chunk starts with less than 3 GB free on disk.
#
# Start detached (survives the terminal and Claude Code exiting):
#   setsid nohup tools/soak2.sh out/run2 08:00 4 200000 >/dev/null 2>&1 &
# Progress:  tools/soak_status.sh out/run2
# Stop:      kill -KILL -- -$(cat out/run2/PGID)    (MAME ignores SIGTERM under -debug)
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
root=${1:-out/run2}; end=${2:-08:00}; jobs=${3:-4}; seedbase=${4:-200000}; chunk=${5:-10800}
(( jobs > 4 )) && jobs=4
mkdir -p "$root"; root=$(cd "$root" && pwd)
start=$(date +%s)
deadline=$(date -d "today $end" +%s); (( deadline <= start )) && deadline=$(date -d "tomorrow $end" +%s)
ps -o pgid= $$ | tr -d ' ' > "$root/PGID"
echo "$$" > "$root/PID"
log() { echo "$(date '+%F %T') $*" >> "$root/soak.log"; }
log "start end=$(date -d @"$deadline" '+%F %T') jobs=$jobs chunk=${chunk}s seedbase=$seedbase commit=$(git -C "$here" rev-parse --short HEAD)"
echo "running" > "$root/STATE"
echo "$start $deadline" > "$root/WINDOW"
# coverage maps for each ROM set (ROM-derived, gitignored): out/maps/<set>.code/.cand
mkdir -p "$here/out/maps"
for s in bzone bzonea bzonec; do
  [ -s "$here/out/maps/$s.cand" ] || python3 "$here/tools/storescan.py" "$here/ext/derived/$s.bin" B9 \
    --code-out "$here/out/maps/$s.code" --cand-out "$here/out/maps/$s.cand" > "$here/out/maps/$s.b9.txt" \
    || { log "cannot build coverage maps for $s (run tools/mkimages.sh): stopping"; echo failed > "$root/STATE"; exit 1; }
done

meta() { grep "^$2=" "$1.meta" | cut -d= -f2; }

run_chunk() {  # dir secs envfile
  local dir=$1 secs=$2 envf=$3 left
  left=$(( deadline - $(date +%s) ))
  (( left <= 30 )) && return 124
  # end the chunk on its own before the deadline (MAME runs at least 5x real time here), so
  # its final summary is written; timeout is only the backstop
  (( secs > (left - 30) * 5 )) && secs=$(( (left - 30) * 5 ))
  mkdir -p "$dir"
  # shellcheck disable=SC2046
  env $(cat "$envf") BZ_COVER=1 timeout --foreground -s KILL "$left" \
    "$here/tools/run.sh" "$(meta "$envf" SCRIPT)" "$dir" "$secs" "$(meta "$envf" SET)" &
  echo $! > "$dir.pid"
  wait $!
}

first_flag() { grep -v '^$' "$1/flags.csv" 2>/dev/null | head -1 | awk -F, '{print $1","$4}'; }

worker() {
  local w=$1 n=0
  while [ ! -e "$root/CONFIRMED" ] && (( $(date +%s) < deadline - 60 )); do
    if (( $(df --output=avail -k "$root" | tail -1) < 3000000 )); then
      log "w$w less than 3 GB free: waiting"; sleep 300; continue
    fi
    local seed=$(( seedbase + 1000 * (w + 1) + n ))
    local cfg mode set script
    cfg=$(python3 "$here/tools/pick2.py" "$seed")       # "mode set script|ENV=.. ENV=.."
    read -r mode set script <<<"${cfg%%|*}"
    local dir="$root/w$w/c$(printf %03d $n)-$mode-$set-$seed"
    mkdir -p "$root/w$w"
    { echo "${cfg#*|}" | tr ' ' '\n' | grep -v '^$'; echo "BZ_SEED=$seed"
      [ -n "${BZ_EXTRA_ENV:-}" ] && echo "$BZ_EXTRA_ENV" | tr ' ' '\n'; } > "$dir.env"   # tests only
    printf 'MODE=%s\nSET=%s\nSCRIPT=%s\nSEED=%s\n' "$mode" "$set" "$script" "$seed" > "$dir.env.meta"
    log "w$w start $mode $set seed=$seed $(tr '\n' ' ' < "$dir.env")"
    run_chunk "$dir" "$chunk" "$dir.env"; rc=$?
    log "w$w end $mode seed=$seed rc=$rc $(head -1 "$dir/summary.txt" 2>/dev/null)"
    if [ -s "$dir/flags.csv" ]; then
      local f t secs
      f=$(first_flag "$dir")
      t=$(grep -v '^$' "$dir/flags.csv" | head -1 | cut -d, -f3)
      secs=$(awk -v t="$t" 'BEGIN{printf "%d", t + 5}')
      log "w$w FLAG $mode seed=$seed first=$f at ${t}s: replaying ${secs}s"
      cp "$dir.env" "$dir.verify.env"; cp "$dir.env.meta" "$dir.verify.env.meta"
      run_chunk "$dir.verify" "$secs" "$dir.verify.env"
      if [ "$mode" = gaps ] || [ "$mode" = fuzz ]; then
        # RAM-poked chunk: recorded as poked, never confirmed, never stops the run
        echo "$(date '+%F %T') mode=$mode set=$set seed=$seed first_flag=$f emu_time=${t}s replayed=$([ "$(first_flag "$dir.verify")" = "$f" ] && echo same || echo different) run=$dir (RAM POKED)" >> "$root/POKED_HITS.txt"
        log "w$w POKED hit in $mode chunk seed=$seed $f: recorded in POKED_HITS.txt, not confirmed, continuing"
      elif [ "$(first_flag "$dir.verify")" = "$f" ] && [ ! -e "$root/CONFIRMED" ]; then
        { echo "mode=$mode set=$set seed=$seed first_flag=$f emu_time=${t}s"; echo "run: $dir"
          echo "replay: $dir.verify"; echo "env: $(tr '\n' ' ' < "$dir.env")"; head -5 "$dir/flags.csv"; } > "$root/CONFIRMED"
        log "w$w CONFIRMED $mode seed=$seed $f: stopping the other jobs, building the kit"
        echo "confirmed" > "$root/STATE"
        for p in "$root"/w*/c*.pid; do     # stop every other MAME by PID
          case $p in "$dir.pid"|"$dir.verify.pid") ;; *) kill -KILL "$(cat "$p")" 2>/dev/null ;; esac
        done
        "$here/tools/kit.sh" "$dir" "$t" >> "$root/soak.log" 2>&1
        return
      fi
      if [ -e "$root/CONFIRMED" ]; then log "w$w stopped: another job confirmed a hit"; break; fi
      log "w$w flag did not replay ($(first_flag "$dir.verify")): continuing"
    else
      rm -f "$dir"/hits_writes.csv "$dir"/bp.csv "$dir"/trials.csv "$dir"/inject.csv
    fi
    n=$(( n + 1 ))
  done
}

for (( w = 0; w < jobs; w++ )); do worker "$w" & done
wait
[ -e "$root/CONFIRMED" ] || echo "finished" > "$root/STATE"
log "stop $(cat "$root/STATE")"
"$here/tools/morning.sh" "$root" >> "$root/soak.log" 2>&1
