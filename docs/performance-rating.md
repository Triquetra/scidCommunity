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

`::perfrating::keptPercent` — `100·ΣE_after / ΣE_best`, a ratio of sums — is the
statistic's own quality check and exists for the calibration. The report does
not print it, and neither does anything else.

## Display

**The report prints the accuracy+ACPL curve (`estimateElo`), not the calibrated
table.** There is one figure per side and one name for it: `sideSummary` returns
`rating`, the header prints it, and `::reviewcoach::summaryFacts` names the level
band from the same key, so the number and the words cannot contradict each other.
The curve is defined over 300–2900, so it has no floor that a beginner's game can
be pinned to.

The table in `tcl/tools/perf_rating.tcl` was refitted for this card on a corpus
sampled from each of the review's seven bands. The pre-registered rule was that
it ships as the display only if, on player-disjoint held-out folds, (a) its MAE
is no worse than `estimateElo`'s **and** (b) its median prediction rises across
the seven bands with at least 100 Elo between adjacent band medians. (a) passes
by 25 Elo; (b) fails: the medians are a plateau of 1860–1952 across the six
populated bands, with adjacent gaps of +45, +25, −12, −2 and +35 Elo, and the
beginner band has no rated game at all to separate. A table that reads the same
number for a club game and an advanced-club game is the defect this card exists
to remove, so the curve stays the display and the table stays the study's result.

The table remains in the module with the machinery that would make it honest if
it ever ships: `::perfrating::range` returns the measured range, `measured` says
whether a loss per move is inside it, and `detailFor` hands a caller the rating,
the loss and that answer together. Anything that prints the table must print a
number outside the measured range as a bound, never as a rating the corpus did
not see. The report reads none of it today.

The statistic is computed the way the calibration computed it: for each move, the
evaluation before it and an independent evaluation of the position it reaches —
the pass's own search of the next ply, not the current search's ranked score for
the move. A pass that runs inside an opening book does not search those plies, so
they carry no evaluation and are not counted; with a book configured the line is
therefore read over fewer moves than the fit saw. Searching book plies only to
rate them would give away the book.

## The calibration

Everything below was measured in one run on 2026-12-06. The corpus, the eval
records, the features and the study were each written to disk. The study report
is `data/REPORT.md` in the run's own workspace; this document is its summary.

### The bands

The review's words are read off the performance rating, and the study samples
its corpus by the same seven bands, so the table is asked about the population
the words name:

| performance rating | words | both-rated games in caissabase (≥40 plies) | drawn | median rating of the drawn games |
|---|---|---|---|---|
| below 800 | beginner | **0** (the 652,919 both-0–799 games are unrated) | 0 | — |
| 800–1199 | improver | 556 | 60 | 1132 |
| 1200–1599 | club player | 11,519 | 60 | 1439 |
| 1600–1999 | advanced club player | 110,533 | 60 | 1842 |
| 2000–2199 | expert | 193,018 | 60 | 2118 |
| 2200–2400 | master | 458,897 | 60 | 2295 |
| above 2400 | grandmaster | 716,443 | 60 | 2578 |

A PGN rating of 0 means *no rating*, not a beginner. There is no game in the
database with both players rated between 1 and 799, so the beginner stratum is
empty and is reported empty rather than filled with unrated games that carry no
ground truth. That empty band alone makes condition (b) unsatisfiable, and it is
the honest answer for the band where the app has least evidence.

Every sampled game's event and date is carried in the features, so a band can be
checked for what it is: the club and improver strata are team, women's and online
events (TCh-TUR, Djerba Women Online, Sharjah Women), and the master and
grandmaster strata are titled Tuesday events, Bundesliga and continental
championships.

### Corpus

| | |
|---|---|
| Source | `caissabase_2022_12_24` (Scid database), read through `scidCommunity --headless` |
| Selection | one stratum per review band, both players in the same band, at least 40 plies, result 1-0 / 0-1 / draw |
| Games | 360 (720 player-games; 667 distinct players) |
| Allocation | 60 games in each of the six populated bands, seed `20261206` |
| Mean rating | 1893, sd 507.3; range 920–2785 |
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
earlier study's depth-18 subsample found that five times the budget did not
improve held-out error; it was not rerun for this corpus, and nothing below
depends on it.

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

### The seven bands, and the verdict

Medians of the held-out predictions (player-disjoint folds, pooled over repeats),
one row per band. `actual` is where the corpus put the game; `table` and `curve`
are what each estimator says about the same play.

| band | actual median | table median | curve median |
|---|---|---|---|
| beginner (<800) | — | — | — |
| improver (800–1199) | 1132 | 1860 | 1565 |
| club player (1200–1599) | 1439 | 1906 | 1650 |
| advanced club player (1600–1999) | 1842 | 1931 | 1740 |
| expert (2000–2199) | 2118 | 1919 | 1736 |
| master (2200–2400) | 2295 | 1917 | 1728 |
| grandmaster (>2400) | 2578 | 1952 | 2026 |

Adjacent gaps in the table's medians: improver→club +45, club→advanced +25,
advanced→expert −12, expert→master −2, master→grandmaster +35 Elo. The rule needs
at least 100 at every step. **Condition (b) fails**, so the table is not the
display; the curve stays.

Why it fails is visible in the statistic itself, not only in the fit. The median
ESL per move falls from 0.0272 in the improver band to 0.0216 in the master band —
a 20% drop over 1200 rating points — and only the grandmaster band separates
(0.0165; median ACPL 22.5 against about 31 elsewhere, median accuracy 91.2
against about 87). The direction is right; the magnitude is not there. At 150 ms,
the median play of two adjacent bands differs by less than the scatter of a
single game, so no monotone table over this input can put a club player and an
advanced-club player 100 Elo apart.

**A 150 ms pass cannot rate club-level play.** That is the study's result and the
reason the display is unchanged. The curve behaves the same way across bands
(1565 → 2026, also non-monotone, also under 100 between most steps); what it has
that the table does not is a response to the *play* within a band — a bad game
reads bad, a clean game reads clean — which is what a review can honestly say
about one game.

### The table

`::perfrating::TABLE`, in the module, is the isotonic fit on all 720 player-games
read at a grid, rounded to 25 and re-monotonised:

| ESL per move | rating |
|---|---|
| 0.0000 | 2350 |
| 0.0025 | 2350 |
| 0.0050 | 2250 |
| 0.0075 | 2000 |
| 0.0100 | 2000 |
| 0.0125 | 2000 |
| 0.0150 | 1950 |
| 0.0200 | 1925 |
| 0.0250 | 1850 |
| 0.0300 | 1750 |
| 0.0400 | 1750 |
| 0.0500 | 1650 |
| 0.0600 | 1650 |
| 0.0800 | 1275 |
| 0.1000 | 1150 |

Between rows the lookup interpolates; outside them it clamps, and the module
states the measured range (1150–2350) so a caller can word an outside number as
a bound. The corpus's own 10–90% range of ESL per move is 0.0099–0.0405, i.e.
most games read the middle of the table — the plateau in the band medians.

### What this number is worth

* **MAE 429 Elo for a single game** in a pool whose rating sd is 507 — the
  statistic explains about 6% of the variance in rating. It is a description of
  the play, not a measurement of the player. The report prints no confidence
  figure, and the number must not be read as one.
* **One game is not a rating.** The report says "performance rating (from this
  game)" for that reason: a player's own rating and this figure are different
  quantities, and the app never subtracts one from the other.
* **The scale is tied to the budget.** Deeper evaluations raise both ACPL and
  ESL on the same game, so a table fitted at one budget is not exactly right at
  another. The table records the budget it came from.
* **Opponent strength is not an input.** It is measurable and it matters, and
  the design withholds it; that is the price of a moves-only figure.
* Book plies, unjudged plies and a side with no measured move are all handled
  and tested; a side with no measured move gets no line at all.

## Reproducing it

`scripts/performance-rating/README.md` has the commands: the seven-band corpus,
the engine pass, features, the fit with the per-band medians and the ship
criterion, and the report. `fit_calibration.py` prints the table that goes into
`tcl/tools/perf_rating.tcl`; the module holds rows, never coefficients, so a
re-fit replaces data and nothing else.

## Tests

`tests/tcl/perf_rating.tcl` (31 checks) covers the table's shape and
monotonicity, the lookup's interpolation, clamping and bin rounding, the stated
measured range, the two games' ESL and accuracy arithmetic, the `0.05 → 0.03`
case, the ratio of sums against the mean of ratios on a set containing a
zero-`E_best` move, and the side attribution across holes and book plies.
`tests/tcl/review_report.tcl` covers the block: one rating line per side, that
figure being the accuracy+ACPL curve, no band, no clamped-floor wording, no
expected-score figure, no kept percentage, and a byte-identical block when the
moves carry ratings. `tests/tcl/review_coach.tcl` pins the seven band edges and
checks that a badly played side is named at a level rather than as a bound.
