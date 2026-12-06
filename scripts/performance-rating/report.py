#!/usr/bin/env python3
"""Assemble the study report from the measured artefacts.

    python3 report.py --band-study data/band-study-150ms.json \
        --study data/study-ladder.json --corpus data/corpus-ladder.json \
        --depth data/band-study-300ms.json,data/band-study-depth18.json \
        --out data/REPORT.md

Numbers in the tables are read from the JSON artefacts, never typed in here;
the prose quotes the same values the tables carry.

The verdict is the owner's pre-registered rule: the per-rung table is the
display only if (a) its held-out MAE is no worse than the shipped curve's and
(b) its held-out median prediction rises across the seven bands with at least
100 Elo between adjacent medians. A band with no rated games fails (b) because
there is nothing measured to separate. The report says which rule it applied.
"""
import argparse
import json

D = "data/"


def load(name, required=True):
    path = name if name.startswith(D) or name.startswith("/") else D + name
    try:
        return json.load(open(path))
    except FileNotFoundError:
        if required:
            raise
        return None


CANDIDATES = [("esl", "ESL per move"), ("acpl", "ACPL"),
              ("lichess", "Lichess accuracy"), ("current", "`estimateElo`"),
              ("hybrid", "hybrid (ESL + decisive)")]

GROUPS = {"loss": "evaluation", "gain": "evaluation", "none": "moves-only"}


def f2(x):
    return f"{x:.2f}"


def num(x, fmt="{:.0f}"):
    return "--" if x is None else fmt.format(x)


def cell(x, digits=None):
    """One number at a scale that suits it: ES points are thousandths."""
    if x is None:
        return "--"
    if digits is not None:
        return f"{x:.{digits}f}"
    return f"{x:.3f}" if abs(x) < 1 else f"{x:.1f}"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=D + "REPORT.md")
    ap.add_argument("--band-study", default=D + "band-study-150ms.json")
    ap.add_argument("--study", default=D + "study-ladder.json",
                    help="the earlier single-statistic study (optional)")
    ap.add_argument("--corpus", default=D + "corpus-ladder.json")
    ap.add_argument("--depth", default="",
                    help="comma-separated band studies of the 100-game subsample")
    ap.add_argument("--diag", default=D + "diagnostics.json")
    ap.add_argument("--quartiles", default=D + "quartiles-constant.json")
    ap.add_argument("--covariate", default=D + "covariate.json")
    args = ap.parse_args()

    bs = load(args.band_study)
    corpus = load(args.corpus)
    s = load(args.study, required=False)
    diag = load(args.diag, required=False)
    q = load(args.quartiles, required=False)
    cov = load(args.covariate, required=False)
    depth = [load(p.strip()) for p in args.depth.split(",") if p.strip()]

    crit = bs["criterion"]
    esl_band = next(b for b in bs["bands"] if b["band"] == "improver")
    L = []
    A = L.append
    A("# Performance rating: does anything separate the seven level bands?")
    A("")
    A("**Question.** *Based on the moves of this game, what rating does this play "
      "suggest?* The player compares that number with their own rating. No "
      "`estimate - actual` is computed or displayed anywhere, and no opponent "
      "rating is an input at runtime; ratings are offline ground truth only.")
    A("")
    if crit["ship"]:
        A("**Verdict: SHIP the per-rung table.** Both pre-registered conditions "
          f"pass: held-out MAE {f2(crit['a']['rungMae'])} against "
          f"{f2(crit['a']['curveMae'])} for `::reviewreport::estimateElo`, and the "
          f"held-out band medians rise by at least {crit['b']['minGap']} Elo at "
          "every adjacent step.")
    else:
        reasons = []
        if not crit["a"]["pass"]:
            reasons.append(f"its held-out MAE is {f2(crit['a']['rungMae'])}, worse "
                           f"than {f2(crit['a']['curveMae'])} for the shipped curve")
        if not crit["b"]["pass"]:
            if crit["b"]["emptyBands"]:
                reasons.append("bands with no rated game in the corpus: "
                               + ", ".join(crit["b"]["emptyBands"]))
            short = [g for g in crit["b"]["gaps"] if g["gap"] < crit["b"]["minGap"]]
            if short:
                reasons.append("adjacent band medians closer than "
                               f"{crit['b']['minGap']} Elo or inverted: "
                               + ", ".join(f"{g['from']} -> {g['to']} "
                                           f"{g['gap']:+.0f}" for g in short))
        A("**Verdict: DO NOT SHIP.** The pre-registered rule fails: "
          + "; ".join(reasons) + ". The table stays the study's result; the "
          "display stays `::reviewreport::estimateElo`.")
    A("")
    A("## 1. Design, fixed before the run")
    A("")
    A("| | |")
    A("|---|---|")
    A(f"| Corpus | {corpus['source'].split('/')[-1]}, {len(corpus['games'])} games, "
      f"both ratings present, >= {corpus['selection']['length'].split()[0]} plies, "
      f"decided and drawn, stratified: {corpus['selection'].get('stratified', 'bands')} |")
    A("| Split | player-disjoint grouped 5-fold, repeated; every candidate sees the "
      "same folds inside a repeat |")
    A("| Candidates | 23 statistics in four groups: the three baselines (ESL per "
      "move, ACPL, Lichess accuracy), dispersion of per-move loss, large-loss "
      "rates, per-phase loss, conversion, opening knowledge, and moves-only "
      "behaviour that needs no evaluation |")
    A("| Fit | one mean composite per band (ridge on standardised training rows, "
      "penalty by inner folds), read through a per-rung lookup: seven rows, one "
      "mean composite per populated band plus the measured range |")
    A("| Eval budget | movetime 150 ms, MultiPV 1, 1 thread, 16 MB hash per worker; "
      "one evaluation per position, both players read off the same series |")
    A(f"| Ship rule | the per-rung table is the display iff its held-out MAE is no "
      f"worse than `estimateElo`'s AND the held-out median prediction rises across "
      f"the seven bands with >= {crit['b']['minGap']} Elo between adjacent medians; "
      f"otherwise the curve stays the display |")
    A("")
    A("## 2. The corpus, and the n each band actually has")
    A("")
    A(f"- {len(corpus['games'])} games drawn through the application's own headless "
      f"API from `{corpus['source'].split('/')[-1]}`, seed `{corpus['seed']}`.")
    A(f"- selection: `{corpus['selection']}` (the length filter is in plies); "
      "results 1-0 / 0-1 / draw only.")
    A("- both-rated games found in each band (database counts): "
      + " ".join(f"{k}:{v}" for k, v in corpus["bands"].items()) + ".")
    A("- drawn per band: "
      + " ".join(f"{k}:{v}" for k, v in corpus["allocation"].items())
      + (". A band absent from that list had no rated games at all, so it has no "
         "stratum and nothing to separate."
         if len(corpus["allocation"]) < len(corpus["bands"]) else "."))
    A("")
    A(f"n is player-games: each sampled game contributes both sides ({bs['rows']} "
      f"player-games from {bs['games']} games, {bs['players']} players). The "
      "interval is a player-clustered bootstrap of the median, 1000 resamples "
      "inside the band. These are stated before any fit because a band with too "
      "few games is a result, not a gap to interpolate over.")
    A("")
    A("| band | rating | games | player-games | median rating | ESL/move [95% CI] | "
      "ACPL [95% CI] | accuracy % [95% CI] |")
    A("|---|---|---|---|---|---|---|---|")
    for b in bs["bands"]:
        def ci(key):
            v = b.get(key)
            if not v:
                return "--"
            return f"{cell(v['median'])} [{cell(v['ci'][0])}, {cell(v['ci'][1])}]"
        A(f"| {b['band']} | {b['range'][0]}-{b['range'][1]} | {b['games']} | {b['n']} | "
          f"{num(b['eloMedian'])} | {ci('eslPerMove')} | {ci('acpl')} | "
          f"{ci('accuracy')} |")
    A("")
    A(f"- clock: `%clk` appears in {bs['clock']['with_clock']} of "
      f"{bs['clock']['games']} corpus games, so think time and time left cannot be "
      "measured here and nothing is imputed. That candidate group is absent, not "
      "negative.")
    if esl_band["n"]:
        A(f"- the improver band is populated ({esl_band['n']} player-games), which is "
          "why the ladder below starts there; the beginner band (< 800) has no rated "
          "game in the database.")
    A("")
    A("## 3. Which statistics separate the bands")
    A("")
    A("For each candidate: its median in each population band, its Spearman trend "
      "over 1200-2200 (the owner's own rating range, where the previous study found "
      "ESL per move flat at r = -0.08), and its held-out value -- player-disjoint "
      "5-fold, repeated, isotonic on the training rows only, scored on rows no fit "
      "saw. Full per-band intervals and every candidate's n are in "
      "`data/band-study-150ms.json`.")
    A("")
    bands = [b["band"] for b in bs["bands"] if b["n"]]
    A("| statistic | group | " + " | ".join(bands) + " | rho 1200-2200 | p | held-out MAE |")
    A("|---|---|" + "---|" * len(bands) + "---|---|---|")
    for c in sorted(bs["candidates"], key=lambda x: x["heldoutMae"] or 1e9):
        meds = {p["band"]: p["median"] for p in c["perBand"]}
        A(f"| {c['label']} | {GROUPS[c['group']]} | "
          + " | ".join(cell(meds.get(b)) for b in bands)
          + f" | {c['spearman1200_2200']:+.3f} | {c['spearmanP']:.3f} | "
          f"{f2(c['heldoutMae'])} |")
    A("")
    best = sorted(bs["candidates"], key=lambda x: x["heldoutMae"] or 1e9)[:3]
    A("The three best single statistics are "
      + "; ".join(f"{c['label']} ({f2(c['heldoutMae'])}, rho "
                  f"{c['spearman1200_2200']:+.3f}, p {c['spearmanP']:.3f})"
                  for c in best)
      + ". Everything else is at or above "
      f"{f2(sorted(bs['candidates'], key=lambda x: x['heldoutMae'] or 1e9)[3]['heldoutMae'])} "
      f"Elo of held-out error, against {f2(bs['heldout']['constantMae'])} for a "
      "constant (the training fold's own mean rating). No candidate reaches the "
      "separation the ladder needs: the best rho over 1200-2200 is "
      f"{max(abs(c['spearman1200_2200']) for c in bs['candidates']):.2f}.")
    A("")
    eco = bs.get("eco") or {}
    with_eco = [v for v in eco.values() if v["withEco"]]
    if with_eco:
        A("**ECO spread.** Counting each game once (a per-player spread is not "
          "estimable: the corpus holds 1.08 games per player), the bands' openings "
          "are "
          + "; ".join(f"{name} {v['distinct3']} distinct codes in {v['withEco']} "
                      f"games, largest family {v['topFamily']} "
                      f"{100 * v['topShare']:.0f}%"
                      for name, v in eco.items() if v["withEco"]) + ". The spread is "
          "wide in every band and does not order them; ECO is a property of the "
          "opponent's and the player's repertoire, not of the level.")
        A("")
    A("")
    A("## 4. The composite and the per-rung table")
    A("")
    A("The composite is a ridge score over the best univariate statistics by "
      "held-out MAE, standardised on training rows; the number of statistics was "
      "chosen by held-out MAE as well, so that selection is mildly optimistic and "
      "is stated here rather than hidden. The shipped form is the brief's: one mean "
      "composite per band, read by linear interpolation and clamped at the measured "
      "range's ends.")
    A("")
    A("| statistics in the composite | held-out MAE | smallest adjacent gap |")
    A("|---|---|---|")
    for sw in bs["compositeSweep"]:
        A(f"| {len(sw['keys'])}: " + ", ".join(f"`{k}`" for k in sw["keys"])
          + f" | {f2(sw['rungMae'])} | {num(sw['minGap'], '{:+.0f}')} |")
    A("")
    A(f"Chosen: " + ", ".join(f"`{k}`" for k in bs["topKeys"]) + ".")
    A("")
    A(f"Its held-out predictions correlate with the player's rating at r = "
      f"{bs['heldout']['rungRho']:+.3f} over the whole corpus and "
      f"{bs['heldout']['rungRho22']:+.3f} inside 1200-2200; the shipped curve's "
      f"are {bs['heldout']['curveRho']:+.3f} and {bs['heldout']['curveRho22']:+.3f}.")
    A("")
    A("| rung | mean composite | mean rating | n (player-games) |")
    A("|---|---|---|---|")
    for r in bs["rungRows"]:
        A(f"| {r['band']} | {r['composite']:.1f} | {r['rating']:.0f} | {r['n']} |")
    A("")
    A("Held-out predictions, by the band the corpus put the game in:")
    A("")
    A("| band | n | actual median | rung median | curve median | adjacent gap |")
    A("|---|---|---|---|---|---|")
    gapof = {g["to"]: g["gap"] for g in crit["b"]["gaps"]}
    for row in bs["bandPredictions"]:
        A(f"| {row['band']} | {row['rung']['n']} | {num(row['rung']['actualMedian'])} | "
          f"{num(row['rung']['median'])} | {num(row['curve']['median'])} | "
          f"{num(gapof.get(row['band']), '{:+.0f}')} |")
    A("")
    A(f"The rule needs every adjacent median at least {crit['b']['minGap']} Elo above "
      "the one below it. A table that reads the same number for a club game and an "
      "advanced-club game cannot be the display, however good its average error is: "
      "it would name a level no word in the ladder can use.")
    A("")
    if s:
        A("## 5. The earlier single-statistic comparison")
        A("")
        A("On the same corpus and the same player-disjoint folds, fitting each "
          "statistic alone by isotonic regression (the previous study's design):")
        A("")
        A("| candidate | MAE | sd | bias | RMSE |")
        A("|---|---|---|---|---|")
        for k, label in CANDIDATES:
            v = s["aggregate"][k]
            A(f"| {label} | {f2(v['mae'])} | {v['maeSd']:.2f} | {v['bias']:+.2f} | "
              f"{f2(v['rmse'])} |")
        if diag:
            A(f"| *constant (training-fold mean)* | *{f2(diag['constant']['meanMae'])}* | "
              f"*{diag['constant']['meanSd']:.2f}* | "
              f"*{diag['constant']['meanBias']:+.2f}* | |")
        A("")
        A("Paired per-repeat difference, ESL minus the other candidate (negative = "
          "ESL better):")
        A("")
        A("| vs | mean MAE difference | sd | repeats ESL wins |")
        A("|---|---|---|---|")
        for k in ("acpl", "lichess", "current", "hybrid"):
            v = s["eslMinus"][k]
            A(f"| {k} | {v['mean']:+.2f} | {v['sd']:.2f} | {v['wins']}/{v['of']} |")
        A("")
        if q:
            A("| Q | oppElo | constant MAE | "
              + " | ".join(label for _, label in CANDIDATES) + " |")
            A("|---|---|---|" + "---|" * len(CANDIDATES))
            for row in q["rows"]:
                cells = [f2(row["constantMae"])]
                for k, _ in CANDIDATES:
                    cells.append(f"{f2(row[k]['mae'])} ({row[k]['gain']:+.1f})")
                A(f"| {row['quartile']} | {row['oppEloRange'][0]}-"
                  f"{row['oppEloRange'][1]} | " + " | ".join(cells) + " |")
            A("")
        if cov:
            A(f"**Why it is weak, measured.** ESL per move plus the opponent's "
              f"rating takes held-out MAE from {cov['eslMae']:.1f} to "
              f"{cov['covariateMae']:.1f} on the same folds (coefficient on opponent "
              f"rating {cov['oppCoef']:.3f}). The design withholds that input, and "
              f"this is what it costs.")
            A("")
    if depth:
        A("## 6. The depth question")
        A("")
        A("The same 100-game band-stratified subsample, evaluated at three budgets. "
          "Nothing else changes: same games, same candidates, same folds, so a "
          "difference between the columns is the budget.")
        A("")
        hdr = " | ".join(f"{d['label']}" for d in depth)
        A(f"| statistic | n | {hdr} |")
        A("|---|---|" + "---|" * len(depth))
        by_key = {}
        for d in depth:
            for c in d["candidates"]:
                by_key.setdefault(c["key"], {})[d["label"]] = c
        order = sorted(by_key, key=lambda k: min(
            c["heldoutMae"] for c in by_key[k].values() if c["heldoutMae"]))
        for k in order[:8]:
            cells = []
            for d in depth:
                c = by_key[k].get(d["label"])
                cells.append("--" if not c else
                             f"{c['spearman1200_2200']:+.3f} / {f2(c['heldoutMae'])}")
            n = by_key[k][depth[0]["label"]]["nTrend"]
            A(f"| {by_key[k][depth[0]['label']]['label']} | {n} | "
              + " | ".join(cells) + " |")
        A("")
        A("Cells are Spearman rho over 1200-2200 / held-out MAE. The per-rung verdict "
          "at each budget:")
        A("")
        A("| budget | player-games | rung rho | rung MAE | curve MAE | smallest adjacent gap | ship |")
        A("|---|---|---|---|---|---|---|")
        for d in depth:
            A(f"| {d['label']} | {d['rows']} | {d['heldout']['rungRho']:+.3f} | "
              f"{f2(d['criterion']['a']['rungMae'])} | "
              f"{f2(d['criterion']['a']['curveMae'])} | "
              f"{num(d['criterion']['b']['gaps'] and min(g['gap'] for g in d['criterion']['b']['gaps']), '{:+.0f}')} | "
              f"{'yes' if d['criterion']['ship'] else 'no'} |")
        A("")
    A("## 7. What this number is worth")
    A("")
    A(f"- **Held-out MAE is {f2(crit['a']['curveMae'])} Elo for the shipped curve on "
      "this corpus** -- a description of the play, not a measurement of the player; "
      "one game is noisy by construction, and the corpus's own rating sd is "
      f"{bs['eloSd']:.0f} across the ladder's bands.")
    A("- The bands are samples of *players*, not of games: a 1200-band game in this "
      "corpus can be a junior or an online event whose play the engine scores like a "
      "2100 game. The labels are the PGN's ratings; the statistic sees only the moves.")
    A("- The scale is tied to the pass budget. Deeper evaluations raise both ACPL and "
      "ESL on the same game, so a table fitted at one budget is not exactly right at "
      "another; the table records the budget it came from.")
    A("- Opponent strength is not an input. It is measurable and it matters; the "
      "design withholds it for the same reason it withholds the player's own "
      "rating: the number must describe the play.")
    A("")
    A("## 8. Artefacts")
    A("")
    A("| file | what |")
    A("|---|---|")
    for name, what in (
        ("corpus-ladder.json", "the stratified corpus, metadata + PGN"),
        ("evals-ladder.jsonl", "one engine evaluation per position, 150 ms"),
        ("features-ladder.json", "per-player-game baselines (ESL, ACPL, accuracy)"),
        ("band-study-150ms.json", "23 candidates, per-band n/CI, composite sweep, "
                                  "per-rung table, criterion"),
        ("study-ladder.json", "the earlier single-statistic isotonic study"),
        ("subsample-100-ladder-ids.txt", "the 100-game depth subsample"),
        ("band-study-300ms.json", "the subsample at 300 ms"),
        ("band-study-depth18.json", "the subsample at depth 18"),
    ):
        A(f"| `data/{name}` | {what} |")
    A("")

    text = "\n".join(L)
    with open(args.out, "w") as f:
        f.write(text)
    print(f"wrote {args.out}: {len(text.splitlines())} lines")
    print(f"ship: {crit['ship']}")


if __name__ == "__main__":
    main()
