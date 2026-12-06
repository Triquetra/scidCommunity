#!/usr/bin/env python3
"""Which statistic separates the review's seven bands, and does a per-rung
table beat the shipped curve?

    python3 band_study.py --evals data/evals-ladder.jsonl \
        --corpus data/corpus-ladder.json --features data/features-ladder.json \
        --out data/band-study-150ms.json

The card's question is not "which single number has the lowest average error"
but "does anything measured here order the seven level bands the review names".
So every candidate statistic is reported three ways:

  * its median in each band, with a player-clustered bootstrap 95% CI. n is
    player-games, not games: each game contributes both sides. A band with n=0
    is a finding about the database, not a gap to interpolate over.
  * a Spearman trend inside 1200-2200, the range where the owner's own games
    live and where the previous study found ESL per move flat (r = -0.08).
  * its held-out value: player-disjoint 5-fold, repeated, isotonic on the
    training folds only, scored on the held-out rows. This is the number that
    says whether the statistic predicts a rating at all.

Candidates are computed per player-game from the per-ply evaluation series the
150 ms pass already produced (one evaluation per position, both sides read off
the same series), plus the SAN move list for the moves-only group. Nothing here
needs another engine call; `--evals` is the only measurement this reads.

Clock is the one candidate group that is *not* computable: caissabase PGNs carry
no `%clk`, so coverage is reported as 0/360 and nothing is imputed.

The shipped artefact, if anything ships, is a per-rung lookup: seven rows, one
mean composite per band, plus the measured range. The composite is a ridge
score fitted on training folds only; the lookup maps that score to the bands'
own median ratings. Both are re-fitted inside every fold, so the held-out MAE
and the held-out band medians never see the row they score.
"""
import argparse
import json
import math
import statistics
import sys

import numpy as np

from fit_calibration import (LADDER, estimate_elo, grouped_folds, ladder_band,
                             pava, predict)

BANDS = LADDER
K = 5
BOOT = 1000
BIG = 0.05           # "opening knowledge": first loss of >= 5 win% of the game
PHASE_EDGES = (10, 30)   # own moves 1-10 opening, 11-30 middlegame, 31+ endgame


# ── per-player-game candidates from one evaluation series ──────────────────
def win_percent(cp):
    """Exactly ::accuracy::winPercent."""
    return 50.0 + 50.0 * (2.0 / (1.0 + math.exp(-0.00368208 * cp)) - 1.0)


def is_pawn_move(san):
    return bool(san) and san[0] in "abcdefgh"


def is_piece_move(san):
    return bool(san) and san[0] in "NBRQ"


def series_for(cps, sans, side):
    """Per own-move loss in expected-score points, plus the moves themselves.

    cps[i] is the evaluation after i plies, from White's point of view; the
    side to move at ply i is White when i is odd. The mover's expectation
    before the move is the evaluation of the position they inherited, so a
    drop from their own point of view is the expected score they gave away.
    """
    own = []
    for i in range(1, len(cps)):
        mover = "white" if i % 2 == 1 else "black"
        if mover != side:
            continue
        eb = win_percent(cps[i - 1]) / 100.0
        ea = win_percent(cps[i]) / 100.0
        if side == "white":
            gap = max(0.0, eb - ea)
            cp_loss = max(0, min(300, cps[i - 1] - cps[i]))
            after = ea
        else:
            gap = max(0.0, ea - eb)
            cp_loss = max(0, min(300, cps[i] - cps[i - 1]))
            after = ea
        own.append({"n": len(own) + 1, "ply": i, "san": sans[i - 1] if i - 1 < len(sans) else "",
                    "gap": gap, "cp": cp_loss, "after": after})
    return own


def candidates_for(own, score):
    """The candidate statistics for one player-game.

    Lower is worse for every loss-based candidate; `accuracy` and `conversion`
    rise with better play (the trend test fixes the direction empirically, so
    the table never relies on this comment).
    """
    n = len(own)
    gaps = np.array([m["gap"] for m in own], dtype=float)
    cps = np.array([m["cp"] for m in own], dtype=float)

    def phase(lo, hi):
        xs = [m["gap"] for m in own if lo <= m["n"] <= hi]
        return float(np.mean(xs)) if xs else float("nan")

    def rate(th):
        return float(np.mean(gaps >= th)) if n else float("nan")

    def window(k, fn):
        if n < k:
            return float("nan")
        return float(fn([gaps[i:i + k].sum() for i in range(n - k + 1)]))

    first_big = next((m["n"] for m in own if m["gap"] >= BIG), n + 1)
    castle = next((m["n"] for m in own if m["san"].startswith("O-O")), n + 1)
    after15 = [m for m in own if m["n"] > 15]

    cap = sum(1 for m in own if "x" in m["san"])
    chk = sum(1 for m in own if "+" in m["san"] or "#" in m["san"])
    quiet = sum(1 for m in own if "x" not in m["san"] and "+" not in m["san"]
                and "#" not in m["san"] and not m["san"].startswith("O-O"))
    pawn = sum(1 for m in own if is_pawn_move(m["san"]))

    conv = score - float(np.mean([m["after"] for m in own])) if n else float("nan")

    out = {
        # baseline rows: the three the previous study compared
        "eslPerMove": float(gaps.mean()),
        "acpl": float(cps.mean()),
        "eslSd": float(gaps.std(ddof=1)) if n > 1 else float("nan"),
        "eslP90": float(np.percentile(gaps, 90)),
        "eslP99": float(np.percentile(gaps, 99)),
        "eslMax": float(gaps.max()),
        "collapse5": window(5, max),
        "rate100": rate(0.10),
        "rate200": rate(0.20),
        "rate500": rate(0.50),
        "openingEsl": phase(1, PHASE_EDGES[0]),
        "middleEsl": phase(PHASE_EDGES[0] + 1, PHASE_EDGES[1]),
        "endgameEsl": phase(PHASE_EDGES[1] + 1, 10 ** 6),
        "conversion": conv,
        "firstBig": float(first_big),
        "openingShare": (float(gaps[:PHASE_EDGES[0]].sum() / gaps.sum())
                         if gaps.sum() > 0 else float("nan")),
        # moves-only: no evaluation needed
        "captureRate": cap / n if n else float("nan"),
        "checkRate": chk / n if n else float("nan"),
        "quietRate": quiet / n if n else float("nan"),
        "castlePly": float(castle),
        "pawnRate": pawn / n if n else float("nan"),
        "pieceRate15": (sum(1 for m in after15 if is_piece_move(m["san"])) / len(after15)
                        if after15 else float("nan")),
    }
    return out


# Adjacent 400-Elo windows, as the card asks: P(game from the higher band looks
# stronger) is a coin flip at 0.50 and has to reach about 0.65 before a finer
# rung is worth anything. The expert band is pooled with master here because the
# ladder's 200-point expert stratum is too narrow to be a "400-Elo band".
PAIRS = [("800\u20131199", 800, 1199, "1200\u20131599", 1200, 1599),
         ("1200\u20131599", 1200, 1599, "1600\u20131999", 1600, 1999),
         ("1600\u20131999", 1600, 1999, "2000\u20132399", 2000, 2399),
         ("2000\u20132399", 2000, 2399, "2400+", 2400, 4000)]

CANDIDATES = [
    ("eslPerMove", "ESL per move", "loss"),
    ("acpl", "ACPL", "loss"),
    ("accuracy", "Lichess accuracy", "gain"),
    ("eslSd", "dispersion: sd of per-move loss", "loss"),
    ("eslP90", "dispersion: p90 per-move loss", "loss"),
    ("eslP99", "dispersion: p99 per-move loss", "loss"),
    ("eslMax", "dispersion: max per-move loss", "loss"),
    ("collapse5", "worst 5-move collapse", "loss"),
    ("rate100", "rate of >=0.10 losses", "loss"),
    ("rate200", "rate of >=0.20 losses", "loss"),
    ("rate500", "rate of >=0.50 losses", "loss"),
    ("openingEsl", "opening loss (own moves 1\u201310)", "loss"),
    ("middleEsl", "middlegame loss (11\u201330)", "loss"),
    ("endgameEsl", "endgame loss (31+)", "loss"),
    ("conversion", "conversion: score \u2212 mean expectation", "gain"),
    ("firstBig", "own move of first >=0.05 loss", "gain"),
    ("openingShare", "opening share of total loss", "loss"),
    ("captureRate", "moves-only: capture rate", "none"),
    ("checkRate", "moves-only: check rate", "none"),
    ("quietRate", "moves-only: quiet-move rate", "none"),
    ("castlePly", "moves-only: castling move", "none"),
    ("pawnRate", "moves-only: pawn-move rate", "none"),
    ("pieceRate15", "moves-only: piece moves after 15", "none"),
]


# ── statistics ─────────────────────────────────────────────────────────────
def spearman(x, y):
    x = np.asarray(x, dtype=float)
    y = np.asarray(y, dtype=float)
    if len(x) < 3:
        return None

    def avg_ranks(v):
        order = np.argsort(v, kind="stable")
        ranks = np.empty(len(v), dtype=float)
        sv = np.asarray(v)[order]
        i = 0
        while i < len(v):
            j = i
            while j + 1 < len(v) and sv[j + 1] == sv[i]:
                j += 1
            ranks[order[i:j + 1]] = (i + j) / 2.0 + 1.0
            i = j + 1
        return ranks

    rx, ry = avg_ranks(x), avg_ranks(y)
    rx -= rx.mean()
    ry -= ry.mean()
    den = math.sqrt(float((rx * rx).sum()) * float((ry * ry).sum()))
    return float((rx * ry).sum() / den) if den else None


def spearman_p(x, y, rho, trials=500, seed=7):
    """Permutation p-value: how often a random re-pairing is at least as strong."""
    if rho is None:
        return None
    rng = np.random.default_rng(seed)
    yy = np.asarray(y, dtype=float)
    hits = 0
    for _ in range(trials):
        rng.shuffle(yy)
        r = spearman(x, yy)
        if r is not None and abs(r) >= abs(rho):
            hits += 1
    return (hits + 1) / (trials + 1)


def cluster_ci(rows, key, reps=BOOT, seed=11):
    """Bootstrap 95% CI of the median, resampling players inside the band."""
    vals = [(r[key], r["player"]) for r in rows if r[key] == r[key]]  # drop NaN
    if not vals:
        return None, None, None
    by_player = {}
    for v, p in vals:
        by_player.setdefault(p, []).append(v)
    players = list(by_player)
    rng = np.random.default_rng(seed)
    meds = []
    for _ in range(reps):
        pick = rng.integers(0, len(players), len(players))
        pool = [x for i in pick for x in by_player[players[i]]]
        meds.append(np.median(pool))
    return (float(np.median([v for v, _ in vals])),
            float(np.percentile(meds, 2.5)), float(np.percentile(meds, 97.5)))


def auc(stronger_a, weaker_b):
    """P(a looks at least as strong as b) + half the ties, with a from the
    higher band. 0.50 is a coin flip; 1.0 is perfect separation."""
    a = np.asarray(stronger_a, dtype=float)
    b = np.asarray(weaker_b, dtype=float)
    a = a[np.isfinite(a)]
    b = b[np.isfinite(b)]
    if not len(a) or not len(b):
        return None
    diff = a[:, None] - b[None, :]
    return float((diff > 0).mean() + 0.5 * (diff == 0).mean())


def auc_pair(rows, lo, hi, up_lo, up_hi, key, kind, reps=BOOT, seed=13):
    """Cluster bootstrap of the adjacent-band AUC, resampling players in each
    band independently (a player is not in both bands by construction)."""
    def side(a, b):
        sub = [r for r in rows if a <= r["elo"] <= b and r[key] == r[key]]
        by = {}
        for r in sub:
            by.setdefault(r["player"], []).append(r[key])
        return by

    lo_by, hi_by = side(lo, hi), side(up_lo, up_hi)
    if not lo_by or not hi_by:
        return None
    lo_vals = [v for vs in lo_by.values() for v in vs]
    hi_vals = [v for vs in hi_by.values() for v in vs]
    lo_players, hi_players = list(lo_by), list(hi_by)
    # orientation: for a loss statistic the higher band should have the smaller
    # value, so the AUC is computed on negated values; for a gain statistic on
    # the values themselves. Ties are half credit either way.
    sign = -1.0 if kind == "loss" else 1.0
    point = auc([sign * v for v in hi_vals], [sign * v for v in lo_vals])
    rng = np.random.default_rng(seed)
    boots = []
    for _ in range(reps):
        hl = [v for i in rng.integers(0, len(hi_players), len(hi_players))
              for v in hi_by[hi_players[i]]]
        ll = [v for i in rng.integers(0, len(lo_players), len(lo_players))
              for v in lo_by[lo_players[i]]]
        boots.append(auc([sign * v for v in hl], [sign * v for v in ll]))
    return {"auc": point, "nLow": len(lo_vals), "nHigh": len(hi_vals),
            "ci": [float(np.percentile(boots, 2.5)),
                   float(np.percentile(boots, 97.5))]}


def calibration(est, act):
    """Per predicted rung: median(predicted - actual). Also the achieved error."""
    est = np.asarray(est, dtype=float)
    act = np.asarray(act, dtype=float)
    err = est - act
    out = {"n": len(err),
           "bias": float(np.median(err)),
           "medianAbs": float(np.median(np.abs(err))),
           "p90Abs": float(np.percentile(np.abs(err), 90)),
           "byPredicted": [], "byActual": []}
    for name, lo, hi in BANDS:
        m = (est >= lo) & (est <= hi)
        if m.any():
            out["byPredicted"].append({"band": name, "n": int(m.sum()),
                                       "median": float(np.median(err[m]))})
        m = (act >= lo) & (act <= hi)
        if m.any():
            out["byActual"].append({"band": name, "n": int(m.sum()),
                                    "median": float(np.median(err[m]))})
    return out


def heldout_univariate(rows, key, reps=5):
    """Player-disjoint held-out MAE of one candidate, direction from train."""
    per = []
    for i in range(reps):
        rng = np.random.default_rng(3000 + i)
        folds = grouped_folds(rows, rng)
        errs = []
        for f in range(len(folds)):
            test = folds[f]
            train = [r for j, fold in enumerate(folds) if j != f for r in fold]
            tr = [r for r in train if r[key] == r[key]]
            te = [r for r in test if r[key] == r[key]]
            if len(tr) < 10 or not te:
                continue
            rho = spearman([r[key] for r in tr], [r["elo"] for r in tr])
            inc = (rho or 0) > 0
            errs.extend(np.abs(
                predict(*pava([r[key] for r in tr], [r["elo"] for r in tr],
                              increasing=inc), [r[key] for r in te])
                - np.array([r["elo"] for r in te])))
        if errs:
            per.append(float(np.mean(errs)))
    return (statistics.mean(per), statistics.pstdev(per)) if per else (None, None)


# ── the composite and the per-rung lookup ──────────────────────────────────
def standardise(train, test, keys):
    """Z-score on training rows; the test rows see the training mean/sd."""
    ztr, zte = {}, {}
    for k in keys:
        tr = np.array([r[k] for r in train], dtype=float)
        good = np.isfinite(tr)
        mu, sd = float(tr[good].mean()), float(tr[good].std()) or 1.0
        ztr[k] = (tr - mu) / sd
        te = np.array([r[k] for r in test], dtype=float)
        zte[k] = (te - mu) / sd
    return ztr, zte


def ridge_weights(X, y, alpha):
    X = np.column_stack([np.ones(len(X)), X])
    pen = np.eye(X.shape[1]) * alpha
    pen[0, 0] = 0.0
    return np.linalg.solve(X.T @ X + pen, X.T @ y)


def composite_fit(train, test, keys, alpha):
    ztr, zte = standardise(train, test, keys)
    X = np.column_stack([np.nan_to_num(ztr[k]) for k in keys])
    Xt = np.column_stack([np.nan_to_num(zte[k]) for k in keys])
    w = ridge_weights(X, np.array([r["elo"] for r in train], dtype=float), alpha)
    return X @ w[1:] + w[0], Xt @ w[1:] + w[0], w


def rung_lookup(train_scores, train_elo, test_scores):
    """One mean composite per populated band -> that band's mean rating.

    Rows are the bands the corpus actually sampled, ordered by the ladder. A
    prediction interpolates linearly between rows and clamps at the ends, which
    is a statement about the measured range, not an extrapolation.
    """
    rows = []
    for name, lo, hi in BANDS:
        pairs = [(s, e) for s, e in zip(train_scores, train_elo) if lo <= e <= hi]
        if not pairs:
            continue
        rows.append((float(np.mean([s for s, _ in pairs])),
                     float(np.mean([e for _, e in pairs])), name, len(pairs)))
    rows.sort()
    xs = np.array([r[0] for r in rows], dtype=float)
    ys = np.array([r[1] for r in rows], dtype=float)
    out = [float(np.interp(s, xs, ys)) for s in test_scores]
    return out, [{"band": n, "composite": x, "rating": y, "n": cnt}
                 for x, y, n, cnt in rows]


def evaluate_composite(rows, keys, reps):
    """Fit a composite and the per-rung lookup inside player-disjoint folds.

    Every repeat re-draws the split; inside a fold the ridge penalty is chosen
    on inner folds of the training rows, the composite is fitted on training
    rows only, and the lookup maps that composite to the *training* bands' mean
    ratings. The test rows contribute nothing but their prediction, which is
    what makes the band medians held out.
    """
    pooled = {"rung": {"est": [], "act": [], "band": []},
              "curve": {"est": [], "act": [], "band": []},
              "constant": {"est": [], "act": [], "band": []}}
    alphas, rung_rows = [], []
    for i in range(reps):
        rng = np.random.default_rng(4000 + i)
        folds = grouped_folds(rows, rng)
        for f in range(len(folds)):
            test = folds[f]
            train = [r for j, fold in enumerate(folds) if j != f for r in fold]
            if not test or not train:
                continue
            best = (float("inf"), 2.0)
            for alpha in (0.5, 2.0, 8.0, 32.0):
                errs = []
                for j in range(3):
                    irng = np.random.default_rng(900 + i * 10 + j)
                    ifolds = grouped_folds(train, irng, k=3)
                    itest = ifolds[j]
                    itrain = [r for m, fold in enumerate(ifolds) if m != j
                              for r in fold]
                    _, p, _ = composite_fit(itrain, itest, keys, alpha)
                    errs.extend(np.abs(p - np.array([r["elo"] for r in itest])))
                mae = float(np.mean(errs)) if errs else float("inf")
                if mae < best[0]:
                    best = (mae, alpha)
            alpha = best[1]
            alphas.append(alpha)
            tr_s, te_s, _ = composite_fit(train, test, keys, alpha)
            pred, rung_rows = rung_lookup(tr_s, [r["elo"] for r in train], te_s)
            pooled["rung"]["est"].extend(pred)
            pooled["rung"]["act"].extend(float(r["elo"]) for r in test)
            pooled["rung"]["band"].extend(r["band"] for r in test)
            pooled["curve"]["est"].extend(
                estimate_elo(r["accuracy"], r["acpl"]) for r in test)
            pooled["curve"]["act"].extend(float(r["elo"]) for r in test)
            pooled["curve"]["band"].extend(r["band"] for r in test)
            kmean = float(np.mean([r["elo"] for r in train]))
            pooled["constant"]["est"].extend([kmean] * len(test))
            pooled["constant"]["act"].extend(float(r["elo"]) for r in test)
            pooled["constant"]["band"].extend(r["band"] for r in test)

    band_rows = []
    for name, lo, hi in BANDS:
        row = {"band": name, "range": [lo, hi]}
        for k in ("rung", "curve"):
            vals = [v for v, b in zip(pooled[k]["est"], pooled[k]["band"]) if b == name]
            acts = [v for v, b in zip(pooled[k]["act"], pooled[k]["band"]) if b == name]
            row[k] = {"n": len(vals),
                      "median": float(np.median(vals)) if vals else None,
                      "actualMedian": float(np.median(acts)) if acts else None}
        band_rows.append(row)

    gaps, inversions = [], []
    prev, prev_name = None, None
    for row in band_rows:
        if not row["rung"]["n"]:
            continue
        if prev is not None:
            g = round(row["rung"]["median"] - prev, 1)
            gaps.append({"from": prev_name, "to": row["band"], "gap": g})
            if g < 100:
                inversions.append({"from": prev_name, "to": row["band"], "gap": g})
        prev, prev_name = row["rung"]["median"], row["band"]

    rung_mae = float(np.mean(np.abs(
        np.array(pooled["rung"]["est"]) - np.array(pooled["rung"]["act"]))))
    curve_mae = float(np.mean(np.abs(
        np.array(pooled["curve"]["est"]) - np.array(pooled["curve"]["act"]))))
    constant_mae = float(np.mean(np.abs(
        np.array(pooled["constant"]["est"]) - np.array(pooled["constant"]["act"]))))

    def pooled_rho(d, lo=0, hi=10 ** 6):
        xs = [e for e, a in zip(d["est"], d["act"]) if lo <= a <= hi]
        ys = [a for e, a in zip(d["est"], d["act"]) if lo <= a <= hi]
        return spearman(xs, ys)

    return {"keys": list(keys), "rungMae": rung_mae, "curveMae": curve_mae,
            "constantMae": constant_mae,
            "rungRho": pooled_rho(pooled["rung"]),
            "curveRho": pooled_rho(pooled["curve"]),
            "rungRho22": pooled_rho(pooled["rung"], 1200, 2200),
            "curveRho22": pooled_rho(pooled["curve"], 1200, 2200),
            "bandRows": band_rows, "gaps": gaps, "inversions": inversions,
            "minGap": min((g["gap"] for g in gaps), default=None),
            "bandMedians": [[b["band"], b["rung"]["median"]] for b in band_rows],
            "rungRows": rung_rows, "alphas": alphas,
            "emptyBands": [b["band"] for b in band_rows if not b["rung"]["n"]]}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--evals", default="data/evals-ladder.jsonl")
    ap.add_argument("--corpus", default="data/corpus-ladder.json")
    ap.add_argument("--features", default="data/features-ladder.json")
    ap.add_argument("--out", default="data/band-study-150ms.json")
    ap.add_argument("--label", default="150 ms")
    ap.add_argument("--ids", default="",
                    help="restrict to an explicit subsample of game ids")
    ap.add_argument("--reps", type=int, default=5)
    ap.add_argument("--topk", type=int, default=6)
    args = ap.parse_args()

    corpus = {g["id"]: g for g in json.load(open(args.corpus))["games"]}
    base = {(r["game"], r["side"]): r
            for r in json.load(open(args.features))["rows"]}
    wanted = None
    if args.ids:
        wanted = {int(x) for x in open(args.ids).read().split()}

    rows, clock = [], {"games": len(corpus), "with_clock": 0}
    for g in corpus.values():
        if "%clk" in g["pgn"]:
            clock["with_clock"] += 1
    for line in open(args.evals):
        e = json.loads(line)
        if "cps" not in e or e["id"] not in corpus:
            continue
        if wanted is not None and e["id"] not in wanted:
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
            cand["eslPerMove"] = b["eslPerMove"]   # identical definition
            cand["acpl"] = b["acpl"]
            row = {"game": e["id"], "side": side, "player": b["player"],
                   "elo": elo, "oppElo": opp, "score": score,
                   "band": ladder_band(elo), "moves": b["moves"],
                   "accuracy": b["accuracy"], "eco": md.get("eco", "")}
            row.update(cand)
            rows.append(row)
    if not rows:
        sys.exit("no rows: --ids matched nothing")

    # ECO spread is a property of the sampled games, not of a player-game, so it
    # is counted once per game. A per-player spread is not estimable here: the
    # corpus holds 1.08 games per player.
    keys = [k for k, _, _ in CANDIDATES]
    rows = [r for r in rows if r["band"]]
    used = {r["game"] for r in rows}
    eco = {}
    for name, lo, hi in BANDS:
        sub = [g for g in corpus.values()
               if g.get("band") == name and g["id"] in used]
        codes = [g["metadata"].get("eco", "") for g in sub]
        codes = [c for c in codes if c]
        fams = {}
        for c in codes:
            fams[c[:1]] = fams.get(c[:1], 0) + 1
        top = max(fams.items(), key=lambda kv: kv[1]) if fams else ("", 0)
        eco[name] = {"games": len(sub), "withEco": len(codes),
                     "distinct3": len(set(codes)), "families": fams,
                     "topFamily": top[0],
                     "topShare": (top[1] / len(codes)) if codes else None}

    # ── per-band n and CI, before any fit ─────────────────────────────────
    bands = []
    for name, lo, hi in BANDS:
        sub = [r for r in rows if r["band"] == name]
        rec = {"band": name, "range": [lo, hi], "n": len(sub),
               "games": len({r["game"] for r in sub})}
        for k in ("eslPerMove", "acpl", "accuracy"):
            med, lo95, hi95 = cluster_ci(sub, k)
            rec[k] = {"median": med, "ci": [lo95, hi95]} if med is not None else None
        elos = [r["elo"] for r in sub]
        rec["eloMedian"] = float(np.median(elos)) if elos else None
        bands.append(rec)

    # ── candidate table ──────────────────────────────────────────────────
    sub22 = [r for r in rows if 1200 <= r["elo"] <= 2200]
    table = []
    for k, label, kind in CANDIDATES:
        rec = {"key": k, "label": label, "group": kind,
               "perBand": [], "nTrend": len(sub22)}
        for name, lo, hi in BANDS:
            sub = [r for r in rows if r["band"] == name]
            med, lo95, hi95 = cluster_ci(sub, k)
            rec["perBand"].append({"band": name, "n": len(sub),
                                   "median": med, "ci": [lo95, hi95]})
        xs = [r[k] for r in sub22 if r[k] == r[k]]
        ys = [r["elo"] for r in sub22 if r[k] == r[k]]
        rho = spearman(xs, ys)
        rec["spearman1200_2200"] = rho
        rec["spearmanP"] = spearman_p(xs, ys, rho)
        mae, sd = heldout_univariate(rows, k)
        rec["heldoutMae"] = mae
        rec["heldoutSd"] = sd
        table.append(rec)
    ranked = sorted([t for t in table if t["heldoutMae"] is not None],
                    key=lambda t: t["heldoutMae"])
    top = [t["key"] for t in ranked[:args.topk]]

    # ── adjacent-band separation (§7) ────────────────────────────────────
    # P(a game from the higher band looks stronger), 0.50 = coin flip, 0.65 is
    # the bar the card sets before finer rungs are worth anything. 200 cluster
    # bootstrap resamples is enough for a ±0.04 interval at n = 120 per side,
    # and keeps the whole table to seconds.
    pairs = {}
    for k, label, kind in CANDIDATES:
        recs = []
        for lo_name, lo, hi, hi_name, up_lo, up_hi in PAIRS:
            r = auc_pair(rows, lo, hi, up_lo, up_hi, k, kind, reps=200)
            recs.append(dict(lo=lo_name, hi=hi_name, **(r or {"auc": None, "ci": None,
                                                              "nLow": 0, "nHigh": 0})))
        pairs[k] = recs
    print("\nadjacent-band separation (AUC; 0.50 = coin flip, 0.65 = the bar)")
    print("statistic            " + "  ".join(f"{lo}v{hi}" for lo, _, _, hi, _, _ in PAIRS))
    for k, label, _ in CANDIDATES:
        cells = []
        for rec in pairs[k]:
            cells.append(f"{rec['auc']:.2f}[{rec['ci'][0]:.2f},{rec['ci'][1]:.2f}]"
                         if rec["auc"] is not None else "   n/a   ")
        print(f"{k:20s} " + " ".join(cells))

    # ── held-out folds: composite + per-rung lookup ──────────────────────
    sweep = []
    for k in (1, 2, 3, 4, 6, 8):
        keys_k = [t["key"] for t in ranked[:min(k, len(ranked))]]
        sweep.append(dict(evaluate_composite(rows, keys_k, args.reps), nKeys=len(keys_k)))
    # The composite is chosen by held-out MAE on these folds; the selection is
    # therefore mildly optimistic, and the report says so.
    chosen = min(sweep, key=lambda s: s["rungMae"])
    top = chosen["keys"]

    band_rows = chosen["bandRows"]
    gaps = chosen["gaps"]
    rung_mae = chosen["rungMae"]
    curve_mae = chosen["curveMae"]
    mono = (not chosen["inversions"]) and bool(gaps)

    # The table the study would ship is fitted on every row, at the penalty the
    # folds chose; its held-out performance is the number above, which never saw
    # the row it scored.
    final_alpha = statistics.median(chosen["alphas"])
    all_s, _, w_all = composite_fit(rows, rows, top, final_alpha)
    _, rung_rows = rung_lookup(all_s, [r["elo"] for r in rows], [])

    study = {
        "label": args.label, "rows": len(rows),
        "games": len({r["game"] for r in rows}),
        "players": len({r["player"] for r in rows}),
        "meanElo": statistics.mean(r["elo"] for r in rows),
        "eloSd": statistics.pstdev(r["elo"] for r in rows),
        "eloRange": [min(r["elo"] for r in rows), max(r["elo"] for r in rows)],
        "idsFile": args.ids or None,
        "clock": clock,
        "eco": eco,
        "bands": bands,
        "candidates": table,
        "pairs": pairs,
        "topKeys": top,
        "compositeSweep": [{kk: v for kk, v in s.items()
                            if kk not in ("bandRows", "rungRows", "gaps", "pooled")}
                           for s in sweep],
        "rungAlpha": {"median": statistics.median(chosen["alphas"]),
                      "values": sorted(set(chosen["alphas"]))},
        "rungRows": rung_rows,
        "rungWeights": {k: float(w) for k, w in zip(top, w_all[1:])},
        "rungAlphaFinal": final_alpha,
        "heldout": {"rungMae": rung_mae, "curveMae": curve_mae,
                    "constantMae": chosen["constantMae"],
                    "rungRho": chosen["rungRho"], "curveRho": chosen["curveRho"],
                    "rungRho22": chosen["rungRho22"],
                    "curveRho22": chosen["curveRho22"],
                    "repeats": args.reps},
        "bandPredictions": band_rows,
        "criterion": {"a": {"pass": rung_mae <= curve_mae,
                            "rungMae": round(rung_mae, 1),
                            "curveMae": round(curve_mae, 1)},
                      "b": {"pass": bool(mono),
                            "minGap": 100, "gaps": gaps,
                            "emptyBands": [b["band"] for b in band_rows
                                           if not b["rung"]["n"]]}},
    }
    study["criterion"]["ship"] = bool(study["criterion"]["a"]["pass"]
                                      and study["criterion"]["b"]["pass"])
    with open(args.out, "w") as fh:
        json.dump(study, fh, indent=1)

    print(f"{study['rows']} player-games, {study['games']} games, "
          f"{study['players']} players; clock coverage "
          f"{clock['with_clock']}/{clock['games']}")
    print("candidates by held-out MAE:")
    for t in ranked:
        print(f"  {t['key']:14s} {t['heldoutMae']:7.1f}  rho={t['spearman1200_2200']:+.3f} "
              f"(p={t['spearmanP']:.3f}, n={t['nTrend']})")
    print("composite sweep (keys -> rung MAE):")
    for s in sweep:
        print(f"  k={s['nKeys']} ({', '.join(s['keys'])}): rungMAE={s['rungMae']:.1f} "
              f"minGap={s['minGap']:.0f}")
    print("chosen:", ", ".join(top))
    print(f"rung MAE {rung_mae:.1f} vs curve {curve_mae:.1f}; ship "
          f"{study['criterion']['ship']}")
    print("band medians (rung/curve):")
    for row in band_rows:
        print(f"  {row['band']:12s} n={row['rung']['n']:4d} "
              f"rung={row['rung']['median']} curve={row['curve']['median']} "
              f"actual={row['rung']['actualMedian']}")
    print("gaps:", json.dumps(gaps))


if __name__ == "__main__":
    main()
