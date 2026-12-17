# Reproducing the results

## What you need

- **MAME 0.285**, built with Lua (the standard build has it). Other versions may schedule POKEY
  differently; section 7 of the report depends on 0.285's `pokey.cpp`.
- **Your own Battlezone ROM sets** for MAME 0.285: `bzone.zip` holding `bzone` (rev 2), `bzonea`
  (rev 1) and `bzonec` (the set MAME labels cocktail). No ROM data is included here. Put them in a folder and set
  `BZ_ROMS` to it.
- Python 3 with Pillow (for the GIFs). The models need only the standard library.
- Bash, awk and coreutils for the controllers.

Everything writes to `out/` and `ext/` under the repository root. Both are gitignored, and both
can hold ROM-derived files (program images, listings, coverage maps, save states, recordings):
do not commit or publish them.

## Layout

- `tools/lua/`: the MAME autoboot scripts. `bzlib.lua` is the shared library (score write tap,
  detectors, input injection, recording); each mode is one script (`nmi.lua` natural play,
  `startrace.lua` the start race, `pokeyll.lua` the lifelike POKEY, `fault.lua` the RAM fault
  census, `adcglitch.lua` the read-glitch injection, `selftest.lua`, `counters.lua`,
  `longsession.lua`, and others).
- `tools/*.py`: the static analyses and models (`pokeymodel.py`, `temp1.py`, `pokeyvar.py`,
  `msetwin.py`, `adcmodel.py`, `storescan.py`, ...), the run pickers (`pick2.py` to `pick4.py`) and
  the summaries.
- `tools/*.sh`: `run.sh` runs one MAME job headless; `soak2.sh` to `soak4.sh` are the run
  controllers; `kit.sh` builds a replay kit with videos.

## Models only (no ROMs needed)

```
python3 tools/pokeymodel.py --window 0.0139   # MAME's RANDOM after reset, and the what-if table (report section 8) at a 1.39% window rate
python3 tools/pokeymodel.py --identify B3 A3 47   # classify three captured reads from a real board
python3 tools/adcmodel.py                     # decimal ADC tables (report section 10)
```

## ROM-derived images (needed by the static tools)

```
BZ_ROMS=/path/to/your/roms tools/mkimages.sh  # writes ext/derived/{bzone,bzonea,bzonec}.bin (ROM-derived, gitignored)
python3 tools/temp1.py ext/derived/bzonea.bin # TEMP1 values after game start (section 6.3)
python3 tools/msetwin.py                      # length of the M.SET window (section 6.2)
python3 tools/storescan.py ext/derived/bzonea.bin B9   # every store that can reach HITS+1 (section 4)
```

## One MAME job

```
export BZ_ROMS=/path/to/your/roms
tools/run.sh SCRIPT.lua OUTDIR EMULATED_SECONDS [SET]
```

Settings are passed as environment variables, documented at the top of each script. Examples:

```
# natural play, 10 emulated minutes, bzonea
BZ_SEED=1 tools/run.sh nmi.lua out/try-nmi 600 bzonea

# the start race with stock POKEY: Start on every window tick (report section 7)
BZ_SEED=2 tools/run.sh startrace.lua out/try-st 1800 bzone

# the same with a lifelike POKEY, behaviour (d) at 3% (MODEL-INJECTED, section 9)
BZ_SEED=401000 BZ_LL=d BZ_LL_D=-3 BZ_LL_E=0.03 BZ_ST_WARM=900 tools/run.sh startrace.lua out/try-ll 1800 bzone

# FAULT-INJECTED on top: angle bit 2 flipped on every start at offset -3 (review-checks.md section 3).
# BZ_LL_F is an XOR mask for RANDOM reads 80-110 clocks after SKCTL = 7 (BZ_LL_FW, BZ_LL_FP).
BZ_SEED=500102 BZ_LL=b BZ_LL_D=-3 BZ_LL_F=04 tools/run.sh startrace.lua out/try-flip 1800 bzone
```

Each job writes `summary.txt`, `flags.csv`, `notes.csv` and `hits_writes.csv` to its folder. A
start-race glitch writes `hit.txt`, including the line needed to replay it from power-on
(`BZ_ST_REPLAY=t0,duration`).

## The README's start-race video

The (d) 3% glitch is `bzone`, seed 401000. Its full environment is:

```
BZ_LIVES=5 BZ_BONUS=None BZ_MISSILE_AT=10000 BZ_ST_WARM=900 BZ_LL=d BZ_LL_D=-3 BZ_LL_E=0.03 \
BZ_LL_BEH=d3 BZ_SEED=401000 BZ_ST_REPLAY=583.474840,0.003600 \
BZ_INITIALS=ZIG BZ_RECORD=out/replay/clean.mng BZ_RECORD_FROM=563 \
  tools/run.sh startrace.lua out/replay 2400 bzone
python3 tools/mng2gif.py out/replay/clean.mng out/replay/full-game.gif
```

The replay presses Start once at 583.47 s and plays the game out; HITS+1 becomes `$96` on the
first frame of the game. `kit.sh` builds the clean and debug versions the same way.

## Full runs

```
setsid nohup tools/soak4.sh out/run4 24 4 400000 >/dev/null 2>&1 &   # 24 h, 4 jobs, seed base 400000
tail -5 out/run4/soak.log                                            # progress
kill -KILL -- -$(cat out/run4/PGID)                                  # stop (MAME ignores SIGTERM under -debug)
```

The seed alone decides each chunk's mode, ROM set and DIPs (`tools/pick4.py`), so any chunk can be
rerun from its seed. Two runs with the same seed give byte-identical output. Runs use about 4 CPU
cores and up to a few GB of disk (MNG recordings are about 33 MB per emulated minute).
