# After Avery Lee's input: what still stands for the start race

16 December 2026.

**The input** (Avery Lee, author of Altirra, December 2026):

- POKEY's init mode clears the LFSRs at one bit per cycle, so 17 cycles reset them fully.
- Battlezone's gap of about 56 cycles between the SKCTL writes therefore gives a fully
  deterministic RANDOM sequence from the SKCTL = 7 write. There is no power-up or chip-to-chip
  variation, short of a broken chip.
- Battlezone has no cycle stealing (a 1.5 MHz 6502A, static RAM).
- He has seen marginal 6502 clock timing shift POKEY's IRQ timing by one cycle, but never RANDOM.

This note takes that as given. It is his statement from hardware experience; nothing here measured
it.

Labels: **code** (BZONE.MAC and disassemblies made from the ROMs, not included here;
[tools/REPRODUCE.md](../tools/REPRODUCE.md)), **in MAME** (MAME 0.285, logs from the earlier runs),
**modelled** (`tools/pokeymodel.py`, and run 4, MODEL-INJECTED). Nothing in this note was run on real hardware, and no new MAME runs were made.

## 0. Is POKEY clocked from the same 1.5 MHz as the 6502?

**Update, 17 December: yes, confirmed from the schematic.** Atari's DP-156 shows POKEY's Φ2 (pin 7)
driven by the 6502A's own Φ2 output, buffered by a 74LS244 and a 74LS32 gate, with nothing on the
board that can add or remove a cycle. A pokey-reset-test result therefore maps onto Battlezone
clock for clock. The first real-hardware result (NTSC 130XE) is +7. See
[real-hardware-1.md](real-hardware-1.md), sections 2 and 3. The text below is kept as written.

- **MAME's driver: yes, the same frequency from the same crystal.** The CPU is
  `M6502(config, m_maincpu, BZONE_MASTER_CLOCK / 8)` (`bzone.cpp` line 609). The POKEY is
  `POKEY(config, "pokey", BZONE_MASTER_CLOCK / 8)` (`bzone_a.cpp` line 403). The master clock is
  `XTAL(12'096'000)` (`bzone.h`), so both run at 1.512 MHz. This is read from a copy of MAME's
  source whose version was not checked against 0.285.
- **Schematic: not found in the sources checked.** There are no schematic notes in this repo or the
  original source tree. One web search found listings that agree on 1.512 MHz for both
  chips (MAME's chip list and others). None named the clock pin feeding POKEY, so whether POKEY's
  φ2 input is the CPU's own φ2 output is not confirmed here. Avery Lee describes a 1.5 MHz 6502A
  with no cycle stealing. The [README](../README.md) already says POKEY is "clocked 1:1 with the CPU
  as on the Battlezone board". That rests on the same frequency, not on a checked schematic.

**Does a pokey-reset-test result map onto Battlezone?** On an Atari 8-bit, POKEY runs from the
CPU's φ2 (1.79 MHz NTSC, 1.77 MHz PAL). The test counts POKEY clocks from the SKCTL = 7 write and
fits an offset d. The generator steps once per POKEY clock, so the sequence against clocks after
release does not depend on the frequency.

- **If Battlezone's POKEY shares the CPU's φ2 (interpretation: the likely case):** CPU cycles
  after the write are POKEY clocks, so the mapping is one-to-one. A chip at offset d gives
  Battlezone the reads `rnd(42+d)`, `rnd(96+d)` and `rnd(219+d)` or `rnd(221+d)`.
  - Remaining risk: d also depends on how a CPU write and read line up with POKEY's clock edges.
    That is bus timing, and the Atari 8-bit's 6502C (SALLY) and Battlezone's 6502A could differ
    slightly. Avery Lee's "marginal timing shifts IRQ by one cycle" is the same kind of effect.
  - So a pokey-reset-test result fixes Battlezone's d to within about one clock. A capture on a
    Battlezone board fixes it exactly.
- **If POKEY had its own divided 1.512 MHz:** the phase between the two clocks would be set by
  the board's logic. It would be the same on every board of that design, not machine-specific,
  and could shift the mapping by part of a cycle, so by at most one clock.

## 1. The gap between the two SKCTL writes, every ROM set (code)

Cycles from the cycle that writes SKCTL = 0 to the cycle that writes SKCTL = 7, counted from the
instructions in between (`STA` zero page 3, `STA` absolute 4, `LDA #` 2):

| Set (MAME 0.285) | SKCTL = 0 | SKCTL = 7 | Instructions between | Gap | Reads after SKCTL = 7 |
|---|---|---|---|---|---|
| bzone (rev 2) | `$5654` | `$567B` | 18 | **56 cycles** | 42, 96, 219 or 221 |
| bzonea (rev 1) | `$5654` | `$567B` | 18 | **56 cycles** | 42, 96, 219 or 221 |
| dsrtwars (Desert Wars bootleg) | `$5654` | `$567B` | 18 | **56 cycles** | as bzone |
| bzonec (the set MAME labels cocktail) | `$5047` | `$507A` | 22 | **72 cycles** | 43, 97, 222 (MAME logs) |

- **bzone and bzonea:** 15 zero-page and absolute stores (clearing HITS, GOVER, TANGLE and so
  on), then `LDA #$07`, then `STA $182F`.
- **bzonec:** the same, plus four stores to its shadow and table bytes.
- **Desert Wars:** its `$5000` ROM is the same chip as bzone rev 2 (CRC `13de36d5`, 036414-02).
  So its start path is byte-identical. Its ROBCHK (`$69BE`-`$6AE6`) and its SIN/COS ROM (CRC
  `5d9d9111`, 036413-01) are identical too. Its few differing bytes are elsewhere: `$6762`,
  `$6B3D`, `$6B96` and `$7074` onwards. This was checked from the ROM files; no ROM data is
  included here.
- **bzonec read cycles:** 472 starts logged in MAME, all with bit 6 set, read at 43, 97 and 222 cycles. That is one cycle later than bzone.
- **Every gap is well over 17 cycles.** The whole start path runs inside the NMI, so nothing can
  interrupt it between the writes or before the reads. Under Avery Lee's rule all four sets leave
  init with a fully cleared generator.

## 2. Without chip variation: fixed offsets only

**Dropped as causes:**

- (c) per-chip start states.
- (a) a free-running generator. The reset is complete, so it can't happen.

**Weakened:** (d), edge jitter between -3 and -2. Avery Lee has never seen RANDOM shift with
marginal timing. It is not ruled out.

**What is left:** one fixed offset d for the design, the same on every machine. For bzone and
bzonea the reads are `rnd(42+d)`, `rnd(96+d)` and `rnd(221+d)` on bit-6 starts (modelled,
`tools/pokeymodel.py`):

| Offset | Reads (42, 96, 221) | TEMP1 on bit-6 starts | Glitch possible |
|---|---|---|---|
| MAME (lagged reads, not a fixed offset) | `$FF $FF $EC` | `$8D` (bit 6 clear: `$44`) | no |
| -4 | `$FC $CF $8F` | `$46` | no |
| -3 | `$FE $67 $47` | `$35` | no |
| **-2** | `$FF $B3 $A3` | **`$88`** | **yes, every bit-6 window start** |
| -1 | `$FF $D9 $D1` | `$84` | no |
| 0 (exact) | `$FF $EC $E8` | `$DE` | no |
| +1 | `$7F $F6 $F4` | `$16` | no |
| +2 | `$3F $7B $FA` | `$9B` | no |
| +3 | `$9F $3D $7D` | `$0E` | no |
| +4 | `$CF $1E $3E` | `$58` | no |
| +5 | `$E7 $8F $1F` | `$46` | no |
| +6 | `$F3 $C7 $8F` | `$35` | no |
| **+7 (Altirra 4.40)** | `$F9 $63 $C7` | **`$88`** | **yes, every bit-6 window start** |
| +8 | `$7C $31 $63` | `$2D` | no |
| +9 | `$3E $98 $B1` | `$5D` | no |

From -14 to +17 the only other dangerous offsets are -14 and +17 (REPORT section 8 checks -20 to
+20, and -64 to +64 adds -41, -34, +22 and +50).

**Rates for a dangerous offset (-2 or +7):**

- **Per random Start press = per game.** Each game has exactly one start, and later presses are
  ignored ([start-timing.md](start-timing.md) 1.1).
  - Model: 1.1 x 10^-3 (REPORT section 8).
  - Run 4 measured, offset -2: 1.35 x 10^-3, about 1 in 740 (MODEL-INJECTED). Run 4's "dangerous
    every start" start state, which acts the same, gave 1.24 x 10^-3.
  - +7, -14 and +17 behave the same (TEMP1 `$88` on every bit-6 window start). Run 4 did not
    measure them.
- **Best-timed press** (battlefield view, PRESS START lit): about 0.35% ([start-timing.md](start-timing.md) 1.5).
- **One cabinet at 300 games a week:** every 2 to 3 weeks. About 70 times in a 50,000-game life.
- **Every other offset in the table:** 0, on every machine, however Start is pressed.

**Against "extremely rare, but some machines repeat it" (interpretation):**

- With no chip variation every machine has the same d. The start race then predicts all or
  nothing: either every Battlezone glitched every few weeks of busy play (d = -14, -2, +7 or +17),
  or none ever did (any other d).
- "All machines, every few weeks" is not "extremely rare, never recreated in testing". 2,000 test
  starts would have shown it with about 88-93% probability.
- "Never" does not explain any report.
- Neither branch makes particular machines repeat it. That needs a machine-specific shift of d
  (section 3). Without one, the start race no longer fits the account. Avery Lee's input weakens
  it as the explanation and gives more weight to the other candidate: a bad read of HITS+1 in a
  kill's score add (REPORT section 10). That one is naturally machine-specific (a marginal board)
  and naturally rare. It is still unproven: no mechanism was found that favours the needed bytes.

## 3. Machine-specific factors that could move the reads

A shift of N cycles turns offset d into d + N; it matters only if it lands d on -14, -2, +7 or +17.
Only the angle read really decides: the halving read has bit 0 set at most clocks near 221
(REPORT section 8).

| Factor | Shift | Can it turn a safe offset into a dangerous one? |
|---|---|---|
| Marginal 6502 clock timing (Avery Lee: seen to move POKEY IRQ timing by one cycle, never RANDOM) | 0 or 1 cycle, per board, perhaps with temperature | Only if the design offset sits next to a dangerous one: -3 or -1 (to -2), +6 or +8 (to +7), and -15, -13, +16, +18. From 0 (exact) or MAME-like timing, no. Possible but unsupported. |
| ROM revision: bzone, bzonea, Desert Wars | 0: identical code and cycle counts from SKCTL = 7 to all three reads | No |
| ROM revision: bzonec (the set MAME labels cocktail) | +1 on every read (43, 97, 222), gap 72 | Its dangerous offsets are one lower in pokey-reset-test terms (-15, -3, +6, +16). But bzonec copies HITS+1 back from the player table 3.4 ms after the stray store (REPORT section 5), so it is immune by this route in MAME. |
| Replacement CPU (CMOS 65C02, other NMOS makers) | 0 on this path (code) | No. From `$567B` to `$6A7D` and in SIN/COS (`$5E4B`-`$5E76`) nothing changes cycle count on a 65C02. There is no decimal-mode arithmetic (the NMI does `CLD` first), no read-modify-write `abs,X`, and no `JMP (ind)`. The one page crossing (`LDA $5E77,X`, which makes the halving read 218 or 221) costs a cycle on both. |
| High-score-save kits | not checked | No kit ROM image or description was found in the sources checked; MAME has no kit sets. A kit that changes only the high-score code (CKSCOR, DISTBL, initials) and keeps its NVRAM elsewhere leaves this path's timing alone. A kit that patches anything from `$5643` (start accepted) to `$6A7D` (ROBCHK, TANKCK, SIN/COS), or holds the CPU with RDY on those accesses, shifts the reads by its added cycles N. That turns d into d + N, which could move a safe design offset onto a dangerous one on kitted machines only. To check: compare a kit's ROM bytes over `$5643`-`$567E`, `$69BE`-`$6AE6` and `$5E4B`-`$5E76` with the stock set, and look for RDY on its schematic. |
| POKEY clock phase, if not the CPU's φ2 | at most part of a cycle | Fixed by the board design, so the same on every machine of that design: not machine-specific. |
| Credit and attract timing, how players press | none on d | Changes how often a start lands in the window, not d. It scales every machine alike. |

**In short:** the code gives no machine-specific shift. Revisions and CPU swaps don't move the
reads (bzonec is immune anyway). Two candidates are left: a marginal board at an offset next to a
dangerous one, which Avery Lee has not seen for RANDOM, and a kit that changes this code, which
was not checked.

## 4. What still stands, what is ruled out

**Still stands:**

- The race is in the code: a Start press in the window, with INTCT bit 6 set and TEMP1 = `$88`,
  makes a motion store land on HITS+1 (REPORT section 6, code and MAME).
- In MAME it is harmless: MAME's reads lag (`$FF $FF $EC`), so TEMP1 is `$8D` or `$44` (in MAME).
- The values it would write, and their 70 and 96 after a kill, are modelled.
- The start-timing work stands (which phases, PRESS START and bit 6). It only matters if d is
  dangerous.
- bzonec is immune by this route (in MAME).

**Ruled out, on Avery Lee's information (not measured here):**

- Chip-to-chip and power-up variation in RANDOM after the reset: behaviour (c) and its "1 chip in
  32".
- An incomplete reset: behaviour (a), the free-running generator, for any set. The gaps are 56 and
  72 cycles, against 17 needed.

**Weakened:**

- Edge jitter (d).
- The start race as the explanation for "extremely rare, some machines". It now needs either a
  dangerous design offset plus some reason reports were rare, or a safe-but-adjacent offset plus
  marginal boards.

**Changed in what a test means:**

- One good measurement now settles the design offset for every machine, rather than one chip.
- "How many chips match" no longer matters, unless marginal timing turns out to move RANDOM.

## 5. The next real-hardware measurement

1. **Ask Avery Lee one question first.** Has Altirra's alignment been checked on a real Atari:
   the counter starting at the SKCTL = 7 write cycle + 1, which gives offset +7? Does he know
   what a real 8-bit reads 96 and 221 clocks after the write? If +7 is hardware-checked, Battlezone's
   d is +7 (subject to section 0) and every machine would glitch. That would contradict the
   accounts and need explaining.
2. **pokey-reset-test v1.2 on any one real Atari 8-bit, NTSC or PAL.** Under determinism one good
   run gives the offset. Run it cold and after 30 minutes, to see whether marginal timing moves it.
   A second machine checks the "same everywhere" claim. Read the result through section 0: it
   fixes Battlezone's d to within about one clock.
3. **A Battlezone board with a logic analyser,** to remove the mapping question. Trigger on the
   write of `$07` to `$182F` at game start. Record the data bus on the next three reads of
   `$182A` (expect 42, 96 and 221 cycles later on a bit-6 start). A handful of starts is enough
   if it is deterministic.
   - If the result is -2 or +7: the race fires on every machine, and the rarity needs another
     explanation.
   - If it is -3, -1, +6 or +8: try a marginal or hot board, since one cycle would make it
     dangerous.
   - If it is anything else: the start race is ruled out on that design, and the read glitch is
     the remaining candidate.
   - Added 16 December: at -3, +6, +8 or +12 (and -15, +16) one wrong bit in a RANDOM read is
     enough, so the measurement should also check whether that bit ever misreads. At 0 no single
     fault is enough. See [review-checks.md](review-checks.md), sections 2, 3 and 6.
4. **High-score kits:** obtain the ROM image of any kit fitted to the photographed machines, and
   do the byte comparison in section 3. No hardware is needed.

## Corrections this work found

- [start-timing.md](start-timing.md) 1.1 said MAME maps `$1828` as a plain input port. In bzone,
  `$1820`-`$182F` is the POKEY and `$1828` is its ALLPOT register, read through
  `pokey.allpot_r().set_ioport("IN3")`. Fixed.
