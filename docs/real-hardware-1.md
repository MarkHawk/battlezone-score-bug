# First real-hardware result: pokey-reset-test v1.2 gives +7

17 December 2026.

Labels used throughout:

- **measured**: on real hardware, by someone else, as reported. Nothing was measured on real
  hardware for this note.
- **from the schematics**: Atari DP-156 (Battlezone schematic package, 2nd printing) and TM-156
  (Operation, Maintenance and Service Manual, 1st printing). They are Atari's documents and are not
  included here. Page references are to the scanned PDFs as circulated, with the sheet or printed
  page number. Quotes are short.
- **code**: disassemblies of the ROMs (bzone = rev 2, bzonea = rev 1, and the set MAME labels
  cocktail, bzonec), Atari's BZONE.MAC, and a program image of Desert Wars (dsrtwars) built from
  MAME's ROM files. The disassemblies and images are ROM-derived, so they are not included.
- **in MAME**: MAME 0.285. Stock unless labelled otherwise.
- **modelled**: `tools/pokeymodel.py` (imported unchanged) and run 4's MODEL-INJECTED data.
- **interpretation**: my reading of the above. It is marked wherever it appears.

## 1. The result (measured)

| Field | Value |
|---|---|
| Program | pokey-reset-test v1.2 |
| Machine | Atari 130XE, NTSC (6502C "SALLY" CPU) |
| Media | ATR |
| Verdict line | MATCH, ALTIRRA-LIKE +7 |
| Readings (clock: value) | 94:`$8F` 95:`$C7` 96:`$63` 219:`$1F` 221:`$C7` |
| Variation | VAR:0 |
| Deep scan | 1,048,576 trials, TEMP1 = `$88` in 524,288 |
| Who | Avery Lee (author of Altirra) |
| Source | [AtariAge thread](https://forums.atariage.com/topic/395675-can-your-atari-8-bit-help-solve-a-1980-battlezone-arcade-mystery-30-second-pokey-test/), Avery Lee's comment 5938680, 17 December 2026. |

Avery Lee also said the following. These are his statements, not checked here:

- Altirra's post-init LFSR timing is cycle-tested against hardware. His Acid800 suite covers
  several models, including an 800.
- His Battlezone schematic shows POKEY pin 7 driven by the CPU's phase 2 clock. Section 2 confirms
  this from DP-156.
- Battlezone loops POKEY's serial output (SOD, pin 28) back to its serial input (SID, pin 24).
  The serial output bit powers up undefined and only a sent byte resets it.

**Check against the model (modelled).** All five readings equal `rnd(c + 7)` for their clock c.
No other offset from -20 to +20 fits all five. Over the generator's whole 131,071-step period, the
only other fit is offset 51,271, which no hardware could give. The deep scan's 524,288 is exactly
half of 1,048,576. That is what offset +7 predicts: TEMP1 = `$88` on every start with INTCT bit 6
set, and never on the others.

What +7 gives Battlezone (bzone and bzonea, reads at 42, 96 and 219 or 221 clocks, modelled):

| Read | Clock | Value at +7 |
|---|---|---|
| `$69E8` (goes to `$BC`) | 42 | `$F9` |
| `$6A47` angle | 96 | `$63` (nibble 3) |
| `$6A7D` halving, bit 6 set | 221 | `$C7` (bit 0 set) |
| `$6A7D` halving, bit 6 clear | 219 | `$1F` (bit 0 set) |
| TEMP1 on a bit-6 start | | **`$88`** |

So, if the 130XE result carries over one-to-one (section 3), every Battlezone start whose Start
press lands in a TEMP1 window with INTCT bit 6 set gets TEMP1 = `$88`, the condition for the stray
store on HITS+1. That is the dangerous case
of [after-phaeron.md](after-phaeron.md) section 2.

## 2. From the schematics: clocks, POKEY, reset, NMI, watchdog

### 2.1 POKEY's clock is the CPU's phase 2 (from the schematics)

The chain, from crystal to POKEY pin 7:

1. **Oscillator** (PDF p5, Sheet 2 Side A, "Clock"). Y2 is a 12.096 MHz crystal with a 2N3904
   (Q1). There is also an "ALTERNATE CKT" box with Y1 (12.096 MHz) between 7404-family gates (P5,
   S04). Either drives R9/S04 into the "12MHZ" line. The parts list gives Y2 as "12.096 MHz,
   ±.005%, Crystal" (TM-156 PDF p49, printed p44).
2. **Divider.** N4 is a 74193 counter clocked by 12MHZ on UP. QA gives 6MHZ, QB 3MHZ and QC
   **1.5MHZ**: 12.096 MHz / 8 = 1.512 MHz. P8 (74LS08) gates 3MHZ and 6MHZ into E3MHZ and E6MHZ,
   with the other input on P,R67. N5 (74LS393) divides further, to "3KHZ" and "E12KHZ".
3. **CPU.** L/M/N3, "90-6013 (6502A)" (PDF p5; parts list "90-6013 Microprocessor (L/M/N3)",
   TM-156 PDF p49). Its **Φ0 input (pin 37)** is the 1.5MHZ line. There is no gate, latch or
   stretch between N4's QC and pin 37.
4. **Φ2 out to the bus** (PDF p5 to p6, the two halves of Sheet 2 Side A). The CPU's **Φ2 output
   (pin 39)** goes through N2, a 74LS244 buffer (pin 17 to pin 3), to the net labelled Φ2. K2
   (7404 family) makes Φ2-bar from it. L2, a 74LS32 OR gate with pin 1 grounded, passes Φ2 to
   **EΦ2** on pin 3. With one input at ground it acts as a plain buffer.
5. **To the Auxiliary PCB.** Main-board connector J19 pin 13 is EΦ2 (PDF p6). On the Auxiliary
   PCB (PDF p11, Sheet 3 Side B), EΦ2 enters on harness pin 12.
6. **POKEY** (PDF p11, "Control Panel Inputs and Audio Generator"). C012294-01 at B/C2. Parts
   list: "Audio I/O N-Channel MOS/LSI Custom Chip (B/C2)" (TM-156 PDF p44, printed p39).
   **Pin 7 (Φ2) is EΦ2.**

**Confirmed (from the schematics):** POKEY is clocked by the 6502A's own Φ2 output, buffered
through one 74LS244 and one 74LS32 gate. It does not have a separately divided clock. This
replaces "Not confirmed by a source checked" in [review-checks.md](review-checks.md) section 1
and the open question in [after-phaeron.md](after-phaeron.md) section 0. The CPU's Φ0 comes
straight from the crystal's divide-by-8 counter, with no gating.

### 2.2 The rest of POKEY's wiring (from the schematics, PDF p11)

- **SOD (pin 28) is wired to SID (pin 24)**, with R46 (1K) pulling the SOD/SID net up to +5 V.
  R46 is in the parts list's 1K resistors (TM-156 PDF p44). On this sheet the net goes nowhere
  else: no test point, edge-connector pin or jumper.
- Chip selects: CS0-bar (pin 30) is SWITCHES; CS1 (pin 31) is P,R3, the "R3,22 1K (PULLUP)" net
  in the Auxiliary PCB's power block. R/W (pin 32) is ER/WB. A0-A3 are EAB0-EAB3. D0-D7 are
  ED0-ED7.
- AUD (pin 37) has R56 (10K) to +5 V and C25 (.015 µF) to ground, and feeds the audio circuit.
- P0-P7 (pot inputs) carry the control-panel switches. That is how Start, fire and the treads
  are read through ALLPOT (`$1828`).
- **Not drawn as connected in this block:** IRQ (pin 29), BCLK, OCLK, K0-K5, KR1 and KR2. Only
  the pins listed above have wires.

### 2.3 Other serial-line connections (from the schematics)

Apart from SOD-to-SID and R46, none was found. The main board's J19 (PDF p6) carries data,
address, ER/WB, EI/O, EΦ2, E6MHZ, E12KHZ and E3MHZ, and no serial signal. The main board has a
"TEST CONNECTOR - FOR ATARI MANUFACTURING ONLY" (PDF p5/p6). It carries the CPU's address and
data lines, Φ2, R/W and DATA DISABLE, so it would be a convenient logic-analyser point (section
7). It carries no serial line.

### 2.4 Anything that could move a CPU read by a clock on a real board (from the schematics)

| Item | What the schematic shows (PDF p5 unless stated) | Can it shift the start path by a whole cycle? |
|---|---|---|
| READY (pin 2) | tied to P,R18 with IRQ and S.O. | No. Nothing pulls it low, so there are no wait states or cycle stealing. The map's "HALT" (read at `$0800`) is the vector generator's status bit, not a CPU halt. |
| IRQ (pin 4) | tied to P,R18; POKEY's IRQ pin not drawn | No. IRQ is never asserted. |
| S.O. (pin 38) | tied to P,R18 | No. |
| NMI (pin 6) | from the "NMI Counter" L4 (74LS161) clocked by 3KHZ, through K2 (S04) | No. The whole start path, from SKCTL = 0 to the third RANDOM read, runs inside one NMI handler (code). The NMI's arrival time decides when the path starts, not the gaps inside it. |
| RESET (pin 40) | "Power Reset and Watchdog Counter": SW1, R33, C30 and CR1 into B6 (74LS14); watchdog M4 (74LS393) clocked by 3KHZ, cleared by WDCLR (memory map `$1400`, "WATCHDOG CLEAR") through J4 (74LS00); WDDIS with R21 and L5 (74LS08); L10 (74LS74) drives RESET-bar | No. A watchdog bite restarts the program. It cannot stretch one instruction. |
| Φ0 | the counter output, no gating | No clock stretching. |
| Φ2 to POKEY | two TTL gates after the CPU's own Φ2 (LS244, LS32) | Not by itself. Interpretation: the address, data and R/W lines are buffered too (the buffers on PDF p6, then the harness). A few tens of nanoseconds of skew sits well inside a 661 ns cycle at 1.512 MHz. |
| Crystal tolerance (±.005%) and the alternate oscillator | same frequency | No. Cycle counts don't depend on frequency. |

**Answer (from the schematics, with the interpretation marked above):** nothing on the board can
add or remove a cycle between the SKCTL = 7 write and the RANDOM reads. There is no RDY, no DMA,
no clock gating, and no interrupt that can land inside the path.

### 2.5 A correction for start-timing 1.1 (from the schematics and in MAME)

The NMI rate is 3KHZ / 12, not 250 a second. 12.096 MHz / 4096 = 2,953 Hz, divided by 12 gives
**246.1 Hz**, one NMI every **6,144** CPU cycles (4.06 ms):

- MAME's driver uses `BZONE_CLOCK_3KHZ / 12` (`bzone.cpp` line 611, in a copy of MAME's source whose
  version was not checked against 0.285).
- The attract-phase runs log 246 or 247 ticks per emulated second.
- [start-timing.md](start-timing.md) 1.1 said 6,048 cycles and 250 a second, now corrected there
  and in [REPORT](REPORT.md). It was an error in the text only. The odds in that note are per
  tick and use counted ticks, so they don't change.

## 3. Mapping the 130XE result to Battlezone

**What the test counts (code, pokey-reset-test `docs/TIMING.md`).** "Clock" runs from the write
cycle of `STA SKCTL` (#7) to the read cycle of `LDA RANDOM`, "as on Battlezone". It counts every
machine cycle, including the refresh cycles ANTIC steals while the CPU is halted. Each of those is
still a Φ2 cycle, so POKEY counts it. The test reads RANDOM at the same distances Battlezone
does: 42, 96, and 219 or 221.

On Battlezone every CPU cycle is a POKEY clock, and nothing steals cycles (section 2.4). So
"cycles from the write to the read" means the same thing on both machines.

**SALLY in a 130XE against a 6502A in Battlezone, for this path (interpretation):**

- **Same instructions, same bus cycles.** Both are NMOS 6502 cores. `STA abs` writes on its 4th
  cycle and `LDA abs` reads on its 4th. SALLY's additions (the HALT input for ANTIC DMA, R/W
  tri-state) are only active when ANTIC halts the CPU. The test's timing proof places those
  stolen cycles and counts them.
- **POKEY sees the same thing on both.** In both machines its Φ2 comes from the CPU's own Φ2
  output (in the XL/XE, the CPU's Φ2 output feeds POKEY; on Battlezone, after two TTL gates). In
  both, POKEY latches writes and drives reads on the same Φ2 edges, so its count of cycles between
  them is the same.
- **Clock speed** (1.79 MHz against 1.512 MHz): the generator steps once per Φ2. Battlezone's
  slower clock gives the bus timing more margin, not less.
- **Same chip family.** Both use the C012294 POKEY. Avery Lee says his tests agree across several
  models, including an 800 (his statement).

**Could Battlezone be +6 or +8?** That needs a whole cycle more or less between the write POKEY
latches and the read it serves. Nothing on DP-156 can do that: no RDY, no clock stretch, no DMA
(section 2.4). Gate delays are tens of nanoseconds against a 661 ns cycle. The remaining risk is a
board or chip with marginal timing, so that an edge lands on the other side of a Φ2 transition.
Avery Lee has seen marginal timing move POKEY's IRQ by one cycle, but never RANDOM.

**Likelihood on a real Battlezone (interpretation): +7, by a wide margin.** +6 and +8 need a
whole-cycle mechanism that the schematic doesn't show. Neither is favoured over the other.

**Other sets at +7 (modelled, code):**

- **bzonec** (the set MAME labels cocktail) reads one cycle later (43, 97, 222). At +7 it gets
  `$7C $31 $63`: TEMP1 `$2D`, not dangerous. It is also immune by this route ([REPORT](REPORT.md) section 5).
- **Desert Wars (dsrtwars): MAME has no POKEY for it.** MAME 0.285 lists its devices as an
  AY-3-8910A, the 6502, the AVG and the math box (`mame -listdevices dsrtwars`). Its map puts the
  AY at `$1820`-`$1821` and IN3 at `$1828`, and leaves `$182A` unmapped (`dsrtwars_map`,
  `bzone.cpp`). The driver is flagged MACHINE_NOT_WORKING. In MAME it still writes SKCTL 0 and 7
  at the same addresses and reads `$182A` (in MAME, section 4). Where bzone writes POKEY's audio
  registers, Desert Wars has JSRs into its own code at `$F800`-`$FAFF` (code). Whether the real
  bootleg board has a POKEY, and so whether the race applies, is not known from the sources
  checked. [after-phaeron.md](after-phaeron.md) section 1 treats it as bzone. That holds for its
  code, not necessarily for its hardware.

## 4. The serial loopback

### 4.1 What the code touches (code)

Every operand pointing at `$1820`-`$182F` was found by a byte search of the full program images
(bzone, bzonea, bzonec and the dsrtwars image, including dsrtwars's upper 2 KB). That catches code
the disassembler may have treated as data.

| Register | Address | bzone / bzonea / dsrtwars | bzonec |
|---|---|---|---|
| SKSTAT (read) | `$182F` | never read | never read |
| SERIN (read) | `$182D` | never read | never read |
| SEROUT (write) | `$182D` | never written | never written |
| IRQEN (write) / IRQST (read) | `$182E` | never | never |
| SKRES (write) | `$182A` | never written | never written |
| SKCTL (write) | `$182F` | `$00` at `$5654` and `$7AD1`; `$07` at `$567B` and `$7ADD` | `$00` at `$5047`, `$75DE`, `$7E48`; `$07` at `$507A`, `$75EA`, `$7E54` |

- SKCTL only ever gets `$00` or `$07`. Bits 4-6 (serial mode) are always 000, bit 7 (force break)
  is always 0, and bit 3 (two-tone) is always 0.
- The only other byte pattern found, `B5 2D 18` at `$6354` (bzonec `$5D67`), is `LDA $2D,X`
  followed by `CLC`. It doesn't touch POKEY.
- `STA $1820,X` (sound, `$79E1` and `$7A0C`) has X from 3 down to 0, so it only reaches
  `$1820`-`$1823`.
- The `(zp),Y` stores go through the vector-list pointer `$02`/`$03` (vector RAM from `$2000`).
  The other `(zp),Y` "stores" in the listing are jump-table data, not code.
- `CMP ($00,X)` at six places per set (bzone `$5F8C`, `$6080`, `$60E1`, `$690C`, `$6979`,
  `$6B79`) is Atari's delay. BZONE.MAC labels it `CMP NX,0 ; WASTE TIME`. Its address depends on
  X and zero page, so it can read anywhere, POKEY included. Its flags are overwritten before they
  are used (checked after `$6B79`: `LDA` sets N and Z, and C is reloaded by `LSR` or `CMP #$80`
  before any branch on it). A POKEY read has no side effects. So these reads can't feed anything
  back.
- bzonec's third pair (`$7E48`/`$7E54`) sits in a stretch of its last ROM (`$7E01`-`$7EA5`) that is
  byte-identical to rev 1 and rev 2's reset code at `$7A8A`-`$7B2E`. No `JMP` or `JSR` to `$7Exx`
  was found, the vectors point to `$75D9`, and the MAME runs below never executed it.
  Interpretation: leftover bytes, not live code.

**The self-test** (BZSTST.MAC, entered with the self-test switch) is covered by the same search
and the MAME runs. It writes `$1820`-`$1826`, `$182B` (POTGO) and SKCTL `$00`/`$07` at reset. It
never reads SKSTAT, SERIN or IRQST, and never writes SEROUT or IRQEN.

### 4.2 The same in MAME (in MAME, inputs only)

A read and write tap on `$1820`-`$182F` (a short MAME Lua script, not included) counted every
access by register, PC and (for `$1829`-`$182F`) value. The runs took about 4 minutes of wall time
in total:

| Run | Emulated | Games started | Reads of `$182D`-`$182F` | Writes to `$182D`/`$182E` | SKCTL values |
|---|---|---|---|---|---|
| bzone, play (`nmi.lua` bot, seed 7) | 1,800 s | 17 | 0 | 0 | `$00`, `$07` only |
| bzonea, play | 1,800 s | 15 | 0 | 0 | `$00`, `$07` only |
| bzonec, play | 1,800 s | 17 | 0 | 0 | `$00`, `$07` only |
| bzone, bzonea, bzonec, self-test switch on | 120 s each | | 0 | 0 | `$00`, `$07` (reset only) |
| dsrtwars, attract | 300 s | | 0 | 0 | `$00`, `$07` |
| dsrtwars, self-test | 120 s | | 0 | 0 | `$00`, `$07` |

There were other reads in the range:

- `$1820`-`$1823`: the 6502's dummy read inside `STA $1820,X`, which MAME models. A real 6502
  makes it too.
- A handful at `$1821`, `$1822`, `$1829` and `$182B`, from the `WASTE TIME` compare at `$6B79`.
- `$1828` (ALLPOT, the switches) and `$182A` (RANDOM).

### 4.3 What the loopback can do

**It can't matter to the game (code, from the schematics).** The SOD-to-SID loop reaches only
SERIN, SKSTAT and the serial IRQ bits. No set reads SERIN or SKSTAT, none enables an IRQ, and
POKEY's IRQ pin isn't drawn as connected, while the CPU's IRQ is tied high (section 2.4). It isn't
a self-test (the manual's self-test is RAM, ROM, math box and switches, TM-156 PDF p14-15, printed
p7-8). It isn't a copy-protection check: the checks in [REPORT](REPORT.md) section 4 use the vector
list and ROM, and none reads POKEY.

**Could a flaky loopback reach the score or TEMP1? No by any logical path.** TEMP1 comes from
RANDOM, and in mode 000 the serial input doesn't feed the generator (interpretation, from POKEY's
register model: SID shifts into SERIN and shows in SKSTAT bit 4). An electrical fault on the
SOD/SID net, such as a short, would be a hardware fault of the chip like any other. It wouldn't be
a code path.

Interpretation of why the loop is there: it gives SID a defined level through R46, rather than
leaving an NMOS input floating. Nothing in the documents says why.

**Service manual (TM-156).** The OCR text and the self-test pages read (PDF p14-15) mention no
serial line, loopback or POKEY test. "Serial" appears only as the game's serial number (PDF p2,
p10). The sounds test is "starting a game and proceeding" (PDF p15, printed p8).

## 5. How rare at +7 (modelled, from run 4's data)

### 5.1 Per game start

At +7, TEMP1 is `$88` on every bit-6 window start, exactly as at -2, the offset run 4 measured as
behaviour b. The halving read has bit 0 set at both 219 and 221 for both offsets. Only the clock-42
read differs (`$F9` against `$FF`), and it goes to `$BC`, not into the store. So run 4's -2 rates
apply unchanged (interpretation).

Inputs, recomputed from the files rather than copied from earlier notes:

- **Glitch per TEMP1 = `$88` start, by window part** (run 4, all start-race chunks): M.SET 20,592 / 21,509 = **0.957**; object check
  12,080 / 151,120 = **0.080**.
- **Window rate per phase** (12 attract-phase runs, pooled; [start-timing.md](start-timing.md) 1.3).
- **M.SET share per phase** (the `starttiming.lua` runs).
- **P(INTCT bit 6)** = 1/2 at a random moment, 3/4 while PRESS START is lit (start-timing 1.4).

| Phase | Mean length | Window rate | M.SET share | Per press | PRESS START lit |
|---|---|---|---|---|---|
| High-score table | 8.3 s | 0 | | **0** | |
| Logo | 13.3 s | 1.50% | 4.3% | 0.088% (1 in 1,130) | (not drawn) |
| Battlefield view in the cycle | 16.8 s | 2.13% | 14.8% | 0.224% (1 in 450) | 0.34% |
| GAME OVER right after a game | 60.1 s | 1.79% | 25.1% | **0.269% (1 in 370)** | 0.40% |
| First battlefield view after power-on | 17.4 s | 0.67% | too few (9 window ticks a run) | 0.070% (range 0.027-0.32%) | |

The power-on row uses the battlefield's M.SET share. The range runs from "all object check" to
"all M.SET".

[start-timing.md](start-timing.md) 1.5 used to give 0.33% for the lit GAME OVER press. That
figure came from the two `starttiming.lua` runs, which are identical and so hold one GAME OVER
screen (window rate 1.46%). The 12 attract-phase runs give 1.79%, varying from 0.78% to 3.23% per
screen. 0.40% is the better figure, and start-timing 1.5 is now corrected to the 12-run rates.

**Realistic start patterns (modelled):**

| How games are started | Glitch per game | About 1 in | 300 games a week | Per year |
|---|---|---|---|---|
| Coin-up then Start at a random moment of the steady attract cycle (table, logo, field), weighted by length (38.4 s cycle) | **0.129%** | 775 | every 2.6 weeks | 20 |
| Start straight after GAME OVER (random moment of the 60 s screen) | **0.269%** | 370 | every 1.2 weeks | 42 |
| Half and half (a queue of players, and idle spells) | 0.20% | 500 | every 1.7 weeks | 31 |
| For comparison, run 4 measured at -2 (presses spread over its attract timeline, MODEL-INJECTED) | 0.135% | 740 | every 2.5 weeks | 21 |

- Over a 50,000-game cabinet life that is about 65 to 135 glitched games.
- At 300 games a week, the chance of at least one in four weeks is 79% to 96%.
- What a glitch looks like (run 4, behaviour b, MODEL-INJECTED): HITS+1 non-zero at the start of
  the game. In 40% of them it is `$6A` or `$96`, which becomes 7,0xx,000 or 9,6xx,000 after the
  first kill.

### 5.2 Could Atari's testing have missed it? (modelled, interpretation)

The chance of seeing at least one glitch in N test starts:

| Starts made from | Per start | 100 starts | 500 | 1,000 | 2,000 |
|---|---|---|---|---|---|
| Power-on or self-test exit, first battlefield view (window share about 1%) | 0.070% (0.027-0.32%) | 7% (3-27%) | 30% (13-80%) | 50% (24-96%) | 75% (42-100%) |
| Random attract moments | 0.129% | 12% | 48% | 72% | 92% |

- Whether leaving self-test restarts through the power-on path wasn't checked here. If it does,
  test-mode starts fall in the first row.
- **In-house testing:** a few hundred starts from power-on could well miss it (70% chance of
  missing it in 500 starts at the central rate).
- **Location testing and production:** they couldn't. Every cabinet would show it every 1 to 3
  weeks of busy play.

**Interpretation: this clashes with the accounts.** If Battlezone is at +7, the start race
predicts that every machine shows a 7-digit (or other wild) score every few weeks of busy play.
That is not "extremely rare, some machines repeat it". Ways out, none tested:

1. Battlezone's offset isn't +7 after all. Section 3 found no mechanism for that, so this is the
   least supported.
2. Real attract timing gives far fewer window starts than MAME's. The window rate depends on the
   main loop's timing, including the math box and the vector generator, as MAME models them.
3. It did happen as often as predicted, and operators and players took it as a fault and didn't
   report it.
4. Something on a real board, not in MAME, undoes the store before it shows.

A capture on a Battlezone board (section 7) separates 1 from the rest.

## 6. The set MAME labels cocktail (bzonec): what MAME says, and its age against rev 1 and rev 2

**MAME's driver (in MAME, driver source and MAME 0.285's listing):**

- `ROM_START( bzonec ) // cocktail version`.
- Its title is "Battle Zone (cocktail)", year 1980, Atari. That is the same year as bzone
  ("Battle Zone (rev 2)") and bzonea ("Battle Zone (rev 1)").
- MAME flags it MACHINE_NO_COCKTAIL (`-listxml`: `cocktail="preliminary"`), so MAME doesn't
  emulate the cocktail screen flip.
- The driver comments say nothing about a prototype or a later revision. Its ROMs are named by
  address (`bz1g4800` to `bz1a7800`, `bz3b3800`), not by Atari part number. It shares only
  `036422-01.bc3` with the other sets.

Whether a cocktail Battlezone was sold: not found in the sources checked. TM-156 describes the
upright only.

**Its code against rev 1 and rev 2 (code):**

| Feature | rev 1 (bzonea) | rev 2 (bzone) | bzonec |
|---|---|---|---|
| What differs between rev 1 and rev 2 | | the `$5000` ROM only: one data byte at `$5340` (`$70` against `$67`) and the high-score display block `$54A8`-`$553C` | |
| High-score icons | up to ten per entry (`CPX #$0A` loop, `$54F1`-`$5515`) | one icon for any entry of 100,000 or more | **rev 1's loop**, byte for byte (`$4E3A`-`$4E5E`) |
| HITS+1 shadow guard in the NMI ([REPORT](REPORT.md) section 5) | no | no | **yes** (`$4F19`-`$4F30`) |
| Two-player save, restore, player-up | no | no | yes |
| Protection checks (TRAP1, TRAP2, FINISH) | yes | yes | yes, moved |
| Start path | gap 56, reads 42, 96, 219/221 | same | 4 extra stores: gap 72, reads 43, 97, 222 |
| Leftover bytes | | | `$7E01`-`$7EA5` identical to rev 1 and rev 2's `$7A8A`-`$7B2E`, not reached (section 4.1) |
| Atari's source tree (historicalsource) | the same as rev 1 | | has no two-player code and no guard |

**Older or newer? (interpretation)**

- bzonec has rev 1's high-score icons, not rev 2's change. So it doesn't contain rev 2's one
  change.
- It adds a whole two-player block, with the score guard inside it, that neither rev has. Atari's
  source tree (rev 1) lacks it too.
- Its last ROM carries a stretch of rev 1 and rev 2's reset code as unused bytes, which fits a
  build made over an image of that code.

My reading: bzonec branched from rev 1's code, or from code common to both revs, and added the
two-player code. So it is newer than rev 1's source. Whether it came before or after rev 2 can't be
told. Missing rev 2's icon change fits either "branched before rev 2" or "a separate line that
never took the change". The guard belongs to the two-player block, so its absence from rev 1 and
rev 2 says nothing about order. None of this shows that it was sold.

## 7. What would settle it

1. **A logic analyser on a Battlezone board**, on the manufacturing test connector (PDF p5/p6:
   address, data, Φ2, R/W). Trigger on the write of `$07` to `$182F` at game start. Record the
   data bus on the next three reads of `$182A` (expect 42, 96 and 221 cycles on a bit-6 start).
   - At +7 the values are `$F9`, `$63`, `$C7`.
   - If they are, the start race fires on real Battlezones, and section 5.2's clash needs
     explaining.
2. **Window rate on a real board:** the share of NMI ticks that land in M.SET or the object check
   during attract. Use the same analyser and count NMI entries with the return PC in
   `$6310`-`$634E`, `$5E00`-`$5EFF` or `$68D6`-`$6992`. That tests way out 2 above.

## How this was checked

- The schematic and manual pages were rendered from the scans and read by eye. Their OCR text is
  too poor to search.
- MAME 0.285: 13 short runs with the register tap above, about 4.5 minutes of wall time.
- `tools/pokeymodel.py` for the offsets, and run 4's logs for the rates (as in
  [REPORT](REPORT.md) section 9).
