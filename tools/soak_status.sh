#!/usr/bin/env bash
# soak_status.sh [OUTROOT ...]: progress report for tools/soak.sh runs (read-only).
# One block per run, then totals over all the runs given (default: out/soak).
[ $# -eq 0 ] && set -- out/soak
shopt -s nullglob
all_sums=()
declare -A seen_seed
dupes=0
for root in "$@"; do
  echo "=== $root"
  [ -d "$root" ] || { echo "no soak at $root"; continue; }
  echo "state: $(cat "$root/STATE" 2>/dev/null)   started: $(head -1 "$root/soak.log" | cut -c1-19)   $(head -1 "$root/soak.log" | grep -o 'seedbase=[0-9]*' || echo 'seedbase=0')"
  if pid=$(cat "$root/PID" 2>/dev/null) && kill -0 "$pid" 2>/dev/null; then echo "controller pid $pid alive"; else echo "controller not running"; fi
  [ -e "$root/CONFIRMED" ] && { echo "*** CONFIRMED HIT ***"; cat "$root/CONFIRMED"; }
  sums=("$root"/w*/c*[0-9]/summary.txt)
  echo "chunks with a summary: ${#sums[@]}   running mame: $(pgrep -c -f "mame .*$root/" || true)"
  for s in "${sums[@]}"; do
    seed=$(basename "$(dirname "$s")"); seed=${seed##*-}
    [ -n "${seen_seed[$seed]:-}" ] && dupes=$((dupes + 1))
    seen_seed[$seed]=1
  done
  all_sums+=("${sums[@]}")
  flags=("$root"/w*/c*[0-9]/flags.csv)
  echo "flag files:"; { (( ${#flags[@]} )) && printf '  %s\n' "${flags[@]}" | grep -v verify; } || echo "  none"
  echo "last log lines:"; tail -3 "$root/soak.log"
done
echo "=== totals over $# run(s)"
(( dupes )) && echo "WARNING: $dupes chunk seed(s) appear in more than one run: those games are repeats (use a different SEED_BASE)"
awk -F= '
  /^game_frames=/ { split($0, a, /[ =]/); emu += a[6]; fl += a[8]; next }
  /^(new_game_checked|inj_|gaps_park|award_|score_event|games|refire|trial_|bonus_life|death_by_shell|saucer_hit|b9_write_)/ { c[$1] += $2 }
  END {
    printf "emulated hours: %.1f   flags: %d\n", emu / 3600, fl
    n = asorti(c, k); for (i = 1; i <= n; i++) printf "  %s=%d\n", k[i], c[k[i]]
  }' "${all_sums[@]}" /dev/null
