> [Back to project overview](../README.md) · [Documentation guide](README.md)
>
> Detailed investigation narrative preserved from the original README. Historical model assumptions and conclusions are retained for traceability; see the project overview for the current evidence boundaries.

# The Battlezone million-point score bug

Atari's *Battlezone* (1980) has a famous glitch: now and then a machine shows a score in the
millions that nobody could have earned. This repository is an investigation of where that score
comes from, done by reading the original code and running the game over a thousand emulated
hours in the MAME emulator.

**Short version:** there are two candidate explanations, and neither is proven. In emulation,
with a modelled POKEY chip, the start race is now the leading one.

- **The start race.** Pressing Start at an unlucky moment can make the game write a stray byte
  into the score's top digits as the new game begins. This has been reproduced in emulation, but
  only with a *model* of the POKEY chip, because MAME's own POKEY never returns the values needed.
  With the model, the stray values, once the first kill has re-added them in decimal, come out as
  70 about 30% of the time and 96 about 10%. Those are the two most common values the race
  produces, and in the photos 70 is the most frequent value (four photos) and 96 one of three seen
  twice. Nothing was tuned to get them.
- **A read glitch.** A hardware fault on one memory read during a kill's score add would leave a
  wrong top byte. It can give any of the reported values, but no mechanism was found that would
  make a real board return the particular bytes needed, or that would favour the ones behind 70
  and 96 (`$69` and `$95`).

The start race is shown in emulation with a modelled chip, not on real hardware. Whether it can
happen at all depends on what a real POKEY returns straight after its reset, which has not been
measured in any source checked. **Nothing here has been tested on real hardware.** A test program
for Atari 8-bit computers, which use the same POKEY, is released as
[pokey-reset-test v1.2](https://github.com/MarkHawk/pokey-reset-test/releases/tag/v1.2).

The figures from run 4, a 24-hour run with the modelled POKEY that finished on 10 December 2026,
are final.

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

**Why the photos are all decimal either way.** The start race writes a raw position byte, which
is often not valid decimal, and before any kill a hex digit in the top byte shows on screen as a
letter ([screenshots](hex-rendering.md)). But every kill re-adds the top byte in the 6502's
decimal mode, even when nothing carries into it, and that turns a hex top byte into a valid
decimal one. Run 4 caught this in natural play: a game began with `$6A` in the top byte, the
first kill made it `$70`, and the game ended at 7,003,000. So a photo taken after any kill shows
decimal digits whatever wrote the top byte, and **the photos having no letters is not evidence
against the start race.** An earlier draft of this write-up argued that it was, with a
probability calculation; that argument was wrong and has been removed.

What the start race predicts instead is a particular mix of decimal values. In run 4's start-race
chunks, 32,672 stray values were left in the top byte across seven modelled behaviours. About 30%
were valid decimal as written. After the first kill's decimal add they become:

| Top byte after the first kill | Share of start-race glitches (run 4) | Photos with this value |
|---|---|---|
| 70 | 30.5% | 4 |
| 96 | 9.9% | 2 |
| 60 | 2.6% | 0 |
| 15 | 2.0% | 0 |
| 55 | 1.6% | 1 |
| 12 | 1.3% | 1 |
| any of the 17 reported values | 53% | 23 |

Every one of the seven behaviours gives 70 first (29% to 31%; 43% in the one with only 47
glitches) and 96 second (8% to 11%), because the two most common raw values are `$6A` and `$96`.
Every one of the 17 values in the photos appears in the start race's output. A read glitch gives
the field picture too, but nothing in it favours 70 and 96.

## The evidence, step by step

### 1. The reported scores

The Arcade Museum forum keeps a
[photo album of Battlezone score-bug pictures](https://forums.arcade-museum.com/media/albums/bz-score-bug-glitch-pics.841/).
When examined for this work it had 23 photographed scores. Which machine each photo came from is
not known, and the high-score table resets at power-off. Reading the photos as two bytes:

- only the **top byte** is ever wrong;
- the **low byte** is always an ordinary score of 0 to 37 thousand, which is a short normal game;
- every top byte is a valid decimal pair (no letters), which is what any cause gives once a kill
  has re-added the top byte;
- some values repeat: 70 in four photos, 45 and 84 in two each.

One in-game photo shows exactly **9,600,000**.

### 2. What the source and the ROMs show

The [original source](https://github.com/historicalsource/battlezone) matches MAME's `bzonea`
ROM set (revision 1) byte for byte. `bzone` (revision 2) differs only in the tank icons drawn on
the high-score table for scores over 100,000. The set MAME labels cocktail, `bzonec`, is a separate build.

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
  lifelike-POKEY build (36 of 7,392 ticks), and **1.39%** over all of run 4's start-race chunks
  (920,631 of 66,294,816 ticks). The run 4 figure comes from the attract timelines of 32 chunks,
  so it is the best measurement so far but covers a limited number of attract sequences.
- The start-up code leaves one of 58 possible values in the index byte. One of them, `$88`, makes
  the motion code's next store land on the score's top byte. It needs a particular pair of POKEY
  random numbers and one bit of the interrupt counter.
- In run 2 the index was `$8D`, which hits the kill counter instead. That is harmless to the
  score, and it is what MAME's POKEY gives.

### 5. The POKEY dependency

The start-up code resets POKEY just before reading its random numbers, so the values are not
random at all. MAME's POKEY gives `$FF`, `$FF`, `$EC` here in about 94% of starts,
and a few other values caused by how MAME schedules the chip. This was checked against MAME's
source and against 50,661 logged reads: every one is explained. With those values the index is
never `$88`. In 36,980 Start presses timed into the window (run 3a, stock MAME), the top byte was
never hit.

A real chip has no scheduling lag. Avery Lee, the author of Altirra, explained (December 2026) that
POKEY's init mode clears its random-number generators one bit per cycle, so 17 cycles reset them
fully. Battlezone holds SKCTL at 0 for 56 cycles (72 in the set MAME labels cocktail, bzonec), so after the reset the
sequence is the same on every start, every power-up and every chip, short of a broken one. What
is not known is the offset: the exact clock on which a real POKEY leaves init and latches a read,
relative to the CPU. Whatever it is, it is the same on every Battlezone, so the values on a real
board are unknown but fixed. Details: [docs/after-phaeron.md](after-phaeron.md).

**Two emulators disagree.** MAME's POKEY gives a harmless result here (above). Altirra, the
Atari 8-bit emulator, models the chip so that each read returns the generator 7 clocks further on
than an exact chip would (offset +7). With Altirra's behaviour the reads are `$63` and then `$C7`:
the dangerous pair, on every start of the upright versions (`bzone`, `bzonea`), so the score is at
risk whenever the start lands in the window with the interrupt-counter bit set. Of the fixed
offsets the test program tries (-16 to +16 clocks), three give TEMP1 = `$88`: -14, -2 and +7.
Altirra's POKEY lands on +7, one of the three, which is why
[pokey-reset-test](https://github.com/MarkHawk/pokey-reset-test) v1.1 showed MATCH in Altirra
4.40: it is what Altirra's model of the chip predicts, not a quirk of the test. v1.2 has not
been run in Altirra. Neither emulator's behaviour at this point has been checked against a real
chip.
If real POKEYs behave like Altirra's model, every busy Battlezone would glitch about every 3 weeks,
which does not fit "extremely rare, never recreated in testing". Real hardware decides, and one
good real result settles it for every machine. Details, with
the places in Altirra's source: [docs/altirra-check.md](altirra-check.md).

### Which read matters

After the reset ROBCHK reads RANDOM three times. The angle read (`$6A47`) is always at clock 96,
but the halving read (`$6A7D`) moves with ROBCHK's own path between the two: a branch on INTCT
bit 6 skips one instruction when the bit is set (one cycle saved), and with the bit set the sine
routine takes three more cycles unless the angle nibble is 0. Counting the cycles:

| Start | Halving read at |
|---|---|
| INTCT bit 6 clear | clock 219 |
| INTCT bit 6 set, angle nibble 1 to 15 | clock 221 |
| INTCT bit 6 set, angle nibble 0 | clock 218 |

TEMP1 = `$88` needs bit 6 set (and angle nibble 3), so **every start that can corrupt the score
makes the read at 221**. The read at 219 happens only with bit 6 clear, where `$88` cannot occur.
The evidence:

- **The cycle count** above, from the code between the two reads.
- **MAME's 714 recorded starts** of `bzone` and `bzonea` (read values fault-injected, CPU timing
  MAME's): 588 read at 221, 118 at 219 and 8 at 218, each where the count predicts, with no
  exceptions.
- **The same timing in `bzone`, `bzonea` and `bzonec`.** `bzonea` has the same bytes here as
  `bzone`; `bzonec` has the same instructions at other addresses. (In MAME all of `bzonec`'s reads
  fall one clock later, at 43, 97 and 222; its guard puts the score byte back anyway.)

So pokey-reset-test v1.2 judges danger from the reads at clocks 96 and 221 only; earlier versions
also counted 219, and on every saved sweep the verdict is the same either way. Detail:
[docs/DANGER-RULE.md](https://github.com/MarkHawk/pokey-reset-test/blob/v1.2/docs/DANGER-RULE.md).

### 6. The model

`tools/pokeymodel.py` reimplements MAME's POKEY random-number generator exactly (it reproduces
the logged reads) and then asks what a real chip might do instead. **These are model results.**
Odds per game start are the window rate x 1/2 (the interrupt-counter bit) x the chance of the
needed pair x the chance the stray store reaches the score (32 of 211, measured).

The table uses run 4's window rate of 1.39% (section 4) and the store share of 32 in 211
measured earlier (`tools/pokeymodel.py --window 0.0139`). Earlier versions used 0.49% to 0.9%,
which made every interval 1.5 to 3 times longer. Run 4 measures the store share directly as about
15% to 21% depending on the behaviour, so the real figures may be a little higher still; section 7
gives the measured odds. The table already judges the pair at clock 221 alone, so the 221-only rule
above changes none of its figures (checked with pokey-reset-test v1.2's `tools/pokeymodel.py`).

| Real-chip behaviour (model) | Odds per game start | One machine at 300 games a week |
|---|---|---|
| Timing exactly at the read clock, or any fixed offset from -20 to +20 clocks except the four below | 0 | never |
| Offset of -2 clocks (every machine) | 1.1 in 1,000 | every 3 weeks |
| Offset of +7 clocks (every machine; how Altirra models POKEY) | 1.1 in 1,000 | every 3 weeks |
| Offset of -14 or +17 clocks (every machine) | 1.1 in 1,000 | every 3 weeks |
| Timing on the edge between -3 and -2, late 1% of the time (weakened, see below) | 1.1 in 100,000 | every 6 years |
| Same, late 10% of the time (weakened) | 1.1 in 10,000 | every 32 weeks |
| *Ruled out:* reset ineffective, generator free-running | 3.3 in 100,000 | about every 2 years |
| *Ruled out:* a different start state per chip (average over all chips) | 3.3 in 100,000 | about every 2 years |
| *Ruled out:* ...for the 1 chip in 32 that has a dangerous start state | 1.1 in 1,000 | every 3 weeks |

Interpretation, after Avery Lee's explanation of the reset ([docs/after-phaeron.md](after-phaeron.md)): the reset is complete
and the same on every chip, so the free-running and per-chip rows are ruled out; they are kept
here only as history. That leaves one fixed offset for every machine. Either every Battlezone
glitched every few weeks of busy play (offset -14, -2, +7 or +17), or none ever did. Neither
fits "extremely rare", and neither makes particular machines repeat it. That would need
something machine-specific to move the reads, such as marginal clock timing next to a dangerous
offset (Avery Lee has seen it move POKEY's IRQ timing by one cycle, never RANDOM) or a high-score
kit that changes the start code (not checked). The marginal-edge rows are weakened for the same
reason. This gives more weight to the read glitch, which is naturally rare and machine-specific,
but still unproven.

### 7. The reproduction, with a modelled POKEY

`tools/lua/pokeyll.lua` replaces every POKEY random read in MAME with what the model predicts
for one behaviour. Nothing else changes: no memory is written, and the game is played by inputs
alone. This is labelled **MODEL-INJECTED** everywhere it appears.

With the "edge, late 3% of the time" behaviour, a replay from power-on (coins, then one Start
press) produced a game that began at 9,600,000 and ended at 9,606,000 after three kills,
entered in the high-score table:

![Start race with modelled POKEY: attract mode, PRESS START, 9,600,000 from the first frame, ZIG on the high-score table](../media/start-race-d3-full-game.gif)

*MODEL-INJECTED POKEY (behaviour "d, 3%"), MAME 0.285, `bzone`. The replay runs from power-on with
coins and one Start press; the recording starts 20 seconds before the press. Compare the in-game
photo of exactly 9,600,000 in the album: wrong top byte, low byte 00, a game that plays on.*

The same moment with the score bytes printed under each frame:
[media/start-race-d3-debug.gif](../media/start-race-d3-debug.gif) (MODEL-INJECTED).

When in the attract cycle a press can land in the race window, what the flashing PRESS START
says about it, and the odds per press (modelled), are in
[docs/start-timing.md](start-timing.md). It includes one full attract loop in stock MAME,
captioned when to press and when not to ([media/start-now.gif](../media/start-now.gif), no pokes),
and two games forced by poking the top byte at game start, 7,007,000
([in play](../media/2-forced-ingame-7007000.png), [high-score table](../media/3-forced-table-ZIG.png))
and 9,602,000 ([in play](../media/4-forced-ingame-9602000.png),
[high-score table](../media/5-forced-table-ZIG-9602000.png)), FORCED IN MAME.

Run 4 measured the rate for each modelled behaviour (final figures; the run ended at 14:09 on 10
December 2026). Each start-race chunk presses Start only on interrupt ticks that land in a
window, rewinding a save state between presses; a glitch is a non-zero top byte three frames
into the game. Odds per real game start = glitches per window start x the window rate (1.39%).

| Modelled behaviour | Window starts | Glitches | Per window start | Odds per real game start | One machine at 300 games a week | Model (section 6) |
|---|---|---|---|---|---|---|
| (b) offset -2 clocks | 140,411 | 13,705 | 9.8% | 1.4 in 1,000 | every 2 weeks | every 3 weeks |
| (c) other start state, dangerous on every start (ruled out, history) | 140,707 | 12,287 | 8.7% | 1.2 in 1,000 | every 3 weeks | every 3 weeks |
| (c) a second chip of that kind (run 4's "about half" chip c014, see below; ruled out, history) | 32,303 | 3,357 | 10.4% | 1.4 in 1,000 | every 2 weeks | every 3 weeks |
| (c) two chips whose start states are safe (c004, c025; ruled out, history) | 76,691 | 0 | 0 | 0 | never | never |
| (d) offset -3, 1% of reads 1 clock late | 67,018 | 47 | 0.07% | 9.6 in a million | every 7 years | every 6 years |
| (d) offset -3, 3% late | 142,372 | 435 | 0.31% | 4.2 in 100,000 | every 18 months | every 2 years |
| (d) offset -3, 10% late | 251,494 | 2,645 | 1.1% | 1.5 in 10,000 | every 23 weeks | every 32 weeks |
| (a) free-running generator (ruled out, history) | 69,634 | 194 | 0.28% | 3.8 in 100,000 | every 20 months | about every 2 years |

How the measurements compare with the model: every case agrees to within a factor of 0.9 to 1.4,
mostly through the store share. An earlier version of the model weighted the third read at clocks
219 and 221 half each. In fact it is at 221 on every start that can glitch (ROBCHK's own path
sets it), which explains the (d) cases' earlier 2x gap and means the run's "dangerous on about
half" chips were really dangerous on every start or on none (REPORT 9.1). The values written into the top byte are in the
table in "The short answer" above.

Caveats on these figures: each behaviour's starts come from a few chunks (two to eight), so from
a small number of attract timelines, and starts from one timeline are not independent; one chunk
each of the half-dangerous (c) case and of (a) added no window starts. The half-dangerous (c)
case draws one chip's start state per chunk, so its figures come from four chips. Cases (a) and
(c) are now ruled out (section 6); their rows are kept as history, as run 4 measured them. Game counts
were corrected on 10 December: the first published counts came from a counter sampled once a
game frame, which merged a game into the one before when it began within a frame of it (Start
pressed with a credit during play). They now come from the game's own start (the write to its
attract flag), which catches every game. The start-race figures above come from the per-start
trial logs, which were never affected; per-game figures in natural play are approximate.

**Natural play with a modelled POKEY.** In 51 emulated hours of ordinary play (1,637 games) with a
modelled POKEY in place of MAME's, the bot's ordinary Start press hit the window once, under
behaviour (b): the game began with `$6A` in the top byte, the first kill made it `$70`, and the
game ended at 7,003,000 (MODEL-INJECTED, inputs only). Against stock MAME's natural play over 27
emulated hours (800 games), with the same bot: game length and score per game (apart from that
one game) are similar, but every modelled behaviour gives about 10% to 30% more tank kills and
10% to 35% more saucers seen per hour. The model changes over 99% of the game's random reads, so the
enemies and saucers it picks differ; with two or three chunks per behaviour, how much of the
difference is real is not yet clear.

### 8. The read glitch, forced

Forcing one bad read in MAME (RAM-poked to set the score just below 100,000 first, then one
forced read on the add that crosses 100,000) gives exactly 7,000,000 and 9,600,000 when the read
returns `$69` or `$95`:

| Forced read `$69` | Forced read `$95` |
|---|---|
| ![Read glitch, forced $69: 7,000,000](../media/read-glitch-x69-clean.gif) | ![Read glitch, forced $95: 9,600,000](../media/read-glitch-x95-clean.gif) |
| *RAM-POKED (score set to 95,000) and FAULT-INJECTED read. [Debug version](../media/read-glitch-x69-debug.gif).* | *RAM-POKED (score set to 95,000) and FAULT-INJECTED read. [Debug version](../media/read-glitch-x95-debug.gif).* |

This shows only that the mechanism works, not that boards did it.

### What would tell the two apart

- **Letters in the score.** Before the first kill the start race often shows letters; the read
  glitch never does. After a kill both show decimal digits, so letters can only appear in a game
  that ends, or is photographed, before its first kill. A photo of a letter score with a low byte
  of 00 would point to the start race.
- **Which values turn up.** The start race, after a kill, gives 70 and 96 far more often than
  any other value (section 7 and the table above). A larger photo record would test that.
- **When the top byte goes wrong.** The start race sets it on the first frame of a game, before
  any kill. A read glitch sets it at a kill, mid-game. A witness, or a machine logged during play,
  would settle it.
- **The POKEY test** (below): if a real chip cannot give the needed values, the start race is
  ruled out.

## Side findings

- **The set MAME labels cocktail guards exactly this byte.** `bzonec` has extra code in its interrupt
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
  Run 4's single session (200 emulated hours and 194 games in one MAME process) raised no flag
  either; the vector timer wrapped once in it.

## How much was tested

All in MAME 0.285. Full details in [docs/REPORT.md](REPORT.md).

| Run | Emulated hours | Games | What it covered | Result |
|---|---|---|---|---|
| Run 1 | 72.8 | 2,118 | Natural play and forced saucer, missile, death and bonus-life sequences (`bzonea`) | No unexplained score write |
| Run 2 | 410.5 | 11,744 | All three ROM sets, random DIPs, Start and coins at random sub-frame times, scores parked near 100,000 boundaries (RAM-poked, labelled) | No unexplained score write; found the start race (110 writes to the enemy kill counter) |
| Targeted and test runs | 17.9 | 26 | Brute force of kill sequences, the bzonec guard, the protection checks, detector self-tests | Nothing reaches the top byte |
| Coverage replays | 18.8 | 509 | Run 1 again with instruction coverage (85% of code executed) | |
| Read-glitch injection | 2.7 | 45 | Forced bad reads in the score add (FAULT-INJECTED) | Every case matched the model; gives the field picture |
| Run 3a | 54.1 | 399 | Start presses timed into the race window (36,980, stock POKEY), RAM fault census (FAULT-INJECTED), one session of 19.6 emulated hours | Stock POKEY never hits the score |
| Run 4 | 503.8 | 4,178 (start-race chunks not counted) | Modelled POKEY at game start and in natural play (MODEL-INJECTED), fault census, stock play, 24-hour session | Start race measured for seven modelled behaviours; values after a kill favour 70 and 96; no unexplained write in stock play; one fault-injected case of the field picture, on a simulated board that also reset often |

## What would settle it

Capture the three random-number reads a real POKEY gives straight after the game's reset. Two
routes:

- **A Battlezone board and a logic analyser.** Trigger on the write of `$07` to SKCTL (`$182F`) at
  game start and record the data bus on the next three reads of RANDOM (`$182A`), about 42, 96
  and 221 clocks later, over many starts, power-ons and temperatures.
- **An Atari 8-bit computer.** The 400, 800, XL and XE use the same POKEY, clocked 1:1 with the
  CPU as on the Battlezone board. A small test program,
  [pokey-reset-test v1.2](https://github.com/MarkHawk/pokey-reset-test/releases/tag/v1.2), writes
  SKCTL 0 then 7 and reads RANDOM at the same clock offsets. The display DMA must be off and
  ANTIC's memory-refresh cycles allowed for, so the read timing is exact. It needs no arcade
  board, and with a complete reset one good result settles the offset for every machine. So far it has been run in MAME and, as v1.1, in Altirra:
  **not yet on a real Atari.**

**What each pokey-reset-test verdict would mean.** The program judges danger from the reads at
clocks 96 and 221 (see "Which read matters"). With a complete reset, a working chip's verdict speaks for the POKEY design, not just
for that chip. How exactly it carries to Battlezone boards (to within about one clock) is
interpretation, resting on the two machines driving POKEY the same way ([docs/after-phaeron.md](after-phaeron.md), section 0).

- **INNOCENT.** The chip resets its generator at a fixed offset that does not give TEMP1 = `$88`.
  A Battlezone board with that chip could not glitch by the start race. If a real chip comes
  out INNOCENT, the start race loses its footing and the read glitch, still unproven, becomes
  the leading candidate.
- **MATCH.** The chip's values at clocks 96 and 221 give the dangerous pair, on every trial or
  only some (a fixed offset of -14, -2 or +7 does it on every trial). A board
  with that chip could corrupt the score at game start, so the start race is physically possible.
  It would not show the race caused the photographed scores, and the read glitch stays open. With a
  complete reset every machine would then match, at about every 3 weeks per machine (section 6):
  too common for "extremely rare", so the rarity would need another explanation.
- **OTHER BEHAVIOUR.** No fixed-offset fit, not MAME-like and no dangerous pair: for example a
  generator that does not reset, a different start state, or readings that wobble between trials.
  After Avery Lee's explanation none of these is expected from a working chip, so this points to
  a faulty chip or marginal timing on that machine. The raw data and the deep scan show which.
- **MAME-LIKE BEHAVIOUR.** RANDOM held between updates, as MAME's POKEY does. A real chip is not
  expected to do this, so it points at an emulator or a fault in the run, and it says nothing
  about how the chip resets.

Two lines on the verdict screen are checks, not verdicts:

- **The timing self-check.** `TIMING CHECK: OK` shows the program ran with correct timing on that
  machine: all 19 groups of sweep clocks, split by how many memory-refresh cycles fall between the
  reset and the read, fit the same offset. A `TIMING SPLIT` points at the program's timing, not the
  chip, and never changes the verdict; `NOT POSSIBLE` means the result has no fixed offset to check.
- **The 9-bit line** is information only. It looks for the run `00 DF EE 16 B9` with the generator
  in 9-bit mode. That pattern's only source is the Altirra Hardware Reference Manual (section 5.5,
  "9/17-bit noise generator"), which does not say it was checked on hardware, so `NOT SEEN` is not
  a fault.

**If you own an Atari 400, 800, XL or XE**, please run it and report the result, whatever it is,
through the [pokey-reset-test issue form](https://github.com/MarkHawk/pokey-reset-test/issues/new?template=result.yml)
or the forum thread for the test.

`tools/pokeymodel.py --identify R1 R2 R3` classifies a capture. What it predicts for each
behaviour, for reads at clocks 42, 96 and 221 (the third read is at 221 on every start with the
interrupt-counter bit set, the only starts that can glitch; 219 on the others):

| Behaviour | Reads predicted | `--identify` reports | What it would mean |
|---|---|---|---|
| Exact: value at the read clock | `$FF $EC $E8` | offset +0, exact | The race cannot reach the score; the read glitch becomes the leading candidate |
| Fixed offset of -2 clocks | `$FF $B3 $A3` | offset -2 | Dangerous on every start: every 2 to 3 weeks on every machine, too common for the accounts |
| Fixed offset of +7 clocks (Altirra's model) | `$F9 $63 $C7` | offset +7 | Dangerous on every start, as at -14 and -2 |
| Another fixed offset, for example -3, -1, +1 | `$FE $67 $47`, `$FF $D9 $D1`, `$7F $F6 $F4` | offset d | The race cannot reach the score (from -20 to +20, only -14 and +17 are also dangerous) |
| A different start state (one chip) | the same three values on every start, but not one of the above | another start index | Not expected from a working chip after a complete reset: points to a fault (the earlier "1 chip in 32" is ruled out) |
| Reset ineffective, free-running | different values on every start, each a run of the polynomial | another start index, changing | Not expected: the reset is complete, so this points to a fault |
| Edge between -3 and -2 | mostly `$FE $67 $47`; now and then one read a clock later (`$FF` first, `$B3` second or `$A3` third) | offset -3, with some captures fitting no single position | Dangerous only when the second read is late (`$FE $B3 $47`); rate set by the board, perhaps by temperature (marginal timing; Avery Lee has not seen it move RANDOM) |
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
- **Avery Lee**, for [Altirra](https://www.virtualdub.org/altirra.html): the emulator, whose
  result is discussed in [docs/altirra-check.md](altirra-check.md), and its source (version
  4.40, GPL) and Hardware Reference Manual, read to check the POKEY and ANTIC timing, and for
  explaining how POKEY's init mode clears its generators (December 2026), which settles that the
  reset is complete and the same on every chip ([docs/after-phaeron.md](after-phaeron.md)). No Altirra code is used in this
  repository.
- The contributors to the Arcade Museum
  [score-bug photo album](https://forums.arcade-museum.com/media/albums/bz-score-bug-glitch-pics.841/).

The investigation, the test harness and this write-up were built with the help of Claude, an AI
assistant made by Anthropic.

## This repository

- [docs/REPORT.md](REPORT.md): the technical report.
- [docs/hex-rendering.md](hex-rendering.md): how hex digits in the score render (RAM-POKED
  screenshots).
- [docs/start-timing.md](start-timing.md): when to press Start (in MAME and modelled), and
  why a report of 300,000 at the start of a new life is not explained by the start race (code).
- [tools/](../tools/): the MAME Lua harness, the Python models and the run controllers;
  [tools/REPRODUCE.md](../tools/REPRODUCE.md) says how to run them.
- [media/](../media/): the GIFs above, each labelled as modelled POKEY, RAM-poked or fault-injected,
  and the three stills for docs/start-timing.md (one stock, two FORCED IN MAME).

No ROM images or ROM-derived files are included. To reproduce anything you need your own copies of
the Battlezone ROM sets for MAME.

Code is under the [MIT licence](../LICENSE). Text in README.md and docs/ is under
[CC BY 4.0](../LICENSE-TEXT.md). The GIFs and screenshots show the game's screen, which remains
Atari's copyright; they are included for commentary and are not covered by either licence.
