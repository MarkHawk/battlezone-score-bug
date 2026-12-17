# When to press Start: timing the start race, and the new-life report

16 December 2026. bzone and bzonea (bzonec has a guard on HITS+1 and is immune by this route in
MAME, [REPORT](REPORT.md) sections 5 and 6.4). Addresses are bzonea; bzone is the same in this
code. Section numbers below refer to [REPORT.md](REPORT.md).

Labels used throughout:

- **code**: read from BZONE.MAC and a disassembly of bzonea (ROM-derived, so not included here;
  [tools/REPRODUCE.md](../tools/REPRODUCE.md) says how to make one from your own ROMs).
- **in MAME**: measured in stock MAME 0.285 with inputs only (coins, one Start press), no pokes.
- **modelled**: what would follow if a real POKEY behaved like one of the dangerous behaviours of
  REPORT section 8 (behaviour (b) of run 4, section 9; run 4's (c) case acts the same at game
  start but is now ruled out as a cause, section 8). Run 4 replaced every RANDOM read
  with that model (MODEL-INJECTED). Nothing here was measured on a real POKEY.
- **FORCED IN MAME**: the score byte was poked (RAM-POKED). Only section 1.8 has this label.

**The important caveat.** In stock MAME the start race never touches the score. ROBCHK's RANDOM
reads after the SKCTL reset come out as `$FF $FF $EC`, so TEMP1 is `$8D` or `$44` and never
`$88` (REPORT section 7). Everything below about "odds" applies only to a cabinet whose POKEY behaves
in one of the dangerous ways after the game-start reset. On a cabinet whose POKEY behaves as MAME
does, no timing of Start makes any difference.

## 1. The best moment to press Start

### 1.1 How Start is read (code)

- The NMI runs every 6,144 CPU cycles (4.06 ms, 246 times a second; BZONE.MAC NMI: `INC $INTCT`
  at `$5595`, and "end of frame (64 ms)" every 16 ticks).
- On every tick in attract it reads Start directly: `LDA $1828` / `AND #$20` at `$563C`
  (`ALLPOT AND START` in the source). It does this only when ATRACT is positive (`$5602`), not
  during initials entry (GOVER bit 7, `$560B`), and only with a credit or on Free Play.
- There is no latch, no edge check and no debounce in the code. The first tick that sees the
  button down starts the game. That tick runs the start path: SKCTL = 0 at `$5654`, HITS
  cleared at `$565F`-`$5665`, SKCTL = 7, then `JSR ROBCHK` (`$567E`).
- `$1828` is POKEY's ALLPOT register (POKEY sits at `$1820`-`$182F`). In MAME, bzone's POKEY reads
  it through `allpot_r`, which returns the IN3 input port, so the read gives the switch state at
  that moment (seen in a copy of MAME's `bzone.cpp` and `bzone_a.cpp`; that copy's version was not
  checked against 0.285). An earlier version of this note said MAME maps `$1828` as a plain input
  port; that line belongs to another driver's map. Whether a real board's POKEY pot circuitry
  delays the switch was not checked.

**Does pressing repeatedly help? No (code).** Only one press counts: the first tick that sees
Start with a credit. After that ATRACT is negative and Start is ignored until the game ends.
Tapping, holding and hammering all give one draw per game started. The tick the game starts on is
set by the moment the switch closes. That moment has 4 ms resolution, far finer than a person can
aim, so a press is in effect a random tick within the moment you choose.

### 1.2 Which ticks are window ticks (code, in MAME)

A tick is a window tick when it interrupts the main line while TEMP1 holds an object index. There
are two windows (REPORT section 6.2):

- **M.SET** (`$6314`-`$634E`, with SIN and COS called from it). The callers M.FOR1, M.REV and
  BAKOUT then store with X = TEMP1. In attract it is called by MOTION, which drives the player's
  view forward or back every main-loop frame (BZONE.MAC MOTION: `JSR M.FOR` / `JSR M.REV` with
  X = 0, skipped while LOGO is set), and by the robot tank.
- **The math-box object check** (`$68D7` `STX TEMP1` ... `$6992` `LDX TEMP1`, called from
  `$68D6`). BAKOUT follows it only when there is a collision. The robot tank calls it every frame.

The two parts are not equally dangerous. Run 4 logged, for each Start press, which window part it
interrupted. Pooled over all run 4 start-race (`llstart`) chunks (MODEL-INJECTED):

| Window part | Window starts | TEMP1 = `$88` | HITS+1 non-zero at start | Glitch per `$88` start |
|---|---|---|---|---|
| M.SET (and SIN/COS called from it) | 114,810 | 21,517 | 20,592 | 0.957 |
| Math-box object check | 806,000 | 151,120 | 12,080 | 0.080 |

So 12% of window ticks (the M.SET part) produce 63% of the glitches. An object-check tick leads
to a store on HITS+1 only when BAKOUT then runs.

### 1.3 Window ticks by attract phase (in MAME)

Sources:

- **Phase shares and lengths**: a MAME Lua tap that logs the attract phase of every NMI tick
  (not included in this repository), 12 runs of 900 s from 10 December (bzonea and bzone,
  seeds 1-6, one game each). 2,402,290 NMI ticks in phases that accept Start, 34,595 of them
  window ticks.
- **The split by window part**: a second Lua tap that logs every window tick (not included in
  this repository), 16 December, one 900 s run per set (bzonea, bzone). This tap uses no random
  numbers, so different seeds give identical runs; one run per set is all there is.

| Phase (what is on screen) | Length | Window rate (of its ticks) | Share of window ticks | M.SET part | Share weighted by danger |
|---|---|---|---|---|---|
| Battlefield view in the cycle, between logo and table (GAME OVER and flashing PRESS START once a game has been played) | 16.8 s | 2.13% | **56.6%** | 14.8% | **70.8%** |
| BATTLEZONE logo over the field | 13.3 s (14.05 s full) | 1.50% | 33.2% | 4.3% | 17.5% |
| GAME OVER screen right after a game | about 60 s (55.6-65.9) | 1.79% | 9.2% | 25.1% | 11.7% |
| First battlefield view after power-on | 17.4 s | 0.67% | 1.0% | (too few) | (too few) |
| High-score table | 8.3 s | **0%** | **0%** | n/a | 0% |
| In play, initials entry | | Start ignored | n/a | | |

The steady attract cycle is table, logo, field: about 38.4 s. The "weighted by danger" column
uses the window-part counts from the second tap and the run 4 glitch rates above
(0.957 and 0.080).

Why the phases differ (code):

- **Table**: the main loop jumps to DISTBL and does not run MOTION or ROBOT. No window ticks.
- **Logo**: MOTION returns at once while LOGO is set, so the view does not move. Only the robot
  tank's object check runs, which is almost all the low-danger part.
- **Battlefield view**: the view drives (M.SET every frame) and the robot moves. This is the
  only phase with plenty of M.SET ticks.

Within the battlefield phases there is no visible sub-moment worth aiming for (in MAME).
Forward and reverse driving (FRAME bit 6) carry similar shares (143 and 158 window ticks in the
first bzonea run). The busiest second of any field had 15-16 window ticks out of about 246, against
an average of about 5. Window ticks fall in about one screen frame in three, all through the phase.

### 1.4 PRESS START shows the other condition (code, in MAME)

To reach HITS+1, TEMP1 must be `$88`, and that needs bit 6 of INTCT (`$3A`) set when ROBCHK tests
it (`BIT $3A` / `BVS` at `$6A4C`). Half of all ticks have it. Bit 6 flips every 64 ticks
(256 ms).

On the battlefield and GAME OVER screens the game draws "PRESS START" (or "INSERT COIN" with no
credit) only when that same bit is set: `BIT $3A` / `BVC` at `$518A`, then `JSR MSGS`
(BZONE.MAC B.END, `13$: BIT $INTCT`). So the flashing PRESS START is a view of the bit that
decides between `$88` and harmless values. It is not drawn during the logo (B.END skips it while
LOGO is set), and the table is a different screen.

The screen lags the bit. Measured on 164 consecutive screen frames of the battlefield view
(bzonea, in MAME), the message appears and disappears about 3 screen frames (about 70 ms) after
the bit changes:

| Screen frames | INTCT bit 6 set in that frame |
|---|---|
| PRESS START lit: 80 | 60 (75%) |
| PRESS START dark: 84 | 19 (23%) |

So a press while PRESS START is lit has the bit set about 75% of the time, against 50% for a press
at a random moment.

### 1.5 Odds per press (modelled)

For a cabinet whose POKEY sits at a dangerous offset, like run 4's behaviour (b) (TEMP1 is `$88` on
every window start with bit 6 set). Since the reset is the same on every chip, that would be every
cabinet ([after-phaeron.md](after-phaeron.md)). Per press = window rate x share of the M.SET part, each part weighted by
its glitch rate x P(bit 6 set):

| When Start is pressed | Per press | About 1 in |
|---|---|---|
| GAME OVER screen just after a game, while PRESS START is lit | 0.40% | 250 |
| Battlefield view, while PRESS START is lit | 0.34% | 300 |
| GAME OVER screen just after a game, any moment | 0.27% | 370 |
| Battlefield view, any moment | 0.22% | 450 |
| Any moment of the steady attract cycle | 0.129% | 775 |
| Logo | 0.088% | 1,130 |
| High-score table | 0 | never |

The window rates are section 1.3's (the 12 attract-phase runs, pooled), the M.SET shares are
from `starttiming.lua`, and P(bit 6) is 1/2 at a random moment and 3/4 while PRESS START is lit
(section 1.4).

The 0.129% row agrees with run 4's measured 0.135% per real start for behaviour (b), which spread
its presses over the whole attract timeline. Best timing gives about 3 times the odds of a press
at a random moment. That is still only about one start in 250 to 300. At an offset that isn't
dangerous the odds are zero whenever you press.

The GAME OVER rows are the least certain. The window rate on that screen varied from 0.78% to
3.23% between the 12 runs (one GAME OVER screen each), so the pooled 1.79% has an uncertainty of
roughly a seventh either way.

**Correction (17 December).** An earlier version of this table took its window rates from the two
`starttiming.lua` runs instead of section 1.3. Those two runs are identical (the script uses no
random numbers, and bzone and bzonea run the same attract code), so they hold one GAME OVER
screen, whose window rate was 1.46%. That gave 0.33% for the lit GAME OVER press, 0.35% and 0.23%
for the battlefield view, 0.125% for the attract cycle and 0.07% for the logo. The 12-run rates
are the larger sample and the ones section 1.3 shows.

### 1.6 Plain advice

> Updated 17 December. The first real-hardware result (an Atari 130XE, offset +7) and Atari's
> schematic predict that every real Battlezone sits at a dangerous offset, so this applies to any
> healthy cabinet ([real-hardware-1.md](real-hardware-1.md)). That is a prediction: it has not been
> seen on a Battlezone board yet. In MAME it never happens. To try it on a real machine (Free Play
> saves coins): a hit shows as a score of 100,000 or more before any kill, sometimes with letters
> in it, and in about 40% of hits it becomes about 7 or 9.6 million at the first kill.
>
> - Don't press during the high-score table: it can never fire there.
> - The logo is poor: about two fifths of the chance of the battlefield view.
> - Best: the GAME OVER screen just after a game, or the battlefield view later in the attract
>   cycle (the view driving about), pressing Start **while PRESS START is lit**, ideally just as it
>   lights up.
> - Pressing again or holding the button changes nothing: only the first press that starts the
>   game counts.
> - Even then it is about 1 game start in 250 to 300, and you can't aim finer than that: the race is
>   decided by which 4 ms tick your press lands on.

### 1.7 When to press, over one attract loop (in MAME, stock bzonea, no pokes)

![One attract loop, captioned when to press Start and when not to](../media/start-now.gif)

*In MAME 0.285, stock `bzonea`, inputs only, no pokes. One full attract loop: logo, battlefield
view, high-score table, back to the logo (39.4 s at 10 frames a second, native size). The caption
is driven by the game's own state, not by eye: the phase (DSPLAY `$033C` and LOGO `$034B`) and
bit 6 of `$3A`, the bit both the flashing PRESS START and ROBCHK test. The state is taken two
screen frames before each picture, because the screen shows a change about two frames late. On
the battlefield view, 160 of 166 frames' captions agree with whether PRESS START is visible; the
other six are at the moments it switches. Captions: PRESS START NOW (battlefield view, PRESS
START lit), WAIT FOR PRESS START (lit off), LOW CHANCE (logo), DON'T BOTHER: CAN'T TRIGGER HERE
(table). In stock MAME nothing happens to the score whenever Start is pressed, because MAME's
POKEY never gives TEMP1 = `$88` (see the caveat at the top). These are window moments, not a
glitch.*

### 1.8 What a hit would look like (FORCED IN MAME)

These images do not show the race. They show where a stray top byte leads, with the byte put
there by hand.

![FORCED IN MAME: bzonea at 7,007,000 just after a saucer kill](../media/2-forced-ingame-7007000.png)

*FORCED IN MAME (RAM-POKED), MAME 0.285, `bzonea` (rev 1). HITS+1 (`$B9`) was set to `$6A` on
the first frame of the game (a Lua tap driving a play bot, seed 9, 5 lives; not included in this
repository). The bot's first kill re-added it in decimal to `$70`, and a saucer kill took the
score to 7,007,000. Shot 0.1 s after that kill.*

![FORCED IN MAME: the same game ended, initials ZIG on the high-score table](../media/3-forced-table-ZIG.png)

*FORCED IN MAME (RAM-POKED), the same game. The bot stopped on its last life, the game ended by
itself and ZIG was entered. The table was never poked. Rev 1 draws one tank per 100,000, so the
row runs off the right edge.*

![FORCED IN MAME: bzonea at 9,602,000 just after a kill](../media/4-forced-ingame-9602000.png)

*FORCED IN MAME (RAM-POKED), MAME 0.285, `bzonea` (rev 1), seed 8, 5 lives. HITS+1 was set to
`$96` on the first frame of the game. That is the start value run 4 most often left for a 96
result: a first kill (no carry) re-adds `$96` unchanged, and no other start value gives `$96`. It
was 3,230 of run 4's 32,672 glitches, second to the 9,977 that became `$70`. One 2,000-point kill
took the score to 9,602,000. Shot 0.1 s after that kill. None of the six seeds tried gave a second
kill. From the code, a non-zero HITS+1 makes the enemy tank always attack (ROBOT, "IF HE'S GOOD":
`LDA HITS+1` / `BNE R.ATCK`) and lets ROBCHK send missiles from the start (`LDA HITS+1` /
`BNE 10$` skips the score threshold). Interpretation: that is why the bot got no second kill.*

![FORCED IN MAME: the same game ended, initials ZIG at 9,602,000](../media/5-forced-table-ZIG-9602000.png)

*FORCED IN MAME (RAM-POKED), the same game: it ended by itself, ZIG was entered and the table was
never poked.*

### 1.9 Landmarks in the gunsight? (in MAME, stock bzonea, no pokes)

Question: can a player use something on screen, such as the pyramid passing through the gunsight,
as a repeatable cue to press Start?

**Method.** Every screen frame of the attract loop in the GIF in section 1.7. In each battlefield frame,
green pixels were counted inside the gunsight below the horizon (x 281-358, y 244-281 of
640x480), where neither the PRESS START text nor the mountains reach. A pass is a run of frames
with 6 or more such pixels; one frame of each pass was then looked at to name the object. PRESS
START lit means `$3A` bit 6 set two screen frames earlier, as in the GIF (section 1.7). Times are from the start
of the loop (the logo appears at 0 s; the battlefield view runs from 13.85 s to 30.43 s).

| Time into loop | In the sights | Object | PRESS START lit | Window ticks / NMI ticks |
|---|---|---|---|---|
| 13.88-14.39 s | 0.54 s | small pyramid and a low box, as the view appears | some (12 of 22 frames) | 0 / 132 |
| 15.19-15.51 s | 0.34 s | only the edge of a mountain (not an object) | some (8 of 14) | 0 / 84 |
| 18.02-19.61 s | 1.61 s | a large, close pyramid | some (34 of 66) | 3 / 396 (0.8%) |
| 25.17-26.90 s | 1.76 s | pyramid | some (38 of 72) | 9 / 432 (2.1%) |
| 27.97-29.04 s | 1.10 s | pyramid | some (24 of 45) | 5 / 270 (1.8%) |
| 30.19-30.41 s | 0.24 s | low box at the right edge of the sight | none (0 of 10) | 0 / 60 |

The whole battlefield view in this loop: 46 window ticks in 4,074 (1.1%). The average over the
12 attract runs was 2.1%, so one loop varies a lot. The window counts in single passes are far
too small to rank them.

**PRESS START is never lit for a whole pass.** It flashes on and off every 256 ms. Every pass
longer than half a second spans both lit and dark stretches. Being in the sights adds nothing to
"press while PRESS START is lit".

**The demo does not follow the same path every loop (in MAME, and from the code).** The same
moment of the next loop's battlefield view (8-11 s into it) shows other mountains and another
object in another place. The length of the battlefield view also changes from loop to loop
(16.91 s, then 16.58 s). From the code: in attract, MOTION drives the view forward or back by
FRAME bit 6, and turns it according to the robot tank's position (`BIT TPOSX+3`, the robot's
X high byte). The robot steers using RANDOM (`$182A`). The player's position and heading carry
on from loop to loop: nothing in the attract cycle resets them. So the scenery passing through
the sights is different in every loop. A MAME run repeats exactly only because its inputs and
timing are identical from power-on.

**Recommendation: no landmark.** None of the objects is a repeatable cue. They pass through the
sights at different times in each loop, and PRESS START is lit for only part of each pass. The
cue that does carry over is the one in section 1.6: on the battlefield view, press while PRESS
START is lit.

## 2. The new-life report

Report: 300,000 awarded for hitting a missile at the very start of a second life, mid-game.

**What runs when a new life starts (code).** When the crack sequence ends and GOVER is 0, WNSHLD
(BZONE.MAC, `13$`) runs in the main line from `$5222`. It sets ACTION, RGOAL and the player's
position with direct stores (`STA $2D`, `$31`, `$2E`, `$32`; X = 0), checks for a collision with
an object (`JSR $68D6`), then sets OBJCOL, EIRNGE and TANGLE. It then calls ROBCHK (`$69BE`) or
TANKCK (`$69E8`) and jumps back into the main loop at `$5159`.

`tools/writeset.py`, run on a bzonea disassembly from `$5222` to `$5159`, lists every RAM write
reachable from it (403 instructions, following JSRs):

- **No SKCTL write.** The only SKCTL writes in the program are in the NMI start path
  (`$5654`, and `STA SKCTL` before `JSR ROBCHK`, BZONE.MAC 1181 and 1199).
- **No write to HITS or HITS+1** (`$B8`, `$B9`). ROBCHK reads HITS+1 (`$69C2`, to choose the robot
  type), but never writes it.
- TEMP1 (`$08`) is written by ROBCHK and the object check, but none of these writes is followed by
  an indexed store through it on this path.
- RANDOM (`$182A`) is read several times. These reads are in the main line at no fixed distance
  from any POKEY reset, so they are ordinary random numbers.

**Can the race fire there? No (code).** The race needs an NMI to rewrite TEMP1 while the main
line holds an index in it. During a game the NMI skips the start path: ATRACT is negative, so the
test at `$5602` branches past it. The rest of the NMI touches only coin and sound variables
(code). The new-life ROBCHK runs in the main line, finishes, and the motion code then loads
TEMP1 itself before using it.

**So the new-life report is not explained by the start-race theory.** Interpretation: a jump of
exactly 300,000 means HITS+1 went up by 3 in one add. Of the mechanisms in REPORT, the closest is a
bad read of HITS+1 during the score add (REPORT section 10). It was not tested for this case here.

## 3. Files and runs

- The two Lua taps (attract phases; every window tick with its part, INTCT bit 6 and FRAME bit 6,
  per-frame tick counts and snapshots) and the script that captioned the images are not included
  in this repository. The tap runs for this note were inputs only; the two FORCED IN MAME images
  are the only poked runs.
- [tools/writeset.py](../tools/writeset.py): the RAM-write listing in section 2.
- Run 4 window-part counts: from the run 4 start-race (`llstart`) trial logs (column `ctx_pc`).
  Run 4 is described in REPORT section 9.
- MAME time used for this note: about 6 minutes of runs.
