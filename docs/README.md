# Documentation guide

[Back to project overview](../README.md)

The investigation concerns an intermittent enormous-score bug in Atari Battlezone (1980). The original hardware trigger is not yet established. Choose a reading path according to your interests.

## Reading paths

| If you want to… | Read |
|---|---|
| Understand the discovery in a minute | [Project README](../README.md) |
| See the full evidence and experimental results | [Detailed investigation overview](investigation-overview.md) |
| Audit the assembly, methods and findings | [Technical report](REPORT.md) |
| Reproduce the experiments | [Reproduction guide](../tools/REPRODUCE.md) |
| Understand the interrupt race and start timing | [Start timing](start-timing.md) |
| Understand the POKEY reset assumptions and expert feedback | [Post-phaeron analysis](after-phaeron.md) |
| Compare MAME and Altirra timing | [Altirra comparison](altirra-check.md) |
| Check an outside review: bit distances, read faults, where 70 and 96 come from | [Review checks](review-checks.md) |
| See the first real-hardware result, the schematic check and the odds at +7 | [Real-hardware result 1](real-hardware-1.md) |
| Understand letters in corrupted scores | [Hex rendering](hex-rendering.md) |
| Help with real-hardware validation | [POKEY Reset Test](https://github.com/MarkHawk/pokey-reset-test) |

## Evidence terminology

| Label | Meaning |
|---|---|
| Stock MAME | Emulator using its normal POKEY implementation; any additional interventions are disclosed separately. |
| MODEL-INJECTED | POKEY RANDOM reads replaced by model predictions. |
| RAM-POKED / FORCED IN MAME | Memory deliberately modified to establish or demonstrate a condition. |
| FAULT-INJECTED | A deliberately introduced fault, such as an incorrect memory read. |
| Hardware hypothesis | Proposed behaviour not yet validated on an original physical board. |

A reproduced consequence of an injected condition does not establish that the condition occurs on original hardware. The absence of a failure in a particular test does not alone establish impossibility outside that test's assumptions.

## Research history

The detailed investigation overview preserves the earlier long-form README, including the full run tables, model assumptions, corrections, historical evidence and credits. The technical report and specialist notes remain the primary references for individual experiments. Where older model assumptions are discussed, read them alongside the later POKEY analysis and the current project overview.

No experimental code or data has been changed as part of this documentation reorganisation.
