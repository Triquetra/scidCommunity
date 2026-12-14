#!/usr/bin/env python3
"""Draw the owner's own reviewed games out of his database, and the one
standalone PGN the review work was reported on.

    python3 extract_owner.py --scid <built scidCommunity> \
        --db /path/to/MyGames.si4 --annotated 8 --min-plies 40 \
        --pgn /path/to/game.pgn --out data/owner.json

Two differences from the band corpus:

  * Selection is "games the review has already annotated", because those are
    the ones whose printed accuracy, ACPL and label tallies a change to the
    score ceiling would move. A game with a `{[Game review]` block or any
    `[%eval` token counts as annotated.
  * A game's PGN is copied off a Windows-mounted Scid database, and one game
    in the owner's file carries a byte that is not UTF-8 -- the headless API
    aborts the whole process serializing it (nlohmann throws on invalid UTF-8,
    `json.exception.type_error.316`). So this reader reconnects after the API
    dies, records the id as unreadable and moves on; the corpus keeps `skipped`
    so the gap is visible rather than silent.

The standalone PGN is read with its comments stripped to the mainline, so the
study evaluates the same moves a reader sees.
"""
import argparse
import json
import os
import re
import subprocess
import sys

GOOD_RESULTS = {"1-0", "0-1", "=-="}


class Headless:
    def __init__(self, scid):
        self.scid = scid
        self.id = 0
        self.p = None
        self.connect()

    def connect(self):
        self.p = subprocess.Popen([self.scid, "--headless"], stdin=subprocess.PIPE,
                                  stdout=subprocess.PIPE, text=True, bufsize=1,
                                  errors="replace")
        self.call("get_version")

    def call(self, method, **params):
        self.id += 1
        req = {"jsonrpc": "2.0", "id": self.id, "method": method, "params": params}
        if self.p.poll() is not None:
            raise RuntimeError("headless API is not running")
        self.p.stdin.write(json.dumps(req) + "\n")
        self.p.stdin.flush()
        line = self.p.stdout.readline()
        if not line:
            raise RuntimeError("headless API died")
        return json.loads(line)["result"]

    def close(self):
        try:
            self.p.stdin.close()
        except Exception:
            pass
        try:
            self.p.wait(timeout=30)
        except Exception:
            self.p.kill()


def annotated(pgn):
    return "[Game review]" in pgn or "[%eval" in pgn


def mainline(pgn_text):
    """The PGN's mainline move text, comments and variations removed."""
    body = []
    started = False
    for line in pgn_text.splitlines():
        if not started:
            if re.match(r"^\s*\[", line) or line.strip() == "":
                continue
            started = True
        body.append(line)
    text = " ".join(body)
    # strip {comments}, (variations), ; line comments and NAGs
    out, depth_curly, depth_paren = [], 0, 0
    for ch in text:
        if ch == "{":
            depth_curly += 1
        elif ch == "}":
            depth_curly = max(0, depth_curly - 1)
        elif ch == "(":
            depth_paren += 1
        elif ch == ")":
            depth_paren = max(0, depth_paren - 1)
        elif depth_curly == 0 and depth_paren == 0:
            out.append(ch)
    text = "".join(out)
    text = re.sub(r"\$\d+", " ", text)
    text = re.sub(r"\d+\.(\.\.)?", " ", text)          # move numbers
    text = re.sub(r"\*|1-0|0-1|1/2-1/2", " ", text)   # result tokens
    toks = [t for t in text.split() if re.match(r"^[A-Za-z][A-Za-z0-9+#=/-]*$", t)]
    return toks


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--scid", required=True)
    ap.add_argument("--db", default="")
    ap.add_argument("--annotated", type=int, default=8)
    ap.add_argument("--min-plies", type=int, default=40)
    ap.add_argument("--pgn", default="", help="a standalone PGN to include verbatim")
    ap.add_argument("--out", default="data/owner.json")
    args = ap.parse_args()

    games, skipped = [], []
    if args.db:
        h = Headless(args.scid)
        handle = h.call("db_open", path=args.db, type="SCID4", readonly=True)["handle"]
        info = h.call("db_info", handle=handle)
        print(info, file=sys.stderr)
        ids = h.call("db_search", handle=handle,
                     length=f"{args.min_plies} 400").get("matches") or []
        print(f"{len(ids)} games of at least {args.min_plies} plies", file=sys.stderr)
        for gid in ids:
            if len(games) >= args.annotated:
                break
            for attempt in (0, 1):
                try:
                    g = h.call("game_get", handle=handle, id=gid)
                except Exception as exc:
                    # The API aborted serializing this game; restart and skip it.
                    print(f"id {gid}: unreadable ({exc})", file=sys.stderr)
                    skipped.append(gid)
                    try:
                        h.close()
                    except Exception:
                        pass
                    h = Headless(args.scid)
                    handle = h.call("db_open", path=args.db, type="SCID4",
                                    readonly=True)["handle"]
                    break
                md = g["metadata"]
                if md.get("result") not in GOOD_RESULTS:
                    break
                if not annotated(g["pgn"]):
                    break
                games.append({"id": f"owner-{gid}", "band": "owner",
                              "metadata": md, "pgn": g["pgn"]})
                print(f"id {gid}: {md.get('white')} - {md.get('black')}",
                      file=sys.stderr)
                break
        h.close()

    if args.pgn:
        raw = open(args.pgn, encoding="utf-8", errors="replace").read()
        moves = mainline(raw)
        games.append({"id": "owner-2026-12-05", "band": "owner",
                      "metadata": {"white": "Komanetz, Victoria",
                                   "black": "Crandall, David",
                                   "date": "2026.12.05", "result": "0-1"},
                      "pgn": raw, "sans": moves})
        print(f"standalone PGN: {len(moves)} mainline moves", file=sys.stderr)

    payload = {"source": args.db, "selection": {"min_plies": args.min_plies,
               "annotated_only": True, "games": args.annotated},
               "skipped": skipped, "games": games}
    with open(args.out, "w") as f:
        json.dump(payload, f)
    print(f"wrote {args.out}: {len(games)} games, {len(skipped)} skipped",
          file=sys.stderr)


if __name__ == "__main__":
    main()
