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
| Arcade ROM sets investigated | 4 (with the Desert Wars bootleg, which has no POKEY in MAME) |
| Real-hardware POKEY results | 1 (130XE, +7) |
| Instruction coverage in coverage replays | 85% |

Results are from the documented experiments through run 4, completed 10 December 2026, and the first hardware result, 17 December 2026. Coverage applies to the coverage replays, not every possible execution path.

## How the race works

The code leaves a fingerprint. TEMP1 = `$88` needs the angle read to give 3, and ROBCHK then stores sin(3) from the ROM table, `$096A`, in the bytes the tank movement adds. So the stray store writes `$6A` into the score's top byte, which the first kill re-adds in decimal as 70 (seven million), or `$96` when reversing (9.6 million). That holds whatever triggers the race; the tank's own movement never gives these values. Details: [review checks](docs/review-checks.md), section 4.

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

Historical photographs cluster at seven and 9.6 million, as this predicts, but the photographic sample is small and cannot by itself establish the cause.

## What the evidence shows

📚 **PRIOR ART / EXPERT CONTRIBUTION** — historical reports or externally established hardware facts; ★ **NEW** — a specific candidate contribution not located in earlier accounts checked; ◆ **NEW ANALYSIS / TEST** — independent analysis or a new experiment, including negative evidence. The million-point symptom itself is historical prior art, and players had [already speculated in 2012](https://forums.arcade-museum.com/threads/scoring-millions-of-points-in-battlezone-in-seconds.244380/page-3) that the fault occurred near the start of a game. The proposed specific code-level mechanism is not a proven explanation of the original cabinet fault. An additional [community analysis linked in a forum thread](https://forums.arcade-museum.com/threads/battlezone-normal-tanks-spawning-at-650-000-points.500054/page-2) could not be retrieved during this review, so priority is provisional.

| Finding | Status | Novelty / contribution |
|---|---|---|
| Start race affecting shared scratch state | Observed in stock MAME; stray writes reached the enemy kill counter | **◆ NEW ANALYSIS:** identifies the shared-state race and its actual stray write. |
| Race reaching player score | Reproduced with model-injected POKEY reads | **★ NEW:** identifies a concrete score-corruption mechanism; not yet reproduced on a cabinet. |
| Targeted stock-MAME attempts | No player score corruption through this race in 36,980 attempts | **◆ NEW TEST:** negative evidence in stock MAME, not proof the bug cannot occur on hardware. |
| Characteristic score values | Modelled distribution resembles historical examples; 70 and 96 are fixed by sin(3) in the code | **★ NEW ANALYSIS:** predicts specific score values from ROM code; the historical high scores were already reported. |
| Chip-to-chip variation in POKEY's reset | Ruled out, on Avery Lee's explanation of POKEY's init | 📚 **EXPERT CONTRIBUTION:** Avery Lee’s POKEY INIT explanation; applying it to Battlezone is new analysis. |
| Alternative score-add read fault | Reproduced by forcing a read; physical mechanism unknown; does not explain why the photos cluster at 7 and 9.6 million, which the race does | **◆ NEW TEST:** alternative mechanism demonstrated only by injected read fault. |
| POKEY timing on real hardware | +7 on an NTSC 130XE (first result); the schematic puts Battlezone at the same offset | **★ NEW EVIDENCE:** Avery Lee’s 130XE measurement using the companion test; Battlezone timing inferred from schematic, not yet measured on a cabinet. |
| POKEY serial loopback (SOD to SID) | Closed: no code in any set touches the serial port | **◆ NEW ANALYSIS:** closes a candidate explanation by inspecting the code. |

POKEY is explicitly initialised at game start. Avery Lee, the author of Altirra, explained that POKEY's init clears its random-number generator fully in 17 cycles; Battlezone holds it for 56, so the RANDOM sequence after the reset is the same on every chip and every start. Chip-to-chip variation is out, so everything comes down to one number: the offset, in clocks, of the RANDOM reads after the SKCTL = 7 write.

The first real-hardware result, from Avery Lee on an NTSC Atari 130XE, is **MATCH, ALTIRRA-LIKE +7** (readings 94:`$8F` 95:`$C7` 96:`$63` 219:`$1F` 221:`$C7`, no variation); Altirra's post-init timing is cycle-tested on real hardware. Atari's schematic (DP-156) shows Battlezone's POKEY clocked by the 6502A's own phase 2, with nothing that can add or remove a cycle, so Battlezone sits at +7: a dangerous offset. Details: [real-hardware result 1](docs/real-hardware-1.md).

| Offset | Wrong bits needed for the stray score write (modelled) |
|---|---|
| -2, **+7** (measured, 130XE; also -14) | 0: every machine exposed on every start that lands in the window |
| -3, +6 (also -15, +16) | 1: bit 2 of the angle read reading 0 instead of 1 |
| +8, +12 | 1: another single bit |
| 0 (exact) | 5: no single fault reaches it |

FAULT-INJECTED, in MAME: with that bit flipped on every start at -3 or +6, 10-11% of window presses wrote the score, and after the first kill 70 was 31-33% of values and 96 was 9%, the same as at a dangerous offset (MODEL-INJECTED: 31% and 10%). Details: [POKEY reset analysis](docs/after-phaeron.md) and [review checks](docs/review-checks.md).

**Prediction at +7** (modelled from run 4): about 1 game in 775 glitches when Start is pressed at a random attract moment, or 1 in 370 when starting straight after GAME OVER. Testing from power-on, where few presses land in the window, could easily miss it: about 1 in 1,400 starts. It also means a healthy cabinet should glitch within a few hundred presses made on the battlefield view while PRESS START is lit (about 1 in 300; nine in ten owners would see it within 700). If you have a Battlezone, please try it: [start timing](docs/start-timing.md), section 1.6.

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
| [Real-hardware result 1](docs/real-hardware-1.md) | The 130XE result, the schematic check, the serial loopback and the odds at +7 |
| [Tools](tools/) · [Media](media/) | Python, Lua and experimental recordings |

## Next step: physical hardware validation

The first home-computer result puts Battlezone at +7. What is still missing is the arcade board itself: a logic-analyser capture of the three RANDOM reads after a game start, or an owner who sees the glitch by pressing Start as described above.

The companion [POKEY Reset Test v1.2](https://github.com/MarkHawk/pokey-reset-test/releases/tag/v1.2) for Atari 8-bit computers checks the offset on more machines; the schematic shows a result carries over to Battlezone clock for clock.

Hardware results, including negative results, are welcome via the [diagnostic result form](https://github.com/MarkHawk/pokey-reset-test/issues/new?template=result.yml).

## Credits and licensing

Thanks to Ed Rotberg, Phil Lapsley, Andy McFadden, Avery Lee (POKEY's INIT behaviour, the first hardware result and the pointer to the schematic), the MAME team and the arcade preservation community. The [full credits and sources](docs/investigation-overview.md#credits-and-sources) include the original Atari source, annotated disassembly and historical accounts.

No ROM images or ROM-derived files are included. Reproduction requires your own Battlezone ROM sets.

Code: [MIT](LICENSE). Documentation: [CC BY 4.0](LICENSE-TEXT.md). Game screenshots and recordings remain Atari's copyright and are not covered by these licences.
