# Battlezone: investigating the million-point score bug

**Reverse engineering · 6502 assembly · Automated emulation · Fault injection · Hardware timing**

Atari's *Battlezone* (1980) has a famous intermittent fault: some machines display scores of several million points that nobody could have earned. The original development team knew about the bug but could not reproduce it in testing.

This independent investigation examines the original code and uses automated experiments in MAME to identify how the score might become corrupted.

## Key discovery

A race condition between the attract-mode tank movement routine and new-game interrupt handler can redirect a memory write into the player's score. Under specific modelled POKEY random-number conditions, the race produces scores resembling historical reports.

**The score corruption mechanism has been demonstrated in emulation with model-injected POKEY reads. The historical cause and physical hardware trigger remain unverified.**

![Model-injected reproduction of a game starting at 9,600,000](media/start-race-d3-full-game.gif)

*Model-injected POKEY, MAME 0.285, upright revision 2. The replay uses inputs from power-on; the random reads are replaced by the model. This is not a stock-MAME or original-hardware reproduction.*

## Investigation at a glance

| Metric | Reported result |
|---|---:|
| Automated emulated testing | Over 1,000 hours |
| Model-injected start-race corruptions analysed | 32,672 |
| Potential score-writing store instructions audited | 106 |
| Targeted start attempts with stock MAME | 36,980 |
| Arcade ROM sets investigated | 3 |
| Instruction coverage in coverage replays | 85% |

Results are from the documented experiments through run 4, completed 10 December 2026. Coverage applies to the coverage replays, not every possible execution path.

## How the race works

```mermaid
flowchart TD
    A[Attract-mode tank movement uses a temporary index] --> B[Start pressed: NMI interrupts movement]
    B --> C[New-game code overwrites the temporary index]
    C --> D{POKEY reads and interrupt counter produce index 0x88?}
    D -->|Yes| E[Movement resumes with wrong index]
    E --> F[Indexed store targets score high byte 0xB9]
    D -->|No| G[This particular score write is not triggered]
```

The indexed movement store can target the score when its index becomes `$88`: `$31 + $88 = $B9`. POKEY supplies the conditions for the index, not the score value itself.

The modelled race produces a concentration of values around seven million and 9.6 million after decimal score arithmetic. These resemble some historical photographs, but the small photographic sample does not establish causation.

## Where 7 and 9.6 million come from

TEMP1 = `$88` needs the angle read to give 3. ROBCHK then stores sin(3) from the ROM table, `$096A`, in `$1D`/`$1E` (`$6A93`), the same bytes the tank movement adds to its position. If the NMI lands after the movement code has loaded its own value there (M.SET, `$6323`), ROBCHK's replaces it. The stray store then writes `$6A` into the score's top byte (M.FOR1, `$6366`), which the first kill re-adds in decimal as 70: seven million. Reversing (M.REV, `$6384`) writes `$96`: 9.6 million. This follows from the code however the race is triggered; the tank's own movement never gives these values. A third writer (BAKOUT, `$63C4`) gives scattered values. Details: [review checks](docs/review-checks.md), section 4.

## What the evidence shows

| Finding | Status |
|---|---|
| Start race affecting shared scratch state | Observed in stock MAME; stray writes reached the enemy kill counter |
| Race reaching player score | Reproduced with model-injected POKEY reads |
| Targeted stock-MAME attempts | No player score corruption through this race in 36,980 attempts |
| Characteristic score values | Modelled distribution resembles historical examples; 70 and 96 are fixed by sin(3) in the code |
| Chip-to-chip variation in POKEY's reset | Ruled out, on Avery Lee's explanation of POKEY's init |
| Alternative score-add read fault | Reproduced by forcing a read; physical mechanism unknown |
| Original hardware behaviour | Not yet tested |

POKEY is explicitly initialised at game start. Avery Lee, the author of Altirra, explained that POKEY's init clears its random-number generator fully in 17 cycles; Battlezone holds it for 56, so the RANDOM sequence after the reset is the same on every chip and every start. Chip-to-chip variation is out. Interpretation: the race is very likely the mechanism. The open question is the trigger, and it comes down to one number: the real offset, in clocks, of the RANDOM reads after the SKCTL = 7 write.

| Offset | Wrong bits needed for the stray score write (modelled) |
|---|---|
| -2, +7 (also -14) | 0: every machine exposed on every start that lands in the window |
| -3, +6 (also -15, +16) | 1: bit 2 of the angle read reading 0 instead of 1 |
| +8, +12 | 1: another single bit |
| 0 (exact) | 5: no single fault reaches it |

FAULT-INJECTED, in MAME: with that bit flipped on every start at -3 or +6, 10-11% of window presses wrote the score, and after the first kill 70 was 31-33% of values and 96 was 9%, the same as at a dangerous offset (MODEL-INJECTED: 31% and 10%). MAME and Altirra put the offset in different places; neither has been checked on a real chip. Details: [POKEY reset analysis](docs/after-phaeron.md) and [review checks](docs/review-checks.md).

## Engineering approach

- Reverse engineer original 6502 code and compare ROM revisions.
- Instrument MAME with Lua and automate gameplay, sub-frame inputs and memory-write monitoring.
- Model POKEY polynomial behaviour in Python and investigate interrupt timing.
- Test competing explanations using controlled fault injection, with injected and stock runs labelled separately.
- Compare experimental results with historical evidence and revise assumptions in response to expert feedback.

The investigation, test harness and write-up were built with the help of Claude, an AI assistant made by Anthropic.

## Explore the research

| Start here | Purpose |
|---|---|
| [Documentation guide](docs/README.md) | Reading paths for the investigation |
| [Detailed investigation overview](docs/investigation-overview.md) | Full evidence narrative, run tables, historical context and sources |
| [Technical report](docs/REPORT.md) | Assembly analysis, methodology and experimental details |
| [Reproduction guide](tools/REPRODUCE.md) | Run the models and emulator experiments |
| [Start-race timing](docs/start-timing.md) | Interrupt windows and the limits of the race explanation |
| [POKEY reset analysis](docs/after-phaeron.md) | Initialisation and revised assumptions |
| [Altirra comparison](docs/altirra-check.md) | Emulator timing differences |
| [Review checks](docs/review-checks.md) | Outside review checked; bit distances, read faults, where 70 and 96 come from |
| [Tools](tools/) · [Media](media/) | Python, Lua and experimental recordings |

## Next step: physical hardware validation

The key unresolved question is whether original POKEY hardware returns the necessary RANDOM values at the relevant CPU clock offsets. If the offset is one bit from danger (-3 or +6), the second question is whether that bit ever misreads.

Two routes are documented: a logic-analyser capture from a Battlezone board, or the companion [POKEY Reset Test v1.2](https://github.com/MarkHawk/pokey-reset-test/releases/tag/v1.2) for Atari 8-bit computers. Home-computer results must account for timing differences before being generalised to arcade boards.

Hardware results, including negative results, are welcome via the [diagnostic result form](https://github.com/MarkHawk/pokey-reset-test/issues/new?template=result.yml).

## Credits and licensing

Thanks to Ed Rotberg, Phil Lapsley, Andy McFadden, Avery Lee, the MAME team and the arcade preservation community. The [full credits and sources](docs/investigation-overview.md#credits-and-sources) include the original Atari source, annotated disassembly and historical accounts.

No ROM images or ROM-derived files are included. Reproduction requires your own Battlezone ROM sets.

Code: [MIT](LICENSE). Documentation: [CC BY 4.0](LICENSE-TEXT.md). Game screenshots and recordings remain Atari's copyright and are not covered by these licences.
