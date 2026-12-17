# Battlezone (Atari, 1980): the million-point score bug. Technical report

This is the cleaned-up report behind the [README](../README.md). It keeps what supports the
conclusions; dead ends are cut down to a sentence each.

Conventions:

- **Fact** means read from the code or measured in MAME 0.285. **Interpretation** is labelled as
  such. Nothing here was run on real hardware.
- Labels on dynamic results: **inputs only** (the harness only presses buttons), **RAM-POKED**
  (the harness wrote game memory), **FAULT-INJECTED** (a hardware fault was simulated),
  **MODEL-INJECTED** (POKEY's random reads were replaced by a model of a real chip).
- Addresses are `bzonea`'s unless marked. Source line numbers refer to `BZONE.MAC` in the
  [historicalsource repository](https://github.com/historicalsource/battlezone), with line
  endings normalised (`sed 's/\r$//' | tr '\r' '\n'`). Short source quotes are from that
  repository, copyright Atari.
- The harness is in [tools/](../tools/); [tools/REPRODUCE.md](../tools/REPRODUCE.md) says how to
  run it.

## Contents

1. ROM sets and the source
2. The score in memory
3. The field reports
4. Software paths ruled out
5. The guard on HITS+1 in the set MAME labels cocktail
6. The start race
7. POKEY in MAME
8. The POKEY what-if model
9. Lifelike-POKEY runs (run 4)
10. The alternative: a bad read in the decimal add
11. RAM faults: the census and the self-test
12. Long uptime
13. Test ledger
14. Open questions

## 1. ROM sets and the source

- The historicalsource ROM images are identical to MAME's **`bzonea`** ("Battle Zone (rev 1)"),
  although the repository's file is named `036414.02`. MAME's `bzone` (rev 2) differs only in the
  tank icons drawn on the high-score table for scores over 100,000 (the `$5000` ROM: one byte at
  `$5340` and the block `$54A8-$553C`; rev 1 draws up to ten icons per entry, scaled by the
  100,000s byte, rev 2 draws one). No
  scoring or collision code differs.
- **`bzonec`** (the set MAME labels cocktail) is a separate build: about 14,000 bytes differ and the zero-page layout
  moves, but the scoring and collision routines are the same logic, and HITS is still `$B8`. It
  adds a two-player save and restore and a guard on HITS+1 (section 5). Which Atari revision it
  is: not found in the sources checked.
- `dsrtwars` (Desert Wars) is a bootleg of rev 2 with the same scoring code.

## 2. The score in memory

The RAM map was computed from the source's storage declarations and checked against every
global in `BZONE.MAP` and by watching writes in MAME.

| Name | Address | Notes |
|---|---|---|
| TEMP1 | `$08` | scratch; the motion code keeps an object index here (section 6) |
| TPOSX / TPOSY | `$2D` / `$31` | player (+0) and enemy (+2) positions, 16-bit |
| INTCT | `$3A` | NMI counter |
| **HITS** | **`$B8`** | `$B8`/`$B9`: player score, BCD, in thousands. **HITS+1 (`$B9`) holds the 100,000s and 1,000,000s digits.** `$BA`/`$BB`: the enemy's kill count, never shown |
| LIVES | `$CC` | |
| SAUCER | `$DE` | saucer present |

The scoring code, SHRTCK (source lines 2340-2360), for tanks, super tanks and missiles:

```
18$: LDA ZX,HITS / STA TEMP1 / LDA ZX,HITS+1 / STA TEMP1+1
     TXA / BNE 4$                     ; X != 0: the enemy scored, add 1
     LDA I,2 / BIT R2D3FL / BMI 90$   ; missile: 2
     JSR TR7CHK / LDA I,3 / BCS 90$   ; super tank: 3
4$:  LDA I,1                          ; tank: 1
90$: CLC / SED / ADC ZX,HITS / STA ZX,HITS
     LDA ZX,HITS+1 / ADC I,0 / CLD / STA ZX,HITS+1
```

The saucer award (SAUCHK, 2478-2507) is a non-indexed decimal add of 5. Only these two adds, the
game-start clear in the NMI and the power-on clear write the player's score (fact: a recursive
code/data split of the whole ROM, `tools/storescan.py`, and a write tap in MAME).

## 3. The field reports

The [Arcade Museum score-bug album](https://forums.arcade-museum.com/media/albums/bz-score-bug-glitch-pics.841/)
had 23 photographed scores when examined. Which machine each photo came from is not known, and
the high-score table resets at power-off. As (HITS+1 / HITS):

| HITS+1 | HITS | Shown as | | HITS+1 | HITS | Shown as |
|---|---|---|---|---|---|---|
| 96 | 02 | 9,602,000 | | 31 | 02 | 3,102,000 |
| 96 | 00 | 9,600,000 | | 04 | 06 | 406,000 * |
| 52 | 17 | 5,217,000 | | 01 | 20 | 120,000 * |
| 62 | 04 | 6,204,000 | | 84 | 26 | 8,426,000 |
| 45 | 17 | 4,517,000 | | 84 | 07 | 8,407,000 |
| 45 | 37 | 4,537,000 | | 55 | 01 | 5,501,000 |
| 35 | 04 | 3,504,000 | | 17 | 22 | 1,722,000 |
| 12 | 07 | 1,207,000 | | 44 | 04 | 4,404,000 |
| 10 | 11 | 1,011,000 | | 23 | 03 | 2,303,000 |
| 70 | 03 | 7,003,000 | | 21 | 03 | 2,103,000 |
| 70 | 04 | 7,004,000 | | | | |
| 70 | 05 | 7,005,000 | | | | |
| 70 | 06 | 7,006,000 | | | | |

\* 120,000 and 406,000 could be genuine scores. The values are a transcription of photos.

Observations: only HITS+1 is ever wrong; the low byte is always an ordinary short game (00-37
thousand); every HITS+1 value is valid BCD; `$70` is in four photos and `$45`, `$84` and `$96`
in two each.

Valid BCD is what any wrong HITS+1 becomes once a kill has been scored: the add re-adds HITS+1
in decimal mode (`ADC I,0` above, even with no carry in), which turns any byte into a valid BCD
pair (section 10). So the photos being all-BCD does not by itself rule any cause in or out; an
earlier draft argued from it, with probabilities such as 0.39^17 for random bit flips, and that
argument has been dropped. Single flips from `$00` give only powers of two, and a stuck bit on one
board cannot explain the same `$70` in four photos unless they all come from that board, which is
not known.

## 4. Software paths ruled out

Each was checked statically and then forced or watched in MAME (runs 1 and 2, section 13). One
line each:

- **Odd X in the indexed add.** Every route sets X to 0 or 2 first, every subroutine on the path
  preserves or resets it, and the NMI saves and restores it. Even X = 1 would give +100,000 per
  kill (the odd-X path awards 1), not the reported values. Debugger breakpoints on odd X never
  fired.
- **Decimal flag left set by the NMI.** The NMI executes only flag-independent instructions
  before its `CLD`; RTI restores P.
- **Scratch bytes overlapping arrays.** The overlaps are deliberate interleaving (each 2-entry
  array's element +2 is a scratch byte's second byte), and only the arrays use those bytes in play.
- **Saucer kill then missile kill.** One shell cannot score twice (the enemy check runs first and
  skips the saucer on a hit; the shell is then disarmed). A fuzzer that keeps the shell alive and
  places the enemy 1-44 collision passes down its path (RAM-POKED, stricter than the real game)
  forced 1,976 saucer-then-kill sequences: every award was legal.
- **Enemy shell kills the saucer; kill on the frame of a death; kill on a bonus-life frame.**
  Forced 1,549, 760 and 70 times respectively; no score change outside the legal awards.
- **Invalid BCD.** Every write to HITS is a decimal add of valid operands; the score wraps from
  9,999,000 to 0. The nine "odd awards" seen in run 1 were all such wraps in fuzz chunks.
- **Other code writing HITS+1.** The high-score insertion, the "cheap trick" in HISCRE, NEWLIF
  and the ram-kill add only read HITS+1 or write other bytes.
- **Indexed stores that could reach `$B9`.** The ROM has 106 store instructions whose effective
  address can equal `$B9` for some index. Instrumented in MAME, only the two legal ones ever
  produced it in run 1. The two that store `$70` (an explosion counter) need X = `$AA`; X was
  always 0 to 2.
- **Copy-protection checks.** TRAP1, TRAP2 and the FINISH check store only to fixed addresses
  (a wrong value costs credits, freezes the super bonus or breaks the display); none writes HITS.
- **Game start during the high-score insertion.** A real window exists, but every value it can
  write to HITS+1 is 0.

Coverage (run 1 replayed with a breakpoint on every instruction): 3,642 of 4,272 decoded
instructions executed (85%). The rest is self-test, other languages, other coin modes, and the
attract logo, which the run-1 bot never waited for. Runs 2 and later cover most of those.

## 5. The guard on HITS+1 in the set MAME labels cocktail

Fact (`bzonec`, in the NMI at `$4F19-$4F30`, every 4 ms): HITS+1 is compared with a per-player
shadow byte (`$0383` or `$038A`, chosen by the player index at `$0372`). If the binary difference
is 0 or 1 the shadow is updated; otherwise HITS+1 is restored from it:

```
4F1C  LDA $B9       ; HITS+1
4F1F  SBC $0383,X   ; minus the shadow (binary)
4F22  LSR
4F23  BNE 4F2D      ; changed by more than +1: restore
4F2D  LDA $0383,X
4F30  STA $B9
```

Facts:

- No other code writes the shadow bytes, apart from the game-start and power-on clears.
- Measured in MAME (RAM-POKED to 999,000, then natural play): a kill carried HITS+1 from `$09` to
  `$10` (a binary +7), and 3.2 ms later the guard put `$09` back. So in `bzonec` a score cannot
  pass 999,999; it drops by 100,000 instead.
- The guard is not part of the copy protection (it uses neither TRAP variable and reads only
  RAM). It is absent from `bzone`, `bzonea`, `dsrtwars` and the historicalsource tree.

Interpretation:

- A guard on exactly this byte, added in a later build, is supporting evidence that Atari saw
  HITS+1 go wrong. Nothing says why it was added.
- It defends against a wild write to HITS+1, but a bad value in the shadow or the player index
  would be stamped onto HITS+1 and kept.
- In a two-player game the swap code changes the index and HITS+1 in separate instructions; an NMI
  between them could carry one player's 100,000s digit to the other. Not tested.

## 6. The start race

### 6.1 How it was found

Run 2 pressed Start at random sub-frame times in attract and logged 110 notes: unexpected writes
to HITS+2/HITS+3 (the enemy's kill count). Facts:

- Every one was written by the tank-motion code (`STA $2D,X` / `STA $2E,X`, TPOSX) with
  X = `$8D`, so `$2D + $8D = $BA`.
- The motion code keeps its object index in TEMP1 (`$6312 STX $08`, then `LDX $08` before the
  stores).
- Each note was in the same frame as an NMI game start that had interrupted that routine.
- The NMI's start path calls ROBCHK (the enemy reset), which writes TEMP1.

### 6.2 The windows

- **M.SET** (`$6310`) does `STX TEMP1` at `$6312`, calls SIN and COS, and reloads X from TEMP1 at
  `$632F` and `$634E`. Its callers then store with that X: M.FOR1 (`$6359-$636C`), M.REV
  (`$6377-$638A`) and BAKOUT (`$63BC-$63C8`), writing TPOSX, TPOSX+1, TPOSY and TPOSY+1.
- A second window in the maths-box position routine: `STX TEMP1` at `$68D7`, `LDX TEMP1` at
  `$6992`, then BAKOUT.
- Length (`tools/msetwin.py`): 151 to 226 CPU cycles per M.SET call, depending on the angle,
  out of a 6,144-cycle NMI period. The share of NMI ticks that interrupt one of the two windows
  depends on the attract state. Measured: 0.64% to 0.9% in the earlier attract measurements
  (about 10,600 consecutive ticks, `bzonea`); 0.49% in a short lifelike-POKEY build test (36 of
  7,392 ticks); 0.78% and 1.19% in two single test chunks; **1.39%** over all 32 of run 4's
  start-race chunks (920,631 of 66,294,816 ticks).
- The NMI reads Start on every tick in attract when there is a credit, with no debounce, so
  which tick starts the game is set by when the button is pressed.

### 6.3 What TEMP1 can hold (`tools/temp1.py`)

Under game-start conditions ROBCHK's last write to TEMP1 is the low byte of 3/4 of sin(angle),
halved again when bit 0 of a second RANDOM read is 1. The angle is +/-(RANDOM AND `$0F`), with the
sign from bit 6 of INTCT.

- Over all RANDOM values: 58 possible TEMP1 values.
- **`$88` is the only one that writes HITS+1**: with X = `$88` the TPOSY store `STA $31,X` lands on
  `$B9`. It needs INTCT bit 6 set, the angle read (`$6A47`) with low nibble 3, and the halving
  read (`$6A7D`) with bit 0 set: 2,048 of the 65,536 read pairs.
- `$8D` (low nibble `$F`, not halved) hits `$BA`/`$BB`: run 2's notes.
- `$8B` and `$8C`, which would put other stores on `$B9`, are not reachable.
- With INTCT bit 6 clear, no pair reaches HITS.
- What lands in HITS+1: M.FOR1 writes Y1 (101 possible values, 30 valid BCD), M.REV writes -Y1
  (101 values, 31 BCD), BAKOUT the low byte of the saved Y position (any value). These come from
  the attract tank's motion, not from POKEY.

### 6.4 Confirmation with forced reads (FAULT-INJECTED)

`tools/lua/startrace.lua` with `BZ_PV=1` replaces ROBCHK's two RANDOM reads at game start with
pairs drawn mostly from the `$88` set. `bzonea`, 340 window starts with bit 6 set: TEMP1 `$88` in
211, a store into HITS+1 in 38, HITS+1 still non-zero three frames into the game in 32 (20 valid
BCD, 12 hex). A larger run-3a chunk: 2,116 stores into HITS+1 (644 BCD, 1,472 hex). Most `$88`
starts wrote nothing because the NMI had not landed in the part of the window before X is
reloaded for the store.

In `bzonec` the stray store hit HITS+1 118 times in 342 starts, and every time the guard (section
5) put HITS+1 back 3.4 ms later. **In MAME, `bzonec` is immune by this route.**

## 7. POKEY in MAME

The start path writes SKCTL = 0 and then 7 (`$5654`, `$567B`), resetting POKEY's polynomial
counters just before ROBCHK reads RANDOM 42, 96 and 219 or 221 CPU cycles later (`bzonec`: 43, 97,
220-222). Which of 219 and 221 is set by ROBCHK's own path between the reads (the sign branch on
INTCT bit 6 at `$6A4C` and the angle-dependent SIN call at `$6A57`): 221 whenever INTCT bit 6 is
set (218 for angle nibble 0), 219 whenever it is clear. Run 4 logged 921,000 starts with no
exception. The 714 `bzone`/`bzonea` starts logged with their angle and INTCT (read values
FAULT-INJECTED) agree: 588 at 221, 118 at 219, 8 at 218. The dangerous pair needs bit 6 set, so its
halving read is always at 221. The README's "Which read matters" sums this up, and
pokey-reset-test v1.2 judges danger the same way
([DANGER-RULE.md](https://github.com/MarkHawk/pokey-reset-test/blob/v1.2/docs/DANGER-RULE.md)).

From MAME 0.285's
[`pokey.cpp`](https://github.com/mamedev/mame/blob/mame0285/src/devices/sound/pokey.cpp) (fact):

- POKEY runs at 1.512 MHz, the CPU clock. AUDCTL is `$00` in Battlezone, so RANDOM is bits 8-15 of
  the 17-bit polynomial.
- SKCTL = 0 holds the polynomial at its start state; SKCTL = 7 releases it.
- Register writes are applied at a scheduler sync, and a read returns the state at the previous
  sync. So each read returns the polynomial as it was at the previous read.

`tools/pokeymodel.py` reimplements this. With the lag, the reads give `$FF`, `$FF`, `$EC`, which
is what MAME returns in about 94% of starts; TEMP1 is then `$8D` (bit 6 set) or `$44` (clear).
The other ~6% are reads where another scheduler event fell between two reads. Across 50,661
logged reads (run 3, plus 472 `bzonec` starts) every value is explained by the model.

Stock MAME, inputs only: in 36,980 Start presses timed into the windows (run 3a), TEMP1 was never
`$88` and HITS+1 was never written. Over 3,144 logged starts the two needed read conditions each
occurred (11 and 131 times) but never together. **The start race cannot reach the score in stock
MAME.**

## 8. The POKEY what-if model (MODEL)

**16 December 2026: cases (a) and (c) ruled out.** Avery Lee, the author of Altirra, explained
that POKEY's init mode clears its generators one bit per cycle, so 17 cycles reset them fully.
Battlezone holds SKCTL at 0 for 56 cycles (72 in `bzonec`). So the reset is complete and gives the
same sequence on every start, power-up and chip, short of a broken chip. That rules out (a), a
generator that does not reset, and (c), a start state that differs between chips. It weakens (d),
since he has seen marginal timing move POKEY's IRQ by one cycle but never RANDOM. The (a) and (c)
rows below and in section 9 are kept as history. What is left is one fixed offset for every
machine: [after-phaeron.md](after-phaeron.md).

A real chip has no scheduling lag: a read returns the polynomial at its own clock. Which clock
the reset release counts from, and which clock a read latches, is not known to within a few
clocks. The model treats that as a parameter and adds other plausible behaviours.

Window rate: run 4's 1.39% (section 6.2; `tools/pokeymodel.py --window 0.0139`). Earlier
versions of this table used 0.49-0.9%, which made every interval 1.5 to 3 times longer.

Odds per game start = window rate x INTCT bit 6 (1/2) x P(dangerous pair) x the
chance the stray store reaches the score (32 of 211, from section 6.4; run 4 measures 15-21%
directly, section 9). The interval assumes 300 games a week per machine. "Seen in testing"
assumes 2,000 game starts in Atari's testing, which is an assumption.

| Behaviour | P(pair, bit 6 set) | Odds per start | Interval, one machine | P(seen in testing) |
|---|---|---|---|---|
| Exact: value at the read clock (MAME's alignment, no lag) | 0 | 0 | never | 0 |
| (b) Fixed offset of -2 clocks: angle read `$B3`, halving read `$A3` | 1 | 1.1 x 10^-3 | 3 weeks | 88% |
| (b) Fixed offset of +7 clocks (Altirra 4.40, see [altirra-check.md](altirra-check.md)): angle read `$63`, halving read `$C7` | 1 | 1.1 x 10^-3 | 3 weeks | 88% |
| (b) Fixed offset of -14 clocks: angle read `$C3`, halving read `$91` | 1 | 1.1 x 10^-3 | 3 weeks | 88% |
| (b) Fixed offset of +17 clocks: angle read `$63`, halving read `$F7` | 1 | 1.1 x 10^-3 | 3 weeks | 88% |
| (b) Every other fixed offset from -20 to +20 | 0 | 0 | never | 0 |
| *Ruled out:* (a) Reset ineffective, polynomial free-running | 1/32 | 3.3 x 10^-5 | 100 weeks | 6% |
| *Ruled out:* (c) Another fixed start state: fleet average (4,096 of 131,071 states are dangerous) | 1/32 | 3.3 x 10^-5 | 100 weeks | 6% |
| *Ruled out:* (c) A machine whose chip has a dangerous start state | 1 | 1.1 x 10^-3 | 3 weeks | 88% |
| (d) Offset -3, each read 1 clock late with p = 0.01 | 0.01 | 1.1 x 10^-5 | 6 years | 2.1% |
| (d) Same, p = 0.03 | 0.03 | 3.2 x 10^-5 | 2 years | 6.1% |
| (d) Same, p = 0.1 | 0.1 | 1.1 x 10^-4 | 32 weeks | 19% |
| (d) Same, p = 0.5 | 0.5 | 5.3 x 10^-4 | 6 weeks | 65% |

Notes:

- The halving read of a dangerous start is always at clock 221 (section 7), so P(pair) is the
  chance that the angle read has low nibble 3 and the read at 221 has bit 0 set. Earlier
  versions of this table weighted 219 and 221 half each, which halved the (c) chip case, gave
  -14 and +17 half the true rate, and made the (d) rows about half what run 4 measured.
- Fixed offsets were checked from -20 to +20 clocks: four are dangerous on every bit-6 start
  (-14, -2, +7, +17). From -64 to +64 there are four more (-41, -34, +22, +50). Within the range
  pokey-reset-test fits (-16 to +16) that leaves three: -14, -2 and +7.
- Judging the pair at 221 alone, as pokey-reset-test v1.2 does, changes no figure in this table:
  it already uses 221 only, and the 219 read happens only when `$88` is impossible. Rechecked with
  v1.2's `tools/pokeymodel.py` (15 December 2026).
- The angle read decides: it must land on a clock whose value has low nibble 3 (`$C3` at -14,
  `$B3` at -2, `$63` at +7 and +17). The halving read then has bit 0 set at most nearby clocks.
- Jitter around offset 0 never gives the pair, so (d) matters only if a board's timing sits at
  the -3/-2 boundary.
- A stuck all-zero polynomial gives TEMP1 `$00` or `$A5`: never.

Interpretation, against "real but extremely rare, never seen in testing":

- Exact alignment, or any fixed offset from -20 to +20 other than -14, -2, +7 and +17: no
  glitch at all; the race is not the explanation.
- (b) at -14, -2, +7 or +17: every 3 weeks on every machine, probably seen in testing. Too
  common. Since the reset is the same on every chip, it would apply to every machine alike, unless
  something machine-specific moves the reads ([after-phaeron.md](after-phaeron.md), section 3). Altirra 4.40 behaves as +7
  ([altirra-check.md](altirra-check.md)); MAME behaves as offset 0 with scheduling lag
  (section 7). Neither has been checked against a real chip here.
- (a), ruled out (history): about every 2 years per machine, evenly spread.
- (c), ruled out (history): the same average, concentrated in about 1 chip in 32.
- (d) with small p, weakened: tunable from decades to months, and plausibly board- and
  temperature-dependent. It needs marginal timing to move RANDOM, which Avery Lee has not seen.

A logic-analyser capture of the three reads on a real board would decide between these;
`tools/pokeymodel.py --identify R1 R2 R3` classifies captured values. On an Atari 8-bit computer,
[pokey-reset-test v1.2](https://github.com/MarkHawk/pokey-reset-test/releases/tag/v1.2) measures
the same reads; it has not yet been run on a real machine.

## 9. Lifelike-POKEY runs (MODEL-INJECTED, run 4)

`tools/lua/pokeyll.lua` replaces the value of every RANDOM read in MAME with what the model gives
for one behaviour, everywhere in the game, not only in ROBCHK. Nothing else changes: no RAM is
written, and play is by inputs only. It follows POKEY's reset history through save states, so
`startrace.lua`'s rewinds stay consistent.

Checks before run 4 (facts, in MAME):

- With (b), ROBCHK reads `$B3` and then `$A3` or `$8F` at game start, as the model predicts, and on
  bit-6 ticks TEMP1 `$88` writes HITS+1.
- Two runs with the same seed are byte-identical, in start-race mode and in natural play.
- A glitch replays from power-on with its one Start press and raises the same first flag.
- In one 300 s (b) test, 32 of 547 window starts left HITS+1 non-zero (5.9%) at a measured window
  rate of 0.78%: about 4.6 x 10^-4 per real game start, inside the model's range.

First glitches of run 4 (both replayed from power-on, same result):

| Behaviour | ROM set | HITS+1 written | Store | Final score |
|---|---|---|---|---|
| (d) p = 0.03 | `bzone` | `$96` | M.REV `$6384` | 9,606,000, entered as ZIG |
| (d) p = 0.1 | `bzone` | `$98` | BAKOUT `$63C4` | |

The first is the run shown in the README: a new game at 9,600,000 from its first frame, matching
the in-game photo of 9,600,000.

### 9.1 Start race per behaviour

Final figures (run 4 ended at 14:09 on 10 December 2026). `tools/summary4.py` over the
start-race (`llstart`) chunks: each presses Start only on NMI ticks in a TEMP1 window, rewinding a
save state between presses. Glitch = HITS+1 non-zero three frames into the game. Window rate over
all these chunks 1.39%. Odds per real game start = glitches per window start x 1.39%.

| Behaviour | Chunks | Emu h | Window starts | TEMP1 `$88` | Glitches (BCD/hex as written) | Per window start | Odds per real start | Interval (300/week) | Section 8 model |
|---|---|---|---|---|---|---|---|---|---|
| (b) offset -2 | 4 | 12.0 | 140,411 | 69,962 | 13,705 (3,996/9,709) | 9.8 x 10^-2 | 1.4 x 10^-3 | 2 weeks | 1.1 x 10^-3 |
| (c) dangerous every start (ruled out, history) | 4 | 11.5 | 140,707 | 70,241 | 12,287 (3,913/8,374) | 8.7 x 10^-2 | 1.2 x 10^-3 | 3 weeks | 1.1 x 10^-3 |
| (c) "dangerous on about half" (see below): chunk c014, state dangerous at 221 (ruled out, history) | 1 | 3.0 | 32,303 | 16,080 | 3,357 (969/2,388) | 1.0 x 10^-1 | 1.4 x 10^-3 | 2 weeks | 1.1 x 10^-3 |
| (c) the same, chunks c004 and c025, states dangerous at 219 only (ruled out, history) | 2 | 6.0 | 76,691 | 0 | 0 | 0 | 0 | never | 0 |
| (d) offset -3, p = 0.01 | 2 | 6.0 | 67,018 | 321 | 47 (15/32) | 7.0 x 10^-4 | 9.6 x 10^-6 | 7 years | 1.1 x 10^-5 |
| (d) offset -3, p = 0.03 | 4 | 12.0 | 142,372 | 2,149 | 435 (131/304) | 3.1 x 10^-3 | 4.2 x 10^-5 | 79 weeks | 3.2 x 10^-5 |
| (d) offset -3, p = 0.1 | 8 | 21.7 | 251,494 | 12,785 | 2,645 (806/1,839) | 1.1 x 10^-2 | 1.5 x 10^-4 | 23 weeks | 1.1 x 10^-4 |
| (a) free-running (ruled out, history) | 5 | 15.0 | 69,634 | 1,089 | 194 (48/146) | 2.8 x 10^-3 | 3.8 x 10^-5 | 88 weeks | 3.3 x 10^-5 |

Comparison with section 8: every case agrees with the model to within a factor of 0.9 to 1.4.
The share of TEMP1 `$88` starts that leave HITS+1 non-zero is 15-21% here against the 15% (32 of
211) the model assumes, which accounts for most of the difference. Earlier versions of this
section reported the (d) cases at 1.8 to 2.5 times the model, unexplained: the model then
weighted the halving read at 219 and 221 half each, but on every bit-6 start it is at 221
(section 7), which doubles the (d) model figures.

The (c) "dangerous on about half" case was meant to be a chip whose start state is dangerous on
half the starts: `tools/pick4.py` drew states dangerous at exactly one of the two halving clocks.
Because the clock is 221 on every start that matters, those states are dangerous on every bit-6
start (221) or on none (219). Its chunks therefore measure the two extremes, shown separately.
Two more chunks drawn for it scanned nothing (below).

Caveats: each behaviour's starts come from two to eight chunks, so from a small number of attract
timelines, and starts within one timeline are correlated. Five chunks added no window starts:
three (a) chunks and one (c) chunk drew the Free Play coinage DIP, under which the credit count
stays 0 and the start-race script waited for a credit that never came; one more (c) chunk was cut
short by the end of the run before its warm-up ended. They count in the chunk and hour columns
but add nothing else. Each (c) chunk uses one chip start state, so the (c) rows come from seven
chips. (a) and (c) are ruled out since 16 December (section 8); these rows are history. Game counts were corrected
on 10 December (section 13); the table above is from the per-start trial logs and the census,
which were not affected. The per-game figures in 9.3 are approximate.

### 9.2 The values the race leaves in HITS+1

32,672 glitch starts with their HITS+1 value (trial logs). As written, 30% are valid BCD (25-32%
by behaviour). The most common raw values are `$6A` and `$96` in every behaviour. Since every kill re-adds HITS+1 in decimal mode (section 10), what a player
sees after the first kill is `adc_d(v, 0, 0)` (carry 0, as the first award never carries):

| HITS+1 after the first kill | Share (all behaviours) | Rank | Photos |
|---|---|---|---|
| 70 | 30.5% | 1 | 4 |
| 96 | 9.9% | 2 | 2 |
| 55 | 1.6% | 5 | 1 |
| 12 | 1.4% | 6 | 1 |
| 21 | 1.3% | 7 | 1 |
| 62 | 1.1% | 13 | 1 |
| 45 | 1.0% | 19 | 2 |
| 10 | 0.9% | 23 | 1 |
| 01 | 0.9% | 24 | 1 |
| 35 | 0.7% | 35 | 1 |
| 31 | 0.7% | 37 | 1 |
| 04 | 0.6% | 38 | 1 |
| 23 | 0.6% | 40 | 1 |
| 52 | 0.6% | 46 | 1 |
| 44 | 0.5% | 57 | 1 |
| 84 | 0.5% | 60 | 2 |
| 17 | 0.4% | 71 | 1 |

All 17 reported values occur; together they are 53% of the race's post-kill values (100 values
occur in all). In every behaviour 70 is first, at 29-31% (43% in (d) p = 0.01, with 47 glitches),
and 96 second, at 8-11%. Values 60 (2.6%) and 15 (2.0%) rank 3 and 4 and are not in the photos.

Interpretation: the two values the race favours are the most frequent value in the photos and one
of the three seen twice, with nothing in the model tuned for them. The read glitch (section 10)
can give the same values but has no mechanism found that favours the reads behind them (`$69`,
`$6A` or `$70` for 70; `$95` or `$96` for 96). This is in emulation, with a modelled POKEY.

### 9.3 Natural play with a modelled POKEY

`llnat` chunks: the same bot, Start timing and DIP draw as the stock `nmi` chunks, with every
RANDOM read replaced by the model (over 99% of reads changed).

| | Chunks | Emu h | Games | Score/game (k) | Game length s | Tanks/h | Missiles/h | Saucer kills/h | Deaths/h | Saucers seen/h |
|---|---|---|---|---|---|---|---|---|---|---|
| stock `nmi` | 9 | 27.0 | 793 | 4.07 | 101 | 67.2 | 3.2 | 11.4 | 112.9 | 34.9 |
| (b) | 2 | 6.0 | 174 | 60.09 | 115 | 78.2 | 0.9 | 16.1 | 125.6 | 39.7 |
| (c) every start | 4 | 11.6 | 306 | 5.16 | 93 | 87.9 | 1.6 | 17.9 | 126.3 | 47.3 |
| (c) dangerous at one halving clock | 3 | 9.0 | 296 | 5.18 | 99 | 75.7 | 1.6 | 16.3 | 125.8 | 41.1 |
| (d) p = 0.01 | 2 | 6.0 | 216 | 4.21 | 91 | 79.9 | 2.9 | 12.6 | 118.8 | 42.5 |
| (d) p = 0.03 | 2 | 6.0 | 237 | 3.68 | 83 | 82.8 | 3.3 | 9.9 | 117.8 | 39.2 |
| (d) p = 0.1 | 3 | 6.3 | 201 | 4.94 | 102 | 76.0 | 1.1 | 15.8 | 117.4 | 41.0 |
| (a) | 2 | 6.0 | 179 | 5.59 | 112 | 74.8 | 0.5 | 16.9 | 122.1 | 40.6 |

(c) dangerous at one halving clock: three chips; one dangerous at 221 (every INTCT bit 6 start), two only at 219 (never; section 7). (a) and (c) rows: ruled out since 16 December (section 8), kept as history.

(Super-tank kills were 0 per hour in every row.) Games: the per-game log's rows split by the
lives setting (a row can hold back-to-back games), so they differ slightly from the start check's
totals (800 stock, 1,637 modelled; two chunks lack the check). Game length is play time over
games. Score per game is the mean of the scores the log recorded, one per row (the last game of
a merged row), so it is a sample of games, not a total over them. The (b) score per game includes one game of
7,003,000: the bot's ordinary Start press hit the window, the game began with HITS+1 = `$6A`
(M.FOR1 store, `$6366`), the first kill's add made it `$70` (`$601B`, carry 0), and the game ended
at 7,003,000 (MODEL-INJECTED, inputs only, `bzonea`). Without it, (b) is about 5.4 thousand per
game.

Side effects: game length and score per game are similar to stock, but every behaviour gives
about 10-30% more tank kills and 10-35% more saucers seen per hour. With two to four chunks per
behaviour, how much of that is real is not yet clear; if it holds, the modelled random numbers
change which enemies and saucers appear.

## 10. The alternative: a bad read in the decimal add

Hypothesis: on real hardware, the read of HITS+1 in the score add sometimes returns a wrong byte
G (a bus or RAM read glitch):

```
6012  ADC $B8,X     ; low byte add (decimal mode)
6014  STA $B8,X     ; HITS written correctly
6016  LDA $B9,X     ; <- G instead of the real HITS+1
6018  ADC #0        ; adds the carry and normalises G
601B  STA $B9,X     ; HITS+1 := adc_d(G, 0, carry)
```

Facts (`tools/adcmodel.py`, two independent models of the NMOS decimal ADC that agree on all
131,072 inputs):

- `adc_d(G, 0, C)` is valid BCD for every G and C. So under this hypothesis every glitch shows
  as a valid BCD score, whatever byte is read. Only HITS+1 goes wrong; the carry out is dropped,
  so HITS+2/+3 are untouched.
- Every reported value has several preimages. `$69` gives `$70`, and `$95` gives `$96`, but only
  with carry 1, that is on the add that crosses a multiple of 100,000.
- No mechanism was found that would make the read return `$69` (the next opcode) or `$95`: the
  6502 has no prefetch, open bus gives `$B9` (`$19`/`$20`, not reported), and a stale high address
  byte reaches ROM pages whose `$xxB9` bytes match reported values only about as often as chance.

Injection in MAME (`tools/lua/adcglitch.lua`, FAULT-INJECTED read, `bzonea`, natural play): every
forced read gave the model's value, only the top byte was wrong, and the game played on and
entered the table:

| Case | Add | Read forced | HITS+1 written | Final score |
|---|---|---|---|---|
| control | tank | none | `$00` | 2,000 |
| `$6A` | tank | `$6A` | `$70` | 7,002,000 |
| `$B9` | tank | `$B9` | `$19` | 1,902,000 |
| `$FF` | tank | `$FF` | `$65` | 6,502,000 |
| `$3F` | tank | `$3F` | `$45` | 4,502,000 |
| `$AA` | tank | `$AA` | `$10` | 1,002,000 |
| x-69 | saucer, crossing 100,000 (score RAM-POKED to 95,000) | `$69` | `$70` | **7,000,000** |
| x-95 | same | `$95` | `$96` | **9,600,000** |

Interpretation: a single bad read of HITS+1 in the add produces exactly the field picture. It
shows the mechanism works, not that boards did it.

Telling it from the start race:

- Fact (in MAME, RAM-POKED, [hex-rendering.md](hex-rendering.md)): a hex digit in HITS+1 is drawn
  as a letter in the in-game score, the HIGH SCORE line and the table (`A`, `F` and `B` tested,
  `bzone` and `bzonea`). But that holds only until the first kill: the add re-adds HITS+1 as
  `adc_d(HITS+1, 0, carry)`, which is valid BCD for every input. Run 4 caught it in natural play
  (section 9.3): `$6A` from the race became `$70` on the first kill, ending at 7,003,000.
- So **all-BCD photos do not distinguish the two causes.** Both give valid BCD once a kill has
  been scored. Letters could only be seen in a game photographed, or ended, before its first
  kill. An earlier draft of this section argued from a (1/3)^23 probability that the start race
  could not explain the all-BCD photos; that missed the re-add on every kill and has been removed.
- What does distinguish them is the distribution of values: the race, after a kill, gives 70
  (30%) and 96 (10%) far more often than anything else (section 9.2), while a read glitch gives whatever `adc_d` makes of the byte read, with no mechanism found that favours those.
- The start race sets the top byte on the first frame of a game; a read glitch sets it at a kill.
- A real-POKEY capture that rules out the needed reads rules the start race out.

## 11. RAM faults: the census and the self-test

### 11.1 The fault census (FAULT-INJECTED)

`tools/lua/fault.lua` simulates marginal RAM during natural play (no RAM written by the harness;
faults act on reads or stored cells, at a probability per access) and counts the symptoms per
emulated hour: resets, stalls, logic errors, a wrong low byte, a wrong top byte, a wrong top byte
with a clean legal add (`topclean`, the field picture), hex digits, and bad table entries. The
work RAM is assumed to be two 2114 (1K x 4) chips, one per nibble; the board's chip layout was
not found in the sources checked.

Run 3a (24.2 emulated hours over eight models, 168 games): `topclean`, the symptom that matches
the field reports, was never seen. The read-fault models (`random`, `slow`) at p = 10^-7 showed
mostly as resets (1.3-3.3 per emulated hour) and stalls (2.0-4.7 per hour). The `stored` model (a
cell that changes while it holds a value) changed the stored score 1.0-1.3 times per emulated
hour and a stored table entry 3.7 times per hour (2 of 11 with hex digits). The `bit`, `chiplo`,
`vgwin` and `warmup` models showed almost nothing at their probabilities. Two fault chunks were
killed when run 3 was stopped and their partial census was lost.

Run 4: 31 fault chunks, 90.6 emulated hours, 815 games, over eight models at p = 10^-9 to
10^-6. The `warmup` model at p = 10^-8 and above showed as frequent resets (29-629 per emulated
hour), stalls and hex digits; `bit`, `chiphi` and `random` at 10^-7 as resets and stalls. The
`stored` model at p = 10^-6 changed the stored score 5 times in 3 emulated hours (1 with a hex
digit) and stored table entries 14 times, with few resets; the summary does not break out whether
those score changes were in the top byte.

**One `topclean`** (FAULT-INJECTED, `chiphi`, p = 10^-7 over `$0000-$01FF`, `bzonea`): a faulty
read of `$0016` (true `$08`, returned `$68`) was followed 0.7 ms later by a store at `$5DCF` with X
= `$7C` that wrote `$3D` into HITS+1 (`$3D + $7C = $B9`) mid-game. The next kill's add (carry 0)
made it `$43`, a legal-looking 4,302,000, and the game carried on. The same store hit HITS+1 twice
more in that chunk (`$53`, `$D7`) without a following kill being logged as `topclean`. This is a
route the census had not shown before: a read fault corrupting an index, then a stray store into
the score, normalised by the next kill. But the simulated board was visibly sick: the same run
reset the game about 6 times and stalled about 7 times per emulated hour. Interpretation: a
marginal RAM chip can produce the field picture this way, but in this model only alongside
frequent resets, which the field reports do not mention.

Combined with run 3a: about 115 emulated hours of fault injection and one `topclean`.

### 11.2 The self-test

Phil Lapsley found that the self-test mis-reports faults in `$0000-$03FF` (credited on the
[Atari Compendium page](https://www.ataricompendium.com/game_library/easter_eggs/arcade/arcadebattlezone.html)).
HITS is in that range. `tools/lua/selftest.lua` sets the service switch, resets, and corrupts
reads of one byte (FAULT-INJECTED, in MAME):

- A hard fault in `$B9` stops the test with two tones and a lock-up; no address, no screen.
- An intermittent bit flip in `$B9` on 1 read in 100 or in 1,000 was caught. At 1 in 10,000 no
  faulty read happened in the test's 1,024 reads and the self-test passed. The pass chance is
  (1 - p)^1024: 90% at p = 10^-4, 99% at 10^-5.
- For faults in pages 1-3 the test computes the "bad RAM" number from the bit pattern, not the
  page: a bit-3 fault at `$0250` was reported as RAM 2, the same as a bit-3 fault in vector RAM.

Interpretation for operators: a board that passes the self-test has no hard RAM fault, but can
still have a marginal cell; run the test several times when the board is warm, or swap the work
RAM chips and see whether the glitch follows.

## 12. Long uptime

The "left on a long time" story suggests a counter that wraps after hours. `tools/lua/counters.lua`
counted every write to `$0000-$03FF` in 40 emulated minutes of play and attract, with wraps and
times between wraps. `tools/lua/longsession.lua` then ran one MAME process for 19.6 emulated
hours (run 3a, inputs only), alternating games with 30-90 minute attract periods, logging the
score at every wrap of the slow counters and checking it for bad digits.

Wraps in 19.6 emulated hours: INTCT `$3A` 68,062; FRAME `$C6` 3,648; FTIMER `$D1` 1,805; TANGLE `$2A` 804;
EXPCNT `$0F` 56; ACTION `$C4` 38; TRDCTR `$A5` 25; VTIMER `$ED` 1. No flag was raised.

Run 4's session: 200.0 emulated hours and 194 games in one MAME process, no flag.
Wraps: INTCT `$3A` 691,987; FRAME `$C6` 37,150; FTIMER `$D1` 18,363; TANGLE `$2A` 7,773;
EXPCNT `$0F` 566; ACTION `$C4` 345; TRDCTR `$A5` 272; VTIMER `$ED` 1.

Interpretation: nothing in these counters reaches the score; no evidence was found for an
uptime effect. Note that the start race does depend on the attract timeline, and so on how long
the machine has been in attract, but not on a long-period counter.

## 13. Test ledger

All in MAME 0.285.

| Run | Emulated h | Games | Modes | What it ruled out or showed |
|---|---|---|---|---|
| Run 1 | 72.8 | 2,118 | `bzonea`, fixed DIPs; natural play, missile and super-tank modes, fuzz (RAM-POKED) | No unexplained score write; every software path of section 4 |
| Run 2 | 410.5 | 11,744 | `bzone`/`bzonea`/`bzonec`, random DIPs; Start and coins at random sub-frame times (inputs only), parked scores (RAM-POKED), fuzz | No unexplained score write; 110 notes that revealed the start race |
| Targeted and tests | 17.9 | 26 | brute force, odd cases, detector self-tests, guard and protection probes | Section 4, 5 |
| Coverage replays | 18.8 | 509 | run 1 again with instruction coverage | 85% of code executed |
| Read-glitch injection | 2.7 | 45 | FAULT-INJECTED reads in the add | Section 10 |
| Run 3a | 54.1 | 399 | start race with stock POKEY (36,980 window presses), fault census, POKEY variance (FAULT-INJECTED), one session of 19.6 emulated hours | Stock MAME cannot reach the score by the race |
| Run 4 | 503.8 | 4,178 (start-race chunks not counted) | lifelike POKEY at game start (30%) and in natural play (20%), fault census (25%), stock play (25%), 24 h session | Section 9: start race measured for seven modelled behaviours; post-kill values favour 70 and 96; one fault-injected `topclean` on a board that also reset often (11.1); no unexplained write in stock play |

Total before run 4: about 577 emulated hours and 14,841 games; with run 4, about 1,081 emulated
hours and 19,019 games.

Game counts corrected 10 December. The first published counts (run 2 8,756, run 3a 306, run 4
2,847; total 14,607) came from a counter sampled once a game frame, which merged a game into the
one before when it began within a frame of it (Start pressed with a credit during play, so the
next game begins at game over). The counts above come from the start check on the write to
ATRACT, which sees every game start. 18 of run 2's 148 chunk summaries predate that check and
keep the old count, so run 2's figure is still a slight undercount. Run 1 and the other rows
are unchanged.

## 14. Open questions

- What does a real POKEY return 42, 96 and about 220 clocks after this reset? (Decides whether the
  start race is possible at all. Since the reset is complete and the same on every chip, one good
  real result answers it for every machine.)
- Did the field glitches appear at the start of a game or at a kill?
- Are there photographs of hex-digit scores with a normal low byte? (The start race predicts them;
  the read glitch cannot produce them.)
- Which Atari revision is `bzonec`, and was the HITS+1 guard added because of field reports?
- Which chips hold the work RAM on the real board?
