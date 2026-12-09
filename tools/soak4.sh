#!/usr/bin/env bash
# soak4.sh OUTROOT HOURS [JOBS] [SEED_BASE] [CHUNK_EMU_SECONDS]
#
# Run 4 (from soak3.sh): HOURS of wall clock from launch, at most JOBS (max 4) MAME processes.
#   job 0      lua/longsession.lua: ONE MAME for the whole run, never restarted: bot games
#              alternating with 30-90 minute attract periods; HITS logged at every counter
#              wrap; any non-BCD digit in HITS or the high-score table is flagged (with a
#              save state and a snapshot) and the session carries on. Inputs only.
#   job 0 wrap counters (census, out/counters): $INTCT $3A 1.0 s, FRAME $C6 18 s, FTIMER $D1 41 s,
#              EXPCNT $0F 128 s, TRDCTR $A5 285 s, ACTION $C4 144 s, TANGLE $2A 53 s, VTIMER $ED
#   jobs 1..   chunks picked from their seed by tools/pick4.py: llstart 30, llnat 20 (lifelike
#              POKEY, MODEL-INJECTED), fault 25, nmi 10, gaps 10 (a third RAM POKED: gapspoke),
#              longplay 5 (stock POKEY).
# Flags:
#   startrace, nmi, longplay, gaps (inputs only): replayed (startrace: from power-on with
#     the one Start press in hit.txt, no rewinds); same first flag = CONFIRMED: every other
#     job is stopped, a kit is built (ZIG on the table), and the run ends.
#   gapspoke (RAM poked): replayed, written to POKED_HITS.txt, never confirmed.
#   llstart, llnat (MODEL-INJECTED: every POKEY RANDOM read replaced, lua/pokeyll.lua): never
#     a stock reproduction, never stops anything. A score glitch (llstart: hit.txt; llnat: a
#     flag or a non-zero HITS+1 at a game start in games.csv) is replayed (llstart from
#     power-on with the one Start press) and written to LL_GLITCHES.txt; its logs are kept.
#     The first replayed glitch of each behaviour gets a kit with a clean and a debug video,
#     ZIG on the table (LL_VIDEO_<behaviour> marks it done).
#   fault (FAULT-INJECTED): never a reproduction, never stops anything. Chunks whose census
#     shows a top-byte, hex or table symptom keep their logs as a kit (at most 20 per model,
#     FAULT_KITS.txt).
#   job 0: flags are written to LONG_FLAGS.txt when it ends (with the save states); they are
#     not confirmed inside the run (a replay would take as long as the session).
# Every chunk's crossings.csv (each 100,000 crossing, natural or parked) is kept. Bulky files
# of clean chunks are deleted or compressed, so OUTROOT holds summaries and kits.
# No chunk starts with less than 3 GB free. At the end tools/summary4.py writes
# OUTROOT/SUMMARY.md (with the fault census table) and appends a row to RUNS.md.
#
# Start detached:  setsid nohup tools/soak4.sh out/run4 24 4 400000 >/dev/null 2>&1 &
# Progress:        tools/soak_status.sh out/run4
# Stop:            kill -KILL -- -$(cat out/run4/PGID)    (MAME ignores SIGTERM under -debug)
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
root=${1:-out/run4}; hours=${2:-24}; jobs=${3:-4}; seedbase=${4:-400000}; chunk=${5:-10800}
(( jobs > 4 )) && jobs=4
mkdir -p "$root"; root=$(cd "$root" && pwd)
start=$(date +%s)
deadline=$(awk -v s="$start" -v h="$hours" 'BEGIN{printf "%d", s + h * 3600}')
ps -o pgid= $$ | tr -d ' ' > "$root/PGID"
echo "$$" > "$root/PID"
log() { echo "$(date '+%F %T') $*" >> "$root/soak.log"; }
log "start end=$(date -d @"$deadline" '+%F %T') jobs=$jobs chunk=${chunk}s seedbase=$seedbase commit=$(git -C "$here" rev-parse --short HEAD)"
echo "running" > "$root/STATE"
echo "$start $deadline" > "$root/WINDOW"
mkdir -p "$here/out/maps"
for s in bzone bzonea bzonec; do
  [ -s "$here/out/maps/$s.cand" ] || python3 "$here/tools/storescan.py" "$here/ext/derived/$s.bin" B9 \
    --code-out "$here/out/maps/$s.code" --cand-out "$here/out/maps/$s.cand" > "$here/out/maps/$s.b9.txt" \
    || { log "cannot build coverage maps for $s: stopping"; echo failed > "$root/STATE"; exit 1; }
done

meta() { grep "^$2=" "$1.meta" | cut -d= -f2; }

run_chunk() {  # dir secs envfile [nocap]
  local dir=$1 secs=$2 envf=$3 left
  left=$(( deadline - $(date +%s) ))
  (( left <= 30 )) && return 124
  # end the chunk on its own before the deadline (MAME runs at least 4x real time here), so
  # its summary is written; timeout is only the backstop. Job 0 stops itself (BZ_WALL_END).
  [ -z "${4:-}" ] && (( secs > (left - 30) * 4 )) && secs=$(( (left - 30) * 4 ))
  mkdir -p "$dir"
  # shellcheck disable=SC2046
  env $(cat "$envf") timeout --foreground -s KILL "$left" \
    "$here/tools/run.sh" "$(meta "$envf" SCRIPT)" "$dir" "$secs" "$(meta "$envf" SET)" &
  echo $! > "$dir.pid"
  wait $!
}

# first flag, compared between a chunk and its replay: kind and detail (not the frame
# counters, which a startrace chunk's rewinds advance)
first_flag() { grep -v '^$' "$1/flags.csv" 2>/dev/null | head -1 | cut -d, -f4-; }

cleanup_chunk() {  # dir mode: keep summaries, crossings, census; drop or compress the rest
  local dir=$1 mode=$2
  rm -f "$dir"/hits_writes.csv "$dir"/bp.csv "$dir"/inject.csv
  rm -rf "$dir"/sta "$dir"/snap "$dir"/cfg "$dir"/nvram "$dir"/diff
  for f in trials.csv faults.csv events.csv; do [ -s "$dir/$f" ] && gzip -9f "$dir/$f"; done
}

stop_others() {  # keep the given pid files' processes
  for p in "$root"/w*/c*.pid "$root"/w0/long.pid; do
    [ -e "$p" ] || continue
    case " $* " in *" $p "*) ;; *) kill -KILL "$(cat "$p")" 2>/dev/null ;; esac
  done
}

long_job() {
  local dir="$root/w0/long" seed=$(( seedbase ))
  mkdir -p "$root/w0"
  { echo "BZ_SEED=$seed"; echo "BZ_LONGPLAY=1"; echo "BZ_INITIALS_WRAP=1"; echo "BZ_INITIALS=LNG"
    echo "BZ_ATTRACT_MIN=1800"; echo "BZ_ATTRACT_MAX=5400"; echo "BZ_LIVES=3"; echo "BZ_BONUS=15k_and_100k"
    echo "BZ_MISSILE_AT=5000"; echo "BZ_WRAP_ADDRS=${BZ_WRAP_ADDRS:-3A,C6,D1,0F,A5,C4,2A,ED}"; echo "BZ_WALL_END=$(( deadline - 90 ))"; } > "$dir.env"
  printf 'MODE=long\nSET=bzonea\nSCRIPT=longsession.lua\nSEED=%s\n' "$seed" > "$dir.env.meta"
  log "w0 start long bzonea seed=$seed $(tr '\n' ' ' < "$dir.env")"
  local left=$(( deadline - $(date +%s) - 60 ))
  run_chunk "$dir" $(( left * 20 )) "$dir.env" nocap; rc=$?
  log "w0 end long rc=$rc $(head -1 "$dir/summary.txt" 2>/dev/null)"
  if [ -s "$dir/flags.csv" ]; then
    { echo "job 0 long session (inputs only, one MAME for $(head -1 "$dir/summary.txt" 2>/dev/null)):"
      cat "$dir/flags.csv"; echo "save states: $(ls "$dir"/sta/*/flag*.sta 2>/dev/null | tr '\n' ' ')"; } >> "$root/LONG_FLAGS.txt"
    log "w0 FLAGS in the long session: see LONG_FLAGS.txt (not confirmed inside the run)"
  fi
  rm -f "$dir"/hits_writes.csv "$dir"/inject.csv
}

ll_glitch() {  # w dir mode set seed: a lifelike chunk ended; MODEL-INJECTED, never stops the run
  local w=$1 dir=$2 mode=$3 set=$4 seed=$5 beh g=no f t secs same vdir="$dir.verify"
  beh=$(grep '^BZ_LL_BEH=' "$dir.env" | cut -d= -f2)
  if [ "$mode" = llstart ]; then [ -s "$dir/hit.txt" ] && g=yes
  else
    [ -s "$dir/flags.csv" ] && g=yes
    awk -F, 'NR>1 && $11!="00"{x=1} END{exit !x}' "$dir/games.csv" 2>/dev/null && g=yes
  fi
  if [ $g = no ]; then cleanup_chunk "$dir" "$mode"; return; fi
  if [ -s "$dir/flags.csv" ]; then
    f=$(first_flag "$dir"); t=$(grep -v '^$' "$dir/flags.csv" | head -1 | cut -d, -f3)
  else
    f="games.csv HITS+1 at start"; t=$(awk -F, 'NR>1 && $11!="00"{printf "%.3f", $1 + 1; exit}' "$dir/games.csv")
  fi
  cp "$dir.env" "$vdir.env"; cp "$dir.env.meta" "$vdir.env.meta"
  if [ "$mode" = llstart ]; then
    grep -o 'BZ_ST_REPLAY=[0-9.,]*' "$dir/hit.txt" | head -1 >> "$vdir.env"
    secs=$(grep -o 'BZ_ST_REPLAY=[0-9.]*' "$dir/hit.txt" | head -1 | cut -d= -f2 | awk '{printf "%d", $1 + 30}')
  else
    secs=$(awk -v t="$t" 'BEGIN{printf "%d", t + 5}')
  fi
  log "w$w LIFELIKE glitch $mode $beh seed=$seed first=$f at ${t}s: replaying ${secs}s (MODEL-INJECTED)"
  run_chunk "$vdir" "$secs" "$vdir.env"
  same=different; [ "$(first_flag "$vdir")" = "$f" ] && same=same
  [ "$f" = "games.csv HITS+1 at start" ] && same=unchecked
  echo "$(date '+%F %T') behaviour=$beh mode=$mode set=$set seed=$seed first_flag=$f emu_time=${t}s replayed=$same run=$dir $(head -1 "$dir/hit.txt" 2>/dev/null | cut -c1-300) (MODEL-INJECTED)" >> "$root/LL_GLITCHES.txt"
  for d in "$dir" "$vdir"; do
    rm -f "$d"/hits_writes.csv "$d"/inject.csv; rm -rf "$d"/sta "$d"/snap "$d"/cfg "$d"/nvram "$d"/diff
    gzip -9f "$d"/trials.csv 2>/dev/null
  done
  if [ $same = same ] && [ -n "$beh" ] && [ ! -e "$root/LL_VIDEO_$beh" ]; then
    echo "$dir" > "$root/LL_VIDEO_$beh"
    log "w$w first replayed $beh glitch: building the video kit (clean + debug, ZIG)"
    if [ "$mode" = llstart ]; then "$here/tools/kit.sh" "$vdir" "$t" startrace >> "$root/soak.log" 2>&1
    else "$here/tools/kit.sh" "$dir" "$t" >> "$root/soak.log" 2>&1; fi
  fi
}

fault_kit_ok() {  # model: fewer than 20 fault kits kept for it so far
  local n; n=$(grep -c " model=$1 " "$root/FAULT_KITS.txt" 2>/dev/null)
  (( ${n:-0} < 20 ))
}

worker() {
  local w=$1 n=0
  while [ ! -e "$root/CONFIRMED" ] && (( $(date +%s) < deadline - 120 )); do
    if (( $(df --output=avail -k "$root" | tail -1) < 3000000 )); then
      log "w$w less than 3 GB free: waiting"; sleep 300; continue
    fi
    local seed=$(( seedbase + 1000 * w + n ))
    local cfg mode set script
    cfg=$(python3 "$here/tools/pick4.py" "$seed")
    read -r mode set script <<<"${cfg%%|*}"
    local dir="$root/w$w/c$(printf %03d $n)-$mode-$set-$seed"
    mkdir -p "$root/w$w"
    { echo "${cfg#*|}" | tr ' ' '\n' | grep -v '^$'; echo "BZ_SEED=$seed"
      case $mode in nmi|longplay|gaps|gapspoke|llnat) echo "BZ_COVER=1" ;; esac
      [ -n "${BZ_EXTRA_ENV:-}" ] && echo "$BZ_EXTRA_ENV" | tr ' ' '\n'; } > "$dir.env"
    printf 'MODE=%s\nSET=%s\nSCRIPT=%s\nSEED=%s\n' "$mode" "$set" "$script" "$seed" > "$dir.env.meta"
    log "w$w start $mode $set seed=$seed $(tr '\n' ' ' < "$dir.env")"
    run_chunk "$dir" "$chunk" "$dir.env"; rc=$?
    log "w$w end $mode seed=$seed rc=$rc $(head -1 "$dir/summary.txt" 2>/dev/null)"
    if [ "$mode" = llstart ] || [ "$mode" = llnat ]; then
      ll_glitch "$w" "$dir" "$mode" "$set" "$seed"
    elif [ "$mode" = fault ]; then
      local sym; sym=$(awk -F= '$1=="topbyte"||$1=="topclean"||$1=="hex"||$1=="table"||$1=="stored_hits_hex"||$1=="stored_table_hex"{s+=$2} END{print s+0}' "$dir/census.txt" 2>/dev/null)
      local model; model=$(grep '^BZ_FAULT_MODEL=' "$dir.env" | cut -d= -f2)
      if (( ${sym:-0} > 0 )) && fault_kit_ok "$model"; then
        echo "$(date '+%F %T') model=$model seed=$seed set=$set dir=$dir $(tr '\n' ' ' < "$dir/census.txt") (FAULT-INJECTED)" >> "$root/FAULT_KITS.txt"
        rm -f "$dir"/hits_writes.csv "$dir"/inject.csv; rm -rf "$dir"/sta "$dir"/snap
        gzip -9f "$dir"/faults.csv "$dir"/events.csv "$dir"/trials.csv 2>/dev/null; rm -rf "$dir"/cfg "$dir"/nvram
      else
        cleanup_chunk "$dir" "$mode"
      fi
    elif [ -s "$dir/flags.csv" ]; then
      local f t secs vdir="$dir.verify"
      f=$(first_flag "$dir")
      t=$(grep -v '^$' "$dir/flags.csv" | head -1 | cut -d, -f3)
      cp "$dir.env" "$vdir.env"; cp "$dir.env.meta" "$vdir.env.meta"
      if [ "$mode" = startrace ] && [ -s "$dir/hit.txt" ]; then
        grep -o 'BZ_ST_REPLAY=[0-9.,]*' "$dir/hit.txt" | head -1 >> "$vdir.env"
        secs=$(grep -o 'BZ_ST_REPLAY=[0-9.]*' "$dir/hit.txt" | head -1 | cut -d= -f2 | awk '{printf "%d", $1 + 30}')
      else
        secs=$(awk -v t="$t" 'BEGIN{printf "%d", t + 5}')
      fi
      log "w$w FLAG $mode seed=$seed first=$f at ${t}s: replaying ${secs}s"
      run_chunk "$vdir" "$secs" "$vdir.env"
      local same=different; [ "$(first_flag "$vdir")" = "$f" ] && same=same
      if [ "$mode" = gapspoke ]; then
        echo "$(date '+%F %T') mode=$mode set=$set seed=$seed first_flag=$f emu_time=${t}s replayed=$same run=$dir (RAM POKED)" >> "$root/POKED_HITS.txt"
        log "w$w POKED hit seed=$seed: recorded in POKED_HITS.txt, not confirmed, continuing"
      elif [ $same = same ] && [ ! -e "$root/CONFIRMED" ]; then
        { echo "mode=$mode set=$set seed=$seed first_flag=$f emu_time=${t}s (inputs only)"; echo "run: $dir"
          echo "replay: $vdir"; echo "env: $(tr '\n' ' ' < "$vdir.env")"; head -5 "$dir/flags.csv"
          cat "$dir/hit.txt" 2>/dev/null; } > "$root/CONFIRMED"
        log "w$w CONFIRMED $mode seed=$seed $f: stopping the other jobs, building the kit"
        echo "confirmed" > "$root/STATE"
        stop_others "$dir.pid" "$vdir.pid"
        if [ "$mode" = startrace ]; then
          "$here/tools/kit.sh" "$vdir" "$t" startrace >> "$root/soak.log" 2>&1
        else
          "$here/tools/kit.sh" "$dir" "$t" >> "$root/soak.log" 2>&1
        fi
        return
      else
        log "w$w flag did not replay ($(first_flag "$vdir")): continuing"
      fi
      if [ -e "$root/CONFIRMED" ]; then log "w$w stopped: another job confirmed a hit"; break; fi
    else
      cleanup_chunk "$dir" "$mode"
    fi
    n=$(( n + 1 ))
  done
}

long_job & echo $! > "$root/w0.long.pid"
for (( w = 1; w < jobs; w++ )); do worker "$w" & done
wait
[ -e "$root/CONFIRMED" ] || echo "finished" > "$root/STATE"
log "stop $(cat "$root/STATE")"
python3 "$here/tools/summary4.py" "$root" >> "$root/soak.log" 2>&1
