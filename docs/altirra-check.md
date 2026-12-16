# Checking the Altirra result

Status: reviewed and published with the write-up, 10 December 2026. Linked from the README's
POKEY section. Updated 15 December 2026 for
[pokey-reset-test v1.2](https://github.com/MarkHawk/pokey-reset-test/releases/tag/v1.2), the
current release (see "Changes since the draft"). Version numbers below that are older than v1.2
are history: the runs this note checks were made with them.

## Summary

- In Altirra 4.40 (PAL, XL/XE), pokey-reset-test v1.0 preview (history) gave MATCH, code
  `B223Z-23WAK-VBF4`: a fixed offset of +7 clocks at all 241 sweep clocks, none varying. v1.1,
  with the same measurement code, gave the same result (pokey-reset-test's release notes). v1.2
  has not been run in Altirra.
- That result follows exactly from how Altirra emulates POKEY, and not from our cycle counting.
  - **Altirra's RANDOM sequence:** it is MAME's sequence 8 clocks further on.
  - **Altirra's counter start:** the counter starts 1 cycle after the SKCTL = 7 write.
  - **Net offset:** 8 - 1 = +7.
  - **Simulation:** replaying our assembled trial code through `tools/timing.py` with that rule
    gives the same code, the same key readings and the same verdict.
- **The cycle counting agrees with Altirra's ANTIC:**
  - 181 of the 241 sweep clocks have between 1 and 18 refresh cycles between the reset release
    and the read, and 60 have none. All 241 fit the same offset.
  - A miscounted refresh would split the fit.
  - Altirra's WSYNC release (cycle 105) and refresh slots (25, 29, ..., 57) are the ones
    `tools/timing.py` uses.
- **Danger at +7:**
  - +7 is one of three fixed offsets in the program's fit range (-16 to +16) that give TEMP1
    `$88`: -14, -2 and +7 (REPORT section 8 also lists +17, from -20 to +20). At +7 the angle
    read is `$63` (low nibble 3) and the halving read `$C7` at clock 221 (bit 0 set).
  - On a Battlezone board that behaved like Altirra's POKEY, every window start with INTCT bit 6
    set would make TEMP1 `$88`, just as at -14 and -2 in REPORT section 8. Altirra's MATCH is
    what its model of the chip predicts, not a quirk of the test.
- **Plausibility:**
  - If every real POKEY behaved like this, the odds would be about 1 in 950 game starts: every
    3 weeks per machine at 300 games a week, and an 88% chance of being seen in 2,000 test starts.
  - That is too common for "an extremely rare bug that we were never able to recreate in our
    testing". Avery Lee has since explained that the reset is complete and the same on every
    chip ([after-phaeron.md](after-phaeron.md)), so real chips do not differ among themselves here.
    Either real POKEYs sit at a different offset from Altirra's +7, or something machine-specific
    or on real boards makes the glitch rarer.
  - Altirra is an emulator. Its +7 is its author's model of the chip, not a measurement we have
    seen.

## 1. Decoding the result

```
$ python3 tools/pokeymodel.py --code B223Z-23WAK-VBF4      (pokey-reset-test)
code B223Z-23WAK-VBF4: check OK
  quick scan (sweep) only: complete
  behaviour: fixed offset, best offset +7 clocks; 241 of 241 clocks fit at that offset
  0 of 241 clocks varied; danger always TEMP1=$88 (bit 6 starts)
  machine: PAL XL/XE; sweep code V-11DA
  verdict screen: MATCH
```

**Offset convention:** offset d means the value at sweep clock k equals MAME's RANDOM sequence at
k + d. Clock k is counted in machine cycles from the write cycle of `STA SKCTL` (#7) to the read
cycle of `LDA RANDOM`, as on Battlezone.

**The key readings at +7:**

| Clock | 94 | 95 | 96 | 219 | 221 |
|---|---|---|---|---|---|
| Value | `$8F` | `$C7` | `$63` | `$1F` | `$C7` |

These are exactly the values reported from Altirra.

**Why +7 counts as dangerous:**
- ROBCHK's angle read is at clock 96. Its halving read is at 221 on every start with INTCT
  bit 6 set, and at 219 when bit 6 is clear: ROBCHK's own path between the two reads depends on
  that bit (REPORT section 7). Only bit-6 starts can give `$88`, so the read that matters is the
  one at 221.
- `$63` has low nibble 3, and `$C7` has bit 0 set (so does `$1F` at 219).
- So on every start with INTCT bit 6 set, TEMP1 is `$88` (REPORT 6.3).

**Other dangerous offsets.** Scanning offsets -20 to +20, the angle nibble is 3 with bit 0 set at
221 at -14, -2, +7 and +17. From -64 to +64 four more do the same (-41, -34, +22, +50).
REPORT section 8 now lists them (it covered -4 to +4 when this note was drafted). Within the
program's fit range, -16 to +16, the dangerous ones are -14, -2 and +7.

## 2. How Altirra 4.40 emulates the parts that matter

**Sources.** Altirra 4.40 source (Avery Lee, GPL), read in a scratch copy outside every repository.
None of its code is used in either repository. The behaviour below is described in our own words;
the scripts that check it were written independently.

### SKCTL = 0, then 7 (`src/ATAudio/source/pokey.cpp`, `ATPokeyEmulator::WriteByte`, from line 2559)

The SKCTL case (lines 2815-2928) acts only when the value changes and init mode (bits 0-1 both 0)
is entered or left.

- **Entering init (lines 2856-2861):** the polynomial counters are left running; a comment
  there gives the reason as emulating the serial shift-out. It records the time init started
  (`mPolyShutOffTime`, line 2860).
- **Leaving init (lines 2862-2883):** the 9-bit and 17-bit counters are set to 0 (line 2881).
  Their time base (`mLastPolyTime`, line 2882) is set to one cycle after the write. So counter 0
  is at the write cycle + 1, and the counter is (read cycle - write cycle - 1).
- **Start state:** a cleared register. `src/ATAudio/source/pokeytables.cpp`,
  `ATPokeyTables::ATPokeyTables()` (lines 23-75), builds the 17-bit sequence from 0 with XNOR
  feedback (lines 65-70). The comment at lines 44-52 explains that RANDOM returns the inverted
  state of the register bits, so a register cleared to 0 reads as `$FF`.
- **The length of init doesn't matter.** Leaving init always starts from 0, so our 56-clock reset
  gap (the same as Battlezone's) gives the same release state as any other gap.

### RANDOM reads (`ATPokeyEmulator::ReadByte`, from line 2412; RANDOM case lines 2466-2495)

- **In init mode:** RANDOM is `$FF` once more than 10 cycles have passed since init started
  (line 2474), with a short shift-out before that. A trial never reads in init mode.
- **Otherwise:**
  - `UpdatePolyTime()` (lines 953-965) brings the counter up to the current scheduler cycle.
  - RANDOM is then 8 consecutive bits from the polynomial table at that counter, inverted
    (line 2494).
  - The value comes from the cycle of the read itself. There is no read pipeline, latch delay
    or deferred update.
- **In our scripts:** written independently from that description, Altirra's 17-bit RANDOM at
  counter n equals MAME's at n + 8 for every n we checked (0-2999).
  - Altirra's value at clock k is therefore MAME's at (k - 1) + 8 = k + 7.
  - That is the +7.

### CPU cycles, ANTIC and POKEY's clock

- **One clock for everything (`src/Altirra/source/simulator.cpp`, lines 3344-3356, the 6502 loop):**
  - Every machine cycle advances the one scheduler (`ATSCHEDULER_ADVANCE`).
  - The CPU is stepped only when ANTIC's DMA pattern and WSYNC leave the cycle free.
  - POKEY's counter is read from that scheduler, so it counts every machine cycle, including
    cycles ANTIC steals. That is the same convention as our clocks.
- **One bus access per cycle (`src/Altirra/h/cpumachine.inl`):** the CPU makes exactly one bus
  access per cycle (`kStateRead` line 218, `kStateWrite` line 332, each ending the cycle). The
  SKCTL write and the RANDOM read are therefore timed by the same rule.
- **Refresh (`src/Altirra/source/antic.cpp`, line 2649):** a comment gives refresh as 9 cycles,
  4 apart, from horizontal cycle 25. This is `STEALS` in `tools/timing.py`. The trial runs with
  DMACTL = 0 and NMIs off, so refresh is the only DMA, and the status lines do no DMA during a trial.
- **WSYNC (`antic.cpp`):**
  - The write is handled at lines 1846-1854, including the cycle-104 case.
  - The CPU is released at horizontal cycle 105 (lines 701-708). That is `RESUME = 105` in
    `tools/timing.py`.
- **PAL:** nothing in Altirra's POKEY polynomial or RANDOM code depends on PAL or NTSC. The line
  is 114 cycles on both.
- **Not independent evidence.** `tools/timing.py` was written from the Altirra Hardware Reference
  Manual (its docstring cites sections 4.9 and "Memory refresh DMA"). Agreement with Altirra
  shows the program matches Altirra's machine model, not that the model matches every real
  machine.

### Tests and history

- **Tests:** the test suite has no test of RANDOM or of the polynomial phase after init.
  - `src/ATTest/source/TestEmu_PokeyTimers.cpp` uses SKCTL = 0 then `$23` (lines 238-239), but
    only for timers.
  - `TestEmu_PokeyPots.cpp` covers the pots.
- **Hardware comment:** when this note was drafted, the only comment about checking against
  hardware found near this code was in `pokeytables.cpp`, lines 56-57, on the 9-bit polynomial:
  in our words, that it was checked on a real Atari and that reads at WSYNC give the run
  `00 DF EE 16 B9`.
  - Our restatement of Altirra's 9-bit rule produces that pattern for reads 114 cycles apart,
    from one starting point (counter 381).
  - At most, that would pin down the 9-bit polynomial, its bit order and its inversion, not the
    phase after a reset.
  - That reading of the source was not repeated for pokey-reset-test v1.2, which cites only the
    Altirra Hardware Reference Manual for the pattern (section 5.5, "9/17-bit noise generator",
    page 112). The manual gives the run but does not say it was checked on hardware, so v1.2
    treats its 9-bit line as information only.
- **Change log (`src/Altirra/res/changes.txt`):** the 17-bit phase has been corrected several
  times. That suggests it was measured, but the measurements are not in the source. In our
  words:
  - 1.3 (2009): the 17-bit polynomial and its shift direction were fixed, and init mode was
    made to reset the polynomial shift registers.
  - 1.8 (2010): the RANDOM offset in 17-bit mode was fixed.
  - 2.30 (2013): the start timing of the polynomial counters was corrected.
  - 2.80 (2016): RANDOM was improved when switching in and out of init mode.

## 3. Our trial against Altirra's rule

`tools/timing.py` traces the assembled trial in `dist/pokeyreset.xex` (v1.0 preview, history;
pokey-reset-test's release notes record the sweep and its timing as unchanged through v1.2) for each
sweep clock and gives the cycle of the SKCTL = 7 write and of the read. Applying the rule above
(counter = read - write - 1; RANDOM as Altirra builds it):

- (read cycle - write cycle) = k at all 241 clocks.
- The predicted values equal MAME's sequence at k + 7 at all 241 clocks.
- Predicted key readings: `42:$F9 94:$8F 95:$C7 96:$63 219:$1F 221:$C7`.
- Predicted result code, PAL XL/XE: **`B223Z-23WAK-VBF4`, MATCH, offset +7**. This is the code
  Altirra showed.

Clock by clock around the reset release and the Battlezone read clocks. The w7 and read columns are
horizontal cycles 0-113; "refresh" is the number of stolen cycles between the write and the read.

| Clock k | w7 | read | read - w7 | refresh | Altirra counter | Value |
|---|---|---|---|---|---|---|
| 20 | 59 | 79 | 20 | 0 | 19 | `$3E` |
| 41 | 59 | 100 | 41 | 0 | 40 | `$F3` |
| 42 | 59 | 101 | 42 | 0 | 41 | `$F9` |
| 43 | 59 | 102 | 43 | 0 | 42 | `$7C` |
| 95 | 59 | 40 | 95 | 4 | 94 | `$C7` |
| 96 | 60 | 42 | 96 | 5 | 95 | `$63` |
| 97 | 59 | 42 | 97 | 5 | 96 | `$31` |
| 218 | 60 | 50 | 218 | 16 | 217 | `$3E` |
| 219 | 59 | 50 | 219 | 16 | 218 | `$1F` |
| 220 | 59 | 51 | 220 | 16 | 219 | `$8F` |
| 221 | 59 | 52 | 221 | 16 | 220 | `$C7` |
| 222 | 60 | 54 | 222 | 17 | 221 | `$63` |

Sweep clocks by refresh cycles between the write and the read:

| Refresh cycles | Clocks |
|---|---|
| 0 | 60 |
| 1-8 | 4 each |
| 9 | 82 |
| 10-17 | 4 each |
| 18 | 35 |

One offset fits every group. If a refresh cycle were miscounted, the clocks after it would show a
different offset from the clocks before it.

**Conclusion:** the +7 is Altirra's chip model (8 from where its RANDOM taps sit relative to MAME's,
-1 from the counter starting the cycle after the write). It is not an artefact of refresh, WSYNC
or the screen.

## 4. MAME on the same points

MAME 0.285, `src/devices/sound/pokey.cpp`:

| Point | MAME 0.285 | Altirra 4.40 |
|---|---|---|
| Reset | SKCTL bits 0-1 = 0 sets the counters to 0 and holds them (lines 1124-1141; `step_one_clock`, lines 624-641, counts only out of reset). | The counters run on in init; leaving init sets them to 0. |
| Start state | 17-bit register from all ones; RANDOM = bits 8-15 (line 966). | Cleared register, inverted on read. The same sequence 8 clocks later. |
| Counting | POKEY is a device scheduled like a CPU: `execute_run` (lines 495-502) steps it in time slices. | The counter is computed from the shared cycle counter when needed. |
| Reads | `read` (line 908) asks for a resync, but returns the counter as POKEY has run so far, usually the previous sync point. | The counter is brought up to the cycle of the read first. |
| Writes | `write` (line 1002) is deferred to a scheduler sync. | Applied on the write cycle. |

So MAME's value at a read depends on where the scheduler's time slices fall, which varies from run
to run: the program sees few distinct values and calls it "emulator lag" (code `D224U-D455C-FW9D`
from the v1.0 preview, NTSC XL/XE; v1.2 shows MAME-LIKE BEHAVIOUR, code `V224U-D4578-Y9V8`, on
MAME's NTSC 800XL).
Altirra computes POKEY's state at the cycle of each access from one cycle counter, so the same code
gives the same values every time: a steady offset, 0 of 241 clocks varying.

## 5. Mapping it back to Battlezone

Battlezone's POKEY runs from the CPU clock (1.512 MHz) and the board has no DMA, so a clock is
simply a CPU cycle. The start path writes SKCTL = 0 at `$5654` and SKCTL = 7 at `$567B` (56
clocks). ROBCHK then reads RANDOM 42, 96 and 221 clocks after the `$567B` write cycle on every
start with INTCT bit 6 set (219 for the third read when it is clear). `bzonec` reads at 43, 97
and 220-222.

**The rule is POKEY-internal.** In Altirra the +7 comes from two places, both inside
`ATPokeyEmulator`:
- where the RANDOM taps sit;
- the counter starting the cycle after the write.

Neither depends on ANTIC, GTIA or anything Atari 8-bit-specific: ANTIC only decides which cycle
the CPU's write and read fall on, and the program counts those. So applying the same rule to
Battlezone's cycle counts is fair, as long as the arcade board's 6502 writes and reads POKEY on the
same bus cycles as an Atari's. Nothing suggests otherwise: both are a 6502 driving POKEY from the
same clock.

**Under Altirra's rule (a POKEY that behaves as Altirra emulates it):**

| Set | Reads | TEMP1 with INTCT bit 6 set |
|---|---|---|
| `bzone`, `bzonea` | 42 `$F9`, 96 `$63`, 221 `$C7` | `$88` |
| `bzonec` | 43 `$7C`, 97 `$31`, 220 `$8F`, 221 `$C7`, 222 `$63` | `$2D` (angle nibble 1: not dangerous; the section 5 guard would undo it anyway) |

So on `bzone` and `bzonea`, every window start with bit 6 set would give TEMP1 = `$88`, as at the
-14 and -2 offsets in REPORT section 8.

## 6. Self-calibration (history: proposed after the v1.0 preview; checks 1 and 2 are in v1.2)

Three checks that a real machine could run, whose right answers follow from Altirra's code or
from our own cycle counting:

1. **Consistency across refresh counts.** It needs no new measurement, only a new line on the
   raw data screen.
   - The sweep already crosses 0 to 18 stolen cycles. Group the 241 clocks by refresh count
     (known from `tools/timing.py`) and report the best offset in each group.
   - On a machine where our cycle counting is right, every group gives the same offset, as in
     Altirra.
   - A split points at our timing, not the chip, and the verdict should say so. This is the most
     direct check of the cycle counting on real hardware.
2. **The verified 9-bit pattern.**
   - Run a short extra pass with AUDCTL = `$80` that reads RANDOM once per scan line just after
     WSYNC, and look for the run `00 DF EE 16 B9` (the pattern this note's draft read in Altirra's
     source; see section 2 for what v1.2 cites).
   - Finding it confirms that the machine's polynomial, bit order and inversion are as Altirra
     says, independently of the reset phase.
3. **A 9-bit sweep.** Altirra zeroes the 9-bit and 17-bit counters together and reads them the
   same way.
   - Its predicted 9-bit sweep starts `20:$A1 21:$D0 22:$68 23:$34 ...`, with `96:$70` and
     `219:$F4`.
   - On a real chip, the same offset in 9-bit and 17-bit sweeps would tie the result to the shared
     release and read timing. A different offset would point at where the 17-bit taps sit.

Each needs about one more page of code and new result-code fields.

**What v1.2 did with this (15 December 2026).** Check 1 is the verdict screen's timing line:
`TIMING CHECK: OK (19 REFRESH GROUPS)` shows the program ran with correct timing on that machine,
and a `TIMING SPLIT` points at the program's timing, never changing the verdict. Check 2 is the
9-bit line, information only, citing the Altirra Hardware Reference Manual (section 5.5), which
does not say the pattern was checked on hardware. Check 3 was not done. v1.2 was checked in MAME
0.285 only; it has not been run in Altirra or on a real Atari.

## 7. Plausibility

Same formula and inputs as REPORT section 8 (window 1.39%, bit 6 one half, store reaches the score
32 of 211, 300 games a week per machine, 2,000 test starts assumed). At +7, P(pair | bit 6) = 1, the
same as -14 and -2:

| Store reaches the score | Odds per game start | One machine at 300 a week | P(seen in 2,000 test starts) |
|---|---|---|---|
| 32/211 (section 6.4) | 1.05 x 10^-3 (1 in 950) | every 3.2 weeks | 88% |
| 15% to 21% (run 4, section 9) | 1.04 to 1.46 x 10^-3 | every 2.3 to 3.2 weeks | 88% to 95% |

**Against Rotberg's account:**
- **The fit is poor.** This would be "a few times a month on every machine", and probably seen in
  testing, against "an extremely rare bug that we were never able to recreate in our testing".
- **What would bring it in line:** for a 10% chance in 2,000 test starts, the odds would need to
  be about 20 times smaller (5 x 10^-5 per start).
- **What that leaves:** either
  - real POKEYs sit at a different offset. Per Avery Lee the reset is the same on every chip, so
    the offset is one value for the design; chip-to-chip variation (case (c) in REPORT section 8)
    is ruled out, and a boundary case (d) is weakened ([after-phaeron.md](after-phaeron.md)); or
  - real boards make the window much rarer than in MAME, for example through how players press
    Start, or credit and attract timing.
- **What it does not show:** that the start race cannot happen on real hardware. A board whose
  POKEY behaves like Altirra's would glitch often.

**The likeliest reading:** Altirra's +7 shows that a careful emulator, written from hardware
study, puts the chip at a dangerous offset. Whether real chips agree is the open question the
program was written to answer, and only real-hardware results can settle it.

## Changes since the draft

- `tools/pokeymodel.py` checks fixed offsets from -20 to +20, and REPORT section 8 lists every
  dangerous one (-14, -2, +7, +17).
- While doing that, the model's halving read was corrected: it weighted clocks 219 and 221 half
  each, but on every start that can glitch the read is at 221. With that, -14 and +17 are as
  dangerous as -2 and +7, and run 4's (d) measurements agree with the model (REPORT 8 and 9.1).
- Altirra and Avery Lee are credited in the README.
- 15 December 2026, for pokey-reset-test v1.2: links point at the v1.2 release; older versions
  are labelled as history. The fit range (-16 to +16) has three dangerous offsets, -14, -2 and
  +7, and +7 is where Altirra's POKEY lands. v1.2 judges danger from the halving read at 221
  only (README, "Which read matters"); for every fixed offset that gives the same answer as before.
  Section 6 says which checks v1.2 adopted. Verbatim quotes from Altirra's source were replaced by
  descriptions in our own words.

## Credits

**Altirra**, by Avery Lee: <https://www.virtualdub.org/altirra.html>.
- Version 4.40, source read for this check only.
- Altirra is GPL. No Altirra code or comments are copied into either repository. File and
  function names and line numbers are given for reference; what the code and comments say is
  described in our own words.
- **Altirra Hardware Reference Manual** (Avery Lee), section 5.5, "9/17-bit noise generator", page
  112: the source pokey-reset-test v1.2 cites for the 9-bit pattern.

**MAME 0.285**, `src/devices/sound/pokey.cpp` (BSD-3-Clause).
