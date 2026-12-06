#!/usr/bin/env python3
"""What the review's curve says about real beginner play, measured on Lichess.

caissabase has no rated game with both players under 800, so the bottom of
`::reviewreport::eloFromAcpl` has never been checked against real play. This
reads the Lichess corpus (`lichess_corpus.py`), its 150 ms eval pass and its
features, and reports:

  * the beginner band's medians with a player-clustered 95% CI, for the same
    candidates `band_study.py` uses, beside the seam slice (Lichess 1200-1599)
    and caissabase's own 1200-1599 band -- the seam is what decides whether the
    two rating scales may be compared at all;
  * what `estimateElo` predicts for those games against their Lichess rating:
    the median over-claim, the achieved error, and which rungs, if any, are
    reachable at the bottom of the ladder;
  * the measured points a reshape of the curve's bottom segments would have to
    pass through. Nothing here changes the shipped curve.

    python3 lichess_beginner.py --lichness-corpus data/corpus-lichess.json \\
        --evals data/evals-lichess.jsonl --features data/features-lichess.json \\
        --caissabase-corpus data/corpus-ladder.json \\
        --caissabase-evals data/evals-ladder.jsonl \\
        --caissabase-features data/features-ladder.json \\
        --out data/lichess-beginner.json
"""
import argparse
import json
import statistics
import sys

import numpy as np

from band_study import candidates_for, cluster_ci, ladder_band, series_for
from fit_calibration import estimate_elo

KEYS = ["eslPerMove", "acpl", "accuracy", "openingEsl", "firstBig",
        "middleEsl", "endgameEsl", "eslSd", "rate100", "pieceRate15"]
BOOT = 1000


def score_of(result, side):
    if result == "1-0":
        return 1.0 if side == "white" else 0.0
    if result == "0-1":
        return 1.0 if side == "black" else 0.0
    return 0.5


def load_rows(corpus_path, evals_path, features_path, band_of):
    corpus = {g["id"]: g for g in json.load(open(corpus_path))["games"]}
    base = {(r["game"], r["side"]): r
            for r in json.load(open(features_path))["rows"]}
    rows = []
    for line in open(evals_path):
        e = json.loads(line)
        if "cps" not in e or e["id"] not in corpus:
            continue
        md = corpus[e["id"]]["metadata"]
        for side, elo, opp in (("white", md["welo"], md["belo"]),
                               ("black", md["belo"], md["welo"])):
            b = base.get((e["id"], side))
            if b is None or b["moves"] < 20:
                continue
            own = series_for(e["cps"], e["sans"], side)
            if not own:
                continue
            cand = candidates_for(own, score_of(md["result"], side))
            cand["eslPerMove"] = b["eslPerMove"]
            cand["acpl"] = b["acpl"]
            rows.append({"game": e["id"], "side": side, "player": b["player"],
                         "elo": elo, "oppElo": opp,
                         "band": band_of(e["id"], elo, md),
                         "moves": b["moves"], "accuracy": b["accuracy"],
                         "eco": md.get("eco", ""), "source": corpus_path,
                         "tc": md.get("timecontrol", ""), **cand})
    return rows, corpus


def band_stats(rows, band, keys):
    sub = [r for r in rows if r["band"] == band]
    out = {"n": len(sub), "players": len({r["player"] for r in sub}),
           "medianRating": statistics.median([r["elo"] for r in sub]) if sub else None,
           "stats": {}}
    for k in keys:
        med, lo, hi = cluster_ci(sub, k)
        out["stats"][k] = {"median": med, "lo": lo, "hi": hi}
    return out


def curve_reading(rows, band):
    sub = [r for r in rows if r["band"] == band]
    if not sub:
        return {"n": 0}
    pred = [estimate_elo(r["accuracy"], r["acpl"]) for r in sub]
    act = [r["elo"] for r in sub]
    err = [p - a for p, a in zip(pred, act)]
    rungs = {}
    for p in pred:
        rungs[ladder_band(p)] = rungs.get(ladder_band(p), 0) + 1
    return {"n": len(sub),
            "medianActual": float(np.median(act)),
            "medianPredicted": float(np.median(pred)),
            "overClaim": float(np.median(err)),
            "medianAbsError": float(np.median(np.abs(err))),
            "p90AbsError": float(np.percentile(np.abs(err), 90)),
            "shareUnder800": float(np.mean([p < 800 for p in pred])),
            "shareImprover": float(np.mean([800 <= p < 1200 for p in pred])),
            "shareClubOrAbove": float(np.mean([p >= 1200 for p in pred])),
            "rungs": rungs,
            "examples": [{"acpl": r["acpl"], "accuracy": r["accuracy"],
                          "actual": r["elo"],
                          "predicted": estimate_elo(r["accuracy"], r["acpl"])}
                         for r in sorted(sub, key=lambda r: r["acpl"])[:5]]}


def diff_ci(a_rows, b_rows, key, reps=BOOT, seed=17):
    """Player-clustered bootstrap of median(a) - median(b)."""
    def by(rows):
        d = {}
        for r in rows:
            if r[key] == r[key]:
                d.setdefault(r["player"], []).append(r[key])
        return d
    da, db = by(a_rows), by(b_rows)
    if not da or not db:
        return None
    pa, pb = list(da), list(db)
    rng = np.random.default_rng(seed)
    diffs = []
    for _ in range(reps):
        ia = rng.integers(0, len(pa), len(pa))
        ib = rng.integers(0, len(pb), len(pb))
        ma = np.median([x for i in ia for x in da[pa[i]]])
        mb = np.median([x for i in ib for x in db[pb[i]]])
        diffs.append(ma - mb)
    return {"medianA": float(np.median([v for vs in da.values() for v in vs])),
            "medianB": float(np.median([v for vs in db.values() for v in vs])),
            "diff": float(np.median([v for vs in da.values() for v in vs])
                          - np.median([v for vs in db.values() for v in vs])),
            "lo": float(np.percentile(diffs, 2.5)),
            "hi": float(np.percentile(diffs, 97.5))}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--lichess-corpus", default="data/corpus-lichess.json")
    ap.add_argument("--evals", default="data/evals-lichess.jsonl")
    ap.add_argument("--features", default="data/features-lichess.json")
    ap.add_argument("--caissabase-corpus", default="data/corpus-ladder.json")
    ap.add_argument("--caissabase-evals", default="data/evals-ladder.jsonl")
    ap.add_argument("--caissabase-features", default="data/features-ladder.json")
    ap.add_argument("--out", default="data/lichess-beginner.json")
    args = ap.parse_args()

    lic_band = {}
    lic_corpus = json.load(open(args.lichess_corpus))
    for g in lic_corpus["games"]:
        lic_band[g["id"]] = g["band"]

    def lic_band_of(gid, elo, md):
        return lic_band.get(gid, "")

    def cai_band_of(gid, elo, md):
        return ladder_band(elo)

    lic, _ = load_rows(args.lichess_corpus, args.evals, args.features, lic_band_of)
    cai, _ = load_rows(args.caissabase_corpus, args.caissabase_evals,
                       args.caissabase_features, cai_band_of)
    cai_club = [r for r in cai if r["band"] == "club"]

    out = {"source": lic_corpus.get("source"), "month": lic_corpus.get("month"),
           "corpusStats": lic_corpus.get("stats"),
           "bands": {}, "curve": {}, "seam": {}, "reshaping": {}}
    for band in ("beginner", "seam"):
        out["bands"][band] = band_stats(lic, band, KEYS)
        out["curve"][band] = curve_reading(lic, band)
    out["bands"]["caissabaseClubN"] = band_stats(
        [dict(r, band="club") for r in cai_club], "club", KEYS)

    out["seam"] = {k: diff_ci([r for r in lic if r["band"] == "seam"],
                              cai_club, k) for k in KEYS}
    out["seam"]["curveOnCaissabaseClub"] = curve_reading(
        [dict(r, band="club") for r in cai_club], "club")

    # Time control is a confound the seam check has to name: caissabase is OTB
    # tournament play, the Lichess dump is mostly blitz. A rapid-only slice
    # (base >= 600 s) is the closest comparable, so both bands are reported
    # whole and rapid-only.
    def tc_base(tc):
        try:
            return int(tc.split("+")[0])
        except (ValueError, AttributeError):
            return None

    out["timeControl"] = {}
    for band in ("beginner", "seam"):
        sub = [r for r in lic if r["band"] == band]
        rapid = [r for r in sub if (tc_base(r["tc"]) or 0) >= 600]
        out["timeControl"][band] = {
            "rapid": {"stats": band_stats(rapid, band, KEYS),
                      "curve": curve_reading(rapid, band)},
            "blitz": {"stats": band_stats(
                [r for r in sub if (tc_base(r["tc"]) or 0) < 600], band, KEYS)},
        }

    # The measured points a reshape would have to pass through: for each band,
    # the median ACPL and accuracy, and the rating that band's median player
    # actually has. The current curve's reading at that ACPL is the gap.
    points = []
    for band, label in (("beginner", "beginner"), ("seam", "seam (1200\u20131599)")):
        sub = [r for r in lic if r["band"] == band]
        if not sub:
            continue
        acpl = statistics.median([r["acpl"] for r in sub])
        acc = statistics.median([r["accuracy"] for r in sub])
        rating = statistics.median([r["elo"] for r in sub])
        points.append({"label": label, "n": len(sub), "acpl": acpl,
                       "accuracy": acc, "actualRating": rating,
                       "curveAtAcpl": estimate_elo(acc, acpl),
                       "gap": estimate_elo(acc, acpl) - rating})
    out["reshaping"]["points"] = points
    out["reshaping"]["note"] = (
        "measured points only; the shipped curve is unchanged and no new "
        "segments are applied in this card")

    with open(args.out, "w") as f:
        json.dump(out, f, indent=1)

    def show(band):
        b = out["bands"][band]
        print(f"\n== {band}: n={b['n']} players={b['players']} "
              f"median rating {b['medianRating']}")
        for k in KEYS:
            s = b["stats"][k]
            if s["median"] is None:
                continue
            print(f"  {k:12s} {s['median']:.4f}  [{s['lo']:.4f}, {s['hi']:.4f}]")
        c = out["curve"][band]
        print(f"  curve: median actual {c['medianActual']:.0f}, predicted "
              f"{c['medianPredicted']:.0f}, over-claim {c['overClaim']:+.0f}, "
              f"|err| {c['medianAbsError']:.0f} (p90 {c['p90AbsError']:.0f})")
        print(f"  rungs: {c['rungs']}")

    show("beginner")
    show("seam")
    b = out["bands"]["caissabaseClubN"]
    print(f"\n== caissabase club (1200-1599): n={b['n']} "
          f"median rating {b['medianRating']}")
    for k in KEYS:
        s = b["stats"][k]
        if s["median"] is None:
            continue
        print(f"  {k:12s} {s['median']:.4f}  [{s['lo']:.4f}, {s['hi']:.4f}]")
    cc = out["seam"]["curveOnCaissabaseClub"]
    print(f"  curve: median actual {cc['medianActual']:.0f}, predicted "
          f"{cc['medianPredicted']:.0f}, over-claim {cc['overClaim']:+.0f}, "
          f"|err| {cc['medianAbsError']:.0f} (p90 {cc['p90AbsError']:.0f})")
    print("\n== rapid only (base >= 600 s)")
    for band in ("beginner", "seam"):
        t = out["timeControl"][band]
        r = t["rapid"]
        s = r["stats"]
        c = r["curve"]
        print(f"  {band}: n={s['n']} median rating {s['medianRating']}; "
              f"ESL/move {s['stats']['eslPerMove']['median']:.4f}, "
              f"ACPL {s['stats']['acpl']['median']:.1f}, "
              f"accuracy {s['stats']['accuracy']['median']:.1f}; "
              f"curve median {c['medianPredicted']:.0f} vs actual "
              f"{c['medianActual']:.0f} ({c['overClaim']:+.0f})")
    print("\n== seam: Lichess 1200-1599 minus caissabase 1200-1599")
    for k in KEYS:
        d = out["seam"][k]
        if d:
            print(f"  {k:12s} {d['medianA']:.4f} vs {d['medianB']:.4f}  "
                  f"diff {d['diff']:+.4f} [{d['lo']:+.4f}, {d['hi']:+.4f}]")
    print("\n== reshaping points")
    for p in out["reshaping"]["points"]:
        print(f"  {p['label']}: acpl {p['acpl']}, accuracy {p['accuracy']}, "
              f"actual {p['actualRating']}, curve {p['curveAtAcpl']} "
              f"(gap {p['gap']:+.0f})")
    print(f"\nwrote {args.out}")


if __name__ == "__main__":
    main()
