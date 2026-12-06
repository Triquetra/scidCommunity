#!/usr/bin/env python3
"""Draw the beginner-band corpus out of a Lichess standard rated dump.

caissabase has no rated game with both players under 800 (they are unrated in
that base), so the bottom rung of the review's ladder has never been measured.
Lichess does rate those games. This script streams one month of

    https://database.lichess.org/standard/lichess_db_standard_rated_<month>.pgn.zst

through `zstd -dc` (no extraction) and keeps two slices:

  * beginner: both players rated below 800, both ratings real (no "?" provisional);
  * seam:     both players rated 1200-1599 -- the same band caissabase covers,
              so the two sources can be checked against each other before any
              number from Lichess is used.

Selection, fixed before the run:

  * standard, rated, decided (1-0 / 0-1 / 1/2-1/2), at least --min-plies plies;
  * time control with a base of at least --min-base seconds (bullet and
    ultrabullet excluded: at 150 ms per position the engine would be measuring
    the clock, not the player);
  * uniform reservoir per slice over every game scanned, so the kept games are
    spread over the whole scanned span instead of being the first few minutes.

Provenance travels with every row: source, month, Lichess game id and the
Lichess ratings. Lichess ratings are Glicko-2 and are not the FIDE/national
scale the ladder is written in; the seam slice exists to test that, not to
assume it.
"""
import argparse
import json
import re
import sys
import time

HEADER = re.compile(r'^\[(\w+)\s+"(.*)"\]\s*$')
COMMENT = re.compile(r"\{[^}]*\}")
MOVE_NO = re.compile(r"\d+\.+")
RESULT = re.compile(r"^(1-0|0-1|1/2-1/2|\*)$")

KEEP_HEADERS = ("Event", "Site", "Date", "Round", "White", "Black", "Result",
                "WhiteElo", "BlackElo", "TimeControl", "ECO", "Opening",
                "Termination", "UTCDate", "UTCTime", "Variant")


def rated_elo(value):
    """A Lichess Elo is an integer, or 'NNNN?' while provisional. Provisional
    ratings are not a rating yet, so they are dropped rather than floored."""
    if not value or value.endswith("?"):
        return None
    try:
        return int(value)
    except ValueError:
        return None


def tc_base(value):
    """Base seconds of a Lichess TimeControl, or None for correspondence."""
    if not value or "/" in value:
        return None
    try:
        return int(value.split("+")[0])
    except ValueError:
        return None


def wanted(h):
    """Cheap pre-filter, decided before the movetext is read."""
    if not h.get("Event", "").startswith("Rated"):
        return False
    if h.get("Variant", "Standard") not in ("Standard", ""):
        return False
    if rated_elo(h.get("WhiteElo")) is None or rated_elo(h.get("BlackElo")) is None:
        return False
    return True


def parse_games(stream, count):
    """Yield (headers, movetext) for candidate games only.

    A game's headers arrive before its moves, so whether the movetext is worth
    keeping is known before any of it arrives; non-candidates are dropped a
    line at a time instead of being joined and then discarded. count[0]
    receives the number of games seen. A '[' line starts a new game only when
    the current header block is over -- inside the header block it is another
    header.
    """
    headers, buf, keep, in_moves = {}, [], False, False
    for line in stream:
        if line[:1] == "[":
            if headers and in_moves:
                count[0] += 1
                if keep:
                    yield headers, "".join(buf)
                headers, buf, keep, in_moves = {}, [], False, False
            m = HEADER.match(line)
            if m:
                headers[m.group(1)] = m.group(2)
        elif headers:
            if not in_moves:
                if not line.strip():
                    continue          # the blank line after the header block
                in_moves = True
                keep = wanted(headers)
            if keep:
                buf.append(line)
    if headers:
        count[0] += 1
        if keep:
            yield headers, "".join(buf)


def ply_count(movetext):
    text = COMMENT.sub(" ", movetext)
    text = MOVE_NO.sub(" ", text)
    return sum(1 for tok in text.split() if not RESULT.match(tok))


class Reservoir:
    """Uniform sample of at most k items over the stream, deterministic seed."""

    def __init__(self, k, rng):
        self.k, self.rng, self.items, self.seen = k, rng, [], 0

    def offer(self, item):
        self.seen += 1
        if len(self.items) < self.k:
            self.items.append(item)
        else:
            j = self.rng.randrange(self.seen)
            if j < self.k:
                self.items[j] = item


def render_pgn(headers, movetext):
    lines = [f'[{k} "{headers[k]}"]' for k in KEEP_HEADERS if k in headers]
    for k, v in headers.items():
        if k not in KEEP_HEADERS:
            lines.append(f'[{k} "{v}"]')
    return "\n".join(lines) + "\n\n" + movetext.strip() + "\n"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--month", required=True, help="e.g. 2026-11")
    ap.add_argument("--min-plies", type=int, default=40)
    ap.add_argument("--min-base", type=int, default=180)
    ap.add_argument("--beginner-max", type=int, default=300)
    ap.add_argument("--seam-max", type=int, default=300)
    ap.add_argument("--scan-games", type=int, default=0,
                    help="stop after this many games (0 = the whole stream)")
    ap.add_argument("--max-seconds", type=float, default=0,
                    help="stop after this wall-clock budget (0 = no limit)")
    ap.add_argument("--seed", type=int, default=20261206)
    ap.add_argument("--probe", action="store_true",
                    help="report rates only, write nothing")
    ap.add_argument("--out", default="data/corpus-lichess.json")
    args = ap.parse_args()

    import random
    rng = random.Random(args.seed)
    beginner = Reservoir(args.beginner_max, rng)
    seam = Reservoir(args.seam_max, rng)

    stats: dict = {"games": 0, "rated_standard": 0, "decided": 0, "long": 0,
                   "tc_ok": 0, "beginner_seen": 0, "seam_seen": 0}
    count = [0]
    started = time.time()
    stopped = "end of stream"

    def finish():
        stats["games"] = count[0]
        stats["seconds"] = round(time.time() - started, 1)
        stats["stopped"] = stopped
        out = {"source": f"lichess_db_standard_rated_{args.month}.pgn.zst",
               "month": args.month,
               "url": ("https://database.lichess.org/standard/"
                       f"lichess_db_standard_rated_{args.month}.pgn.zst"),
               "selection": {"rated": True, "standard": True, "both_in_band": True,
                             "min_plies": args.min_plies,
                             "min_base_seconds": args.min_base,
                             "results": ["1-0", "0-1", "1/2-1/2"],
                             "sampling": "uniform reservoir per slice over every "
                                         "game scanned (dump order is chronological)"},
               "seed": args.seed, "stats": stats, "games": []}
        for band, res in (("beginner", beginner), ("seam", seam)):
            for g in sorted(res.items, key=lambda g: g["id"]):
                g["band"] = band
                out["games"].append(g)
        for i, g in enumerate(out["games"], 1):
            g["id"] = i
        if args.probe:
            print(json.dumps(stats, indent=1))
            print("kept: beginner %d seam %d"
                  % (len(beginner.items), len(seam.items)))
            return
        with open(args.out, "w") as f:
            json.dump(out, f, indent=1)
        print(json.dumps(stats), file=sys.stderr)
        print("wrote %d games (%d beginner, %d seam) to %s"
              % (len(out["games"]), len(beginner.items), len(seam.items), args.out),
              file=sys.stderr)

    try:
        for headers, movetext in parse_games(sys.stdin, count):
            stats["rated_standard"] += 1
            if headers.get("Result") not in ("1-0", "0-1", "1/2-1/2"):
                continue
            stats["decided"] += 1
            base = tc_base(headers.get("TimeControl"))
            if base is None or base < args.min_base:
                continue
            stats["tc_ok"] += 1
            plies = ply_count(movetext)
            if plies < args.min_plies:
                continue
            stats["long"] += 1
            welo, belo = int(headers["WhiteElo"]), int(headers["BlackElo"])

            def row(band):
                md = {"welo": welo, "belo": belo,
                      "white": headers.get("White", ""),
                      "black": headers.get("Black", ""),
                      "result": headers.get("Result", "*"),
                      "event": headers.get("Event", ""),
                      "date": headers.get("UTCDate") or headers.get("Date", ""),
                      "site": headers.get("Site", ""), "eco": headers.get("ECO", ""),
                      "opening": headers.get("Opening", ""),
                      "timecontrol": headers.get("TimeControl", ""),
                      "termination": headers.get("Termination", ""), "plies": plies}
                return {"id": headers.get("Site", "").rsplit("/", 1)[-1],
                        "band": band, "metadata": md,
                        "pgn": render_pgn(headers, movetext)}

            if welo < 800 and belo < 800:
                stats["beginner_seen"] += 1
                beginner.offer(row("beginner"))
            elif 1200 <= welo <= 1599 and 1200 <= belo <= 1599:
                stats["seam_seen"] += 1
                seam.offer(row("seam"))

            if count[0] % 100000 == 0:
                print("scanned %d games, %d beginner, %d seam, %.0fs"
                      % (count[0], stats["beginner_seen"], stats["seam_seen"],
                         time.time() - started), file=sys.stderr)
            if args.scan_games and count[0] >= args.scan_games:
                stopped = f"--scan-games {args.scan_games}"
                break
            if args.max_seconds and time.time() - started >= args.max_seconds:
                stopped = f"--max-seconds {args.max_seconds}"
                break
    except (KeyboardInterrupt, BrokenPipeError):
        stopped = "interrupted"
    finish()


if __name__ == "__main__":
    main()
