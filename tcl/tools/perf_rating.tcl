# Copyright (C) 2026 Hugh Whelan
# SPDX-License-Identifier: GPL-2.0-or-later
#
# perf_rating.tcl -- the performance rating the report prints, and nothing else.
#
# The number answers one question: "based on the moves of this game, what rating
# does this play suggest?" It is computed from the moves alone. A rating in the
# PGN header is not read here and cannot change the answer -- the calibration
# corpus that fits the table needed ratings as ground truth; the report does not.
#
# The statistic is the expected score given away:
#
#   E(p) = ::accuracy::winPercent(eval at p) / 100
#   d_i  = max(0, E(best at p_i) - E(position after the move played))
#   ESL  = sum of d_i over the player's own moves        (expected-score points)
#
# It is additive on purpose. Accuracy pushes the same win%-point gap through an
# exponential (103.1668*exp(-0.04354*gap) - 3.1669) and averages the moves with
# volatility weights and a harmonic mean, so equal steps of accuracy are not
# equal amounts of expected score: 39 one-point losses plus one fifty-point loss
# cost 0.89 expected-score points against 0.40 for forty one-point losses, while
# the app's accuracy moves between 95.60 and 80.39 across the same pair -- the
# tail that separates players is not linear in the number the report shows.
# The per-move ratio E_after/E_best is rejected for the same reason in decided
# positions: at E_best = 0.05 a drop to 0.03 is 0.02 of expected score, and the
# ratio form calls it a 40% collapse of a position that was already lost.
#
# The table below is the calibration, fitted offline. It is the study's result
# and is NOT the figure the report prints: the study sampled one stratum per
# band of the review's seven-band ladder, and on player-disjoint held-out folds
# the fitted table's median prediction does not separate the bands at the
# review's 150 ms budget (a plateau 1860-1952 across the six populated bands,
# adjacent gaps 25-45 Elo). The pre-registered rule therefore keeps
# ::reviewreport::estimateElo as the display. docs/performance-rating.md carries
# the corpus, the folds, the per-band medians and the verdict.
#
# The table stays in the module as the study's fitted result: a re-fit replaces
# the rows and nothing else, and no coefficients live in this file.
#
# Outside the fitted range the table clamps at its ends, and a clamp is not a
# measurement -- so the module also says where the fitted range is (`range`,
# `measured`). Anything that prints this table must print the number with that
# range: a reader is owed the difference between an interpolation between
# measured rows and the last row asserted for a game the corpus never saw.

namespace eval ::perfrating {
    # {expected-score loss per move, rating}: non-increasing in the loss.
    #
    # Fitted on 360 caissabase_2022_12_24 games, 60 from each populated band of
    # the review's ladder (improver 800-1199 through grandmaster 2401+), both
    # players inside the same band, at least 40 plies, one evaluation per
    # position with Stockfish 19 at movetime 150, MultiPV 1, 1 thread, 16 MB
    # hash -- 720 player-games -- by isotonic regression on player-disjoint
    # 5-fold splits, averaged over 10 repeats, rounded to the display's 25 and
    # re-monotonised. Held out: MAE 429.2 for this statistic against 454.2 for
    # ::reviewreport::estimateElo on the same folds; ACPL alone is 417.8, so the
    # statistic is not the best predictor on this corpus either. docs/performance-rating.md
    # carries the corpus, the folds and the table of comparisons.
    #
    # The beginner band (below 800) has no rated game in the database -- a PGN
    # rating of 0 means "no rating", and the 580k 0-799 games are unrated -- so
    # there is nothing below 800 to fit. The fitted range starts at the table's
    # bottom row, not at a floor inherited from a stronger population, and it is
    # still a clamp below that row.
    variable TABLE {
        {0.0000 2350}
        {0.0025 2350}
        {0.0050 2250}
        {0.0075 2000}
        {0.0100 2000}
        {0.0125 2000}
        {0.0150 1950}
        {0.0200 1925}
        {0.0250 1850}
        {0.0300 1750}
        {0.0400 1750}
        {0.0500 1650}
        {0.0600 1650}
        {0.0800 1275}
        {0.1000 1150}
    }
    # Displayed at the table's own resolution: a rating to the nearest 25.
    variable BIN 25
}

# Load the app's win% function if the caller has not. The configured path is
# only joined when the global exists: a bare `tclsh` sourcing this module has no
# ::scidTclDir, and reading it there would abort the block before the
# sibling-file fallback below ever ran.
if {[llength [info commands ::accuracy::winPercent]] == 0} {
    set _perfrating_candidates {}
    if {[info exists ::scidTclDir]} {
        lappend _perfrating_candidates [file join $::scidTclDir tools accuracy.tcl]
    }
    lappend _perfrating_candidates [file join [file dirname [info script]] accuracy.tcl]
    foreach f $_perfrating_candidates {
        if {[file exists $f]} { catch { source -encoding utf-8 $f } ; break }
    }
    unset _perfrating_candidates
}

proc ::perfrating::table {} {
    variable TABLE
    return $TABLE
}

# The line's wording. The report block is English today; the label still goes
# through the translation table so the one user-visible string this feature adds
# is translatable like every other, and falls back to the English text in a
# tclsh harness where language.tcl is not loaded.
proc ::perfrating::label {} {
    if {[llength [info commands tr]]} {
        set t [tr ReviewEstimatedRating]
        if {$t ne "ReviewEstimatedRating"} { return $t }
    }
    return "performance rating (from this game)"
}

proc ::perfrating::tableMonotone {} {
    variable TABLE
    set last 1.0e9
    foreach row $TABLE {
        lassign $row x y
        if {$y > $last} { return 0 }
        set last $y
    }
    return 1
}

# The ratings at the table's two ends: the range the corpus measured. Anything
# outside it is a clamp, not an interpolation between measured rows.
proc ::perfrating::range {} {
    variable TABLE
    return [list [lindex [lindex $TABLE end] 1] [lindex [lindex $TABLE 0] 1]]
}

# Whether a loss per move was measured by the corpus: the table read at this
# value is an interpolation between its rows rather than its last row repeated.
# Above the top row the answer is yes -- the top row IS the fitted answer for a
# game that gave away nothing, and a negative figure there is search noise, not
# a better-than-perfect game. Below the last row the table can only say "at
# least this bad", and the report words the number that way.
proc ::perfrating::measured {eslPerMove} {
    variable TABLE
    set x [expr {double($eslPerMove)}]
    return [expr {$x <= [lindex [lindex $TABLE end] 0]}]
}

# The moves of one side that carry an evaluation. A ply the pass has no verdict
# for is not a measured move: scored as a perfect one it would pull every
# estimate up. Every judged ply is counted, whatever its label -- the fit's ESL
# is summed over exactly the plies the pass evaluated, so the display has to
# count the same ones or the table would be read at the wrong place on its axis.
proc ::perfrating::measuredMoves {moves side} {
    set out {}
    foreach m $moves {
        if {[dict get $m side] ne $side} { continue }
        if {[dict get $m eval_before_white] eq "" || [dict get $m eval_after_white] eq ""} {
            continue
        }
        lappend out $m
    }
    return $out
}

# The calibration's pair: the evaluation before the move, and an INDEPENDENT
# evaluation of the position the move reaches. The pass searches every position,
# so the successor's own figure is the next ply's `before` -- exactly the
# consecutive positions the fit scored, `cps[i-1]` and `cps[i]`.
#
# The verdict's `after` is a different number: the root search's ranked score for
# the played move, which is the right input for a label (one search, so the drop
# it measures is not search noise) but is `before` by construction whenever the
# move is the engine's, which would read a best move as costing nothing at all.
#
# Keyed by ply, not by list position: a ply the pass has no verdict for is absent
# from the list, and its predecessor must lose its successor rather than pair
# with the position two moves later.
proc ::perfrating::pairs {moves side} {
    set at {}
    foreach m $moves {
        if {![dict exists $m ply]} { continue }
        dict set at [dict get $m ply] [dict get $m eval_before_white]
    }
    set out {}
    foreach m $moves {
        if {[dict get $m side] ne $side} { continue }
        if {![dict exists $m ply]} { continue }
        set before [dict get $m eval_before_white]
        if {$before eq ""} { continue }
        # The move carries its own successor evaluation when `collect` had the
        # pass's search of the reached position; the ply map is the fallback for
        # callers that build only the pair. The last move of a game has no `next`
        # record, which is why the carried field is the primary source.
        set after ""
        if {[dict exists $m eval_successor_white]} {
            set after [dict get $m eval_successor_white]
        }
        if {$after eq ""} {
            set next [expr {[dict get $m ply] + 1}]
            if {[dict exists $at $next]} { set after [dict get $at $next] }
        }
        if {$after eq ""} { continue }
        lappend out [list $before $after]
    }
    return $out
}

# Expected score given away with these moves, in expected-score points (0..1
# scale, summed): the fit's feature, over the fit's pairs.
proc ::perfrating::esl {moves side} {
    set sum 0.0
    foreach pair [pairs $moves $side] {
        lassign $pair before after
        set eb [::accuracy::winPercent $before]
        set ea [::accuracy::winPercent $after]
        if {$side eq "black"} { set gap [expr {$ea - $eb}] } else { set gap [expr {$eb - $ea}] }
        if {$gap > 0} { set sum [expr {$sum + $gap / 100.0}] }
    }
    return $sum
}

# Expected score kept, as a percentage of the expected score that was on offer:
# a ratio of sums, not a mean of per-move ratios, which is the form that breaks
# where E_best is 0. This is the statistic's own quality check and a figure the
# calibration reads; the report does not print it.
proc ::perfrating::keptPercent {moves side} {
    set offered 0.0
    set kept 0.0
    foreach m [measuredMoves $moves $side] {
        set before [dict get $m eval_before_white]
        set after [dict get $m eval_after_white]
        set eb [::accuracy::winPercent $before]
        set ea [::accuracy::winPercent $after]
        if {$side eq "black"} { set eb [expr {100.0 - $eb}] ; set ea [expr {100.0 - $ea}] }
        if {$eb <= 0.0} { continue }
        set offered [expr {$offered + $eb}]
        set kept [expr {$kept + $ea}]
    }
    if {$offered <= 0.0} { return "" }
    return [expr {100.0 * $kept / $offered}]
}

# The table read at one value: interpolated between its rows, clamped at both
# ends, and rounded to the bin the report displays.
proc ::perfrating::estimate {eslPerMove} {
    variable TABLE
    variable BIN
    set x [expr {double($eslPerMove)}]
    set first [lindex $TABLE 0]
    set last [lindex $TABLE end]
    if {$x <= [lindex $first 0]} {
        set y [lindex $first 1]
    } elseif {$x >= [lindex $last 0]} {
        set y [lindex $last 1]
    } else {
        set y [lindex $last 1]
        set prev $first
        foreach row $TABLE {
            if {$x <= [lindex $row 0]} {
                lassign $prev x0 y0
                lassign $row x1 y1
                if {$x1 == $x0} {
                    set y $y1
                } else {
                    set y [expr {$y0 + ($y1 - $y0) * ($x - $x0) / ($x1 - $x0)}]
                }
                break
            }
            set prev $row
        }
    }
    return [expr {round($y / $BIN) * $BIN}]
}

# Everything the report needs about one side's play: the rating, the loss per
# move it was read at, and whether that reading was measured or clamped. The
# report decides how to word the number from `measured`; it never recomputes the
# figure, so there is still exactly one estimate per player.
proc ::perfrating::detailFor {moves side} {
    set n [llength [pairs $moves $side]]
    if {$n == 0} {
        return [dict create rating "" esl "" moves 0 measured 0 range [range]]
    }
    set per [expr {[esl $moves $side] / $n}]
    return [dict create rating [estimate $per] esl $per moves $n \
        measured [measured $per] range [range]]
}

# The rating this side's play suggests, or "" when the pass measured none of
# its moves.
proc ::perfrating::estimateFor {moves side} {
    return [dict get [detailFor $moves $side] rating]
}
