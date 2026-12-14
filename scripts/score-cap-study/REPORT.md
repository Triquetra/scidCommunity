# What the numbers say

*(This part is the reading. Everything after it is generated from the metrics
files by `report.py`; no number in the generated part is typed by hand, and the
figures quoted here are the same ones, taken from those tables.)*

## The short answer

**Do not move the ceiling in front of the curve.** It does not buy what it was
supposed to buy, and at Lichess's own value (1000) it buys the wrong thing.

Two facts decide it, and the first needs no corpus:

1. **The win curve is flat long before `DECISIVE_CP`.** `winPercent(1000)` is
   97.5447, `winPercent(2000)` is 99.9367 and `winPercent(5000)` is 100.0000 to
   four decimals. The 82-pawn scores the review was capped for are therefore
   already invisible to accuracy: a hash-dependent swing between +8200 and
   +5085 — the exact shape from the 2026-12-05 game — changes the win
   percentage by **0.0000 points** under the ceiling at 0, 1000 and 2000 alike,
   and so changes no accuracy figure at all (`data/saturation.txt`).
2. **What a ceiling in front of the curve does change is the case it should
   not.** A real collapse from +8000 to +1000 scores 89.54 accuracy with no
   ceiling, 89.80 at 2000 and **100.00** at 1000: the ceiling merges "still
   winning" with "gave the win back" and calls the move perfect.

So `DECISIVE_CP` (2000) in front of the curve is inert — on the collapse above it
moves the win percentage by 0.06 points, i.e. 0.26 accuracy points — and 1000 is
an aggressive bias, not a noise filter. The hash noise the cap was introduced to
remove does not reach accuracy at any of those values.

## What the corpus adds

Measured on 141 games (caissabase 1200-2200, ten per 100-point band, plus the
owner's own reviewed games) and, at the production budget, on the 12 games that
reach a decided score.

**The ceiling is not what makes the figure move.** At 60 000 nodes only **1.0%**
of judged move-sides are exposed to a 1000 cp ceiling and **0.03%** to 2000; at
depth 22 the exposure is 7.5% and 0.1%. Across the three ceilings the accuracy
mean moves by 0.001 points (cheap budget) and 0.029 points (depth 22), while the
hash state moves it by 1.15 and 1.01. Label tallies are identical under all three
ceilings in both arms; the ceiling changes **zero** labels.

**The hash state does move the figure**, and it is not a capping problem:

| contrast | what differs | mean \|Δ accuracy\| |
|---|---|---|
| `cold16` vs `cold128` (60 k nodes) | the table's *size* only | 0.03 |
| `cold16` vs `warm16` (60 k nodes) | an informed table, same node budget | 1.15 |
| `cold22` vs `warm22` (depth 22) | an informed table, same depth | 0.98 |

The first row says a different table of the same kind changes almost nothing.
The second says an informed table is worth about a point of accuracy at a fixed
node count — a strength difference, not randomness. The third is the one that
answers the app's question: at the review pass's own bound (depth 22, so both
states reach the same depth) the figure still moves 0.98 points of accuracy on
average (max 2.25), 4.7 cp of ACPL and 69 points of performance rating, on 62.5%
of game-sides moving more than half a point. A repeat pass of the *same* arm is
byte-identical on all six games checked, so that movement is hash state, not
harness noise.

**The instability lives in the ordinary range**, which is where a cap must not
act: only 7.5% of moves are past 1000 cp at depth 22, yet 62.5% of game-sides
change their accuracy. The lever for that is the evaluation itself (budget,
MultiPV, a stability rule over the pair), not a ceiling.

**Ceiling 1000 shifts the level instead of steadying it.** At depth 22 it takes
ACPL from 51.8 to 46.7 and the performance rating from 1445 to 1523 — every game
scores up, because a move that collapses inside a won position stops costing
anything — while the run-to-run spread goes *up* (1.008 points against 0.979),
not down. Ceiling 2000 leaves the figures where no ceiling left them (one
exposed move in 993).

**Level positions are untouched by construction, and checked.** Moves whose both
ends are inside (-1000, 1000) carry the same label under all three ceilings: 758
of 758 (cold) and 736 of 736 (warm) at depth 22, 0 differences. A ceiling is
therefore *safe* — it is just not useful.

## What to do instead

* Keep the ceiling where it is: after the curve, on the way into the ladder and
  the `[%eval]` token, where it bounds a displayed number without touching a
  measurement.
* Do **not** clip the score in `::accuracy::winPercent` or in the ACPL
  subtraction. Both already resist a deep score: the win curve saturates, and the
  per-move cost is clamped at 300 cp.
* If the remaining instability (≈1 accuracy point, ≈5 cp ACPL, ≈70 rating
  points between two hash states) is worth reducing, the lever is the review
  pass's **thread count**, not the ceiling: one thread is byte-identical on a
  repeat and finishes sooner at the pass's own depth, while four threads move one
  label in four between runs. Measured in [`threads.md`](threads.md).


## Where this is weak

* The depth-22 arm is 12 games, chosen because they reach a decided score at the
  cheap budget. That makes it the right population for the ceiling question and
  the wrong one for a corpus-wide accuracy average; the band table for that arm
  is 1-3 games per band.
* The harness is MultiPV 1, one thread, and the base ladder — no `book`,
  `forced`, `brilliant`, `great` or `miss` refinement — so its tallies are not
  the app's printed block (the owner's game reads 85.97/48 here against the
  app's 84.6/46). Holding the harness fixed is what makes the variant
  comparison valid; reproducing the app's block is a different job.
* This box's Stockfish 19 runs at ~200 000 nodes/s single-threaded, so a
  150 ms search is about 30 000 nodes and depth 22 is 1-2 M nodes. The budgets
  are stated in the tables for that reason.

# Capping the score: before or after the win% curve

A measurement over a corpus. Every figure below is the application's own
arithmetic -- `::accuracy::calculatePairs`, `::movelabels::label` and
`::reviewreport::estimateElo`, run from tclsh over engine scores -- once
per ceiling variant. Nothing here is a port of it.

| variant | what it does |
|---|---|
| **0** | no ceiling: today's accuracy and ACPL path, and the label path before `DECISIVE_CP` |
| **1000** | the Lichess ceiling (`scalachess Eval.Cp.CEILING = 1000`, `cp.ceiled`), applied to the score *before* the curve |
| **2000** | today's `DECISIVE_CP`, moved in front of the curve instead of behind it |

A mate encoding is exempt from every ceiling, so the variants differ only
where a score is an ordinary centipawn value -- the range where a deep
search reports a number that is not a fact about the position.

## cheap budget: 60 000 nodes per position, all 141 games

Budget: 60 000 nodes per position (about a 300 ms search on this box), Threads 1, Hash 16 MB (128 MB for cold128).

Arms — one engine pass each, differing in nothing but hash state:

- `cold16`: one engine per game, `ucinewgame` before every position: each search starts on an empty table
- `warm16`: one engine per game, `ucinewgame` once: the table accumulates over the game, which is what the review pass does
- `cold128`: as `cold16` with a 128 MB table, so a second, independent hash-state contrast

**Corpus:** 141 games, 282 game-side rows, 12 bands:

| band | games |
|---|---|
| 1200-1299 | 10 |
| 1300-1399 | 10 |
| 1400-1499 | 10 |
| 1500-1599 | 10 |
| 1600-1699 | 10 |
| 1700-1799 | 10 |
| 1800-1899 | 10 |
| 1900-1999 | 10 |
| 2000-2099 | 17 |
| 2100-2199 | 25 |
| 2200-2200 | 10 |
| owner | 9 |

**Where a ceiling can act.** A move-side is *exposed* when the score before the move is already past the ceiling; nothing else can move with a ceiling.

| arm | ceiling | exposed move-sides | judged moves | share |
|---|---|---|---|---|
| cold16 | 1000 | 103 | 9832 | 1.0% |
| cold16 | 2000 | 3 | 9832 | 0.0% |
| warm16 | 1000 | 119 | 9832 | 1.2% |
| warm16 | 2000 | 6 | 9832 | 0.1% |
| cold128 | 1000 | 103 | 9832 | 1.0% |
| cold128 | 2000 | 3 | 9832 | 0.0% |

**The figures themselves.**

| arm | ceiling | mean accuracy | mean ACPL | mean perf rating | labels best/exc/good/inacc/mist/blunder |
|---|---|---|---|---|---|
| cold16 | 0 | 84.98 | 35.5 | 1783 | 4602/2379/1152/999/462/238 |
| cold16 | 1000 | 84.98 | 35.2 | 1790 | 4602/2379/1152/999/462/238 |
| cold16 | 2000 | 84.98 | 35.5 | 1783 | 4602/2379/1152/999/462/238 |
| warm16 | 0 | 85.02 | 35.7 | 1784 | 4579/2337/1188/1025/463/240 |
| warm16 | 1000 | 85.02 | 35.1 | 1794 | 4579/2337/1188/1025/463/240 |
| warm16 | 2000 | 85.02 | 35.7 | 1785 | 4579/2337/1188/1025/463/240 |
| cold128 | 0 | 84.99 | 35.5 | 1784 | 4598/2386/1149/999/462/238 |
| cold128 | 1000 | 84.99 | 35.2 | 1790 | 4598/2386/1149/999/462/238 |
| cold128 | 2000 | 84.99 | 35.5 | 1784 | 4598/2386/1149/999/462/238 |

**Sensitivity to hash state.** Paired per game and side against the base arm. A figure that does not move is one a reader can trust.

##### `cold16` vs `warm16`

| ceiling | mean accuracy | accuracy: mean \|Δ\| / RMS / max | ACPL: mean \|Δ\| / max | perf rating: mean \|Δ\| / max | sides moved >0.5 |
|---|---|---|---|---|---|
| 0 | 84.98 | 1.15 / 1.56 / 5.62 | 3.3 / 19 | 77 / 379 | 68.8% |
| 1000 | 84.98 | 1.15 / 1.56 / 5.62 | 3.2 / 14 | 75 / 379 | 69.1% |
| 2000 | 84.98 | 1.15 / 1.56 / 5.62 | 3.3 / 19 | 76 / 379 | 68.8% |

##### `cold16` vs `cold128`

| ceiling | mean accuracy | accuracy: mean \|Δ\| / RMS / max | ACPL: mean \|Δ\| / max | perf rating: mean \|Δ\| / max | sides moved >0.5 |
|---|---|---|---|---|---|
| 0 | 84.98 | 0.03 / 0.08 / 0.97 | 0.1 / 2 | 3 / 100 | 0.4% |
| 1000 | 84.98 | 0.03 / 0.08 / 0.97 | 0.1 / 2 | 3 / 100 | 0.4% |
| 2000 | 84.98 | 0.03 / 0.08 / 0.97 | 0.1 / 2 | 3 / 100 | 0.4% |

**The same cut, restricted to the games that actually reach a decided score** (a game-side with a move past the 1000 cp ceiling):

| ceiling | game-sides | mean \|Δ accuracy\| | mean \|Δ ACPL\| |
|---|---|---|---|
| 0 | 46 | 1.04 | 4.5 |
| 1000 | 46 | 1.04 | 3.8 |
| 2000 | 46 | 1.04 | 4.5 |

**Label churn caused by the hash state.** Two reasons a label can move: the engine's *best move* changed (a `best` against a ladder word -- moves the engine rates equally), or the ladder read a different score.

| comparison | ceiling | best-flag flips | ladder flips | judged moves | share, ladder only |
|---|---|---|---|---|
| `cold16` vs `warm16` | 0 | 1169 | 1386 | 9832 | 14.1% |
| `cold16` vs `warm16` | 1000 | 1169 | 1386 | 9832 | 14.1% |
| `cold16` vs `warm16` | 2000 | 1169 | 1386 | 9832 | 14.1% |
| `cold16` vs `cold128` | 0 | 10 | 14 | 9832 | 0.1% |
| `cold16` vs `cold128` | 1000 | 10 | 14 | 9832 | 0.1% |
| `cold16` vs `cold128` | 2000 | 10 | 14 | 9832 | 0.1% |

**Label churn caused by the ceiling**, the engine held fixed:

| arm | 0 → 1000 | 0 → 2000 | 1000 → 2000 |
|---|---|---|---|
| cold16 | 0 (0.0%) | 0 (0.0%) | 0 (0.0%) |
| warm16 | 0 (0.0%) | 0 (0.0%) | 0 (0.0%) |
| cold128 | 0 (0.0%) | 0 (0.0%) | 0 (0.0%) |

A label that moves with the hash is a comment that says something different about the same move in the same game. Examples (same move, same game, same ceiling):

| game | ply | move | ceiling | label | with the other hash state | before → after (mover's view) |
|---|---|---|---|---|---|---|
| 1024411 | 21 | Qd1 | 0 | best | excellent | -108 → -104 |
| 1024411 | 22 | Be7 | 0 | best | excellent | 104 → 123 |
| 1024411 | 26 | Nxe3 | 0 | best | excellent | 199 → 215 |
| 1024411 | 36 | e5 | 0 | excellent | best | 113 → 161 |
| 1024411 | 37 | Nc5 | 0 | best | excellent | -161 → -91 |
| 1024411 | 45 | Ne4 | 0 | best | excellent | -112 → -103 |
| 1024411 | 56 | Qxa1 | 0 | excellent | best | 1082 → 1211 |
| 1025943 | 30 | Qe8 | 0 | excellent | best | -371 → -323 |
| 1025943 | 36 | Nxf4 | 0 | excellent | best | -463 → -382 |
| 1025943 | 60 | Ne5 | 0 | excellent | best | -704 → -660 |

**By band.** Mean \|Δ accuracy\| between the arms, per band.

`cold16` vs `warm16`

| band | games | ceiling 0 | 1000 | 2000 |
|---|---|---|---|---|
| 1200-1299 | 10 | 1.43 | 1.42 | 1.43 |
| 1300-1399 | 10 | 1.21 | 1.21 | 1.21 |
| 1400-1499 | 10 | 0.80 | 0.79 | 0.80 |
| 1500-1599 | 10 | 1.15 | 1.15 | 1.15 |
| 1600-1699 | 10 | 0.99 | 0.97 | 0.99 |
| 1700-1799 | 10 | 1.68 | 1.67 | 1.68 |
| 1800-1899 | 10 | 1.08 | 1.09 | 1.08 |
| 1900-1999 | 10 | 0.70 | 0.70 | 0.70 |
| 2000-2099 | 17 | 0.94 | 0.94 | 0.94 |
| 2100-2199 | 25 | 1.32 | 1.33 | 1.32 |
| 2200-2200 | 10 | 1.63 | 1.63 | 1.63 |
| owner | 9 | 0.75 | 0.75 | 0.75 |

`cold16` vs `cold128`

| band | games | ceiling 0 | 1000 | 2000 |
|---|---|---|---|---|
| 1200-1299 | 10 | 0.01 | 0.01 | 0.01 |
| 1300-1399 | 10 | 0.00 | 0.00 | 0.00 |
| 1400-1499 | 10 | 0.03 | 0.03 | 0.03 |
| 1500-1599 | 10 | 0.03 | 0.03 | 0.03 |
| 1600-1699 | 10 | 0.03 | 0.03 | 0.03 |
| 1700-1799 | 10 | 0.02 | 0.02 | 0.02 |
| 1800-1899 | 10 | 0.02 | 0.02 | 0.02 |
| 1900-1999 | 10 | 0.02 | 0.02 | 0.02 |
| 2000-2099 | 17 | 0.07 | 0.07 | 0.07 |
| 2100-2199 | 25 | 0.02 | 0.02 | 0.02 |
| 2200-2200 | 10 | 0.02 | 0.02 | 0.02 |
| owner | 9 | 0.01 | 0.01 | 0.01 |

**The game this started from** (2026-12-05, Komanetz - Crandall).

The review block the app printed for it reads White 84.6% accuracy /
ACPL 46 and Black 91.5% / ACPL 54, with 8 White blunders in the tally.

The rows below are this harness at its own budget (MultiPV 1, one
thread, the base ladder without the book/forced/brilliant/miss
refinement), so the level and the tally are not the app's block and are
not meant to reproduce it: what is being compared here is the figure
*across the variants*, holding the harness fixed. That the level sits
about a point away from the app's own print is itself the size of the
hash-state effect measured above.

| arm | ceiling | side | accuracy | ACPL | perf rating | blunders | mistakes |
|---|---|---|---|---|---|---|
| cold16 | 0 | black | 92.63 | 28 | 1830 | 0 | 1 |
| cold16 | 0 | white | 84.93 | 47 | 1460 | 1 | 3 |
| cold16 | 1000 | black | 92.63 | 28 | 1830 | 0 | 1 |
| cold16 | 1000 | white | 84.93 | 47 | 1460 | 1 | 3 |
| cold16 | 2000 | black | 92.63 | 28 | 1830 | 0 | 1 |
| cold16 | 2000 | white | 84.93 | 47 | 1460 | 1 | 3 |
| warm16 | 0 | black | 92.16 | 32 | 1710 | 1 | 0 |
| warm16 | 0 | white | 84.51 | 49 | 1432 | 1 | 3 |
| warm16 | 1000 | black | 92.16 | 32 | 1710 | 1 | 0 |
| warm16 | 1000 | white | 84.51 | 49 | 1432 | 1 | 3 |
| warm16 | 2000 | black | 92.16 | 32 | 1710 | 1 | 0 |
| warm16 | 2000 | white | 84.51 | 49 | 1432 | 1 | 3 |
| cold128 | 0 | black | 92.63 | 28 | 1830 | 0 | 1 |
| cold128 | 0 | white | 84.93 | 47 | 1460 | 1 | 3 |
| cold128 | 1000 | black | 92.63 | 28 | 1830 | 0 | 1 |
| cold128 | 1000 | white | 84.93 | 47 | 1460 | 1 | 3 |
| cold128 | 2000 | black | 92.63 | 28 | 1830 | 0 | 1 |
| cold128 | 2000 | white | 84.93 | 47 | 1460 | 1 | 3 |

**Level positions are untouched.** A ceiling at C maps every score inside (-C, C) to itself, so no figure for a level position can move. Checked rather than assumed: a move whose both ends are inside (-1000, 1000) must carry the same label under 0, 1000 and 2000.

- `cold16`: 9392 level moves identical across ceilings, 0 differ
- `warm16`: 9348 level moves identical across ceilings, 0 differ
- `cold128`: 9392 level moves identical across ceilings, 0 differ

**Ranking of the ceilings by stability** (mean \|Δ\| against the base arm, lower is steadier), cold16 against each other arm:

| ceiling | accuracy mean \|Δ\| (all arms) | ACPL mean \|Δ\| (all arms) | perf rating mean \|Δ\| (all arms) |
|---|---|---|---|
| 0 | 0.589 | 1.72 | 39.9 |
| 1000 | 0.588 | 1.64 | 39.0 |
| 2000 | 0.589 | 1.70 | 39.6 |

**Verdict.** Against `cold16`, the steadiest ceiling on accuracy is **1000** (mean \|Δ\| 0.588 points, ACPL 1.64 cp, perf rating 39); the spread across the three ceilings is 0.001 points, against 1.15 points moved by the hash state. So the ceiling is not what makes the figure move.

## production budget: depth 22 on the games that reach a decided score

Budget: depth 22 (1-2 M nodes per position on this corpus), Threads 1, Hash 16 MB; 11 band games with the most plain-centipawn exposure at the cheap budget, plus the 2026-12-05 game.

Arms — one engine pass each, differing in nothing but hash state:

- `cold22`: one engine per game, `ucinewgame` before every position, depth 22
- `warm22`: one engine per game, `ucinewgame` once, depth 22 (the review pass's own shape)

**Corpus:** 12 games, 24 game-side rows, 8 bands (the band table is in the first group).

**Where a ceiling can act.** A move-side is *exposed* when the score before the move is already past the ceiling; nothing else can move with a ceiling.

| arm | ceiling | exposed move-sides | judged moves | share |
|---|---|---|---|---|
| cold22 | 1000 | 74 | 993 | 7.5% |
| cold22 | 2000 | 1 | 993 | 0.1% |
| warm22 | 1000 | 84 | 993 | 8.5% |
| warm22 | 2000 | 7 | 993 | 0.7% |

**The figures themselves.**

| arm | ceiling | mean accuracy | mean ACPL | mean perf rating | labels best/exc/good/inacc/mist/blunder |
|---|---|---|---|---|---|
| cold22 | 0 | 82.61 | 51.8 | 1445 | 437/238/94/152/46/26 |
| cold22 | 1000 | 82.65 | 46.7 | 1523 | 437/238/94/152/46/26 |
| cold22 | 2000 | 82.61 | 51.8 | 1445 | 437/238/94/152/46/26 |
| warm22 | 0 | 82.62 | 53.3 | 1419 | 433/234/111/150/37/28 |
| warm22 | 1000 | 82.68 | 47.0 | 1512 | 433/234/111/150/37/28 |
| warm22 | 2000 | 82.62 | 53.1 | 1421 | 433/234/111/150/37/28 |

**Sensitivity to hash state.** Paired per game and side against the base arm. A figure that does not move is one a reader can trust.

##### `cold22` vs `warm22`

| ceiling | mean accuracy | accuracy: mean \|Δ\| / RMS / max | ACPL: mean \|Δ\| / max | perf rating: mean \|Δ\| / max | sides moved >0.5 |
|---|---|---|---|---|---|
| 0 | 82.61 | 0.98 / 1.22 / 2.25 | 4.7 / 16 | 69 / 270 | 62.5% |
| 1000 | 82.65 | 1.01 / 1.22 / 2.14 | 5.1 / 17 | 85 / 381 | 70.8% |
| 2000 | 82.61 | 0.98 / 1.22 / 2.25 | 4.5 / 11 | 67 / 270 | 62.5% |

**The same cut, restricted to the games that actually reach a decided score** (a game-side with a move past the 1000 cp ceiling):

| ceiling | game-sides | mean \|Δ accuracy\| | mean \|Δ ACPL\| |
|---|---|---|---|
| 0 | 18 | 1.11 | 5.5 |
| 1000 | 18 | 1.14 | 6.0 |
| 2000 | 18 | 1.11 | 5.2 |

**Label churn caused by the hash state.** Two reasons a label can move: the engine's *best move* changed (a `best` against a ladder word -- moves the engine rates equally), or the ladder read a different score.

| comparison | ceiling | best-flag flips | ladder flips | judged moves | share, ladder only |
|---|---|---|---|---|
| `cold22` vs `warm22` | 0 | 92 | 104 | 993 | 10.5% |
| `cold22` vs `warm22` | 1000 | 92 | 104 | 993 | 10.5% |
| `cold22` vs `warm22` | 2000 | 92 | 104 | 993 | 10.5% |

**Label churn caused by the ceiling**, the engine held fixed:

| arm | 0 → 1000 | 0 → 2000 | 1000 → 2000 |
|---|---|---|---|
| cold22 | 0 (0.0%) | 0 (0.0%) | 0 (0.0%) |
| warm22 | 0 (0.0%) | 0 (0.0%) | 0 (0.0%) |

A label that moves with the hash is a comment that says something different about the same move in the same game. Examples (same move, same game, same ceiling):

| game | ply | move | ceiling | label | with the other hash state | before → after (mover's view) |
|---|---|---|---|---|---|---|
| 1024411 | 60 | d2 | 0 | excellent | best | 99100 → 99200 |
| 1239845 | 20 | c5 | 0 | best | excellent | -47 → -61 |
| 1239845 | 36 | c4 | 0 | best | excellent | 328 → 298 |
| 1239845 | 51 | Bc7 | 0 | best | excellent | -639 → -642 |
| 1239845 | 59 | Kd2 | 0 | best | excellent | -572 → -598 |
| 1239845 | 61 | Bc7 | 0 | excellent | best | -588 → -599 |
| 1239845 | 62 | Ke6 | 0 | best | excellent | 599 → 616 |
| 1239845 | 73 | Kd2 | 0 | best | good | -698 → -885 |
| 1239845 | 80 | Kxf3 | 0 | inaccuracy | best | 1173 → 990 |
| 1239845 | 81 | Kd3 | 0 | best | excellent | -990 → -1326 |

**By band.** Mean \|Δ accuracy\| between the arms, per band.

`cold22` vs `warm22`

| band | games | ceiling 0 | 1000 | 2000 |
|---|---|---|---|---|
| 1200-1299 | 2 | 0.44 | 0.57 | 0.45 |
| 1400-1499 | 1 | 1.15 | 1.16 | 1.15 |
| 1600-1699 | 1 | 1.42 | 1.43 | 1.42 |
| 1700-1799 | 1 | 1.94 | 1.91 | 1.94 |
| 1800-1899 | 1 | 0.99 | 1.08 | 0.99 |
| 1900-1999 | 1 | 0.41 | 0.42 | 0.41 |
| 2100-2199 | 3 | 0.91 | 0.93 | 0.91 |
| owner | 2 | 1.10 | 1.08 | 1.10 |

**The game this started from** (2026-12-05, Komanetz - Crandall).

The review block the app printed for it reads White 84.6% accuracy /
ACPL 46 and Black 91.5% / ACPL 54, with 8 White blunders in the tally.

The rows below are this harness at its own budget (MultiPV 1, one
thread, the base ladder without the book/forced/brilliant/miss
refinement), so the level and the tally are not the app's block and are
not meant to reproduce it: what is being compared here is the figure
*across the variants*, holding the harness fixed. That the level sits
about a point away from the app's own print is itself the size of the
hash-state effect measured above.

| arm | ceiling | side | accuracy | ACPL | perf rating | blunders | mistakes |
|---|---|---|---|---|---|---|
| cold22 | 0 | black | 92.97 | 30 | 1770 | 1 | 0 |
| cold22 | 0 | white | 85.97 | 48 | 1447 | 1 | 3 |
| cold22 | 1000 | black | 92.97 | 30 | 1770 | 1 | 0 |
| cold22 | 1000 | white | 85.97 | 48 | 1447 | 1 | 3 |
| cold22 | 2000 | black | 92.97 | 30 | 1770 | 1 | 0 |
| cold22 | 2000 | white | 85.97 | 48 | 1447 | 1 | 3 |
| warm22 | 0 | black | 92.52 | 31 | 1740 | 1 | 0 |
| warm22 | 0 | white | 85.53 | 45 | 1487 | 1 | 3 |
| warm22 | 1000 | black | 92.52 | 31 | 1740 | 1 | 0 |
| warm22 | 1000 | white | 85.53 | 45 | 1487 | 1 | 3 |
| warm22 | 2000 | black | 92.52 | 31 | 1740 | 1 | 0 |
| warm22 | 2000 | white | 85.53 | 45 | 1487 | 1 | 3 |

**Level positions are untouched.** A ceiling at C maps every score inside (-C, C) to itself, so no figure for a level position can move. Checked rather than assumed: a move whose both ends are inside (-1000, 1000) must carry the same label under 0, 1000 and 2000.

- `cold22`: 758 level moves identical across ceilings, 0 differ
- `warm22`: 736 level moves identical across ceilings, 0 differ

**Ranking of the ceilings by stability** (mean \|Δ\| against the base arm, lower is steadier), cold22 against each other arm:

| ceiling | accuracy mean \|Δ\| (all arms) | ACPL mean \|Δ\| (all arms) | perf rating mean \|Δ\| (all arms) |
|---|---|---|---|
| 0 | 0.979 | 4.71 | 69.2 |
| 1000 | 1.008 | 5.12 | 84.7 |
| 2000 | 0.979 | 4.50 | 67.1 |

**Verdict.** Against `cold22`, the steadiest ceiling on accuracy is **0** (mean \|Δ\| 0.979 points, ACPL 4.71 cp, perf rating 69); the spread across the three ceilings is 0.029 points, against 1.01 points moved by the hash state. So the ceiling is not what makes the figure move.

