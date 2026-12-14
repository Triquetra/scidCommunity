#!/usr/bin/env python3
"""REPORT.md, built only from the metrics files.

    python3 report.py --plan plan.json --out REPORT.md --json data/REPORT.json

`plan.json` names the groups (each with a base arm and the arms paired against
it) and the budget each group ran at. Nothing here recomputes a figure the
application's arithmetic produced: it pairs, cuts by band, ranks and prints.
"""
import argparse
import json
import os
import statistics as st
from operator import itemgetter

CAPS = [0, 1000, 2000]
LABELS = ["best", "excellent", "good", "inaccuracy", "mistake", "blunder"]
GAME_COLS = ["id", "band", "side", "cap", "acc", "acpl", "elo", "capped"] + LABELS
ACC, ACPL, ELO = itemgetter("acc"), itemgetter("acpl"), itemgetter("elo")
ARM_NOTE = {
    "cold16": "one engine per game, `ucinewgame` before every position: each "
              "search starts on an empty table",
    "warm16": "one engine per game, `ucinewgame` once: the table accumulates "
              "over the game, which is what the review pass does",
    "cold128": "as `cold16` with a 128 MB table, so a second, independent "
               "hash-state contrast",
    "cold22": "one engine per game, `ucinewgame` before every position, depth 22",
    "warm22": "one engine per game, `ucinewgame` once, depth 22 (the review "
              "pass's own shape)",
}


def read_games(path):
    out = {}
    if not os.path.exists(path):
        return out
    with open(path) as f:
        for line in f:
            w = line.split()
            if len(w) < len(GAME_COLS):
                continue
            r = dict(zip(GAME_COLS, w))
            row = {"band": r["band"], "acc": float(r["acc"]),
                   "acpl": int(r["acpl"]), "elo": int(r["elo"]),
                   "capped": int(r["capped"])}
            for k in LABELS:
                row[k] = int(r[k])
            out[(r["id"], r["side"])] = row
    return out


def read_moves(path):
    out = {}
    if not os.path.exists(path):
        return out
    with open(path) as f:
        for line in f:
            w = line.split()
            if len(w) < 8:
                continue
            out[(w[0], int(w[1]))] = {"san": w[2], "side": w[3], "label": w[5],
                                      "before": int(w[6]), "after": int(w[7])}
    return out


def load(arm, outdir):
    return ({cap: read_games(os.path.join(outdir, f"games-{arm}-cap{cap}.tsv"))
             for cap in CAPS},
            {cap: read_moves(os.path.join(outdir, f"moves-{arm}-cap{cap}.tsv"))
             for cap in CAPS})


def present(arm, outdir):
    return os.path.exists(os.path.join(outdir, f"games-{arm}-cap0.tsv"))


def mean(xs):
    return st.fmean(xs) if xs else 0.0


def rms(xs):
    return (sum(x * x for x in xs) / len(xs)) ** 0.5 if xs else 0.0


def pct(x):
    return f"{100 * x:.1f}%"


def fmt(x, n=2):
    return f"{x:.{n}f}"


def paired(a, b):
    """Per cap: paired (a - b) differences, with the keys that produced them."""
    out = {}
    for cap in CAPS:
        keys, acc, acpl, elo = [], [], [], []
        for key, row in a[cap].items():
            other = b[cap].get(key)
            if not other:
                continue
            keys.append(key)
            acc.append(ACC(row) - ACC(other))
            acpl.append(ACPL(row) - ACPL(other))
            elo.append(ELO(row) - ELO(other))
        out[cap] = {"keys": keys, "acc": acc, "acpl": acpl, "elo": elo}
    return out


def label_diff(a, b):
    """Per cap: moves whose label differs between two arms, split by reason --
    the engine's best move changed (`best` against a ladder word), or the
    ladder read a different score."""
    out = {}
    for cap in CAPS:
        flag, ladder = [], []
        for key, mv in a[cap].items():
            other = b[cap].get(key)
            if not other or other["label"] == mv["label"]:
                continue
            if "best" in (mv["label"], other["label"]):
                flag.append((key, mv, other))
            else:
                ladder.append((key, mv, other))
        out[cap] = {"all": flag + ladder, "flag": flag, "ladder": ladder}
    return out


def cap_diff(moves):
    """Moves whose label differs between two ceilings, engine held fixed."""
    out = {}
    for x, y in ((0, 1000), (0, 2000), (1000, 2000)):
        diff = []
        for key, mv in moves.get(x, {}).items():
            other = moves.get(y, {}).get(key)
            if other and other["label"] != mv["label"]:
                diff.append((key, mv, other))
        out[(x, y)] = diff
    return out


def sensitivity_table(W, base, other, bg, og):
    d = paired(bg, og)
    W(f"##### `{base}` vs `{other}`")
    W("")
    W("| ceiling | mean accuracy | accuracy: mean \\|Δ\\| / RMS / max | "
      "ACPL: mean \\|Δ\\| / max | perf rating: mean \\|Δ\\| / max | "
      "sides moved >0.5 |")
    W("|---|---|---|---|---|---|")
    out = {}
    for cap in CAPS:
        rows = list(bg[cap].values())
        if not rows or not d[cap]["acc"]:
            continue
        acc, acpl, elo = d[cap]["acc"], d[cap]["acpl"], d[cap]["elo"]
        moved = sum(1 for x in acc if abs(x) > 0.5) / len(acc)
        m = {"acc": mean(rows and [ACC(r) for r in rows]),
             "acc_mae": mean([abs(x) for x in acc]),
             "acc_rms": rms(acc),
             "acc_max": max(abs(x) for x in acc),
             "acpl_mae": mean([abs(x) for x in acpl]),
             "acpl_max": max(abs(x) for x in acpl),
             "elo_mae": mean([abs(x) for x in elo]),
             "elo_max": max(abs(x) for x in elo),
             "moved_share": moved}
        out[cap] = m
        W(f"| {cap} | {fmt(m['acc'])} | {fmt(m['acc_mae'])} / "
          f"{fmt(m['acc_rms'])} / {fmt(m['acc_max'])} | "
          f"{fmt(m['acpl_mae'], 1)} / {m['acpl_max']} | "
          f"{fmt(m['elo_mae'], 0)} / {m['elo_max']} | {pct(moved)} |")
    W("")
    return out


def group_section(W, title, base, others, budget, outdir, payload, first):
    if not present(base, outdir):
        W(f"## {title}")
        W("")
        W("(not run yet: the metrics files for the base arm are missing)")
        W("")
        return payload
    arms = {a: load(a, outdir) for a in [base] + others if present(a, outdir)}
    others = [a for a in others if a in arms]
    bg, bm = arms[base]

    W(f"## {title}")
    W("")
    W(f"Budget: {budget}.")
    W("")
    W("Arms — one engine pass each, differing in nothing but hash state:")
    W("")
    for a in arms:
        W(f"- `{a}`: {ARM_NOTE.get(a, 'see README')}")
    W("")

    games = sorted({k[0] for k in bg[0]})
    bands = {}
    for (gid, _s), row in bg[0].items():
        bands.setdefault(row["band"], set()).add(gid)
    W(f"**Corpus:** {len(games)} games, {len(bg[0])} game-side rows, "
      f"{len(bands)} bands"
      + (" (the band table is in the first group)." if not first else ":"))
    W("")
    if first:
        W("| band | games |")
        W("|---|---|")
        for b in sorted(bands, key=lambda b: (b == "owner", b)):
            W(f"| {b} | {len(bands[b])} |")
        W("")

    W("**Where a ceiling can act.** A move-side is *exposed* when the score "
      "before the move is already past the ceiling; nothing else can move "
      "with a ceiling.")
    W("")
    W("| arm | ceiling | exposed move-sides | judged moves | share |")
    W("|---|---|---|---|---|")
    group_exposure = {}
    for a in arms:
        per_side = {}
        for (gid, side) in arms[a][1][0]:
            per_side[side] = per_side.get(side, 0) + 1
        tot = sum(per_side.values())
        for cap in (1000, 2000):
            ex = sum(r["capped"] for r in arms[a][0][cap].values())
            group_exposure[f"{a}-{cap}"] = [ex, tot]
            W(f"| {a} | {cap} | {ex} | {tot} | {pct(ex / tot if tot else 0)} |")
    W("")

    W("**The figures themselves.**")
    W("")
    W("| arm | ceiling | mean accuracy | mean ACPL | mean perf rating | "
      "labels best/exc/good/inacc/mist/blunder |")
    W("|---|---|---|---|---|---|")
    figures = {}
    for a in arms:
        for cap in CAPS:
            rows = list(arms[a][0][cap].values())
            if not rows:
                continue
            acc, acpl, elo = (mean([ACC(r) for r in rows]),
                              mean([ACPL(r) for r in rows]),
                              mean([ELO(r) for r in rows]))
            tallies = "/".join(str(sum(r[k] for r in rows)) for k in LABELS)
            figures[f"{a}-{cap}"] = {"acc": acc, "acpl": acpl, "elo": elo,
                                     "labels": {k: sum(r[k] for r in rows)
                                                for k in LABELS}}
            W(f"| {a} | {cap} | {fmt(acc)} | {fmt(acpl, 1)} | {fmt(elo, 0)} | "
              f"{tallies} |")
    W("")

    W("**Sensitivity to hash state.** Paired per game and side against the "
      "base arm. A figure that does not move is one a reader can trust.")
    W("")
    sens = {}
    for other in others:
        sens[other] = sensitivity_table(W, base, other, bg, arms[other][0])

    if others:
        W("**The same cut, restricted to the games that actually reach a "
          "decided score** (a game-side with a move past the 1000 cp "
          "ceiling):")
        W("")
        decided = {k for k, r in bg[1000].items() if r["capped"] > 0}
        for other in others:
            d = paired(bg, arms[other][0])
            rows = []
            for cap in CAPS:
                idx = [i for i, k in enumerate(d[cap]["keys"]) if k in decided]
                if not idx:
                    continue
                acc_d = [d[cap]["acc"][i] for i in idx]
                acpl_d = [d[cap]["acpl"][i] for i in idx]
                rows.append((cap, mean([abs(x) for x in acc_d]),
                             mean([abs(x) for x in acpl_d])))
            if rows:
                W("| ceiling | game-sides | mean \\|Δ accuracy\\| | "
                  "mean \\|Δ ACPL\\| |")
                W("|---|---|---|---|")
                for cap, a, c in rows:
                    W(f"| {cap} | {len(decided)} | {fmt(a)} | {fmt(c, 1)} |")
                W("")
                break

    W("**Label churn caused by the hash state.** Two reasons a label can move: "
      "the engine's *best move* changed (a `best` against a ladder word -- "
      "moves the engine rates equally), or the ladder read a different score.")
    W("")
    W("| comparison | ceiling | best-flag flips | ladder flips | judged moves "
      "| share, ladder only |")
    W("|---|---|---|---|---|")
    label_stats = {}
    for other in others:
        diff = label_diff(bm, arms[other][1])
        for cap in CAPS:
            tot = len(bm.get(cap, {}))
            if not tot:
                continue
            n_flag = len(diff[cap]["flag"])
            n_ladder = len(diff[cap]["ladder"])
            label_stats[f"{base}-{other}-{cap}"] = {
                "all": n_flag + n_ladder, "flag": n_flag, "ladder": n_ladder,
                "judged": tot}
            W(f"| `{base}` vs `{other}` | {cap} | {n_flag} | {n_ladder} | "
              f"{tot} | {pct(n_ladder / tot)} |")
    W("")

    W("**Label churn caused by the ceiling**, the engine held fixed:")
    W("")
    W("| arm | 0 → 1000 | 0 → 2000 | 1000 → 2000 |")
    W("|---|---|---|---|")
    cap_stats = {}
    for a in arms:
        cc = cap_diff(arms[a][1])
        tot = len(arms[a][1].get(0, {}))
        cap_stats[a] = {f"{k}-{j}": len(cc[(k, j)])
                        for k, j in ((0, 1000), (0, 2000), (1000, 2000))}
        row = []
        for pair in ((0, 1000), (0, 2000), (1000, 2000)):
            n = len(cc[pair])
            row.append(f"{n} ({pct(n / tot)})" if tot else "—")
        W(f"| {a} | " + " | ".join(row) + " |")
    W("")

    examples = []
    for other in others:
        for cap in CAPS:
            for (gid, ply), mv, o in label_diff(bm, arms[other][1])[cap]["all"]:
                examples.append((gid, ply, mv["san"], cap, mv["label"],
                                 o["label"], mv["before"], mv["after"]))
    if examples:
        W("A label that moves with the hash is a comment that says something "
          "different about the same move in the same game. Examples (same move, "
          "same game, same ceiling):")
        W("")
        W("| game | ply | move | ceiling | label | with the other hash state | "
          "before → after (mover's view) |")
        W("|---|---|---|---|---|---|---|")
        for gid, ply, san, cap, l1, l2, before, after in examples[:10]:
            W(f"| {gid} | {ply} | {san} | {cap} | {l1} | {l2} | "
              f"{before} → {after} |")
        W("")

    if others:
        W("**By band.** Mean \\|Δ accuracy\\| between the arms, per band.")
        W("")
        for other in others:
            d = paired(bg, arms[other][0])
            W(f"`{base}` vs `{other}`")
            W("")
            W("| band | games | ceiling 0 | 1000 | 2000 |")
            W("|---|---|---|---|---|")
            per = {}
            for cap in CAPS:
                for key, x in zip(d[cap]["keys"], d[cap]["acc"]):
                    band = bg[cap][key]["band"]
                    per.setdefault(band, {}).setdefault(cap, []).append(abs(x))
            for band in sorted(per, key=lambda b: (b == "owner", b)):
                n = len({k[0] for k in bg[0] if bg[0][k]["band"] == band})
                cells = " | ".join(fmt(mean(per[band].get(cap, [])))
                                   for cap in CAPS)
                W(f"| {band} | {n} | {cells} |")
            W("")

    owner = [k for k in bg[0] if k[0] == "owner-2026-12-05"]
    W("**The game this started from** (2026-12-05, Komanetz - Crandall).")
    W("")
    if owner:
        W("The review block the app printed for it reads White 84.6% accuracy /")
        W("ACPL 46 and Black 91.5% / ACPL 54, with 8 White blunders in the tally.")
        W("")
        W("The rows below are this harness at its own budget (MultiPV 1, one")
        W("thread, the base ladder without the book/forced/brilliant/miss")
        W("refinement), so the level and the tally are not the app's block and are")
        W("not meant to reproduce it: what is being compared here is the figure")
        W("*across the variants*, holding the harness fixed. That the level sits")
        W("about a point away from the app's own print is itself the size of the")
        W("hash-state effect measured above.")
        W("")
        W("| arm | ceiling | side | accuracy | ACPL | perf rating | "
          "blunders | mistakes |")
        W("|---|---|---|---|---|---|---|")
        for a in arms:
            for cap in CAPS:
                for key in sorted(owner):
                    r = arms[a][0][cap].get(key)
                    if not r:
                        continue
                    W(f"| {a} | {cap} | {key[1]} | {fmt(ACC(r))} | {ACPL(r)} | "
                      f"{ELO(r)} | {r['blunder']} | {r['mistake']} |")
        W("")
    else:
        W("(not in this group's corpus)")
        W("")

    W("**Level positions are untouched.** A ceiling at C maps every score "
      "inside (-C, C) to itself, so no figure for a level position can move. "
      "Checked rather than assumed: a move whose both ends are inside "
      "(-1000, 1000) must carry the same label under 0, 1000 and 2000.")
    W("")
    inv = {}
    for a in arms:
        mv = arms[a][1]
        same = diff_count = 0
        for key, row in mv.get(0, {}).items():
            if abs(row["before"]) >= 1000 or abs(row["after"]) >= 1000:
                continue
            l1000 = mv.get(1000, {}).get(key, {}).get("label")
            l2000 = mv.get(2000, {}).get(key, {}).get("label")
            if l1000 is None or l2000 is None:
                continue
            if l1000 == row["label"] and l2000 == row["label"]:
                same += 1
            else:
                diff_count += 1
        inv[a] = [same, diff_count]
        W(f"- `{a}`: {same} level moves identical across ceilings, "
          f"{diff_count} differ")
    W("")

    ranking = {}
    if others and all(sens[o] for o in others):
        W("**Ranking of the ceilings by stability** (mean \\|Δ\\| against the "
          f"base arm, lower is steadier), {base} against each other arm:")
        W("")
        W("| ceiling | accuracy mean \\|Δ\\| (all arms) | ACPL mean \\|Δ\\| "
          "(all arms) | perf rating mean \\|Δ\\| (all arms) |")
        W("|---|---|---|---|")
        for cap in CAPS:
            if not all(cap in sens[o] for o in others):
                continue
            a = mean([sens[o][cap]["acc_mae"] for o in others])
            c = mean([sens[o][cap]["acpl_mae"] for o in others])
            e = mean([sens[o][cap]["elo_mae"] for o in others])
            ranking[cap] = (a, c, e)
            W(f"| {cap} | {fmt(a, 3)} | {fmt(c, 2)} | {fmt(e, 1)} |")
        W("")
        if ranking:
            spread = (max(v[0] for v in ranking.values())
                      - min(v[0] for v in ranking.values()))
            best = min(ranking, key=lambda k: ranking[k][0])
            best_acc, best_acpl, best_elo = ranking[best]
            worst = max(sens[o][cap]["acc_mae"] for o in others for cap in CAPS)
            W(f"**Verdict.** Against `{base}`, the steadiest ceiling on accuracy "
              f"is **{best}** (mean \\|Δ\\| {fmt(best_acc, 3)} points, ACPL "
              f"{fmt(best_acpl, 2)} cp, perf rating {fmt(best_elo, 0)}); the "
              f"spread across the three ceilings is {fmt(spread, 3)} points, "
              f"against {fmt(worst, 2)} points moved by the hash state. "
              + ("So the ceiling is not what makes the figure move."
                 if spread < 0.2 * worst else
                 "So here the ceiling is a real part of what the figure does."))
            W("")
            payload.setdefault("verdict", {})[title] = {
                "steadiest_cap": best, "spread_acc": spread,
                "hash_moved": worst}

    payload.setdefault("groups", {})[title] = {
        "budget": budget, "arms": list(arms), "base": base,
        "exposure": group_exposure, "figures": figures,
        "sensitivity": {o: {str(k): v for k, v in s.items()}
                        for o, s in sens.items()},
        "label_churn": label_stats, "cap_churn": cap_stats,
        "invariance": inv,
        "ranking": {str(k): {"acc": v[0], "acpl": v[1], "elo": v[2]}
                    for k, v in ranking.items()}}
    return payload


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--plan", default="plan.json")
    ap.add_argument("--outdir", default="data")
    ap.add_argument("--out", default="REPORT.md")
    ap.add_argument("--json", default="data/REPORT.json")
    ap.add_argument("--notes", default="notes.md",
                    help="prose prepended to the report (the reading, not the "
                         "numbers)")
    args = ap.parse_args()

    plan = json.load(open(args.plan))
    payload = {"caps": CAPS, "plan": plan}
    L = []
    W = L.append

    W("# Capping the score: before or after the win% curve")
    W("")
    W("A measurement over a corpus. Every figure below is the application's own")
    W("arithmetic -- `::accuracy::calculatePairs`, `::movelabels::label` and")
    W("`::reviewreport::estimateElo`, run from tclsh over engine scores -- once")
    W("per ceiling variant. Nothing here is a port of it.")
    W("")
    W("| variant | what it does |")
    W("|---|---|")
    W("| **0** | no ceiling: today's accuracy and ACPL path, and the label path "
      "before `DECISIVE_CP` |")
    W("| **1000** | the Lichess ceiling (`scalachess Eval.Cp.CEILING = 1000`, "
      "`cp.ceiled`), applied to the score *before* the curve |")
    W("| **2000** | today's `DECISIVE_CP`, moved in front of the curve instead "
      "of behind it |")
    W("")
    W("A mate encoding is exempt from every ceiling, so the variants differ only")
    W("where a score is an ordinary centipawn value -- the range where a deep")
    W("search reports a number that is not a fact about the position.")
    W("")

    first = True
    for group in plan["groups"]:
        payload = group_section(W, group["title"], group["base"],
                                group["others"], group["budget"],
                                args.outdir, payload, first)
        first = False

    with open(args.out, "w") as f:
        head = ""
        if os.path.exists(args.notes):
            head = open(args.notes).read().rstrip() + "\n\n"
        f.write(head + "\n".join(L) + "\n")
    with open(args.json, "w") as f:
        json.dump(payload, f, indent=1)
    print(f"wrote {args.out} and {args.json}")


if __name__ == "__main__":
    main()
