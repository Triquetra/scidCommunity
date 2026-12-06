# Performance-rating calibration

The scripts that produced the calibration table in
[`docs/performance-rating.md`](../../docs/performance-rating.md). They are not
part of the application: the app ships the table, not the fit.

They need `python-chess` and `numpy`, a Stockfish binary, a built
`scidCommunity` (for its `--headless` JSON-RPC API, `src/api_headless.cpp`) and
a Scid database carrying both players' ratings. The numbers in the document
come from the seven-band run below (caissabase_2022_12_24, 360 games, 60 per
populated band). The older KingBase2018 run that fitted the first table is kept
as the 100-point-band example.

```sh
# 1a. the seven-band study: one stratum per band of the review's ladder
#     (tcl/tools/review_coach.tcl, ::reviewcoach::levelBand), both players in
#     band, >= 40 plies, seed fixed before the run
python3 extract_corpus.py --scid /path/to/scidCommunity --db /path/to/caissabase.si4 \
    --ladder --per-band 60 --min-plies 40 --seed 20261206 \
    --out data/corpus-ladder.json

python3 engine_pass.py --engine /path/to/stockfish \
    --corpus data/corpus-ladder.json --movetime 0.15 --workers 10 --hash 16 \
    --out data/evals-ladder.jsonl

python3 features.py --evals data/evals-ladder.jsonl --corpus data/corpus-ladder.json \
    --accuracy-tcl /path/to/scidCommunity/tcl/tools/accuracy.tcl \
    --out data/features-ladder.json

# the five single-statistic candidates, isotonic, on player-disjoint folds
python3 fit_calibration.py --features data/features-ladder.json \
    --out data/study-ladder.json --label "150 ms, seven bands"

# 23 candidates, per-band n/CI, the composite, the per-rung lookup and the
# ship criterion. This is the card's study; it reads the evals, not the engine.
python3 band_study.py --evals data/evals-ladder.jsonl --corpus data/corpus-ladder.json \
    --features data/features-ladder.json --label "150 ms" \
    --out data/band-study-150ms.json

python3 report.py --band-study data/band-study-150ms.json \
    --study data/study-ladder.json --corpus data/corpus-ladder.json \
    --out data/REPORT.md
```

A PGN rating of 0 means "no rating", so the beginner stratum starts at 1:
caissabase has no game with both players rated below 800, and the report lists
that band with n = 0 rather than filling it with unrated games that carry no
ground truth. `band_study.py` prints, per band, the n and the interval before
any fit; then, per candidate, the seven band medians, the Spearman trend inside
1200-2200 and the held-out MAE. `report.py` writes the same numbers, the
composite sweep and the verdict into `REPORT.md`.

```sh
# 1c. the empty bottom band: beginners from one month of the Lichess dump.
#     Streamed through zstd (no extraction); the script keeps a uniform
#     reservoir of both-under-800 games and a 1200-1599 seam slice, with the
#     Lichess rating and month recorded on every row.
curl -s https://database.lichess.org/standard/lichess_db_standard_rated_2026-11.pgn.zst \
    | zstd -dc | python3 lichess_corpus.py --month 2026-11 --max-seconds 1200 \
        --out data/corpus-lichess.json

python3 engine_pass.py --engine /path/to/stockfish \
    --corpus data/corpus-lichess.json --movetime 0.15 --workers 10 --hash 16 \
    --out data/evals-lichess.jsonl

python3 features.py --evals data/evals-lichess.jsonl \
    --corpus data/corpus-lichess.json \
    --accuracy-tcl /path/to/scidCommunity/tcl/tools/accuracy.tcl \
    --out data/features-lichess.json

# the beginner medians, the seam against caissabase's own 1200-1599 band, and
# what the shipped curve predicts for those games
python3 lichess_beginner.py --out data/lichess-beginner.json
```

```sh
# 1b. the older 100-point-band sample (KingBase2018, 500 games both 2001-2855)
python3 extract_corpus.py --scid /path/to/scidCommunity --db /path/to/KingBase2018.si4 \
    --count 500 --seed 20261103 --lo 1200 --hi 2900 --min-plies 40 \
    --out data/corpus.json

# 2. the engine pass: one evaluation per position, movetime 150, MultiPV 1,
#    Threads 1 / Hash 16 MB per worker. Checkpoints per game, so a re-run resumes.
python3 engine_pass.py --engine /path/to/stockfish \
    --corpus data/corpus.json --movetime 0.15 --workers 10 --hash 16 \
    --out data/evals.jsonl

# 3. per player-game features. The accuracy figures come from the app's own
#    accuracy.tcl through tclsh (app_accuracy.tcl), not from a port of it.
python3 features.py --evals data/evals.jsonl --corpus data/corpus.json \
    --accuracy-tcl /path/to/scidCommunity/tcl/tools/accuracy.tcl \
    --out data/features.json

# 4. the fit, the player-disjoint folds and the five candidates
python3 fit_calibration.py --features data/features.json \
    --out data/study-150ms.json --label "150 ms"

# 5. the other baselines: the constant predictor, the opponent-quartile table
#    with that constant in it, and the opponent regression the design does not use
python3 diagnostics.py --features data/features.json --out data/diagnostics.json
python3 quartile_baseline.py --features data/features.json \
    --study data/study-150ms.json --out data/quartiles-constant.json
python3 covariate.py --features data/features.json --out data/covariate.json

# 6. the report: every number in it is read from the JSON files, none typed in
python3 report.py --out data/REPORT.md
```

The budget question — how much of the result is the 150 ms — is answered by
re-running the same 100 games of the ladder corpus at 300 ms and at depth 18 and
putting all three budgets through the identical candidates and folds:

```sh
python3 subsample.py --corpus data/corpus-ladder.json --n 100 \
    --out data/subsample-100-ladder-ids.txt

python3 engine_pass.py --engine /path/to/stockfish --corpus data/corpus-ladder.json \
    --movetime 0.3 --workers 10 --hash 16 --ids data/subsample-100-ladder-ids.txt \
    --out data/evals-300ms.jsonl

python3 engine_pass.py --engine /path/to/stockfish --corpus data/corpus-ladder.json \
    --depth 18 --workers 10 --hash 16 --ids data/subsample-100-ladder-ids.txt \
    --out data/evals-depth18.jsonl

python3 features.py --evals data/evals-300ms.jsonl --corpus data/corpus-ladder.json \
    --accuracy-tcl /path/to/scidCommunity/tcl/tools/accuracy.tcl \
    --workdir data/work-300 --out data/features-300ms.json
python3 features.py --evals data/evals-depth18.jsonl --corpus data/corpus-ladder.json \
    --accuracy-tcl /path/to/scidCommunity/tcl/tools/accuracy.tcl \
    --workdir data/work-d18 --out data/features-depth18.json

for b in 300ms depth18; do
  python3 band_study.py --evals data/evals-$b.jsonl --corpus data/corpus-ladder.json \
      --features data/features-$b.json --ids data/subsample-100-ladder-ids.txt \
      --label "$b (100 games)" --out data/band-study-$b.json
done

# the same 100 games at 150 ms, for the paired comparison
python3 band_study.py --evals data/evals-ladder.jsonl --corpus data/corpus-ladder.json \
    --features data/features-ladder.json --ids data/subsample-100-ladder-ids.txt \
    --label "150 ms (100 games)" --out data/band-study-150ms-100.json

python3 report.py --band-study data/band-study-150ms.json \
    --study data/study-ladder.json --corpus data/corpus-ladder.json \
    --depth data/band-study-150ms-100.json,data/band-study-300ms.json,data/band-study-depth18.json \
    --out data/REPORT.md

# 1d. the estimator that ships: a plain ridge over five per-game features, at
#     k = 5 and k = 8, on the same player-disjoint folds, plus the out-of-sample
#     audit on the 600 Lichess beginner player-games. --tcl prints the data block
#     and nothing else, so a re-fit touches tcl/tools/perf_rating.tcl's data only.
python3 ridge.py --evals data/evals-ladder.jsonl --corpus data/corpus-ladder.json \
    --features data/features-ladder.json \
    --lichess-evals data/evals-lichess.jsonl --lichess-corpus data/corpus-lichess.json \
    --lichess-features data/features-lichess.json \
    --out data/ridge-150ms.json --tcl
```

`fit_calibration.py` prints the held-out MAE, bias and RMSE of ESL per move
against ACPL, Lichess accuracy, the report's accuracy+ACPL curve and the ESL +
decisive-error hybrid, plus the opponent-quartile table and the table it fits.
`ridge.py` fits the estimator that ships — the five-feature plain ridge at k = 5
and k = 8 — reports the held-out MAE, the calibration table by predicted rung,
the achieved interval and the Lichess audit, and prints the data block that goes
into `tcl/tools/perf_rating.tcl`. The module holds weights and the training
mean/sd, never a second implementation, so a re-fit replaces data and nothing
else.

The run's own artefacts (corpus, eval records, features, studies, `REPORT.md`)
belong in `data/` next to the scripts and are not committed: the corpus is a
database extract and the eval records run to hundreds of megabytes.
