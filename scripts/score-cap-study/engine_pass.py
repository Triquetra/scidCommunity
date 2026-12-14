#!/usr/bin/env python3
"""Two engine passes over one corpus that differ in nothing but hash state.

    python3 engine_pass.py --corpus data/corpus.json --corpus data/owner.json \
        --mode cold  --depth 18 --out data/evals-cold-d18.jsonl
    python3 engine_pass.py ... --mode warm  --depth 18 --out data/evals-warm-d18.jsonl

The study asks how much of the accuracy/ACPL/label figure is the engine's *hash
state* rather than the position. So the two passes must differ in exactly that:

  warm   one engine per game, `ucinewgame` once at the start; the transposition
         table then accumulates over the game, which is what the review pass
         does (it walks a game in one engine).
  cold   the same engine, but `ucinewgame` before every position, so every
         search starts on an empty table.

Both run at a fixed `go depth N` (not `movetime`), so the *node budget* is
identical between the passes: a difference in the score cannot be the clock.
Threads defaults to 1 for the same reason -- a multi-threaded search varies
with thread timing -- and `--threads N` exists to measure exactly that; threads.md has
the result (one thread is both reproducible and, at the pass's depth, faster).

Scores are written the way the application carries them: centipawns from
White's perspective, a proven mate encoded with `::movelabels::mateToCp`
(+-100000 -+ 100*mate), so a mate stays outside any cp a search can return.

The script never touches Tk; it is meant to run as a background job. It
checkpoints per game, so a re-run resumes.
"""
import argparse
import io
import json
import multiprocessing as mp
import os
import subprocess
import sys
import time

import chess
import chess.pgn

# ::movelabels::MATE_CP_THRESHOLD is 90000; a mate at distance d encodes just
# past it, and the encoding clamps at (100000 - 90000) / 100 = 100 moves.
MATE_LIMIT = 100


def mate_to_cp(mate):
    if mate > MATE_LIMIT:
        mate = MATE_LIMIT
    if mate < -MATE_LIMIT:
        mate = -MATE_LIMIT
    if mate > 0:
        return 100000 - mate * 100
    return -100000 - mate * 100


class Uci:
    """A UCI engine driven by hand: `ucinewgame` is part of the experiment."""

    def __init__(self, path, hash_mb, threads=1):
        self.p = subprocess.Popen([path], stdin=subprocess.PIPE,
                                  stdout=subprocess.PIPE, text=True, bufsize=1)
        self.write("uci")
        self.until("uciok")
        self.write(f"setoption name Threads value {threads}")
        self.write(f"setoption name Hash value {hash_mb}")
        self.sync()

    def write(self, line):
        self.p.stdin.write(line + "\n")
        self.p.stdin.flush()

    def until(self, token):
        while True:
            line = self.p.stdout.readline()
            if not line:
                raise RuntimeError("engine died")
            if line.startswith(token):
                return line.strip()

    def sync(self):
        self.write("isready")
        self.until("readyok")

    def newgame(self):
        self.write("ucinewgame")
        self.sync()

    def search(self, fen, depth, nodes=0):
        """(white-perspective cp, nodes, bestmove uci) for one position.

        Either a depth or a node budget bounds the search. A node budget is
        what two passes at different budgets would use to stay comparable: the
        same number of nodes searched, so the score can only differ by the
        table the search started from.
        """
        self.write("position fen " + fen)
        self.write(f"go nodes {nodes}" if nodes else f"go depth {depth}")
        score, n_nodes, best = None, None, ""
        while True:
            line = self.p.stdout.readline()
            if not line:
                raise RuntimeError("engine died during search")
            if line.startswith("bestmove"):
                best = line.split()[1] if len(line.split()) > 1 else ""
                break
            if not line.startswith("info "):
                continue
            words = line.split()
            if "score" in words:
                i = words.index("score")
                kind = words[i + 1]
                if kind == "cp":
                    score = ("cp", int(words[i + 2]))
                elif kind == "mate":
                    score = ("mate", int(words[i + 2]))
            if "nodes" in words:
                n_nodes = int(words[words.index("nodes") + 1])
        if score is None:
            raise RuntimeError(f"no score for {fen}")
        kind, val = score
        cp = val if kind == "cp" else mate_to_cp(val)
        return cp, n_nodes, best

    def quit(self):
        try:
            self.write("quit")
            self.p.wait(timeout=30)
        except Exception:
            self.p.kill()


def game_positions(rec):
    """FENs (one per position, starting at ply 0), the played UCI moves and
    their SAN, which the report uses to name a move whose label moved."""
    if rec.get("sans"):
        board = chess.Board()
        fens, ucis, sans = [board.fen()], [], []
        for san in rec["sans"]:
            mv = board.parse_san(san)
            ucis.append(mv.uci())
            sans.append(board.san(mv))
            board.push(mv)
            fens.append(board.fen())
        return fens, ucis, sans
    game = chess.pgn.read_game(io.StringIO(rec["pgn"]))
    if game is None or game.errors:
        raise RuntimeError("pgn parse")
    board = game.board()
    fens, ucis, sans = [board.fen()], [], []
    for mv in game.mainline_moves():
        ucis.append(mv.uci())
        sans.append(board.san(mv))
        board.push(mv)
        fens.append(board.fen())
    return fens, ucis, sans


def run_game(task):
    rec, mode, depth, nodes_budget, hash_mb, engine_path, threads = task
    gid = rec["id"]
    try:
        fens, ucis, sans = game_positions(rec)
    except Exception as exc:
        return {"id": gid, "error": f"moves: {exc}"}
    eng = Uci(engine_path, hash_mb, threads)
    try:
        if mode == "warm":
            eng.newgame()
        cps, nodes, best = [], [], []
        for i, fen in enumerate(fens):
            if mode == "cold":
                eng.newgame()
            cp, n, bm = eng.search(fen, depth, nodes_budget)
            # UCI scores are from the side to move; carry them as White sees
            # them, which is what ::reviewreport::evalSeries hands accuracy.tcl.
            white = cp if i % 2 == 0 else -cp
            cps.append(int(white))
            nodes.append(n)
            best.append(bm)
    except Exception as exc:
        return {"id": gid, "error": f"engine: {exc}"}
    finally:
        eng.quit()
    return {"id": gid, "mode": mode, "depth": depth if not nodes_budget else 0,
            "nodes_budget": nodes_budget, "hash": hash_mb,
            "white_cps": cps, "nodes": nodes, "best": best,
            "sans": sans, "ucis": ucis, "plies": len(fens) - 1}


def load_done(path):
    done = {}
    if not os.path.exists(path):
        return done
    with open(path) as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            try:
                rec = json.loads(line)
            except json.JSONDecodeError:
                continue
            if "white_cps" in rec:
                done[rec["id"]] = rec
    return done


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--engine", default="/usr/bin/stockfish")
    ap.add_argument("--corpus", action="append", required=True)
    ap.add_argument("--mode", choices=["cold", "warm"], required=True)
    ap.add_argument("--depth", type=int, default=18)
    ap.add_argument("--nodes", type=int, default=0,
                    help="a fixed node budget instead of a depth: the same work "
                         "in both passes, so only the hash state differs")
    ap.add_argument("--hash", type=int, default=16)
    ap.add_argument("--threads", type=int, default=1,
                    help="search threads; 1 is deterministic, >1 varies with "
                         "thread timing because the TT is shared and racy")
    ap.add_argument("--workers", type=int, default=10)
    ap.add_argument("--ids", default="",
                    help="file of game ids, one per line: an explicit subsample")
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    games = []
    for path in args.corpus:
        payload = json.load(open(path))
        for g in payload["games"]:
            g = dict(g)
            g.setdefault("source", os.path.basename(path))
            games.append(g)
    if args.ids:
        wanted = {x.strip() for x in open(args.ids).read().split() if x.strip()}
        games = [g for g in games if str(g["id"]) in wanted]
    done = load_done(args.out)
    todo = [g for g in games if g["id"] not in done]
    print(f"{len(games)} games, {len(done)} done, {len(todo)} to run",
          file=sys.stderr, flush=True)

    version = subprocess.run([args.engine], input="quit\n", text=True,
                             capture_output=True).stdout.splitlines()
    print("engine:", version[0] if version else "?", file=sys.stderr, flush=True)

    tasks = [(g, args.mode, args.depth, args.nodes, args.hash, args.engine,
              args.threads) for g in todo]
    t0, n = time.time(), 0
    with open(args.out, "a") as out, mp.Pool(args.workers) as pool:
        for rec in pool.imap_unordered(run_game, tasks):
            out.write(json.dumps(rec) + "\n")
            out.flush()
            n += 1
            if n % 10 == 0:
                el = time.time() - t0
                print(f"{n}/{len(tasks)} games, {el:.0f}s, {el / n:.1f}s/game",
                      file=sys.stderr, flush=True)

    done = load_done(args.out)
    bad = [g["id"] for g in games if g["id"] not in done]
    meta = {"engine": args.engine, "engine_version": version[:1], "mode": args.mode,
            "depth": args.depth if not args.nodes else None, "nodes": args.nodes or None,
            "hash_mb": args.hash, "threads": args.threads,
            "games": len(games), "done": len(done), "failed": bad,
            "corpora": args.corpus}
    with open(args.out + ".meta.json", "w") as f:
        json.dump(meta, f, indent=1)
    print(f"done {len(done)}/{len(games)}; missing {len(bad)}", file=sys.stderr)


if __name__ == "__main__":
    main()
