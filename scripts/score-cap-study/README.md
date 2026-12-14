# Capping the score: before or after the win% curve

A measurement study, not a code change. It answers one question with a corpus:
**should `::accuracy::winPercent` read a raw engine score, or a ceiled one?**

Today the review caps a score at `DECISIVE_CP` *after* the win curve (the cap
lives in the line -> centipawn conversion, so the ladder, the `[%eval]` token,
the variation scores and the coach facts read a ceiled value, while
`::accuracy::calculatePairs` and the ACPL arithmetic read the raw one). Lichess
takes the other route: `scalachess` ceils the cp (`Eval.Cp.CEILING = 1000`,
`cp.ceiled`) and the win curve reads the ceiled value, so their win%, accuracy
and ACPL never see a score above 10.00.

Nobody has measured whether capping in front of the curve is better. It moves
every game's accuracy number, so it needs a corpus.

## What is measured

For every position of every corpus game, two engine passes that differ in
**nothing but hash state**:

| arm | how |
|---|---|
| `cold16` | one engine per game, `ucinewgame` before **every** position: each search starts on an empty table |
| `warm16` | one engine per game, `ucinewgame` once: the table accumulates over the game, which is what the review pass does |
| `cold128` | as `cold16`, with a 128 MB table instead of 16 MB (a second, independent hash-state contrast) |

Both arms are bounded by the *same* search budget (a node count, or a depth),
so a difference in the score cannot be the clock or the effort.

Each pass's scores then go through the application's own arithmetic —
`::accuracy::calculatePairs`, `::movelabels::label`, `::reviewreport::estimateElo`
— once per ceiling variant:

| variant | meaning |
|---|---|
| `0` | no ceiling (today's accuracy path) |
| `1000` | the Lichess ceiling, applied to the score before the curve |
| `2000` | today's `DECISIVE_CP`, moved in front of the curve |

A mate encoding is exempt from every ceiling, so the variants differ only where
a score is an ordinary centipawn value — the range where a deep search reports
a number that is not a fact about the position.

## The corpus

* The band-stratified set the performance-rating study used: caissabase,
  both players rated 1200-2200, at least 40 plies, ten games per 100-point band,
  drawn with the fixed seed `20261103` (`extract_corpus.py` from
  `../performance-rating/`).
* The owner's own reviewed games: the games in `MyGames.si4` that already carry
  a `{[Game review]` block or a `[%eval` token (the ones whose printed figures a
  change would move), plus the 2026-12-05 PGN the label work was reported on.

At 60 000 nodes per position only about a third of the band games ever reach a
score past 2000 cp, so the decided games are also run at depth 22 — the
production budget — where a proven-win score is common.

## Running it

```sh
# 0. a python with `chess` (the host has no pip)
uv venv data/venv && uv pip install --python data/venv/bin/python chess

# 1. corpora
python3 ../performance-rating/extract_corpus.py --scid <built scidCommunity> \
    --db /path/to/caissabase.si4 --count 132 --seed 20261103 --lo 1200 --hi 2200 \
    --min-plies 40 --out data/corpus.json
python3 extract_owner.py --scid <built scidCommunity> \
    --db /path/to/MyGames.si4 --annotated 8 --min-plies 40 \
    --pgn data/owner-2026-12-05.pgn --out data/owner.json

# 2. the engine passes (one per arm)
data/venv/bin/python engine_pass.py --corpus data/corpus.json --corpus data/owner.json \
    --mode cold --nodes 60000 --hash 16 --workers 8 --out data/evals-cold-n60k.jsonl
data/venv/bin/python engine_pass.py ... --mode warm --nodes 60000 --hash 16 \
    --out data/evals-warm-n60k.jsonl

# 3. figures, from the application's own arithmetic
data/venv/bin/python study.py --evals data/evals-cold-n60k.jsonl --label cold16 \
    --tools ../../tcl/tools --caps 0,1000,2000

# 4. the report (every number in it is read from the TSVs)
data/venv/bin/python report.py --plan plan.json --out REPORT.md
```

The production budget is a second group: the games that reach a decided score
at the cheap budget (`|cp|` past 2000 somewhere), at depth 22.

```sh
data/venv/bin/python engine_pass.py --corpus data/corpus.json --corpus data/owner.json \
    --mode cold --depth 22 --workers 7 --ids data/ids-deep.txt \
    --out data/evals-cold-d22.jsonl
data/venv/bin/python engine_pass.py ... --mode warm --depth 22 --workers 7 \
    --ids data/ids-deep.txt --out data/evals-warm-d22.jsonl
data/venv/bin/python study.py --evals data/evals-cold-d22.jsonl --label cold22 \
    --tools ../../tcl/tools --band-from data/corpus.json data/owner.json
```

Two controls belong with any result:

* **The harness is deterministic.** Repeat one arm over a few games and compare
  the score lists; identical output means a difference between arms is hash
  state, not noise in the harness.
* **The win curve's own saturation.** `saturation.tcl` prints `winPercent`
  at the values the decision turns on, and what one move does under each
  ceiling. It needs no corpus and it bounds what a ceiling can change.

```sh
tclsh saturation.tcl > data/saturation.txt
```

`data/` is not committed: the corpus is a database extract and the eval records
run to tens of megabytes.

## Files

* `extract_owner.py` — the owner's annotated games, and the standalone PGN
  (a game whose PGN carries a non-UTF-8 byte kills the headless API; this reader
  reconnects and records the id).
* `engine_pass.py` — one arm. `ucinewgame` is the experiment, so the engine is
  driven over its own pipe rather than through a library.
* `metrics.tcl` — the arithmetic. Sources `accuracy.tcl`, `move_labels.tcl` and
  `review_report.tcl` from the tree under test and calls them; it does not port
  them.
* `study.py` — lays a pass out for `metrics.tcl` and runs it once per ceiling.
* `report.py` — pairs arms, cuts by band, and writes `REPORT.md`.
* `saturation.tcl` — the win curve's own numbers at the values the decision
  turns on, with no engine involved.
* `threads.md` — the thread-count arm: reproducibility, node cost and wall time
  at one, four and eight threads; `engine_pass.py --threads N` runs it.
* `notes.md` — the reading, prepended to the generated report.
* `plan.json` — the groups, their base arm and their budget.

## What it does not do

* It does not run `::movelabels::refine`, so `book`, `forced`, `brilliant`,
  `great` and `miss` are not in the tallies: those depend on the position and the
  MultiPV set, not on the score, so holding them fixed is what isolates the
  question. The tallies here are the base ladder's six labels.
* It uses one thread per engine and a fixed budget. A multi-threaded search
  varies with thread timing, which would sit on top of the property being
  measured.
