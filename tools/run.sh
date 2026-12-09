#!/usr/bin/env bash
# run.sh SCRIPT OUTDIR SECONDS [SET] [extra mame args...]
# Runs MAME headless with lua/SCRIPT, output to OUTDIR. ROMs from $BZ_ROMS (required: your own ROM folder).
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
script=$1; out=$2; secs=$3; set_=${4:-bzonea}; shift $(( $# >= 4 ? 4 : 3 ))
mkdir -p "$out"
out=$(cd "$out" && pwd)
export BZ_HOME=$here/tools BZ_OUT=$out   # Lua scripts live in tools/lua
cd "$out"
export BZ_SET=$set_
exec mame "$set_" -rompath "${BZ_ROMS:?set BZ_ROMS to the folder holding your own bzone.zip}" \
  -video none -sound none -nothrottle -skip_gameinfo -nomouse \
  -cfg_directory "$out/cfg" -nvram_directory "$out/nvram" -state_directory "$out/sta" \
  -snapshot_directory "$out/snap" -diff_directory "$out/diff" \
  -debug -debugger none -seconds_to_run "$secs" \
  -autoboot_script "$here/tools/lua/$script" "$@" >"$out/mame.log" 2>&1
