#!/usr/bin/env bash
# morning.sh RUNROOT : write RUNROOT/MORNING.md (emulated hours, games, flags, hits with
# replay paths, mode/set mix) and append one row to RUNS.md in the repo. Read-only on the
# chunks; safe to run again (it rewrites MORNING.md but appends a row each time).
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
root=$(cd "$1" && pwd); name=$(basename "$root")
shopt -s nullglob
sums=("$root"/w*/c*[0-9]/summary.txt)
read -r t0 t1 < "$root/WINDOW" 2>/dev/null || { t0=0; t1=0; }
stats=$(awk -F= '
  /^game_frames=/ { split($0, a, /[ =]/); emu += a[6]; fl += a[8]; next }
  /^games=/ && !/max_score/ { g += $2 }
  /^new_game_checked=/ { ng += $2 }
  /^b9_write_UNKNOWN=/ { unk += $2 }
  END { printf "%.1f %d %d %d %d", emu / 3600, g, fl, ng, unk }' "${sums[@]}" /dev/null)
read -r hours games flags newgames unknown <<<"$stats"
mix=$(for s in "${sums[@]}"; do b=$(basename "$(dirname "$s")"); echo "$b" | cut -d- -f2,3; done | sort | uniq -c | awk '{printf "%s %s; ", $2, $1}')
state=$(cat "$root/STATE" 2>/dev/null)
flagged=("$root"/w*/c*[0-9]/flags.csv)
{
  echo "# $name: morning summary"
  echo
  echo "- Window: $(date -d @"$t0" '+%F %R') to $(date '+%F %R') (planned end $(date -d @"$t1" '+%F %R')); state: $state"
  echo "- Emulated time: $hours hours in ${#sums[@]} chunks (MAME 0.285, commit $(git -C "$here" rev-parse --short HEAD))"
  echo "- Games started: $games (new-game HITS+1 checks: $newgames)"
  echo "- Flags: $flags; HITS+1 writes from an unknown PC: $unknown"
  echo "- Mode and ROM set mix (chunks): $mix"
  echo
  if [ -e "$root/CONFIRMED" ]; then
    echo "## Confirmed hit (replayed with the same seed and same first flag)"
    echo
    sed 's/^/    /' "$root/CONFIRMED"
    echo
    for k in "$root"/w*/c*.kit; do echo "Replay kit: $k (KIT.md, clean.gif, debug.gif, clean/clean.mng)"; done
    echo
  fi
  if [ -s "$root/POKED_HITS.txt" ]; then
    echo "## Hits in RAM-poked chunks (gaps/fuzz: not confirmed, did not stop the run)"
    echo
    sed 's/^/- /' "$root/POKED_HITS.txt"
    echo
  fi
  notes=$(cat "${sums[@]}" /dev/null | awk -F= '/^note_/{n+=$2} END{print n+0}')
  echo "Notes (log-only anomalies, notes.csv in each chunk): $notes"
  echo
  if (( ${#flagged[@]} )); then
    echo "## Chunks with flags"
    echo
    for f in "${flagged[@]}"; do
      d=$(dirname "$f")
      echo "- $d: $(grep -v '^$' "$f" | head -1)$([ -d "$d.verify" ] && echo " (replay: $d.verify)")"
    done
  else
    echo "No chunk raised a flag."
  fi
} > "$root/MORNING.md"
ledger=${BZ_LEDGER:-$here/RUNS.md}   # tests point this elsewhere
[ -e "$ledger" ] || printf '| Run | Window | Emulated h | Games | Flags | Hits | Notes |\n|---|---|---|---|---|---|---|\n' > "$ledger"
hit=$( [ -e "$root/CONFIRMED" ] && head -1 "$root/CONFIRMED" || echo none)
poked=$(grep -c . "$root/POKED_HITS.txt" 2>/dev/null || echo 0)
echo "| $name | $(date -d @"$t0" '+%F %R') to $(date '+%F %R') | $hours | $games | $flags | $hit | $state; poked hits $poked; $mix |" >> "$ledger"
echo "morning summary: $root/MORNING.md"
