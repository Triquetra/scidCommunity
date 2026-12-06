#!/usr/bin/env python3
"""Fit the shipped performance rating: a plain ridge over per-game features.

    .venv/bin/python ridge.py --evals data/evals-ladder.jsonl \
        --corpus data/corpus-ladder.json --features data/features-ladder.json \
        --out data/ridge-150ms.json

The estimator answers one question about one game: what rating does this play
suggest? It is a linear ridge regression on z-scored per-player-game features,
one global weight set, fitted on the seven-band corpus (docs/performance-rating.md).
No curve input, no per-band weights, no percentile or rank transform, no clock.

Two feature sets are fitted and reported so the document can state the trade:

  k = 5  opening loss, ACPL, piece moves after move 15, rate of >=0.10 losses,
         middlegame loss
  k = 8  the five above plus pawn-move rate, opening share of total loss, and the
         own move of the first >=0.05 loss

The k = 5 order is the greedy order the card fixed. Both are scored on
player-disjoint folds: a player is in exactly one test fold, the penalty is
chosen on inner folds of the training rows only, and the test rows contribute
nothing but their prediction.

The interval is the shipped estimator's own held-out residual distribution
(median |error|, p90) -- not a figure borrowed from the curve. The same weights
are then applied, unchanged, to the 600 Lichess beginner player-games as an
out-of-sample audit: they never trained the model.

`--tcl` prints the data block that tcl/tools/perf_rating.tcl carries; a re-fit
replaces that block and nothing else.
"""
import argparse
import json
import statistics
import sys

import numpy as np

from band_study import candidates_for, series_for
from fit_calibration import LADDER, estimate_elo, grouped_folds, ladder_band

K5 = ["openingEsl", "acpl", "pieceRate15", "rate100", "middleEsl"]
K8 = K5 + ["pawnRate", "openingShare", "firstBig"]
ALPHAS = (0.05, 0.1, 0.25, 0.5, 1.0, 2.0, 4.0, 8.0, 16.0, 32.0, 64.0)
REPEATS = 3
# The review's scale, the same domain the shipped curve clamps to. A linear fit
# extrapolates past it on very bad (and very clean) play, and a rating below 300
# is not a rating this ladder has a word for.
LO, HI = 300, 2900


def clamp(x):
    return np.clip(np.asarray(x, dtype=float), LO, HI)


# ── rows ────────────────────────────────────────────────────────────────────
def load_rows(evals, corpus_path, features_path):
    """One row per player-game, features rebuilt from the eval records."""
    corpus = {g["id"]: g for g in json.load(open(corpus_path))["games"]}
    base = {(r["game"], r["side"]): r
            for r in json.load(open(features_path))["rows"]}
    rows = []
    for line in open(evals):
        e = json.loads(line)
        if "cps" not in e or e["id"] not in corpus:
            continue
        md = corpus[e["id"]]["metadata"]
        for side, elo, opp, score in (
                ("white", md["welo"], md["belo"], 1.0 if md["result"] == "1-0"
                 else 0.0 if md["result"] == "0-1" else 0.5),
                ("black", md["belo"], md["welo"], 0.0 if md["result"] == "1-0"
                 else 1.0 if md["result"] == "0-1" else 0.5)):
            b = base.get((e["id"], side))
            if b is None or b["moves"] < 20:
                continue
            own = series_for(e["cps"], e["sans"], side)
            if not own:
                continue
            cand = candidates_for(own, score)
            # The features file's own figures are the same definitions, and they
            # are what the report prints beside the rating.
            cand["eslPerMove"] = b["eslPerMove"]
            cand["acpl"] = b["acpl"]
            row = {"game": e["id"], "side": side, "player": b["player"],
                   "elo": elo, "oppElo": opp, "score": score,
                   "band": ladder_band(elo), "moves": b["moves"],
                   "accuracy": b["accuracy"]}
            row.update(cand)
            rows.append(row)
    return rows


# ── the fit ─────────────────────────────────────────────────────────────────
def standardise(train, test, keys):
    """Z-score on training rows; test rows see the training mean and sd."""
    ztr, zte, stats = {}, {}, {}
    for k in keys:
        tr = np.array([r[k] for r in train], dtype=float)
        good = np.isfinite(tr)
        mu, sd = float(tr[good].mean()), float(tr[good].std()) or 1.0
        stats[k] = (mu, sd)
        ztr[k] = (tr - mu) / sd
        te = np.array([r[k] for r in test], dtype=float)
        zte[k] = (te - mu) / sd
    return ztr, zte, stats


def ridge_fit(train, test, keys, alpha):
    ztr, zte, stats = standardise(train, test, keys)
    X = np.column_stack([np.nan_to_num(ztr[k]) for k in keys])
    Xt = np.column_stack([np.nan_to_num(zte[k]) for k in keys])
    Xb = np.column_stack([np.ones(len(X)), X])
    pen = np.eye(Xb.shape[1]) * alpha
    pen[0, 0] = 0.0                      # the intercept is not penalised
    w = np.linalg.solve(Xb.T @ Xb + pen, Xb.T @ np.array([r["elo"] for r in train], float))
    return (clamp(Xb @ w), clamp(np.column_stack([np.ones(len(Xt)), Xt]) @ w),
            w, stats)


def choose_alpha(train, keys, repeat):
    """Pick the penalty on inner player-disjoint folds of the training rows."""
    best = (float("inf"), ALPHAS[0])
    for alpha in ALPHAS:
        errs = []
        for j in range(3):
            rng = np.random.default_rng(900 + repeat * 10 + j)
            ifolds = grouped_folds(train, rng, k=3)
            itest = ifolds[j]
            itrain = [r for m, fold in enumerate(ifolds) if m != j for r in fold]
            _, p, _, _ = ridge_fit(itrain, itest, keys, alpha)
            errs.extend(np.abs(p - np.array([r["elo"] for r in itest])))
        mae = float(np.mean(errs)) if errs else float("inf")
        if mae < best[0]:
            best = (mae, alpha)
    return best[1]


def heldout(rows, keys, repeats=REPEATS):
    """Player-disjoint folds; pooled out-of-fold predictions and residuals."""
    est, act, band, curve = [], [], [], []
    alphas, per_repeat = [], []
    for i in range(repeats):
        rng = np.random.default_rng(4000 + i)
        folds = grouped_folds(rows, rng)
        errs = []
        for f in range(len(folds)):
            test = folds[f]
            train = [r for j, fold in enumerate(folds) if j != f for r in fold]
            if not test or not train:
                continue
            alpha = choose_alpha(train, keys, i)
            alphas.append(alpha)
            _, p, _, _ = ridge_fit(train, test, keys, alpha)
            a = np.array([r["elo"] for r in test], dtype=float)
            est.extend(float(x) for x in p)
            act.extend(float(x) for x in a)
            band.extend(r["band"] for r in test)
            curve.extend(float(estimate_elo(r["accuracy"], r["acpl"])) for r in test)
            errs.extend(np.abs(p - a))
        per_repeat.append(float(np.mean(errs)))
    return {"est": est, "act": act, "band": band, "curve": curve,
            "mae": float(np.mean(per_repeat)),
            "maeSd": float(np.std(per_repeat, ddof=1)) if len(per_repeat) > 1 else 0.0,
            "perRepeat": per_repeat, "alphas": alphas}


def baseline(rows, repeats=REPEATS):
    """The curve and the training-fold mean on the same folds, as scale."""
    curve, const = [], []
    for i in range(repeats):
        rng = np.random.default_rng(4000 + i)
        folds = grouped_folds(rows, rng)
        for f in range(len(folds)):
            test = folds[f]
            train = [r for j, fold in enumerate(folds) if j != f for r in fold]
            if not test or not train:
                continue
            curve.extend(np.abs(np.array(
                [estimate_elo(r["accuracy"], r["acpl"]) for r in test]) -
                np.array([r["elo"] for r in test], dtype=float)))
            mean = float(np.mean([r["elo"] for r in train]))
            const.extend(np.abs(mean - np.array([r["elo"] for r in test], dtype=float)))
    return float(np.mean(curve)), float(np.mean(const))


def mae_at_alpha(rows, keys, alpha, repeats=REPEATS):
    """Held-out MAE when the penalty is fixed rather than chosen per fold."""
    errs = []
    for i in range(repeats):
        rng = np.random.default_rng(4000 + i)
        folds = grouped_folds(rows, rng)
        for f in range(len(folds)):
            test = folds[f]
            train = [r for j, fold in enumerate(folds) if j != f for r in fold]
            if not test or not train:
                continue
            _, p, _, _ = ridge_fit(train, test, keys, alpha)
            errs.extend(np.abs(p - np.array([r["elo"] for r in test], dtype=float)))
    return float(np.mean(errs))


def final_fit(rows, keys, alphas):
    """The shipped weights: one fit on every row, at the folds' median penalty."""
    alpha = float(statistics.median(alphas))
    _, _, w, stats = ridge_fit(rows, rows, keys, alpha)
    return {"alpha": alpha,
            "intercept": float(w[0]),
            "weights": {k: float(v) for k, v in zip(keys, w[1:])},
            "stats": {k: {"mean": float(stats[k][0]), "sd": float(stats[k][1])}
                      for k in keys}}


def predict_rows(rows, fit):
    out = []
    for r in rows:
        z = []
        for k in fit["weights"]:
            v = r[k]
            mu, sd = fit["stats"][k]["mean"], fit["stats"][k]["sd"]
            z.append(0.0 if v != v else (float(v) - mu) / sd)
        out.append(float(clamp(fit["intercept"] +
                               sum(w * zi for w, zi in zip(fit["weights"].values(), z)))))
    return out


# ── the tables ──────────────────────────────────────────────────────────────
def calibration_by_predicted_rung(est, act):
    rows = []
    for name, lo, hi in LADDER:
        idx = [i for i, p in enumerate(est) if lo <= p <= hi]
        if not idx:
            rows.append({"band": name, "range": [lo, hi], "n": 0})
            continue
        p = np.array([est[i] for i in idx])
        a = np.array([act[i] for i in idx])
        err = p - a
        rows.append({"band": name, "range": [lo, hi], "n": len(idx),
                     "medianPredicted": float(np.median(p)),
                     "medianActual": float(np.median(a)),
                     "medianBias": float(np.median(err)),
                     "medianAbs": float(np.median(np.abs(err))),
                     "p90Abs": float(np.percentile(np.abs(err), 90))})
    return rows


def by_actual_band(est, act, band, curve_est):
    rows = []
    for name, lo, hi in LADDER:
        idx = [i for i, b in enumerate(band) if b == name]
        if not idx:
            rows.append({"band": name, "range": [lo, hi], "n": 0})
            continue
        rows.append({"band": name, "range": [lo, hi], "n": len(idx),
                     "actualMedian": float(np.median([act[i] for i in idx])),
                     "ridgeMedian": float(np.median([est[i] for i in idx])),
                     "curveMedian": float(np.median([curve_est[i] for i in idx])),
                     "ridgeMae": float(np.mean([abs(est[i] - act[i]) for i in idx])),
                     "curveMae": float(np.mean([abs(curve_est[i] - act[i]) for i in idx]))})
    return rows


def rung_agreement(est, act, band):
    order = [name for name, _, _ in LADDER]

    def idx(b):
        return order.index(b) if b in order else -99

    same = sum(1 for p, b in zip(est, band) if ladder_band(p) == b)
    within = sum(1 for p, b in zip(est, band)
                 if abs(idx(ladder_band(p)) - idx(b)) <= 1)
    return {"agreement": same / len(band), "withinOne": within / len(band),
            "n": len(band),
            "byActual": {name: (sum(1 for p, b in zip(est, band)
                                   if b == name and ladder_band(p) == name) /
                                max(1, sum(1 for b in band if b == name)))
                         for name, _, _ in LADDER}}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--evals", default="data/evals-ladder.jsonl")
    ap.add_argument("--corpus", default="data/corpus-ladder.json")
    ap.add_argument("--features", default="data/features-ladder.json")
    ap.add_argument("--out", default="data/ridge-150ms.json")
    ap.add_argument("--lichess-evals", default="data/evals-lichess.jsonl")
    ap.add_argument("--lichess-corpus", default="data/corpus-lichess.json")
    ap.add_argument("--lichess-features", default="data/features-lichess.json")
    ap.add_argument("--repeats", type=int, default=REPEATS)
    ap.add_argument("--tcl", action="store_true", help="print the module's data block")
    args = ap.parse_args()

    rows = [r for r in load_rows(args.evals, args.corpus, args.features) if r["band"]]
    print(f"rows {len(rows)} players {len({r['player'] for r in rows})} "
          f"mean {np.mean([r['elo'] for r in rows]):.0f}", file=sys.stderr)

    out = {"rows": len(rows), "players": len({r["player"] for r in rows}),
           "estimators": {}}
    curve_mae, const_mae = baseline(rows, args.repeats)
    out["curveMae"] = curve_mae
    out["constantMae"] = const_mae

    fits = {}
    for label, keys in (("k5", K5), ("k8", K8)):
        ho = heldout(rows, keys, args.repeats)
        fit = final_fit(rows, keys, ho["alphas"])
        fits[label] = fit
        err = np.array(ho["est"]) - np.array(ho["act"])
        rec = {"keys": keys, "mae": ho["mae"], "maeSd": ho["maeSd"],
               "perRepeat": ho["perRepeat"], "alphas": ho["alphas"],
               "medianAbs": float(np.median(np.abs(err))),
               "p90Abs": float(np.percentile(np.abs(err), 90)),
               "medianBias": float(np.median(err)),
               "calibrationByPredictedRung": calibration_by_predicted_rung(ho["est"], ho["act"]),
               "byActualBand": by_actual_band(
                   ho["est"], ho["act"], ho["band"], ho["curve"]),
               "rungAgreement": rung_agreement(ho["est"], ho["act"], ho["band"]),
               "curveRungAgreement": rung_agreement(ho["curve"], ho["act"], ho["band"]),
               "predRange": [float(np.min(ho["est"])), float(np.max(ho["est"]))],
               "fit": fit,
               "alphaSweep": {str(a): mae_at_alpha(rows, keys, a, args.repeats)
                              for a in (0.05, 1.0, 8.0, 32.0)}}
        out["estimators"][label] = rec
        print(f"{label}: MAE {ho['mae']:.1f} (sd {ho['maeSd']:.1f}) "
              f"median|e| {rec['medianAbs']:.0f} p90 {rec['p90Abs']:.0f} "
              f"curve {curve_mae:.1f} constant {const_mae:.1f}", file=sys.stderr)

    # ── the Lichess audit: the shipped k=5 weights, unchanged ──────────────
    shipped = fits["k5"]
    lrows = [r for r in load_rows(args.lichess_evals, args.lichess_corpus,
                                  args.lichess_features) if r["band"] == "beginner"]
    if lrows:
        pred = predict_rows(lrows, shipped)
        act = np.array([r["elo"] for r in lrows], dtype=float)
        err = np.array(pred) - act
        names = {}
        for p, r in zip(pred, lrows):
            b = ladder_band(p)
            names[b] = names.get(b, 0) + 1
        out["lichessAudit"] = {
            "n": len(lrows), "players": len({r["player"] for r in lrows}),
            "medianActual": float(np.median(act)),
            "medianPredicted": float(np.median(pred)),
            "overClaim": float(np.median(pred) - np.median(act)),
            "medianAbs": float(np.median(np.abs(err))),
            "p90Abs": float(np.percentile(np.abs(err), 90)),
            "rungs": dict(sorted(names.items())),
            "curveOverClaim": 410.0}
        for k, v in out["lichessAudit"].items():
            print(f"lichess {k}: {v}", file=sys.stderr)

    json.dump(out, open(args.out, "w"), indent=1)
    print(f"wrote {args.out}", file=sys.stderr)

    if args.tcl:
        f = fits["k5"]
        rec = out["estimators"]["k5"]
        print("# ── the fit (replace this block on a re-fit; nothing else) ──")
        print(f"# alpha {f['alpha']} intercept {f['intercept']:.2f}")
        for k in f["weights"]:
            print(f"# {k:14s} {f['weights'][k]:+9.4f}  mean {f['stats'][k]['mean']:.6f} sd {f['stats'][k]['sd']:.6f}")
        print("# Tcl data rows:")
        print("    variable WEIGHTS {")
        for k in f["weights"]:
            print(f"        {{{k} {f['weights'][k]:.8f} {f['stats'][k]['mean']:.8f} {f['stats'][k]['sd']:.8f}}}")
        print("    }")
        print(f"    variable INTERCEPT {f['intercept']:.6f}")
        print(f"    variable INTERVAL {{{rec['medianAbs']:.0f} {rec['p90Abs']:.0f}}}")


if __name__ == "__main__":
    main()
