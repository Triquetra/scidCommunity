#!/usr/bin/env python3
"""Turn one engine pass into the figures, under every ceiling variant.

    python3 study.py --evals data/evals-cold-d18.jsonl --label cold-d18 \
        --tools ../.. --caps 0,1000,2000

The arithmetic is not ported: `metrics.tcl` sources the application's own
accuracy.tcl, move_labels.tcl and review_report.tcl from `--tools` (the `tcl`
directory of the tree the study measures) and calls ::accuracy::calculatePairs,
::movelabels::label and ::reviewreport::estimateElo. This script only lays the
engine pass out in the shape the Tcl side reads, and runs it once per ceiling.

Outputs, per label and ceiling:

    data/series-<label>.txt                 the input, kept as the audit trail
    data/games-<label>-cap<c>.tsv           per game and side figures
    data/moves-<label>-cap<c>.tsv           per move label
"""
import argparse
import json
import os
import subprocess
import sys


def series(records, path, bands=None):
    bands = bands or {}
    with open(path, "w") as f:
        for rec in records:
            if "white_cps" not in rec:
                continue
            band = rec.get("band") or bands.get(str(rec["id"]), "?")
            f.write(f"G {rec['id']} {band} {rec['plies']}\n")
            f.write("P " + " ".join(str(c) for c in rec["white_cps"]) + "\n")
            cps = rec["white_cps"]
            for i, (uci, san) in enumerate(zip(rec["ucis"], rec["sans"])):
                white = i % 2 == 0            # ply i+1 is White's move when i even
                sign = 1 if white else -1
                before = cps[i] * sign         # mover's view
                after = cps[i + 1] * sign
                is_best = 1 if rec["best"][i] == uci else 0
                side = "white" if white else "black"
                f.write(f"M {side} {san} {is_best} {before} {after}\n")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--evals", required=True)
    ap.add_argument("--label", required=True)
    ap.add_argument("--tools", required=True, help="the tree's tcl directory")
    ap.add_argument("--caps", default="0,1000,2000")
    ap.add_argument("--band-from", nargs="*", default=[],
                    help="corpus/owner JSON files carrying each game's band")
    ap.add_argument("--outdir", default="data")
    args = ap.parse_args()

    records = []
    bad = 0
    with open(args.evals) as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            rec = json.loads(line)
            if "white_cps" not in rec:
                bad += 1
                print("skipped:", rec.get("id"), rec.get("error"), file=sys.stderr)
                continue
            records.append(rec)
    records.sort(key=lambda r: str(r["id"]))
    print(f"{len(records)} games, {bad} records with an error", file=sys.stderr)

    path = os.path.join(args.outdir, f"series-{args.label}.txt")
    bands = {}
    for corpus_path in args.band_from:
        for g in json.load(open(corpus_path))["games"]:
            bands[str(g["id"])] = g.get("band", "?")
    series(records, path, bands)

    for cap in [int(c) for c in args.caps.split(",")]:
        games = os.path.join(args.outdir, f"games-{args.label}-cap{cap}.tsv")
        moves = os.path.join(args.outdir, f"moves-{args.label}-cap{cap}.tsv")
        subprocess.run(["tclsh", os.path.join(os.path.dirname(__file__),
                                              "metrics.tcl"),
                        args.tools, str(cap), path, games, moves], check=True)
        n = sum(1 for _ in open(games))
        m = sum(1 for _ in open(moves))
        print(f"cap {cap}: {n} game-side rows, {m} move rows", file=sys.stderr)


if __name__ == "__main__":
    main()
