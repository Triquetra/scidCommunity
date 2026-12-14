## Threads: the price of a reproducible review

The review pass reads Threads and Hash from the engine preset (`game_review.tcl:304-330`,
capped at 8). The study above ran everything at Threads 1 for a reason: the
transposition table is **one table shared by every thread**, and Stockfish leaves the
accesses racy on purpose — `tt.h`: *"we even allow racy updates between threads to and
from the TT, as taking the time to synchronize access would cost thinking time and thus
Elo."* A multi-threaded search is therefore not reproducible even from an empty table.

Measured on this machine (Ryzen 7 2700X, WSL2, Stockfish 19).

**Reproducibility, at a fixed 60 000-node budget, 44 games (88 game-sides), 3244 judged
moves, shipped ceiling 2000:**

| arm | sides | mean accuracy | ACPL | perf rating | best / exc / good / inacc / mist / blunder |
|---|---|---|---|---|---|
| threads 1 | 88 | 83.25 | 40.0 | 1685 | 702 / 427 / 343 / 180 / 92 / 0 |
| threads 1, repeat | 88 | 83.25 | 40.0 | 1685 | 702 / 427 / 343 / 180 / 92 / 0 |
| threads 4 | 88 | 83.23 | 40.7 | 1657 | 696 / 409 / 373 / 192 / 87 / 0 |
| threads 4, repeat | 88 | 83.13 | 40.2 | 1669 | 700 / 431 / 351 / 174 / 91 / 0 |
| threads 8 | 88 | 83.34 | 40.3 | 1670 | 714 / 402 / 359 / 181 / 88 / 0 |

| comparison | judged moves whose label differs | game-sides moving >0.5 accuracy | accuracy mean \|Δ\| / max | ACPL mean \|Δ\| | perf rating mean \|Δ\| |
|---|---|---|---|---|---|
| threads 1 vs its repeat | **0 (0.0%)** | 0.0% | 0.00 / 0.00 | 0.0 | 0 |
| threads 4 vs its repeat | 814 (25.1%) | 60.2% | 0.81 / 3.64 | 2.5 | 56 |
| threads 1 vs 4 | 851 (26.2%) | 70.5% | 1.04 / 7.41 | 3.2 | 72 |
| threads 1 vs 8 | 820 (25.3%) | 80.7% | 1.34 / 8.77 | 3.7 | 78 |
| threads 4 vs 8 | 819 (25.2%) | 60.2% | 0.86 / 3.36 | 2.8 | 60 |

One move in four changes its word between two runs of the same engine at four threads,
and one in four again when the thread count changes. At one thread there is no movement
at all: the repeat is identical to the last digit.

**Time, and the reason it is not a trade-off.** Lazy SMP searches different trees per
thread, so a fixed *depth* costs far more *nodes*. One position, `go depth 22`, 512 MB
hash, the preset's size:

| threads | wall | nodes | throughput |
|---|---|---|---|
| 1 | 6.4 s | 2.3 M | 360 kn/s |
| 4 | 13.2 s | 19.3 M | 1458 kn/s |

Four threads buy 4× the throughput and spend 8.4× the nodes, so they are **2.1× slower**
at the same depth. The same shape at depth 18 over three games, one game at a time, with
a 64 MB hash: 187 s / 292 s / 416 s for 1 / 4 / 8 threads (336 k / 1.95 M / 3.99 M nodes
per position). The node counts are load-independent; the wall times were taken while the
machine carried other work, and they run in the same direction as the nodes.

**So for the pass, one thread is not the cautious setting — it is the fast one.** It
removes a quarter of the label churn and the ~1 accuracy point / ~70 Elo of run-to-run
wobble, and it finishes sooner at the depths the pass uses. The pass is per-game and
runs in the background, so the single thread costs nothing a reader sees.

**Where this is weak.** The depth-22 timing is one position; the depth-18 corpus timing
is three games; the 60 000-node arms are a cheap budget, not the pass's own limits. A
machine with more cores or a deeper preset may scale better, so the *time* claim should
be re-measured on the machine that will run the pass. The *reproducibility* claim does
not depend on any of that: it follows from the shared racy table and is confirmed by the
zero-difference repeat.
