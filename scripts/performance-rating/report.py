#!/usr/bin/env python3
"""Assemble the study report from the measured artefacts.

    python3 report.py --study data/study-ladder.json --corpus data/corpus-ladder.json \
        --out data/REPORT.md

Numbers in the tables are read from a data/ JSON, never typed in by hand; where
the prose quotes one of them it quotes the same value, and where it describes a
comparison it names the log that records the comparison rather than asserting
its result.

The verdict is the pre-registered rule the study carries in `bands.criterion`:
the fitted table is the display only if its held-out MAE is no worse than the
shipped curve's AND its median prediction rises across the seven review bands
with at least 100 Elo between adjacent medians. A study that predates the band
criterion falls back to the older stop rule (MAE against the curve on the same
folds), and the report says which rule it applied.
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


def f2(x):
    return f"{x:.2f}"


def num(x, fmt="{:.0f}"):
    return "--" if x is None else fmt.format(x)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=D + "REPORT.md")
    ap.add_argument("--study", default=D + "study-150ms.json")
    ap.add_argument("--corpus", default=D + "corpus.json")
    args = ap.parse_args()

    s = load(args.study)
    corpus = load(args.corpus)
    diag = load("diagnostics.json", required=False)
    q = load("quartiles-constant.json", required=False)
    cov = load("covariate.json", required=False)
    evals_meta = load("evals.jsonl.meta.json", required=False)

    const = diag["constant"]["meanMae"] if diag else None
    esl_mae = s["aggregate"]["esl"]["mae"]
    cur_mae = s["aggregate"]["current"]["mae"]
    criterion = (s.get("bands") or {}).get("criterion")
    stop_passes = (bool(criterion["ship"]) if criterion
                   else esl_mae < cur_mae)

    L = []
    A = L.append
    A("# ESL performance-rating calibration study")
    A("")
    A("**Question.** *Based on the moves of this game, what rating does this play "
      "suggest?* The player compares that number with their own rating. No "
      "`estimate - actual` is computed or displayed anywhere, and no opponent "
      "rating is an input at runtime; ratings are offline ground truth only.")
    A("")
    if criterion:
        a, b = criterion["a"], criterion["b"]
        if criterion["ship"]:
            A("**Verdict: SHIP.** Both pre-registered conditions pass: held-out MAE "
              f"{f2(a['eslMae'])} against {f2(a['currentMae'])} for the shipped "
              "`::reviewreport::estimateElo`, and the fitted table's median "
              "prediction rises across the seven bands by at least "
              f"{b['minGap']} Elo at every step. The table is the display.")
        else:
            reasons = []
            if not a["pass"]:
                reasons.append(f"its held-out MAE is {f2(a['eslMae'])}, worse than "
                               f"{f2(a['currentMae'])} for the shipped curve")
            if not b["pass"]:
                if b["emptyBands"]:
                    reasons.append("bands with no corpus: "
                                   + ", ".join(b["emptyBands"]))
                short = [g for g in b["gaps"] if g["gap"] < b["minGap"]]
                if short:
                    reasons.append(f"adjacent band medians closer than "
                                   f"{b['minGap']} Elo: " + ", ".join(
                                       f"{g['from']}->{g['to']} {g['gap']:+.0f}"
                                       for g in short))
            A("**Verdict: DO NOT SHIP.** The pre-registered rule fails: "
              + "; ".join(reasons) + ". The table stays the study's result; the "
              "display stays `::reviewreport::estimateElo`.")
    elif stop_passes:
        A("**Verdict: SHIP** by the older stop rule (the pinned statistic's held-out "
          f"MAE, {f2(esl_mae)}, beats the shipped curve's {f2(cur_mae)} on the same "
          "folds).")
    else:
        A("**Verdict: DO NOT SHIP.** The older stop rule fails: the pinned "
          f"statistic's held-out MAE is {f2(esl_mae)} against {f2(cur_mae)} for the "
          "shipped `::reviewreport::estimateElo` on the same folds.")
    A("")
    A("## 1. Design, fixed before the run")
    A("")
    A("| | |")
    A("|---|---|")
    A("| Statistic | ESL = `sum over the player's own moves of "
      "max(0, E(best) - E(after))`, `E = ::accuracy::winPercent/100` |")
    A(f"| Corpus | {corpus['source'].split('/')[-1]}, "
      f"{len(corpus['games'])} games, both ratings present, >= "
      f"{corpus['selection']['length'].split()[0]} plies, decided and drawn, "
      f"stratified: {corpus['selection'].get('stratified', 'rating bands')} |")
    A("| Split | player-disjoint grouped 5-fold, repeated; every candidate sees "
      "the same folds inside a repeat |")
    A("| Candidates | ESL per move, ACPL, Lichess accuracy, "
      "`::reviewreport::estimateElo`, hybrid (ESL + decisive-error count) |")
    A("| Fit | isotonic (PAVA), monotone only, clamped at the fitted range's "
      "ends; hybrid's lambda by inner cross-validation on the training folds |")
    A("| Eval budget | movetime 150 ms, MultiPV 1, 1 thread, 16 MB hash per "
      "worker; one evaluation per position, both players' ESL from the same "
      "series |")
    if criterion:
        A(f"| Ship rule | the table is the display iff its held-out MAE is no "
          f"worse than `estimateElo`'s AND the median prediction rises across the "
          f"seven bands with >= {criterion['b']['minGap']} Elo between adjacent "
          f"medians; otherwise the curve stays the display |")
    else:
        A("| Stop rule | if the winner's held-out MAE is worse than `estimateElo` "
          "on the same folds, write no Tcl |")
    A("")
    A("## 2. The corpus")
    A("")
    A(f"- {len(corpus['games'])} games drawn through the application's own "
      f"headless API from `{corpus['source'].split('/')[-1]}`, seed "
      f"`{corpus['seed']}`.")
    A(f"- selection: `{corpus['selection']}` (the length filter is in plies); "
      "results 1-0 / 0-1 / draw only.")
    A("- both-rated games found in each band (db counts): "
      + " ".join(f"{k}:{v}" for k, v in corpus["bands"].items()))
    A("- drawn per band: "
      + " ".join(f"{k}:{v}" for k, v in corpus["allocation"].items())
      + ("; a band absent from this list had no rated games at all"
         if len(corpus["allocation"]) < len(corpus["bands"]) else ""))
    A(f"- the fitted range is {s['tableRange'][0]}-{s['tableRange'][1]}; the "
      f"table clamps outside it and the module states the range "
      f"(`::perfrating::range`, `::perfrating::measured`).")
    A("")
    A("## 3. The engine pass")
    A("")
    if evals_meta:
        done = evals_meta["games"] - len(evals_meta.get("failed") or [])
        A(f"- {done}/{evals_meta['games']} games, "
          f"{evals_meta['engine_version'][0]}, movetime "
          f"{evals_meta.get('movetime_ms')} ms, MultiPV "
          f"{evals_meta.get('multipv')}, {evals_meta.get('threads_per_worker')} "
          "thread / 16 MB hash per worker.")
        A("- one evaluation per position, shared by both players; the pass "
          "checkpoints per game and a re-run skips ids already present.")
    else:
        A("- the eval-record metadata for this run is not in `data/`.")
    A("")
    A(f"## 4. Held-out error, {s['games']} games at {s.get('movetime_ms') or ''} ms")
    A("")
    A(f"{s['rows']} player-games, {s['players']} players, mean Elo "
      f"{s['meanElo']:.0f}, sd {s['eloSd']:.1f}, range "
      f"{s['eloRange'][0]}-{s['eloRange'][1]}. Out-of-fold predictions pooled "
      f"within a repeat, then averaged over {s['folds']['repeats']} repeats; "
      "`sd` is the spread of the per-repeat MAE.")
    A("")
    A("| candidate | MAE | sd | bias | RMSE |")
    A("|---|---|---|---|---|")
    for k, label in CANDIDATES:
        v = s["aggregate"][k]
        A(f"| {label} | {f2(v['mae'])} | {v['maeSd']:.2f} | {v['bias']:+.2f} | "
          f"{f2(v['rmse'])} |")
    if diag:
        A(f"| *constant (training-fold mean)* | *{f2(const)}* | "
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
    if s.get("bands"):
        A("## 5. The seven review bands")
        A("")
        A("One stratum per band of the review's ladder, both players in the same "
          "band. The medians are of held-out predictions (player-disjoint folds, "
          "pooled over repeats), so no row is the fit's own input. `actual` is "
          "the band the corpus put the game in; `table` and `curve` are what each "
          "estimator says about the same play. A band with n = 0 has no rated "
          "games in the database and therefore nothing to separate.")
        A("")
        A("| band | rating | n | actual median | table median | curve median |")
        A("|---|---|---|---|---|---|")
        for row in s["bands"]["table"]:
            A(f"| {row['band']} | {row['range'][0]}-{row['range'][1]} | "
              f"{row['n']} | {num(row['actualMedian'])} | "
              f"{num(row['eslMedian'])} | {num(row['currentMedian'])} |")
        A("")
        if criterion and criterion["b"]["gaps"]:
            A("Adjacent band medians, table: "
              + "; ".join(f"{g['from']} -> {g['to']} {g['gap']:+.0f}"
                          for g in criterion["b"]["gaps"]) + ".")
            A("")
        A(f"The rule needs every adjacent median at least "
          f"{criterion['b']['minGap'] if criterion else 100} Elo above the one "
          "below it. A table that reads the same number for a club game and an "
          "advanced-club game cannot be the display, however good its average "
          "error is: it would name a level no word in the ladder can use.")
        A("")
    if q:
        A("## 6. Stratified by opponent-strength quartile")
        A("")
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
    A("## 7. The fitted table")
    A("")
    A("Isotonic, integer ratings on the display's 25, re-monotonised, clamped at "
      f"both ends: {s['tableRange'][0]} at ESL/move <= "
      f"{s['table'][0]['eslPerMove']:.4f} and {s['tableRange'][1]} at >= "
      f"{s['table'][-1]['eslPerMove']:.4f}.")
    A("")
    A("| ESL per move | rating |")
    A("|---|---|")
    for row in s["table"]:
        A(f"| {row['eslPerMove']:.4f} | {row['rating']} |")
    A("")
    A("## 8. What this number is worth")
    A("")
    A(f"- **Held-out MAE is {f2(esl_mae)} Elo for a single game** in a pool whose "
      f"rating sd is {s['eloSd']:.0f}. It is a description of the play, not a "
      "measurement of the player; one game is noisy by construction.")
    if s.get("quantiles"):
        A(f"- Most games sit in a handful of the display's bins: the corpus's own "
          f"10-90% range of ESL per move is "
          f"{s['quantiles']['eslPerMove']['p10']:.4f}-"
          f"{s['quantiles']['eslPerMove']['p90']:.4f}.")
    A("- The scale is tied to the pass budget. Deeper evaluations raise both ACPL "
      "and ESL on the same game, so a table fitted at one budget is not exactly "
      "right at another; the table records the budget it came from.")
    A("- Opponent strength is not an input. It is measurable and it matters; the "
      "design withholds it, and the corpus shows the price.")
    A("")
    A("## 9. Artefacts")
    A("")
    A("| file | what |")
    A("|---|---|")
    for name, what in (
        ("corpus-ladder.json", "the stratified corpus, metadata + PGN"),
        ("evals-ladder.jsonl", "one engine evaluation per position, 150 ms"),
        ("features-ladder.json", "per-player-game features (ESL, ACPL, accuracy)"),
        ("study-ladder.json", "candidate metrics, per-band medians, table, verdict"),
    ):
        A(f"| `data/{name}` | {what} |")
    A("")

    text = "\n".join(L)
    with open(args.out, "w") as f:
        f.write(text)
    print(f"wrote {args.out}: {len(text.splitlines())} lines")
    print(f"ship: {stop_passes} (esl MAE {esl_mae:.2f} vs curve {cur_mae:.2f})")


if __name__ == "__main__":
    main()
