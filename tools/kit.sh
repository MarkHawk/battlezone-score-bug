#!/usr/bin/env bash
# kit.sh CHUNKDIR FLAG_TIME : replay kit for a confirmed hit from a soak2 chunk.
# Writes CHUNKDIR.kit/:
#   KIT.md            what happened, how to replay it (seed, set, DIPs, commit, commands)
#   chunk.env/.meta   the exact environment of the chunk
#   flags.csv, b9_unknown.txt, hits_writes (around the hit)
#   clean/            replay with no RAM writes (nmi and longplay modes only): MNG from 20 s
#                     before the hit until the game has ended and ZIG is on the high-score
#                     table; clean.gif (hit +-3 s, then the final table)
#   debug/            the same replay; debug.gif with a caption strip of HITS bytes, score,
#                     ATRACT, GOVER, lives on every frame (MAME does not record Lua overlays)
# Modes that poke RAM (fuzz, gaps) get only the debug version, labelled "RAM poked".
# Run 4 lifelike modes (llstart, llnat) write no RAM but replace every POKEY RANDOM read with
# a model of a real chip (BZ_LL): both videos, labelled MODEL-INJECTED.
# kit.sh CHUNKDIR FLAG_TIME startrace : run 3, CHUNKDIR is the startrace replay (its env has
# BZ_ST_REPLAY: one Start press from power-on, no rewinds); the replay plays the game out and
# enters ZIG itself.
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
dir=$1; t=$2; kind=${3:-}
kit="$dir.kit"; mkdir -p "$kit"
cp "$dir.env" "$kit/chunk.env"; cp "$dir.env.meta" "$kit/chunk.env.meta"
cp "$dir/flags.csv" "$kit/" 2>/dev/null; cp "$dir/b9_unknown.txt" "$kit/" 2>/dev/null
meta() { grep "^$1=" "$kit/chunk.env.meta" | cut -d= -f2; }
mode=$(meta MODE); set=$(meta SET); script=$(meta SCRIPT); seed=$(meta SEED)
awk -F, -v t="$t" 'NR==1 || ($3 >= t-30 && $3 <= t+30)' "$dir/hits_writes.csv" > "$kit/hits_writes_near_hit.csv" 2>/dev/null
from=$(awk -v t="$t" 'BEGIN{x=t-20; if (x<0) x=0; printf "%d", x}')
s0=$(awk -v t="$t" 'BEGIN{printf "%.3f", t-3}'); s1=$(awk -v t="$t" 'BEGIN{printf "%.3f", t+3}')
fin=$(awk -v t="$t" 'BEGIN{printf "%.3f", t+2}')
total=$(awk -v t="$t" 'BEGIN{printf "%d", t+1800}')
clean=no; case $mode in nmi|longplay|startrace|llstart|llnat) clean=yes ;; gaps) grep -q "^BZ_PARK_P=0$" "$kit/chunk.env" && clean=yes ;; esac
common=(BZ_INITIALS=ZIG BZ_FINISH_AT="$fin" BZ_SNAP_FROM="$s0" BZ_SNAP_TO="$s1")
[ "$kind" = startrace ] && { common=(BZ_INITIALS=ZIG BZ_SNAP_FROM="$s0" BZ_SNAP_TO="$s1"); }
# shellcheck disable=SC2046
if [ $clean = yes ]; then
  env $(cat "$kit/chunk.env") "${common[@]}" BZ_RECORD="$kit/clean/clean.mng" BZ_RECORD_FROM="$from" BZ_RECORD_MAX=1200 \
    "$here/tools/run.sh" "$script" "$kit/clean" "$total" "$set"
  python3 "$here/tools/mkgif.py" "$kit/clean" "$kit/clean.gif"
fi
# shellcheck disable=SC2046
env $(cat "$kit/chunk.env") "${common[@]}" BZ_OVERLAY=1 \
  "$here/tools/run.sh" "$script" "$kit/debug" "$total" "$set"
python3 "$here/tools/mkgif.py" "$kit/debug" "$kit/debug.gif" --caption \
  --title "$mode $set seed $seed$([ $clean = no ] && echo ' (RAM poked)')$(grep -q '^BZ_LL=' "$kit/chunk.env" && echo " (MODEL-INJECTED POKEY $(grep '^BZ_LL_BEH=' "$kit/chunk.env" | cut -d= -f2))")"
same=$( [ "$(head -1 "$kit/debug/flags.csv" 2>/dev/null | cut -d, -f1,4)" = "$(head -1 "$dir/flags.csv" | cut -d, -f1,4)" ] && echo yes || echo NO)
{
  echo "# Replay kit: $mode, $set, seed $seed"
  echo
  echo "Commit: $(git -C "$here" rev-parse --short HEAD). First flag: $(head -1 "$dir/flags.csv")"
  echo
  echo "Environment (chunk.env): $(tr '\n' ' ' < "$kit/chunk.env")"
  echo
  echo "RAM writes by the harness: $([ $clean = yes ] && echo 'none (inputs only)' || echo 'yes: this mode pokes RAM, so the hit is not natural play')"
  grep -q '^BZ_SELFTEST=1' "$kit/chunk.env" && { echo; echo "ROM PATCHED: BZ_SELFTEST=1 (detector test), not a real hit"; }
  grep -q '^BZ_LL=' "$kit/chunk.env" && { echo; echo "MODEL-INJECTED: every POKEY RANDOM read replaced by lua/pokeyll.lua ($(grep '^BZ_LL' "$kit/chunk.env" | tr '\n' ' ')): a model of a real chip, REPORT 12.5. Not a stock-MAME reproduction."; }
  echo
  echo "Replay (in MAME 0.285, ROMs from \$BZ_ROMS):"
  echo
  echo '```'
  echo "env \$(cat chunk.env) tools/run.sh $script out/replay $(awk -v t="$t" 'BEGIN{printf "%d", t+5}') $set"
  echo '```'
  echo
  echo "Debug replay raised the same first flag: $same"
  [ $clean = yes ] && echo "Clean recording: clean/clean.mng (from ${from}s; ends with ZIG on the high-score table), clean.gif"
  echo "Debug version: debug.gif (caption strip with HITS bytes on every frame)"
} > "$kit/KIT.md"
echo "kit written: $kit"
