# How a hex digit in the score's top byte renders (RAM-POKED, MAME 0.285)

Question: if HITS+1 (the hundred-thousands and millions digits) holds a byte that is not valid
decimal, what does the screen show?

Method (`tools/lua/hexshow.lua`, inputs only apart from one poke): natural
play until 3 s into the first game, then HITS+1 is set once to `$A0`, `$F4` or `$3B`
(**RAM-POKED**). One second later the screen is saved (the in-game score); the bot then stops,
the game runs out, ZIG is entered and the high-score table is saved. Seed 7, both revisions.

Result (fact, in MAME): the three hex digits tested, `A`, `F` and `B`, are drawn as **letters**, in
the in-game score, in the HIGH SCORE line and in the table (`C`, `D` and `E` were not tested). The score routine draws each nibble with a hex digit routine.
The game does not blank or correct them, and the score still qualifies for the table.

| HITS+1 | Shown | In-game (`bzone`) | Table, rev 2 (`bzone`) | Table, rev 1 (`bzonea`) |
|---|---|---|---|---|
| `$A0` | A000000 | ![](hex/bzone-A0-ingame.png) | ![](hex/bzone-A0-table.png) | ![](hex/bzonea-A0-table.png) |
| `$F4` | F400000 | ![](hex/bzone-F4-ingame.png) | ![](hex/bzone-F4-table.png) | ![](hex/bzonea-F4-table.png) |
| `$3B` | 3B00000 | ![](hex/bzone-3B-ingame.png) | ![](hex/bzone-3B-table.png) | ![](hex/bzonea-3B-table.png) |

The in-game screens for `bzonea` are in `hex/bzonea-*-ingame.png` and look the same. Rev 1 draws a
row of tank icons after the entry, scaled by the top byte, running off the right of the screen;
rev 2 draws one.

**These screenshots show the score before any kill.** Every kill re-adds the top byte in the
6502's decimal mode (`LDA HITS+1 / ADC #0 / STA HITS+1`, even when nothing carries in), and that
turns a hex top byte into valid decimal: `$A0` becomes `$00` with the carry dropped, `$F4` becomes
`$54`, `$3B` becomes `$41`, and `$6A` becomes `$70`. Run 4 caught the last case in natural play
with a modelled POKEY: a game began with `$6A`, the first kill made it `$70`, and it ended at
7,003,000. So letters can only be seen in a game photographed, or ended, before its first kill.

Interpretation: a hex top byte would be obvious on the screen as a letter among the digits, but
only until the first kill. `B` is the hardest to spot, since in this vector font it can pass for
an `8` at a glance. The field photos being all-decimal is therefore what any cause of a wrong top
byte would give once the player has scored, and is not evidence against the start race. Whether
anyone photographed a letter score is a separate question; the "score in hex" story suggests
some saw one.

All images: RAM-POKED. They show the game's screen, which remains Atari's copyright.
