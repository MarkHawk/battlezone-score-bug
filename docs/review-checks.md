# Checks on an outside review's proposals

16 December 2026. An outside review (ChatGPT; it ran nothing) proposed facts and tests. Each one
is checked here against the code before anything relies on it.

Labels:

- **code**: BZONE.MAC and disassemblies of the ROMs (bzone = rev 2, bzonea = rev 1; not included, as
  they are ROM-derived).
- **modelled**: `tools/pokeymodel.py` and `tools/temp1.py`, imported unchanged.
- **in MAME**: MAME 0.285, stock unless labelled otherwise.
- **MODEL-INJECTED**: every RANDOM read replaced by the model (`tools/lua/pokeyll.lua`).
- **FAULT-INJECTED**: a deliberate fault added on top, in RANDOM reads only. Score RAM is never
  written.
- **RAM-POKED**: a byte written directly.

Nothing here was run on real hardware.

## 1. The review's facts

| Claim | Verdict | Evidence |
|---|---|---|
| TEMP1 = `$88` needs the RANDOM read at `$6A47` to have low nibble 3, the read at `$6A7D` to have bit 0 set, and INTCT bit 6 set | **Verified** (code, modelled) | `$6A47` `LDA $182A` / `AND $08`: the mask in `$08` is `$0F` at game start (the start path sets `$CE` = `$FF` and clears `$B8`-`$BA`, so ROBCHK takes `$69F9`-`$6A08` to `$6A1D`). `$6A4C` `BIT $3A` / `BVS`: without bit 6 the nibble is inverted. The start path clears `$2A` (`$5673`), so nothing is added to the angle. `$6A7D` `LDA $182A` / `LSR`: bit 0 chooses the halving. Brute force over all 64 combinations of (bit 6, nibble, bit 0) through `temp1_of`: only (set, 3, 1) gives `$88`. |
| `STA $31,X` then hits `$B9` | **Verified, and more** (code) | `$31` + `$88` = `$B9` (HITS+1). Three routines store there with X = `$88`: M.FOR1 `$6366` (`LDA $31,X` / `CLC` / `ADC $1D` / `STA $31,X`), M.REV `$6384` (`SEC` / `LDA $31,X` / `SBC $1D` / `STA $31,X`) and BAKOUT's store at `$63C4` (`LDA $C2` / `STA $31,X`). |
| CPU-reset SKCTL writes at `$7AD1` and `$7ADD`, 2,313 cycles apart | **Verified** (code, bzone and bzonea) | `$7AD1` `STA $182F` (A = 0), then `CLD` 2, `TAX` 2, the zero-page clear loop `STA $00,X` / `INX` / `BNE` (4 + 2 + 3 = 9 cycles, 256 times, the last branch not taken: 2,303), `LDY #$07` 2, `$7ADD` `STY $182F` 4. Total 2,313 cycles, write to write. An NMI landing in the loop would only make it longer. Either way it is far over the 17 cycles a full reset needs. It doesn't matter for the start race, because the game-start reset (56 cycles) comes later and resets the generator again. |
| POKEY is clocked from the CPU's phase 2 | **Not confirmed by a source checked** | MAME's driver gives both chips 12.096 MHz / 8 = 1.512 MHz, set separately (`bzone.cpp` 609, `bzone_a.cpp` 403). Avery Lee, having looked at the schematics, describes a 6502A at 1.5 MHz with no HALT circuitry and POKEY "running safely slower than on the computer". That fits a shared clock, but no source checked names the pin. See [after-phaeron.md](after-phaeron.md), section 0. |
| The high-score display stops at a zero entry (`$54B7` rev 2, `$54B8`-`$54C0` rev 1) | **Verified** (code) | rev 2 `$54B7` `LDA $0300,X` / `ORA $0301,X` / `BEQ $553D`; rev 1 the same at `$54B8`-`$54C0` (`BEQ` at `$54C0`). An entry whose two score bytes are both zero ends the table: it and every entry below it are not drawn. |

## 2. Bit distance to the danger condition (modelled)

For each offset d (in pokey-reset-test terms), the angle read is `rnd(96+d)` and the halving read
is `rnd(221+d)`. On a bit-6 start, danger needs angle nibble 3 and halving bit 0 set. The minimum
number of wrong bits is checked by brute force over all 65,536 flip patterns of the two bytes;
it always equals (bits of the nibble that differ from 3) + (1 if halving bit 0 is clear). The
read at clock 42 doesn't take part: it only goes to `$BC`.

| Offset | Angle `rnd(96+d)` | Halving `rnd(221+d)` | TEMP1 (bit 6 set) | Min wrong bits | Which bits |
|---|---|---|---|---|---|
| -16 | `$0E` | `$46` | `$58` | 4 | angle bits 0,2,3; halve bit 0 |
| -15 | `$87` | `$23` | `$35` | 1 | angle bits 2 |
| -14 | `$C3` | `$91` | `$88` | 0 | - |
| -13 | `$E1` | `$C8` | `$5B` | 2 | angle bits 1; halve bit 0 |
| -12 | `$F0` | `$64` | `$00` | 3 | angle bits 0,1; halve bit 0 |
| -11 | `$F8` | `$B2` | `$BA` | 4 | angle bits 0,1,3; halve bit 0 |
| -10 | `$FC` | `$D9` | `$EF` | 4 | angle bits 0,1,2,3 |
| -9 | `$FE` | `$EC` | `$58` | 4 | angle bits 0,2,3; halve bit 0 |
| -8 | `$FF` | `$F6` | `$8D` | 3 | angle bits 2,3; halve bit 0 |
| -7 | `$7F` | `$7B` | `$46` | 2 | angle bits 2,3 |
| -6 | `$3F` | `$3D` | `$46` | 2 | angle bits 2,3 |
| -5 | `$9F` | `$1E` | `$8D` | 3 | angle bits 2,3; halve bit 0 |
| -4 | `$CF` | `$8F` | `$46` | 2 | angle bits 2,3 |
| -3 | `$67` | `$47` | `$35` | 1 | angle bits 2 |
| -2 | `$B3` | `$A3` | `$88` | 0 | - |
| -1 | `$D9` | `$D1` | `$84` | 2 | angle bits 1,3 |
| +0 | `$EC` | `$E8` | `$DE` | 5 | angle bits 0,1,2,3; halve bit 0 |
| +1 | `$F6` | `$F4` | `$16` | 3 | angle bits 0,2; halve bit 0 |
| +2 | `$7B` | `$FA` | `$9B` | 2 | angle bits 3; halve bit 0 |
| +3 | `$3D` | `$7D` | `$0E` | 3 | angle bits 1,2,3 |
| +4 | `$1E` | `$3E` | `$58` | 4 | angle bits 0,2,3; halve bit 0 |
| +5 | `$8F` | `$1F` | `$46` | 2 | angle bits 2,3 |
| +6 | `$C7` | `$8F` | `$35` | 1 | angle bits 2 |
| +7 | `$63` | `$C7` | `$88` | 0 | - |
| +8 | `$31` | `$63` | `$2D` | 1 | angle bits 1 |
| +9 | `$98` | `$B1` | `$5D` | 3 | angle bits 0,1,3 |
| +10 | `$CC` | `$D8` | `$DE` | 5 | angle bits 0,1,2,3; halve bit 0 |
| +11 | `$E6` | `$EC` | `$16` | 3 | angle bits 0,2; halve bit 0 |
| +12 | `$73` | `$F6` | `$10` | 1 | halve bit 0 |
| +13 | `$39` | `$7B` | `$84` | 2 | angle bits 1,3 |
| +14 | `$1C` | `$BD` | `$EF` | 4 | angle bits 0,1,2,3 |
| +15 | `$8E` | `$DE` | `$58` | 4 | angle bits 0,2,3; halve bit 0 |
| +16 | `$C7` | `$EF` | `$35` | 1 | angle bits 2 |

**The review's values are all confirmed:** -3: 1, -2: 0, 0: 5, +6: 1, +7: 0.

**Not in the review:** a single wrong bit is also enough at -15, +8, +12 and +16.

**At -3 and +6 the bit is the same:** bit 2 of the angle read must read 0 where the chip gives 1
(nibble 7 to 3).

**Other fault types (modelled), offsets -16 to +16:**

- **One bit stuck** (on every RANDOM read): bit 2 stuck at 0 makes -15, -3, +6 and +16 dangerous;
  bit 1 stuck at 1 makes +8 dangerous; bit 0 stuck at 1 makes +12 dangerous. A stuck bit acts on
  every start, so that machine would glitch at the full dangerous rate (section 3).
- **Stale bus value:** a read that returns the last byte on the data bus gets `$18`, the high byte
  of the address `$182A`, which was the previous byte fetched. Its nibble is 8, so it is never
  dangerous at any offset.
- **Stale latch** (each read returns the previous RANDOM read: the angle read gets the clock-42
  value, the halving read gets the angle value): dangerous at +6 and +13.
- **Offset 0 (exact)** needs 5 wrong bits, so no single fault of these kinds can reach it.

## 3. Read faults at offsets 0, -3 and +6

**Method.** `tools/lua/pokeyll.lua` gained a fault option, `BZ_LL_F` (FAULT-INJECTED). On top of the
lifelike model at offset d (MODEL-INJECTED), it XORs a mask into RANDOM reads that fall 80-110
clocks after an SKCTL release: only the angle read at game start. Score RAM is never written.
Runs: `startrace.lua` (window presses with rewinds, inputs only), bzone, mask `$04` (angle bit 2)
on every start, the worst case. Settings: `BZ_LL=b BZ_LL_F=04`, with `BZ_LL_D=-3` (seed
500102) or `BZ_LL_D=6` (seed 5001011); see [tools/REPRODUCE.md](../tools/REPRODUCE.md). Each run stopped at the 25-minute wall-clock limit, after 4,579
and 4,409 emulated seconds; their trial logs are complete up to that point.

**Offset 0** was not run in MAME. It needs 5 wrong bits (section 2), so no single-bit fault, stuck
bit, stale bus or stale latch can give TEMP1 = `$88` there. Its rate is 0 by the code and the
model.

| In MAME | Window presses | TEMP1 = `$88` | Glitches | Per window press | Per random start (x 1.39%) |
|---|---|---|---|---|---|
| -3, angle bit 2 flipped every start (FAULT-INJECTED) | 12,756 | 6,441 | 1,372 | 10.8% | 1.5 x 10^-3 |
| +6, angle bit 2 flipped every start (FAULT-INJECTED) | 13,086 | 6,595 | 1,349 | 10.3% | 1.4 x 10^-3 |
| run 4, -2, no fault (MODEL-INJECTED), for comparison | 140,411 | | 13,705 | 9.8% | 1.36 x 10^-3 |
| 0, any single fault (code, modelled) | | 0 | 0 | 0 | 0 |

The per-start figure uses run 4's window rate (1.39% of random presses land in a window), as in
[after-phaeron.md](after-phaeron.md). Per start is per game: one start per game.

**Rates for realistic faults** (modelled from the rows above):

- **Bit 2 stuck low** on POKEY's RANDOM output, at -3 or +6: the same as the rows above, about
  1.5 x 10^-3 per game. That's every 2 to 3 weeks at 300 games a week, **on that machine only**.
- **A random single-bit read error** with probability q per read, at -3 or +6: 1 in 8 such errors
  hits bit 2, so about 1.9 x 10^-4 x q per game. For example, q = 1 in 100 gives one glitch in
  about 530,000 games, about 35 years at 300 games a week.
- **At offset 0:** never, for any single fault.

**Values** (raw HITS+1, then after the first kill, `adc_d(v, 0, 0)`):

| In MAME | Writers (M.FOR1 / BAKOUT / M.REV) | After the first kill, top 5 |
|---|---|---|
| -3, bit 2 flipped | 53% / 31% / 16% | **70 31.3%**, 25 8.9%, **96 8.5%**, 62 3.7%, 15 3.0% |
| +6, bit 2 flipped | 59% / 28% / 13% | **70 33.1%**, **96 9.3%**, 88 4.2%, 20 3.6%, 21 3.0% |
| run 4, all behaviours (MODEL-INJECTED) | 47% / 35% / 16% | **70 30.5%**, **96 9.9%**, 60 2.6%, 15 2.0%, 55 1.6% |

**Answer:** yes. A one-bit read fault at -3 or +6 gives the same 70 and 96 dominance as a
dangerous offset, as section 4 predicts from the code.

The other values in the top five differ between runs (25 at -3, 88 at +6). They come from
BAKOUT, which writes the tank's saved position. Each fault run is one seed and one chunk, so it
revisits the same attract positions, while run 4 spread over 32 chunks. Interpretation: a sample
effect, not an effect of the fault.

## 4. What the movement code can write to HITS+1 (code)

**The stored value is set by ROBCHK, not by the tank.** ROBCHK uses the same scratch bytes as
M.SET. At `$6A5C`/`$6A5E` it stores COS(angle) in `$19`/`$1A`. At `$6A93`/`$6A95` it stores
SIN(angle) in `$1D`/`$1E`, the bytes M.SET uses for Y1. M.FOR1 and M.REV add or subtract `$1D`.

- TEMP1 = `$88` needs angle nibble 3 (section 1), and SIN(3) in the ROM table is `$096A`. So
  whenever TEMP1 is `$88`, ROBCHK leaves `$1D` = `$6A` and `$1E` = `$09`, for every heading and
  position of the tank. This holds however TEMP1 became `$88`: an offset, a fault or anything
  else.
- M.SET (`$6310`-`$634E`) saves X in TEMP1 at `$6312`, writes its own Y1 to `$1D` at `$631B` and
  `$6323` and to `$1E` at `$632D`, and restores X at `$632F` and `$634E`.
- **NMI after `$6323`** (from there to `$634E`, about 90 of the window's roughly 150 cycles): `$1D`
  keeps ROBCHK's `$6A`. Then:
  - M.FOR1 writes HITS+1 = 0 + `$6A` = **`$6A`**, and `$BA` = 0 + `$09`.
  - M.REV writes HITS+1 = 0 - `$6A` = **`$96`**.
  - After the first kill the decimal re-add makes these **70** and **96** (`tools/adcmodel.py`).
- **NMI before `$631B`:** M.SET overwrites `$1D` with the tank's own Y1, 3/4 of SIN(heading):
  - M.FOR1 writes Y1 and M.REV writes -Y1.
  - Over the 256 headings this gives 101 values. The commonest, `$5E`/`$A0` (and `$60`/`$A2` for
    M.REV), come from 15 headings each, at the flat top of the sine.
  - `$6A` and `$96` are not among them: the tank's Y1 never exceeds `$5E`.
- **NMI between `$631B` and `$6323`** (a few cycles): `$6321` `ADC $1D` adds ROBCHK's `$6A` to
  part of the tank's value, so it gives a mixed value.
- **BAKOUT** (`$63C4`, after a collision) writes `$C2`, the low byte of the saved Y position:
  any of 256 values, set by where the tank is, not by the maths.

**Run 4's logs agree** (in MAME, MODEL-INJECTED, behaviours a, b, c, d, 32,672 glitch starts, by
the routine that wrote `$B9`):

| Writer | Share of glitches | Top values |
|---|---|---|
| M.FOR1 `$6366` | 46.9% | `$6A` 64%, then `$A0`, `$5E` (tank Y1) |
| BAKOUT `$63C4` | 35.2% | spread: `$FA`, `$EF`, `$0F`, `$50`, `$07` (about 1% each) |
| M.REV `$6384` | 16.3% | `$96` 60%, then `$60`, `$A2` (minus tank Y1) |
| M.FOR1 then BAKOUT, or M.FOR1 twice | 1.5% | mixed |

**Answer:** yes, from the code alone `$6A` and `$96` dominate. They don't depend on how TEMP1
became `$88`, because the same condition (angle 3) fixes the value stored. Their share (about
30% and 10% of glitches) is set by where in M.SET the NMI lands and by which routine runs next.
Those depend on the attract play, not on POKEY.

## 5. The high-score table with a 7-million entry

Same method as the forum images: RAM-POKED HITS+1 = `$6A` on the first frame of the game, then
inputs only. The game played on (7,003,000 in rev 2; 7,007,000 in rev 1), ended and took the
initials ZIG. The table itself was not poked. In MAME a fresh NVRAM starts with a full table of
ten 5,000 entries.

**Rev 2 (bzone),** checked on a MAME snapshot (not included), against a stock attract table:

- 7003000 ZIG is at the top.
- The nine 5,000 entries below it are all drawn. The tenth stock entry (GJR) has dropped off the
  bottom, as an insert always does.
- Nothing is hidden. No entry is zero, so the `BEQ` at `$54BF` is never taken.
- One tank icon follows the ZIG entry. Rev 2 draws one icon for any entry whose top byte is
  non-zero (`$54F0`-`$550C`), meaning 100,000 or more.
- In MAME the rev 2 lines step slightly left down the screen, and the last entry overlaps the
  BONUS TANK line. The stock table looks the same, so the forced entry doesn't cause it.

**Rev 1 (bzonea),** [media/3-forced-table-ZIG.png](../media/3-forced-table-ZIG.png):

- 7007000 ZIG is at the top, with all nine 5,000 entries below it. Nothing is hidden.
- Rev 1 draws one tank icon per unit of the top byte, binary, capped at 10 (`$54F1`-`$5515`,
  `CPX #$0A`). So the forced entry gets 10 icons, which run off the right edge.

**What could hide entries:** only an entry whose two score bytes are both `$00`. The race writes
HITS+1, so an entry it produced is never zero, and inserting it can't create a zero below it. Not
compared with any photo: none was described for this check.

## 6. What this means for the next hardware measurement

**Offsets by how many wrong bits they need** (modelled, -16 to +16):

| Wrong bits needed | Offsets |
|---|---|
| 0 (dangerous with no fault) | -14, -2, +7 (and +17, just outside the range) |
| 1 | -15, -3, +6, +8, +12, +16 |
| 2 or more | all the others, including 0 (5) |

**Interpretation:** with a deterministic reset (Avery Lee), the 1-bit offsets are the ones that
could reconcile everything.

- At -3 or +6 a healthy machine never glitches.
- A machine whose POKEY sometimes reads RANDOM bit 2 as 0, or always does, would glitch.
- The values would be 70 and 96, as in the photos.
- It would be rare across machines and would repeat on the faulty ones.

This is a hypothesis: no such fault has been seen in POKEY.

**So the measurement should give two things, not one:**

1. **The offset.** pokey-reset-test v1.2 on a real Atari, or a logic analyser on a Battlezone
   board on the three reads after the SKCTL = 7 write (expected at 42, 96 and 221 cycles). An
   Atari result fixes Battlezone's offset to within about one clock (after-phaeron.md, section
   0). Note that one clock either side of -3 or +6 includes the dangerous -2 and +7.
2. **Whether any bit ever misreads, especially bit 2 of the angle read, if the offset is -3 or
   +6** (bit 1 at +8, bit 0 of the halving read at +12). pokey-reset-test already repeats each
   clock and reports a wobble. A wobble at clock 96 that only clears bit 2 is the pattern to look
   for. On a Battlezone board, capture the angle read over many game starts, cold and hot, and
   count bit 2.

- **Offset 0, or anything 2 or more bits from danger:** single read faults can't trigger the race.
  It is then out, and the read glitch in the score add remains the candidate.
- **Offset -2 or +7:** every machine is exposed (after-phaeron.md).
