# The performance rating

`tcl/tools/review_report.tcl` turns one game's moves into one number:

```
White performance rating (from this game): ≈1650
Black performance rating (from this game): ≈1500
```

It answers exactly that question — *based on the moves of this game, what rating
does this play suggest?* — and nothing else. It is not a FIDE tournament
performance (`R_opp + dp(score)`), which measures a result against a field; the
two must never be blended, and the outcome-only figure appears in this document
only as a row of scale (below).

**Ratings are not a runtime input.** The estimate is a function of the moves
alone. The report block is byte-identical whether the PGN carries no ratings,
one, or both; `tests/tcl/review_report.tcl` asserts it. Ratings enter in two
places and neither is the running application: the offline calibration, which
needed them as ground truth, and the reader's own arithmetic outside the app.

## The statistic

`E(p)` is `::accuracy::winPercent` on the side to move, divided by 100.

```
d_i  = max(0, E(best at p_i) - E(position after the move played))
ESL  = sum of d_i over the player's own moves      (expected-score points)
```

The calibration is fitted on `ESL` per move. It is additive on purpose, and the
two alternatives it rejects are rejected by arithmetic, not taste:

* **Lichess accuracy** pushes the same win%-point gap through
  `103.1668·e^(−0.04354·gap) − 3.1669` and averages the moves with volatility
  weights and a harmonic mean. Forty one-point losses score **95.60** for an
  expected-score cost of **0.40**; thirty-nine one-point losses plus one
  fifty-point loss score **80.39** for a cost of **0.89**. The cost more than
  doubles and the accuracy does not follow it. (Measured with the app's own
  `::accuracy::calculatePairs`; `tests/tcl/perf_rating.tcl` asserts both.)
  Note for the record: the card that specified this feature quoted 93.4 for the
  second game. That is the *unweighted mean of the per-move accuracies* (93.43),
  which `accuracy.tcl` does not compute — its weighted, harmonic figure is 80.39.
  The argument for the statistic is stronger than the card claimed, not weaker.
* **The per-move ratio** `E_after / E_best`. In a decided position `E_best → 0`,
  so `0.05 → 0.03` scores as a 60% collapse when 0.02 of expected score was at
  stake. The test file pins that case: 0.02 given away, not a ratio.

`::perfrating::esl` is the sum the loss features average, over the per-move
series those features are built from. The ratio-of-sums quality check that used
to sit beside it (`keptPercent`) had one consumer — the ESL table's calibration —
and went with the table.

## Display

**The report prints one figure per side, read off the fitted estimator below.**
There is one name for it: `sideSummary` returns `rating`, the header prints it,
and `::reviewcoach::summaryFacts` names the level band from the same key, so the
number and the words cannot contradict each other.

The estimator is the study's one surviving candidate: a **plain ridge over five
per-player-game features**, one global weight set, no curve input. The
accuracy+ACPL curve it replaces scored 454.2 MAE on the same player-disjoint
folds; the ridge scores 396.6 (the section *The estimator that ships* below).
The seven-band rung table and the earlier ESL-only table are gone from the
module — a fit that reads a plateau across the middle of the scale was the defect
this work exists to remove, and neither is what a reader is shown.

The figure is a description with a measured width: the estimator's own held-out
residuals are 377 Elo at the median absolute error and 753 at the 90th
percentile. That interval is in the module (`::perfrating::interval`,
`::perfrating::range`, `::perfrating::detailFor`) and **nothing prints it**. The
line is one bare figure per side, and that is the settled form rather than a
default: the interval was declined for the line, and so were the level words
beside the number. The words are the coach's — `summaryFacts` names each side's
measured level from this same `rating` — so printing them beside the figure
would state one estimate twice in one report. What the width is worth stays
here, in this document, where a reader can see what 377 Elo means.

The features are computed the way the calibration computed them: for each move,
the evaluation before it and an independent evaluation of the position it reaches
— the pass's own search of the next ply, not the current search's ranked score
for the move. A pass that runs inside an opening book does not search those
plies, so they carry no evaluation and are not counted; with a book configured
the features are read over fewer moves than the fit saw. Searching book plies
only to rate them would give away the book.

## The calibration

Everything below was measured on 2026-12-06. The corpus, the eval records, the
features and the studies were each written to disk; every number here is read
from those artefacts, none typed in by hand.

### The bands, and the n each one actually has

The review's words are read off the performance rating, and the corpus is
sampled by the same seven bands, so the table is asked about the population the
words name. `n` is player-games: each sampled game contributes both sides. The
interval is a player-clustered bootstrap of the median, 1000 resamples inside
the band.

| performance rating | words | games | player-games | median rating | ESL/move [95% CI] | ACPL [95% CI] |
|---|---|---|---|---|---|---|
| below 800 | beginner | **0** | 0 | — | — | — |
| 800–1199 | improver | 60 | 120 | 1132 | 0.027 [0.024, 0.030] | 38.6 [34.6, 42.9] |
| 1200–1599 | club player | 60 | 120 | 1439 | 0.024 [0.021, 0.026] | 33.9 [32.3, 35.9] |
| 1600–1999 | advanced club player | 60 | 120 | 1842 | 0.022 [0.020, 0.023] | 31.0 [28.6, 35.0] |
| 2000–2199 | expert | 60 | 120 | 2118 | 0.022 [0.020, 0.025] | 31.0 [28.0, 34.8] |
| 2200–2400 | master | 60 | 120 | 2295 | 0.022 [0.020, 0.024] | 31.4 [28.0, 35.7] |
| above 2400 | grandmaster | 60 | 120 | 2578 | 0.016 [0.014, 0.019] | 22.5 [18.6, 26.0] |

A PGN rating of 0 means *no rating*, not a beginner. There is no game in the
database with both players rated between 1 and 799, so the beginner stratum is
empty and is reported empty rather than filled with unrated games that carry no
ground truth. That empty band alone makes condition (b) unsatisfiable, and it is
the honest answer for the band where the app has least evidence.

Every sampled game's event and date is carried in the features, so a band can be
checked for what it is: the club and improver strata are team, women's and online
events (TCh-TUR, Djerba Women Online, Sharjah Women), and the master and
grandmaster strata are titled Tuesday events, Bundesliga and continental
championships. The labels are the PGN's ratings; the statistic sees only moves,
and a 1200-band junior game can be one whose play the engine scores like a 2100
game.

**Clock.** `%clk` appears in 0 of the 360 corpus games, so think time and time
left cannot be measured here and nothing is imputed. The clock candidate group
is absent, not negative — it is the one group the brief named that this corpus
cannot answer.

### Corpus

| | |
|---|---|
| Source | `caissabase_2022_12_24` (Scid database), read through `scidCommunity --headless` |
| Selection | one stratum per review band, both players in the same band, at least 40 plies, result 1-0 / 0-1 / draw |
| Games | 360 (720 player-games; 667 distinct players) |
| Allocation | 60 games in each of the six populated bands, seed `20261206` |
| Mean rating | 1893, sd 507; range 920–2785 |
| Results | decided and drawn only; a `*` game is dropped and the band refilled |

The bands are searched through the headless API, which reports a band's true
match count but returns at most 10,000 ids. Every band but the improver is
larger than that, so those samples are drawn from the ids the search returns;
the corpus records each such band in its `capped` field.

### Engine pass

| | |
|---|---|
| Engine | Stockfish 19 |
| Limit | `movetime 150`, no depth cap, MultiPV 1 |
| Threads / Hash | 1 per worker, 16 MB; 10 workers |
| Positions | one evaluation per position, shared by both players (median 84 plies a game) |
| Cost | 360 games in about nine minutes wall |

MultiPV 1 is the correct setting for this statistic and not a shortcut: it needs
the primary evaluation at `p_i` and at the child position, which is exactly what
the pass measures. Candidates belong to the verdict layer.

This is a **pilot budget**, deliberately cheap — the app's own review budget. The
budget question is answered on evidence in *The depth question* below: the same
100 games at 300 ms and at depth 18.

### Which statistics separate the bands

Every candidate is computed per player-game from the same per-ply evaluation
series (one evaluation per position, both sides read off it) plus the SAN move
list. For each: the seven band medians, a Spearman trend inside 1200–2200 — the
range the owner's own games live in, where ESL per move was found flat at
r = −0.08 — and its held-out value, player-disjoint 5-fold repeated, isotonic on
the training rows only.

| statistic | group | imp | club | adv | exp | mast | GM | rho 1200–2200 | p | held-out MAE |
|---|---|---|---|---|---|---|---|---|---|---|
| opening loss (own moves 1–10) | evaluation | 0.017 | 0.012 | 0.008 | 0.009 | 0.009 | 0.007 | −0.171 | 0.002 | **406.2** |
| own move of first ≥0.05 loss | evaluation | 9.0 | 11.0 | 13.0 | 13.0 | 13.5 | 17.0 | +0.121 | 0.010 | 411.5 |
| ACPL | evaluation | 38.6 | 33.9 | 31.0 | 31.0 | 31.4 | 22.5 | −0.131 | 0.012 | 417.9 |
| opening share of total loss | evaluation | 0.180 | 0.126 | 0.100 | 0.119 | 0.079 | 0.111 | −0.006 | 0.908 | 429.0 |
| ESL per move | evaluation | 0.027 | 0.024 | 0.022 | 0.022 | 0.022 | 0.016 | −0.106 | 0.048 | 429.6 |
| middlegame loss (11–30) | evaluation | 0.033 | 0.027 | 0.027 | 0.028 | 0.024 | 0.018 | −0.045 | 0.421 | 431.7 |
| dispersion: p99 per-move loss | evaluation | 0.226 | 0.203 | 0.158 | 0.160 | 0.173 | 0.122 | −0.117 | 0.030 | 431.8 |
| Lichess accuracy | evaluation | 84.3 | 86.7 | 87.7 | 87.7 | 87.2 | 91.2 | +0.095 | 0.104 | 432.5 |
| dispersion: sd of per-move loss | evaluation | 0.054 | 0.048 | 0.039 | 0.040 | 0.041 | 0.029 | −0.099 | 0.072 | 432.7 |
| conversion: score − mean expectation | evaluation | −0.011 | −0.018 | −0.012 | −0.005 | 0.008 | −0.008 | +0.051 | 0.299 | 432.9 |
| dispersion: max per-move loss | evaluation | 0.279 | 0.232 | 0.190 | 0.196 | 0.214 | 0.142 | −0.130 | 0.014 | 433.1 |
| moves-only: piece moves after 15 | moves-only | 0.625 | 0.632 | 0.687 | 0.698 | 0.632 | 0.686 | +0.138 | 0.006 | 434.3 |
| dispersion: p90 per-move loss | evaluation | 0.066 | 0.058 | 0.055 | 0.059 | 0.057 | 0.040 | −0.043 | 0.445 | 434.8 |
| worst 5-move collapse | evaluation | 0.465 | 0.428 | 0.349 | 0.385 | 0.408 | 0.261 | −0.116 | 0.048 | 436.0 |
| rate of ≥0.10 losses | evaluation | 0.065 | 0.060 | 0.045 | 0.052 | 0.054 | 0.032 | −0.047 | 0.381 | 438.1 |
| moves-only: capture rate | moves-only | 0.221 | 0.212 | 0.209 | 0.219 | 0.202 | 0.200 | +0.071 | 0.188 | 439.7 |
| endgame loss (31+) | evaluation | 0.015 | 0.016 | 0.014 | 0.015 | 0.020 | 0.017 | −0.071 | 0.238 | 440.2 |
| moves-only: check rate | moves-only | 0.066 | 0.053 | 0.036 | 0.031 | 0.059 | 0.040 | −0.081 | 0.122 | 442.2 |
| moves-only: quiet-move rate | moves-only | 0.713 | 0.729 | 0.741 | 0.726 | 0.727 | 0.744 | −0.026 | 0.623 | 442.9 |
| moves-only: pawn-move rate | moves-only | 0.264 | 0.267 | 0.269 | 0.282 | 0.250 | 0.243 | +0.099 | 0.058 | 443.1 |
| moves-only: castling move | moves-only | 9.0 | 10.0 | 9.0 | 9.0 | 9.0 | 9.0 | −0.063 | 0.204 | 444.2 |
| rate of ≥0.20 losses | evaluation | 0.022 | 0.019 | 0.000 | 0.000 | 0.014 | 0.000 | −0.107 | 0.052 | 453.8 |
| rate of ≥0.50 losses | evaluation | 0.000 | 0.000 | 0.000 | 0.000 | 0.000 | 0.000 | −0.080 | 0.138 | 579.2 |

What the table says, group by group:

* **Opening loss is the best single statistic** (406.2, rho −0.171, p = 0.002),
  and the *ply of the first ≥0.05 loss* is second (411.5). Stronger players
  start cleanly and their first real error comes later (own move 9 in the
  improver band, 17 in the grandmaster band). ACPL is third.
* **Dispersion separates weakly**: every p90/p99/sd/max/collapse statistic sits
  between 431 and 436, i.e. at or below ESL per move's own error. Club play is
  no more erratic than the labels say it should be, once the eval is this cheap.
* **The large-loss rates do not separate at all**: at this budget a ≥0.20
  expected-score loss is rare enough that the band medians are 0.000 in four of
  six bands, and the ≥0.50 rate is 0.000 everywhere (579.2 MAE — it predicts
  nothing).
* **Per-phase**: only the opening carries signal; the middlegame term is nearly
  flat (rho −0.045) and the endgame term falls inside the noise (rho −0.071).
* **Conversion — score minus mean expectation — has no trend** (rho +0.051,
  p = 0.30). What a player held from a winning position is mostly about the
  opponent and the result, not about the level of the play.
* **Moves-only behaviour is nearly silent.** Piece moves after move 15 reach
  rho +0.138 (p = 0.006) but only 434.3 MAE; captures, checks, quiet moves, pawn
  rate and castling ply are all at or above 439.7.
* **ECO spread** was counted per band, each game once, because a per-player
  spread is not estimable at 1.08 games per player: 55–59 distinct three-letter
  codes per band, and the largest ECO family (A–E) holds 28–38% of a band's
  games. The spread is wide everywhere and orders nothing; ECO describes the
  repertoire, not the level.
* **Clock is absent from the corpus** (coverage 0/360), so the group the brief
  called "often the strongest separator of all" is unmeasured here, not refuted.

Nothing in this table is close to what the ladder needs. The best rho inside
1200–2200 is −0.171, and the held-out error of every statistic but the ≥0.50
loss rate (which predicts nothing) is between 406 and 454 Elo, against a constant
predictor's 441.8: one game's moves simply do not carry a rating to within a
band.

### Adjacent-band separation

The rank correlation is one way to ask the question; the card's own test is
direct. For each candidate and each adjacent 400-Elo pair, P(the game from the
higher band looks stronger) over player-games, clustered by player and
bootstrapped (200 resamples per pair). 0.50 is a coin flip; a statistic has to
reach about 0.65 before finer rungs are worth anything. Intervals are about
±0.04 at n = 120 player-games per side and are in
`data/band-study-150ms.json` under `pairs`.

| statistic | 800–1199 v 1200–1599 | 1200–1599 v 1600–1999 | 1600–1999 v 2000–2399 | 2000–2399 v 2400+ |
|---|---|---|---|---|
| opening loss (1–10) | **0.63** | **0.66** | 0.48 | 0.60 |
| own move of first ≥0.05 loss | 0.60 | 0.59 | 0.49 | 0.64 |
| ACPL | 0.58 | 0.54 | 0.51 | **0.67** |
| opening share of total loss | 0.60 | 0.58 | 0.51 | 0.47 |
| ESL per move | 0.55 | 0.56 | 0.48 | **0.67** |
| middlegame loss (11–30) | 0.58 | 0.51 | 0.51 | **0.66** |
| dispersion: p99 | 0.55 | 0.60 | 0.45 | 0.64 |
| Lichess accuracy | 0.56 | 0.57 | 0.47 | **0.66** |
| dispersion: sd | 0.56 | 0.59 | 0.45 | **0.66** |
| conversion | 0.50 | 0.49 | 0.53 | 0.47 |
| dispersion: max | 0.54 | 0.60 | 0.45 | 0.64 |
| moves-only: piece moves after 15 | 0.55 | 0.58 | 0.48 | 0.53 |
| dispersion: p90 | 0.56 | 0.50 | 0.49 | **0.67** |
| worst 5-move collapse | 0.53 | 0.61 | 0.44 | **0.65** |
| rate of ≥0.10 losses | 0.54 | 0.54 | 0.48 | **0.65** |
| moves-only: capture rate | 0.43 | 0.47 | 0.52 | 0.47 |
| endgame loss (31+) | 0.46 | 0.51 | 0.45 | 0.54 |
| moves-only: check rate | 0.45 | 0.44 | 0.55 | 0.48 |
| moves-only: quiet-move rate | 0.57 | 0.53 | 0.45 | 0.56 |
| moves-only: pawn-move rate | 0.54 | 0.51 | 0.49 | 0.42 |
| moves-only: castling move | 0.52 | 0.43 | 0.51 | 0.55 |
| rate of ≥0.20 losses | 0.54 | 0.57 | 0.47 | 0.60 |
| rate of ≥0.50 losses | 0.52 | 0.50 | 0.51 | 0.51 |

The headline is the middle of the ladder: **between 1600 and 2399 no statistic
separates the adjacent bands** — every AUC is 0.42–0.55, i.e. a coin flip. The
two lowest pairs are the only place a statistic clears 0.60: opening loss at
0.63 and 0.66, with the ply of the first ≥0.05 loss just behind. At the top
(2400+), most evaluation statistics reach 0.64–0.67, which is why a table can
order the ends of the scale and cannot order its middle.

### Folds and baselines

Player-disjoint: a player appears in exactly one test fold, and the whole
procedure is repeated 10 times with a different deal. Every candidate is fitted
on the same folds and evaluated on the same held-out player-games.

| Model | MAE | sd | bias | RMSE |
|---|---|---|---|---|
| **ESL per move, isotonic** | **429.2** | 0.98 | +1.7 | 496.1 |
| ACPL, isotonic | 417.8 | 1.07 | +1.2 | 487.1 |
| Lichess accuracy, isotonic | 431.4 | 1.46 | −1.1 | 498.4 |
| `::reviewreport::estimateElo {accuracy acpl}` | 454.2 | 0.00 | −77.8 | 555.3 |
| hybrid: ESL + decisive-error count, isotonic | 429.1 | 1.25 | +1.9 | 496.2 |

Paired per-repeat differences, ESL minus the other candidate:

| | mean ΔMAE | sd | repeats won |
|---|---|---|---|
| ESL − `estimateElo` | −25.0 | 0.98 | 10/10 |
| ESL − Lichess accuracy | −2.2 | 1.14 | 10/10 |
| ESL − hybrid | +0.2 | 0.69 | 3/10 |
| ESL − ACPL | +11.4 | 1.13 | 0/10 |

Two things have to be said in the same breath. On equal strata the fitted table
beats the shipped curve by 25 Elo of held-out MAE in every repeat — condition (a)
of the ship rule, and on its own that would be the usual reason to ship a refit.
But the statistic is **not the best predictor even here**: plain ACPL, the number
the report already computes, is 11 Elo better, and the hybrid is level with it.
The Pearson correlation of ESL per move with rating is −0.238 over the whole
seven-band corpus (r² = 0.057) and −0.098 inside 1200–2200 — most of the
correlation is the grandmaster band standing apart from the other six.

### The composite and the per-rung table

The brief's shipped form is a per-rung lookup, not a free regression: one mean
composite per band of the ladder, read by interpolation and clamped at the
measured range's ends. The composite is a ridge score over the best univariate
statistics by held-out MAE, standardised on training rows; the number of
statistics in it was itself chosen by held-out MAE, so that one selection is
mildly optimistic and is stated rather than hidden.

| statistics in the composite | held-out MAE | smallest adjacent gap |
|---|---|---|
| 1: `openingEsl` | 522.2 | −20 |
| 2: + `firstBig` | 504.7 | −68 |
| 3: + `acpl` | 494.7 | −129 |
| 4: + `openingShare` | 497.6 | −228 |
| 6: + `eslPerMove`, `middleEsl` | 493.0 | −135 |
| 8: + `eslP99`, `accuracy` | **491.8** | −195 |

The chosen composite holds eight statistics and its held-out predictions
correlate with the player's rating at r = 0.371 over the corpus (0.115 inside
1200–2200); the shipped curve's are 0.294 and 0.131. It ranks better than the
curve overall — that is the grandmaster band, again — and it is *worse* in
absolute error, because a per-rung table is a coarse instrument: one misread
rung moves the prediction by 200–500 Elo, and at r = 0.37 that happens often.
Its error (491.8) is worse than a constant's (441.8) and worse than the curve's
(454.2). The weights are not interpretable one by one: the loss statistics are
collinear, the penalty the inner folds chose is nearly none, and a coefficient
can carry the "wrong" sign while the score as a whole still predicts. That is a
reason not to ship a composite whose individual terms are claimed to mean
something; it is not a reason to doubt the held-out error, which is measured.

The rows the full-data fit produced, ordered by the composite (the held-out
medians above come from the folds, not from this fit):

| rung | mean composite | mean rating | n (player-games) |
|---|---|---|---|
| improver | 1719.2 | 1116 | 120 |
| club player | 1848.0 | 1429 | 120 |
| expert | 1905.7 | 2115 | 120 |
| advanced club player | 1918.0 | 1829 | 120 |
| master | 1944.3 | 2299 | 120 |
| grandmaster | 2025.6 | 2572 | 120 |

The composite's band means are ordered exactly as the labels are, except in one
place: the expert band's mean composite (1905.7) is 12 units *below* the advanced
band's (1918.0), while its mean rating is 286 Elo *above* it. The lookup cannot
have it both ways; it sorts expert below advanced, and the held-out medians come
out advanced 2077, expert 1882.

Held-out predictions, by the band the corpus put the game in (`n` is
repeats × player-games):

| band | n | actual median | rung median | curve median | adjacent gap |
|---|---|---|---|---|---|
| beginner | 0 | — | — | — | — |
| improver | 600 | 1132 | 1204 | 1565 | +371 |
| club player | 600 | 1439 | 1575 | 1650 | +503 |
| advanced club player | 600 | 1842 | 2077 | 1741 | −195 |
| expert | 600 | 2118 | 1882 | 1736 | +438 |
| master | 600 | 2295 | 2320 | 1728 | +241 |
| grandmaster | 600 | 2578 | 2561 | 2026 | — |

### The seven bands, and the verdict

The rule needs every adjacent median at least 100 Elo above the one below it.
The per-rung table gets four of the five steps right and by a wide margin, and
inverts the fifth by 195 Elo — advanced club player reads *above* expert. It
also costs 37 Elo of held-out accuracy against the curve, and 50 against a
constant. **Condition (a) fails and condition (b) fails.** The table is not the
display; the curve stayed for that card, and the ridge below is what replaces it.

Why one step inverts is visible in the statistic, not only in the fit. The expert
band (2000–2199) is a narrow 200-point band whose games the engine scores like
the 1600–1999 band: median ACPL 31.0 in both, median accuracy 87.7 in both, median
ESL per move 0.022 in both, opening loss 0.009 against 0.008. The corpus has no
measurement that puts the advanced-club stratum and the expert stratum 100 Elo
apart, and the composite follows the measurements.

The previous study's isotonic fit fails differently: it beats the curve on
average error but reads a plateau of 1860–1952 across six bands. Both results
are the same finding stated twice — **a 150 ms pass cannot rate club-level play** —
and the plateau is the form the failure takes when the fit is smooth, the
inversion the form it takes when the fit is per-rung. The curve behaves the same
way across bands (1565 → 2026, also non-monotone); what it has that neither table
has is a response to the *play* within a band — a bad game reads bad, a clean
game reads clean — which is what a review can honestly say about one game.

### The depth question

One hundred games drawn from the same ladder corpus (16–17 per populated
band, seed `20261206`) were evaluated at three budgets — 150 ms, 300 ms and
depth 18 — and put through the identical candidates and the identical
player-disjoint folds. The same games in every column, so a difference between
columns is the budget and nothing else.

| statistic | 150 ms | 300 ms | depth 18 |
|---|---|---|---|
| own move of first ≥0.05 loss | rho +0.018, MAE 411.6 | +0.062, 403.3 | +0.038, 411.4 |
| ESL per move | −0.139, 406.0 | −0.148, 408.8 | −0.110, 410.5 |
| opening loss (own moves 1–10) | −0.035, 410.6 | −0.078, 406.0 | **+0.034, 419.1** |
| Lichess accuracy | +0.151, 410.5 | +0.162, 415.6 | +0.153, 419.2 |
| ACPL | −0.175, 410.8 | −0.145, 416.4 | −0.142, 419.3 |
| dispersion: sd of per-move loss | −0.152, 413.9 | −0.161, 421.3 | −0.168, 427.7 |

| budget | rung rho | rung MAE | curve MAE | smallest adjacent gap | ship |
|---|---|---|---|---|---|
| 150 ms | +0.326 | 491.5 | 456.9 | −242 | no |
| 300 ms | +0.352 | 472.1 | 487.4 | −410 | no |
| depth 18 | +0.311 | 489.3 | 495.0 | −253 | no |

**Band separation does not improve with the budget.** On 200 player-games a
Spearman rho of 0.33 carries a 95% interval of about ±0.12, so the three rung
rho values are one number; the smallest adjacent gap is negative at every
budget and no budget produces a table that both orders the bands and beats the
curve. The one 150 ms advantage that looked real — opening loss as the best
single statistic — does not survive: at depth 18 its rho is +0.034 and its
held-out MAE 419.1, worse than at 150 ms. Deeper evaluations find more errors in
the same game (median Lichess accuracy on these 100 games falls from 87.3 at
300 ms to 85.9 at depth 18), which moves the scale but not the ordering.

The cost of knowing this: about seven minutes wall for the 300 ms pass and
twenty-nine for depth 18 on 100 games at 8 workers (the 150 ms column reuses the
360-game pass, about two and a half minutes for the same hundred). It is not a
budget question within the range the app could pay — the statistic is flat in
club play at all three, and the finding that a 150 ms pass cannot rate club-level
play is not an artefact of the 150 ms.

### The bottom of the ladder: Lichess beginners

caissabase holds no rated game with both players under 800 — every such game in
that base is unrated — so everything above says nothing about the bottom rung.
The shipped curve is a fixed hand-written ladder with no fitted parameters, so
an empty band cannot bias it; what the empty band costs is evidence, and this
section buys it.

**Corpus.** One month of the Lichess standard rated dump (`2026-11`, 30.9 GB
compressed), streamed through `zstd -dc`, never extracted
(`lichess_corpus.py`). The scan covered the first 7,428,748 games of the dump
(it is chronological), and a uniform reservoir over them kept 300 games with
both players under 800 and 300 with both 1200–1599. Standard, rated, decided,
at least 40 plies, base of at least 180 s — bullet is excluded because at
150 ms per position the engine would be measuring the clock — and no provisional
("?") ratings. That is 600 games, 1,200 player-games, 589 beginner players.
Every row carries `source: lichess`, the month, the game id and both Lichess
ratings.

| band | games | player-games | median rating | ESL/move [95% CI] | ACPL [95% CI] | accuracy % [95% CI] | opening loss | first ≥0.05 loss |
|---|---|---|---|---|---|---|---|---|
| Lichess beginner (< 800) | 300 | 600 | 688 (400–799) | 0.0530 [0.0493, 0.0569] | 79.9 [77.5, 83.0] | 64.1 [61.8, 65.9] | 0.062 [0.059, 0.066] | own move 4 |
| Lichess seam (1200–1599) | 300 | 600 | 1422 (1202–1599) | 0.0417 [0.0402, 0.0447] | 56.6 [54.4, 58.2] | 74.3 [73.3, 75.7] | 0.029 [0.027, 0.031] | own move 6 |
| caissabase 1200–1599 | 60 | 120 | 1439 | 0.0242 [0.0210, 0.0260] | 33.9 [32.3, 35.9] | 86.7 [84.7, 88.0] | 0.012 [0.011, 0.014] | own move 11 |

**The seam does not hold, so the sources are not pooled.** At the same nominal
1200–1599 rating the two corpora are not playing the same game: ACPL 56.6
against 33.9 (+22.7, 95% CI +19.3 to +25.4), accuracy 74.3 against 86.7 (−12.4,
−14.2 to −9.7), ESL/move 0.0417 against 0.0242, the first ≥0.05 loss five moves
earlier. Restricting Lichess to rapid (base ≥ 600 s, 158 player-games) moves it
barely: ACPL 55.2, accuracy 73.1, median rating 1453 — so it is not a blitz
artefact. Lichess is Glicko-2 on a server pool and caissabase is OTB tournament
play; the two scales cannot be assumed equal, and nothing here pools them. The
Lichess numbers below are therefore on the Lichess scale, and they are used for
the bottom band only — the band caissabase cannot supply at all.

**What the curve says at the bottom.** For the 600 beginner player-games the
curve's median figure is **1086 against a median Lichess rating of 688: an
over-claim of +410 Elo**, median |error| 410, p90 808. The rung the words would
name: 83 games "beginner" (13.8%), 300 "improver" (50.0%), 186 "club player"
(30.9%), 22 "advanced club player" (3.7%), 9 "expert" or higher (1.5%). So
"beginner" is reachable — the curve is not pinned to a floor — but the typical
real beginner is named an improver, and almost a third are named club players.
The rapid-only slice is the same picture (+456). At the Lichess seam the curve
reads 1332 against 1422 (−90), so on the Lichess scale the curve is roughly
right at 1400 and over-claims as the play worsens — the bottom is where the
compression bites. This is the same defect the curve shows on the ladder's own
corpus, where it reads 1565 for the improver band's median 1132; it is not a
separate bottom-segment bug.

**What a reshape would take, and why it was not applied.** At the measured beginner
median (ACPL 79.9, accuracy 64.1, Lichess 688) the ladder would have to return
**708** where it now returns 1101 (−393). The Lichess seam (ACPL 56.6) is
already close (1334 against 1422), so a bottom-only reshape would leave ACPL
≤ 57 alone and steepen below it: 57–80 → 1330…700, 80–100 → 700…300, and the
300 floor from ACPL 100. That maps the measured beginner point to ≈700 and
keeps the seam where it is. Its costs are real: every game at ACPL ≥ 100 would
read the floor, and the ladder would still over-claim in 800–1600 on
caissabase's own scale, where it reads 1565 for the improver band's 1132 and
1650 for club's 1439. The edit moves the contradiction rather than removing it.
It is not applied; the curve in the module is unchanged.

**The decision (owner, 2026-12-06): no reshape, no downward correction, and no
interval display yet.** The arithmetic above is kept as the measurement, not as
pending work.

* The reshape is declined on mechanism rather than on arithmetic: it bakes a
  Glicko-2↔OTB offset into a curve the app uses on over-the-board games, floors
  every game at ACPL ≥ 100 at 300, and leaves the 800–1600 over-claim — 1565 read
  for a 1132 median band — untouched.
* A rule that lowers the number when the play looks weak is declined too. The
  curve's error is asymmetric — +370 below 1200, −450 above 2400 — so a
  one-directional correction doubles the error at the top and would name a
  2600-rated player's game "advanced club player".
* The interval display is accepted in principle and lands with the ridge
  estimator, where the interval is that estimator's own residual spread rather
  than a figure attached to this curve; that work also reports the ridge's
  bottom-end over-claim on these same 600 Lichess games as an out-of-sample check
  (they cannot train it, they can audit it).

Until that lands the printed figure is unchanged, one per side, and it states no
range.

### The estimator that ships: ridge, k = 5

The study's one surviving candidate, measured on the same 720 player-games and
the same player-disjoint folds (`scripts/performance-rating/ridge.py`,
`data/ridge-150ms.json`). Player-disjoint 5-fold, three repeats, the penalty
chosen on inner folds of the training rows only, features z-scored on the
training rows. Held-out predictions are pooled across repeats.

| estimator | held-out MAE |
|---|---|
| constant (training-fold mean) | 442.0 |
| today's curve (`estimateElo`) | 454.2 |
| **ridge, k = 5** | **396.6** |
| ridge, k = 8 | 392.6 |

Per repeat the k = 5 fit scores 395.7, 395.4 and 398.6 — the fold draw does not
move it. The penalty is nearly inert at this sample size: fixed at α = 1 the
held-out MAE is 396.5, at α = 8 it is 396.8, at α = 32 it is 397.9, and the
inner folds pick the grid's floor (α = 0.05). It is a shrunk line, but at 720
rows it is effectively least squares, and a larger corpus is free to move the
penalty.

**k = 5 ships, not k = 8.** The eighth feature set buys 4.0 Elo of MAE (1.0%) and
costs a collinear pair: with the opening share of total loss in the model, the
opening-loss coefficient moves from −129 to −14, i.e. the two features split one
signal between them and a re-fit on a new corpus would move both. The card's rule
was to prefer k = 5 unless k = 8 is as cheap to maintain; a pair whose
coefficients trade places is not.

The weights, as they sit in `tcl/tools/perf_rating.tcl` (`mean` and `sd` are the
training corpus's, so the line is read on standardised features):

| feature | coefficient | mean | sd |
|---|---|---|---|
| opening loss, own moves 1–10 | −129.19 | 0.013041 | 0.011030 |
| ACPL (capped at 300) | −115.08 | 32.814537 | 15.757859 |
| piece moves after move 15 | +53.85 | 0.648017 | 0.155436 |
| rate of ≥ 0.10 losses | +118.49 | 0.056787 | 0.045638 |
| middlegame loss, own moves 11–30 | −92.17 | 0.028761 | 0.017757 |
| intercept | 1893.46 | | |

Opening loss, ACPL and middlegame loss push the rating down and the piece rate
pushes it up, as expected. The positive sign on the rate of ≥ 0.10 losses is
**not** a claim that giving away big losses is good: with ACPL in the model, that
rate is a dispersion term — the same total loss spread over more moves reads
higher than one collapse — and on its own it is a loss feature like the others.

#### Calibration by predicted rung

Held-out predictions grouped by the band the *prediction* falls in; `bias` is the
median predicted minus actual rating in that group.

| predicted rung | n | median predicted | median actual | bias | median \|error\| | p90 |
|---|---|---|---|---|---|---|
| beginner | 0 | — | — | — | — | — |
| improver | 15 | 1128 | 1181 | −159 | 159 | 1024 |
| club player | 183 | 1488 | 1318 | +146 | 354 | 879 |
| advanced club player | 1238 | 1860 | 1909 | −24 | 416 | 750 |
| expert | 636 | 2073 | 2185 | −92 | 317 | 731 |
| master | 83 | 2238 | 2440 | −180 | 230 | 457 |
| grandmaster | 0 | — | — | — | — | — |

Two structural facts follow from the same table:

* **The line cannot reach the ladder's ends.** Its held-out predictions span
  820–2319: no game, however clean, is predicted inside the beginner band, and
  none inside the grandmaster band. Even the best case the line can express — no
  loss at all, a piece on every late move — lands in the 2400s
  (`tests/tcl/perf_rating.tcl` pins it).
* **The bias is not one-directional.** It is +146 in the club rung and −180 in
  the master rung, which is why no single downward or upward shift is a fix.

#### What the report prints, before and after

Median held-out prediction per *actual* band, the curve against the ridge on the
same rows. This is the diff a reader sees: the number changes, the format does
not.

| actual band | n | actual median | curve | ridge | curve MAE | ridge MAE |
|---|---|---|---|---|---|---|
| improver | 360 | 1132 | 1565 | 1762 | 539 | 622 |
| club player | 360 | 1439 | 1650 | 1869 | 368 | 434 |
| advanced club player | 360 | 1842 | 1740 | 1937 | 298 | 166 |
| expert | 360 | 2118 | 1736 | 1931 | 430 | 219 |
| master | 360 | 2295 | 1728 | 1938 | 543 | 377 |
| grandmaster | 360 | 2578 | 2026 | 2018 | 546 | 563 |

The ridge wins where the corpus is dense (advanced, expert, master — 166/219/377
against 298/430/543) and loses at both ends: it over-claims the improver and club
bands by more than the curve does, and it is level with the curve at grandmaster.
On this corpus the curve's own compression is smaller at the bottom than the
ridge's, because the curve at least reads a very inaccurate game as very
inaccurate. Pooled over all bands the ridge is 57.6 Elo better; per band it is
not uniformly better.

#### The achieved interval

From the shipped estimator's own held-out residuals, not from the curve:

| | k = 5 | k = 8 |
|---|---|---|
| median \|error\| | **377** | 366 |
| p90 \|error\| | **753** | 749 |
| median signed error | −47 | −39 |

The p90 is 753 Elo — wider than the expert and master rungs put together, and
almost two club rungs. That is the honest width of a single game's evidence with
these five features and no clock, and it is why the line is read as a
description rather than a measurement: the interval is recorded here, not
printed beside the figure.

#### Out-of-sample audit: the 600 Lichess beginner games

The 600 beginner player-games from
[the bottom of the ladder](#the-bottom-of-the-ladder-lichess-beginners) never
trained this model — they are a different population on a different rating scale
— so they audit it, and they are the only data here from below 800.

| | ridge (shipped weights) | curve |
|---|---|---|
| median actual rating | 688 | 688 |
| median predicted | **1023** | 1086 |
| over-claim | **+335** | +410 |
| median \|error\| | **404** | 410 |
| p90 \|error\| | 991 | 808 |
| the words name | beginner 217 · improver 176 · club 125 · advanced 73 · expert 9 | beginner 83 · improver 300 · club 186 · advanced 22 · expert+ 9 |

The ridge cuts the bottom-end over-claim from +410 to +335 and names three times
as many of these games "beginner" as the curve does (36% against 14%), but its
p90 error is wider (991 against 808) because the linear fit extrapolates harder
on the worst play before the floor clamps it. The bottom is improved, not fixed:
a typical real beginner still reads 335 Elo above their rating.

### The weights in the module, and what is not there

`::perfrating::WEIGHTS`, `INTERCEPT` and the interval data are the whole fit.
There is no table left: the ESL table, the per-rung table and the machinery that
read them (`estimate`, `table`, `tableMonotone`, `keptPercent`) are removed, and
`tcl/tools/perf_rating.tcl` no longer holds a second implementation of anything —
a re-fit replaces the data block and nothing else. `::perfrating::esl` and the
per-move series stay because the features are built from them and the tests pin
the arithmetic.

The measured-range machinery §13 asked to land even though nothing reads it is
here as the interval API: `::perfrating::interval` returns the two residual
figures, `::perfrating::range` turns a rating into its low/high pair,
`::perfrating::measured` answers whether the corpus covered that rating
(400–2785: the lowest Lichess beginner game and the highest rated game in the
fit), and `::perfrating::detailFor` hands a caller all of it at once. **The
report reads none of it** — the display wiring is the decision below.

### What this number is worth

* **Held-out MAE is 396.6 Elo for the shipped ridge** on this corpus, against
  454.2 for the curve it replaces and 442.0 for the best constant, in a pool
  whose rating sd is 507. It is a description of the play, not a measurement of
  the player. The report prints no confidence figure, and the number must not be
  read as one.
* **Its measured error is 377 Elo at the median, 753 at p90.** That is the width
  the module carries and nothing prints.
* **It is compressed at the ends.** Held-out predictions span 820–2319, so the
  beginner and grandmaster rungs are not reachable at all and the words beside
  the number will land in the middle bands. Exact-rung agreement on the corpus
  is 19%, within one rung 56% — the same as the curve's 21% and 56%. The words
  carry the level about as well as they did; the number carries it better.
* **One game is not a rating.** The report says "performance rating (from this
  game)" for that reason: a player's own rating and this figure are different
  quantities, and the app never subtracts one from the other.
* **The scale is tied to the budget.** Deeper evaluations move both ACPL and the
  loss features, so a fit made at one budget is not exactly right at another.
  The module records the budget it came from.
* **Opponent strength is not an input.** It is measurable and it matters, and
  the design withholds it; that is the price of a moves-only figure.
* Book plies, unjudged plies and a side with no measured move are all handled
  and tested; a side with no measured move gets no line at all.

## Reproducing it

`scripts/performance-rating/README.md` has the commands: the seven-band corpus,
the engine pass, features, the 23-candidate band study with the per-band
intervals, the adjacent-band separation and the ship criterion, the depth
comparison, the Lichess beginner corpus and its seam check, the ridge fit, and
the report. `ridge.py` fits the shipped estimator and prints the data block that
goes into `tcl/tools/perf_rating.tcl`; the module holds weights and the training
mean/sd, never a second implementation, so a re-fit replaces data and nothing
else. `band_study.py` writes the candidate table, the adjacency matrix, the
composite sweep and the per-rung lookup; `lichess_corpus.py` streams the Lichess
dump and writes the beginner and seam corpus, and `lichess_beginner.py` writes
the beginner medians and the curve's over-claim; `report.py` reads the JSON
artefacts and writes `data/REPORT.md`.

## Tests

`tests/tcl/perf_rating.tcl` (45 checks) covers the fit's shape, that every
weighted feature is one the module computes, the five features on constructed
games (phase windows, the ≥ 0.10 rate, piece moves after 15, a feature the game
could not measure), the line's direction and its clamping, the measured
interval and the range/measured/detailFor machinery, and the statistic's own
arithmetic: the two games' ESL and accuracy (95.60 for 0.40 given away, 80.39 for
0.89), the `0.05 → 0.03` case as 0.02 rather than a ratio, and side attribution
across holes and book plies. `tests/tcl/review_report.tcl` covers the block: one
rating line per side, that figure being the fitted estimator and not the curve,
no band, no expected-score figure, and a byte-identical block when the moves
carry ratings. `tests/tcl/review_coach.tcl` pins the seven band edges and checks
that a badly played side is named at a level rather than as a bound.
