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
* If the remaining hash-state instability (≈1 accuracy point, ≈5 cp ACPL, ≈70
  rating points) is worth reducing, the lever is the review pass's evaluation
  budget or a stability rule over the pair — not the ceiling. That is a
  separate decision and a separate card.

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
