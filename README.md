# The Battlezone million-point score bug

Atari's *Battlezone* (1980) has a famous glitch: now and then a machine shows a score in the
millions that nobody could have earned. This repository is an investigation of where that score
comes from, done by reading the original code and running the game many hundreds of emulated
hours in the MAME emulator.

**Short version:** there are two candidate explanations, and neither is proven.

- **The start race.** Pressing Start at an unlucky moment can make the game write a stray byte
  into the score's top digits as the new game begins. This has been reproduced in emulation,
  but only with a *model* of the POKEY chip, because MAME's own POKEY never returns the values
  needed. Its weak point: it would often write values with hex digits, which the game draws as
  letters, and every photographed glitch score is all-decimal.
- **A read glitch.** A hardware fault on one memory read during a kill's score add would leave a
  wrong top byte that is always valid decimal, which is what the photos show. Its weak point: no
  mechanism was found that would make a real board return the particular bytes needed.

Which one is more likely depends on two things that are not settled yet: how often the start
race writes all-decimal values under each modelled POKEY behaviour (being measured in run 4), and
what a real POKEY does after its reset. **Nothing here has been tested on real hardware.**

Everything below separates what was measured from what is interpretation. "In MAME" means in
the emulator; emulation is not hardware.

## The legend

Operators and players have reported Battlezone scores of several million points, far beyond
anything a normal game reaches. The folklore says it happens when you shoot a saucer and then
hit a missile straight afterwards. Another story says the score turns strange if the machine is
left on a long time.

Ed Rotberg, the game's programmer, has said it was "an extremely rare bug that we were never able
to recreate in our testing". His full account is on the
[Atari Compendium Battlezone page](https://www.ataricompendium.com/game_library/easter_eggs/arcade/arcadebattlezone.html):
the team knew it was real, it appeared only after the game had shipped, and it was never found.

## The short answer

The score is four decimal digits of thousands in two bytes. In every photographed glitch only the
**top byte** (the hundred-thousands and millions digits) is wrong, the low byte is an ordinary
short game, and every top byte is valid decimal. Two mechanisms can produce a wrong top byte with
a normal low byte.

**Candidate 1: the start race (reproduced in MAME with a modelled POKEY).** When Start is pressed,
the game's start-up code runs inside an interrupt (the NMI, about every 4 milliseconds). If that
interrupt lands while the attract-mode demo is moving the tank, the start-up code overwrites a
scratch byte the demo is using as an array index. When the demo carries on, it writes a position
byte to the wrong place, and with one particular index value that place is the score's top byte.
The new game then starts with a wrong top byte from its first frame, for example 9,600,000.

The index value comes from random numbers the start-up code reads from POKEY straight after
resetting it. In MAME, POKEY never returns the values needed, so **this cannot happen in stock
MAME**. On a real chip the values depend on timing details that were not measured in any source
checked. With a model of plausible real-chip behaviours in place of MAME's POKEY, the glitch
happens, and the game plays on and enters the score in the table.

**Candidate 2: a read glitch in the score add (reproduced in MAME by forcing the read).** If one
read of the top byte returns a wrong value during the decimal add that scores a kill, the 6502's
decimal arithmetic turns whatever was read into a valid decimal pair. The result always looks
like a legal score, as in the photos. No mechanism was found that would make a real board return
the particular bytes needed (for example `$69` or `$95` for 7,000,000 or 9,600,000).

**The hex argument, plainly.** The start race writes a raw position byte, not a decimal one. In
MAME a hex digit in the top byte shows on screen as a letter, in the score and in the table
([screenshots](docs/hex-rendering.md)). In the POKEY-variance injection runs only about 30% of the
values the race left in the top byte were valid decimal (644 of 2,116). If each photo were an
independent start-race glitch with a 1-in-3 chance of being all-decimal, 23 all-decimal photos
would have a probability of about (1/3)^23, roughly 1 in 10^11; for the 17 distinct values it is
(1/3)^17, roughly 1 in 10^8. That would rule the start race out as the explanation for the
photos, unless:

- the share of decimal values is much higher under a real chip's behaviour than in the injection
  runs (the values come from the demo tank's motion, and the first two run-4 glitches were both
  decimal, `$96` and `$98`), or
- letter scores happened but were not photographed, or were reported separately (there is a
  separate "score in hex" story).

TODO(run4): the measured decimal/hex split of the values the start race writes, per modelled
POKEY behaviour, from out/run4/SUMMARY.md. The conclusion depends on that split and on the
rendering check above; it is not drawn here.

## The evidence, step by step

### 1. The reported scores

The Arcade Museum forum keeps a
[photo album of Battlezone score-bug pictures](https://forums.arcade-museum.com/media/albums/bz-score-bug-glitch-pics.841/).
When examined for this work it had 23 photographed scores. Which machine each photo came from is
not known, and the high-score table resets at power-off. Reading the photos as two bytes:

- only the **top byte** is ever wrong;
- the **low byte** is always an ordinary score of 0 to 37 thousand, which is a short normal game;
- every top byte is a valid decimal pair (no letters);
- some values repeat: 70 in four photos, 45 and 84 in two each.

One in-game photo shows exactly **9,600,000**.

### 2. What the source and the ROMs show

The [original source](https://github.com/historicalsource/battlezone) matches MAME's `bzonea`
ROM set (revision 1) byte for byte. `bzone` (revision 2) differs only in the tank icons drawn on
the high-score table for scores over 100,000. The cocktail version, `bzonec`, is a separate build.

The score is changed only by two decimal add routines (kills and saucers), the game-start clear
and the power-on clear. Every legal award is 1, 2, 3 or 5 thousand.

### 3. What was ruled out

Each of these was checked by reading the code and then forced or watched in MAME. None of them
can put a wrong value in the top byte:

- an odd index register in the score add (it is always 0 or 2; and even if it were 1, the award
  would be 100,000 per kill, not millions);
- the decimal flag being left in the wrong state by the interrupt;
- scratch variables overlapping the score (the overlaps are deliberate array layout);
- a saucer kill followed by a missile kill, including two kills on one shell, forced thousands of
  times by a test that pokes positions;
- the enemy's shell hitting the saucer, a kill on the frame the player dies, a kill on a bonus-life
  frame;
- the copy-protection checks (none of them writes the score);
- every store instruction in the ROM whose address could reach the top byte (106 of them):
  none of them can, with the index values the code really uses.

In about 520 emulated hours of normal and forced play, with detectors on every write to the
score, no unexplained write to the top byte happened.

### 4. The start race

Pressing Start at random sub-frame moments (rather than on frame boundaries, as earlier tests
did) produced 110 log entries in run 2: stray writes to the enemy's kill counter, the two bytes
just after the score. All came from the attract demo's tank-motion code, straight after a game
start. The start-up code had overwritten the motion code's index byte.

Looking at it closely:

- The window is about 150 to 230 CPU cycles inside the motion code, and a second, similar one in
  the maths routine. The share of interrupt ticks that land in one of them depends on what the
  attract demo is doing, and the measurements so far differ: 0.64% to 0.9% in the earlier attract
  measurements (about 10,600 consecutive ticks, `bzonea`), 0.49% in a short test of the
  lifelike-POKEY build (36 of 7,392 ticks), and 1.33% to 1.52% in run 4's chunks so far (about 11
  million ticks). TODO(run4): the final measured rate.
- The start-up code leaves one of 58 possible values in the index byte. One of them, `$88`, makes
  the motion code's next store land on the score's top byte. It needs a particular pair of POKEY
  random numbers and one bit of the interrupt counter.
- In run 2 the index was `$8D`, which hits the kill counter instead. That is harmless to the
  score, and it is what MAME's POKEY gives.

### 5. The POKEY dependency

The start-up code resets POKEY just before reading its random numbers, so on a given chip the
values are not random at all. MAME's POKEY gives `$FF`, `$FF`, `$EC` here in about 94% of starts,
and a few other values caused by how MAME schedules the chip. This was checked against MAME's
source and against 50,661 logged reads: every one is explained. With those values the index is
never `$88`. In 36,980 Start presses timed into the window (run 3a, stock MAME), the top byte was
never hit.

A real chip has no scheduling lag, and the exact clock on which it releases its reset and latches
a read is not documented to within a few cycles. So the values on a real board are unknown.

### 6. The model

`tools/pokeymodel.py` reimplements MAME's POKEY random-number generator exactly (it reproduces
the logged reads) and then asks what a real chip might do instead. **These are model results.**
Odds per game start are the window rate x 1/2 (the interrupt-counter bit) x the chance of the
needed pair x the chance the stray store reaches the score (32 of 211, measured).

**Provisional: to be recomputed with run 4's measured window rate.** The table below uses a window
rate of 0.49% to 0.9% (section 4); run 4's chunks so far measure 1.33% to 1.52%, which would make
every rate about 1.5 to 3 times higher and every interval shorter. TODO(run4): rerun
`tools/pokeymodel.py` with the final rate and replace this table.

| Real-chip behaviour (model) | Odds per game start | One machine at 300 games a week |
|---|---|---|
| Timing exactly at the read clock, or offset by -4, -3, -1 or +1 to +4 clocks | 0 | never |
| Offset of -2 clocks on every chip | 3.7 to 6.8 in 10,000 | every 5 to 9 weeks |
| Reset ineffective, generator free-running | 1.1 to 2.1 in 100,000 | every 3 to 6 years |
| A different start state per chip (average over all chips) | 1.1 to 2.1 in 100,000 | every 3 to 6 years |
| ...for the 1 chip in 18 that has a dangerous start state | 1.8 to 6.8 in 10,000 | every 5 to 18 weeks |
| Timing on the edge between -3 and -2, late 1% of the time | 1.9 to 3.6 in a million | every 18 to 34 years |
| Same, late 10% of the time | 2.1 to 3.9 in 100,000 | every 1.6 to 3 years |

Interpretation: a free-running generator, a chip-dependent start state, or timing on a marginal
edge all fit "real, extremely rare, never seen in testing". A chip-dependent start state would
also make the glitch repeat on particular machines.

### 7. The reproduction, with a modelled POKEY

`tools/lua/pokeyll.lua` replaces every POKEY random read in MAME with what the model predicts
for one behaviour. Nothing else changes: no memory is written, and the game is played by inputs
alone. This is labelled **MODEL-INJECTED** everywhere it appears.

With the "edge, late 3% of the time" behaviour, a replay from power-on (coins, then one Start
press) produced a game that began at 9,600,000 and ended at 9,606,000 after three kills,
entered in the high-score table:

![Start race with modelled POKEY: attract mode, PRESS START, 9,600,000 from the first frame, ZIG on the high-score table](media/start-race-d3-full-game.gif)

*MODEL-INJECTED POKEY (behaviour "d, 3%"), MAME 0.285, `bzone`. The replay runs from power-on with
coins and one Start press; the recording starts 20 seconds before the press. Compare the in-game
photo of exactly 9,600,000 in the album: wrong top byte, low byte 00, a game that plays on.*

The same moment with the score bytes printed under each frame:
[media/start-race-d3-debug.gif](media/start-race-d3-debug.gif) (MODEL-INJECTED).

Run 4 measures the rate for each modelled behaviour over 24 hours:

TODO(run4): table of glitches per window start for each behaviour (b, c every start, c about
half, d 1%, d 3%, d 10%, a), the measured window rate, the odds per real game start and the
interval at 300 games a week, from out/run4/SUMMARY.md.

TODO(run4): one sentence on whether the measured rates agree with the model table above.

TODO(run4): the side-effect comparison of modelled-POKEY natural play against stock MAME (score
per game, game length, kills and deaths per hour, saucers).

### 8. The read glitch, forced

Forcing one bad read in MAME (RAM-poked to set the score just below 100,000 first, then one
forced read on the add that crosses 100,000) gives exactly 7,000,000 and 9,600,000 when the read
returns `$69` or `$95`:

| Forced read `$69` | Forced read `$95` |
|---|---|
| ![Read glitch, forced $69: 7,000,000](media/read-glitch-x69-clean.gif) | ![Read glitch, forced $95: 9,600,000](media/read-glitch-x95-clean.gif) |
| *RAM-POKED (score set to 95,000) and FAULT-INJECTED read. [Debug version](media/read-glitch-x69-debug.gif).* | *RAM-POKED (score set to 95,000) and FAULT-INJECTED read. [Debug version](media/read-glitch-x95-debug.gif).* |

This shows only that the mechanism works, not that boards did it.

### What would tell the two apart

- **Letters in the score.** The start race often writes hex digits, shown as letters; the read
  glitch never does. The measured split (TODO(run4)) and the photo record decide how much weight
  this carries.
- **When the top byte goes wrong.** The start race sets it on the first frame of a game, before
  any kill. A read glitch sets it at a kill, mid-game. A witness, or a machine logged during play,
  would settle it.
- **The POKEY test** (below): if a real chip cannot give the needed values, the start race is
  ruled out.

## Side findings

- **The cocktail version guards exactly this byte.** `bzonec` has extra code in its interrupt
  that compares the score's top byte with a saved copy every 4 ms and puts the copy back if it
  changed by anything other than 0 or +1. Nothing like it is in the upright versions or the
  source. Why it was added is not recorded; a guard on exactly this byte suggests (interpretation)
  that Atari saw it go wrong. In MAME it also stops a legitimate score from passing 999,999, and
  it makes `bzonec` immune to the start race.
- **A passing self-test doesn't prove the RAM is good.** Phil Lapsley found that the self-test
  mis-reports faults in the low 1 KB of RAM (credited on the Atari Compendium page). Testing in MAME also
  showed that an intermittent fault in the score's RAM, failing 1 read in 10,000, passes the
  self-test about 90% of the time. A board that passes the self-test can still have a marginal
  RAM cell.
- **"Left on a long time".** A census of the RAM counters and timers found the ones that wrap,
  and a continuous MAME session of 19.6 emulated hours (run 3a) logged the score at every wrap of
  each, with a check for bad digits. It raised no flag. Of the counters watched, the slowest, the
  vector timer, wrapped once in the 19.6 emulated hours.
  TODO(run4): add the 24-hour job 0 session result.

## How much was tested

All in MAME 0.285. Full details in [docs/REPORT.md](docs/REPORT.md).

| Run | Emulated hours | Games | What it covered | Result |
|---|---|---|---|---|
| Run 1 | 72.8 | 2,118 | Natural play and forced saucer, missile, death and bonus-life sequences (`bzonea`) | No unexplained score write |
| Run 2 | 410.5 | 8,756 | All three ROM sets, random DIPs, Start and coins at random sub-frame times, scores parked near 100,000 boundaries (RAM-poked, labelled) | No unexplained score write; found the start race (110 writes to the enemy kill counter) |
| Targeted and test runs | 17.9 | 26 | Brute force of kill sequences, the cocktail guard, the protection checks, detector self-tests | Nothing reaches the top byte |
| Coverage replays | 18.8 | 509 | Run 1 again with instruction coverage (85% of code executed) | |
| Read-glitch injection | 2.7 | 45 | Forced bad reads in the score add (FAULT-INJECTED) | Every case matched the model; gives the field picture |
| Run 3a | 54.1 | 306 | Start presses timed into the race window (36,980, stock POKEY), RAM fault census (FAULT-INJECTED), one session of 19.6 emulated hours | Stock POKEY never hits the score |
| Run 4 | TODO(run4) | TODO(run4) | Modelled POKEY at game start and in natural play (MODEL-INJECTED), fault census, stock play, 24-hour session | TODO(run4) |

## What would settle it

Capture the three random-number reads a real POKEY gives straight after the game's reset. Two
routes:

- **A Battlezone board and a logic analyser.** Trigger on the write of `$07` to SKCTL (`$182F`) at
  game start and record the data bus on the next three reads of RANDOM (`$182A`), about 42, 96
  and 221 clocks later, over many starts, power-ons and temperatures.
- **An Atari 8-bit computer.** The 400, 800, XL and XE use the same POKEY, clocked 1:1 with the
  CPU as on the Battlezone board. A small test program (to be published in the pokey-reset-test
  repository, coming soon) writes SKCTL 0 then 7 and reads RANDOM at the same clock offsets. The
  display DMA must be off and ANTIC's memory-refresh cycles allowed for, so the read timing is
  exact. It needs no arcade board, and many chips can be tried.

`tools/pokeymodel.py --identify R1 R2 R3` classifies a capture. What it predicts for each
behaviour, for reads at clocks 42, 96 and 221 (219 for the third read on some starts):

| Behaviour | Reads predicted | `--identify` reports | What it would mean |
|---|---|---|---|
| Exact: value at the read clock | `$FF $EC $E8` (or `$FF $EC $A3`) | offset +0, exact | The race cannot reach the score; the read glitch becomes the leading candidate |
| Fixed offset of -2 clocks | `$FF $B3 $A3` (or `$FF $B3 $8F`) | offset -2 | Dangerous on every start: every 5 to 9 weeks per machine, so too common unless it varies between boards |
| Another fixed offset, for example -3, -1, +1 | `$FE $67 $47`, `$FF $D9 $D1`, `$7F $F6 $F4` | offset d | The race cannot reach the score |
| A different start state (one chip) | the same three values on every start, but not one of the above | another start index | Usually harmless; about 1 chip in 18 is dangerous and would repeat on that machine |
| Reset ineffective, free-running | different values on every start, each a run of the polynomial | another start index, changing | About 1 start in 32 has the needed pair: rare and spread evenly |
| Edge between -3 and -2 | mostly `$FE $67 $47`; now and then one read a clock later (`$FF` first, `$B3` second or `$A3` third) | offset -3, with some captures fitting no single position | Dangerous only when the second read is late (`$FE $B3 $47`); rate set by the board, perhaps by temperature |
| MAME's `$FF $FF $EC` | | emulator lag | Not expected from a real chip: recheck the capture timing |

## Credits and sources

- **Ed Rotberg**, the game's programmer, for his account of the bug, via the
  [Atari Compendium](https://www.ataricompendium.com/game_library/easter_eggs/arcade/arcadebattlezone.html)
  (Scott Stilphen).
- **Phil Lapsley**, for the self-test RAM report, also on the Atari Compendium page.
- **Andy McFadden**, for the annotated
  [Battlezone disassembly at 6502disassembly.com](https://6502disassembly.com/va-battlezone/).
- The [historicalsource Battlezone repository](https://github.com/historicalsource/battlezone)
  for the original source. It is linked, not copied; the few lines quoted in the report are
  credited there.
- The [MAME team](https://www.mamedev.org/), whose emulator and POKEY source made the measurements
  possible.
- The contributors to the Arcade Museum
  [score-bug photo album](https://forums.arcade-museum.com/media/albums/bz-score-bug-glitch-pics.841/).

The investigation, the test harness and this write-up were built with the help of Claude, an AI
assistant made by Anthropic.

## This repository

- [docs/REPORT.md](docs/REPORT.md): the technical report.
- [docs/hex-rendering.md](docs/hex-rendering.md): how hex digits in the score render (RAM-POKED
  screenshots).
- [tools/](tools/): the MAME Lua harness, the Python models and the run controllers;
  [tools/REPRODUCE.md](tools/REPRODUCE.md) says how to run them.
- [media/](media/): the GIFs above, each labelled as modelled POKEY, RAM-poked or fault-injected.

No ROM images or ROM-derived files are included. To reproduce anything you need your own copies of
the Battlezone ROM sets for MAME.

Code is under the [MIT licence](LICENSE). Text in README.md and docs/ is under
[CC BY 4.0](LICENSE-TEXT.md). The GIFs and screenshots show the game's screen, which remains
Atari's copyright; they are included for commentary and are not covered by either licence.
