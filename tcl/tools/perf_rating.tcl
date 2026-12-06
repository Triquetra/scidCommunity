# Copyright (C) 2026 Hugh Whelan
# SPDX-License-Identifier: GPL-2.0-or-later
#
# perf_rating.tcl -- the performance rating the report prints, and nothing else.
#
# The number answers one question: "based on the moves of this game, what rating
# does this play suggest?" It is computed from the moves alone. A rating in the
# PGN header is not read here and cannot change the answer -- the calibration
# corpus that fitted the weights needed ratings as ground truth; the report does
# not.
#
# The estimator is a plain ridge over five per-game features, one global weight
# set, fitted on a corpus sampled from the review's seven level bands
# (scripts/performance-rating/ridge.py, docs/performance-rating.md). It replaces
# the accuracy+ACPL curve, which the same folds scored 57 Elo of MAE worse:
#
#   feature       what it measures
#   openingEsl    mean expected score given away on own moves 1-10
#   acpl          mean centipawn loss, capped at 300 as the report caps it
#   pieceRate15   share of own moves after move 15 that moved a piece
#   rate100       share of own moves that gave away >= 0.10 expected score
#   middleEsl     mean expected score given away on own moves 11-30
#
# The statistic underneath is the expected score given away:
#
#   E(p) = ::accuracy::winPercent(eval at p) / 100
#   d_i  = max(0, E(best at p_i) - E(position after the move played))
#
# It is additive on purpose. Accuracy pushes the same win%-point gap through an
# exponential (103.1668*exp(-0.04354*gap) - 3.1669) and averages the moves with
# volatility weights and a harmonic mean, so equal steps of accuracy are not
# equal amounts of expected score: 39 one-point losses plus one fifty-point loss
# cost 0.89 expected-score points against 0.40 for forty one-point losses, while
# the app's accuracy moves between 95.60 and 80.39 across the same pair -- the
# tail that separates players is not linear in the number the report shows.
#
# The weights below are data. No coefficients are computed here, and a re-fit
# from scripts/performance-rating/ridge.py replaces this block and nothing else.

namespace eval ::perfrating {
    # {feature coefficient mean sd}: the fit is on (value-mean)/sd, so the
    # module needs the training corpus's centre and spread, not just the
    # weights. One row per feature, in the order the fit used.
    #
    # Fitted on 720 player-games (360 caissabase games, 667 players, both
    # players in the same band, one stratum per band of the review's ladder) at
    # least 40 plies, Stockfish 19 at movetime 150, MultiPV 1, 1 thread, 16 MB
    # hash. Player-disjoint 5-fold, three repeats, penalty chosen on inner folds
    # of the training rows only. Held out: MAE 396.6 against 454.2 for
    # ::reviewreport::estimateElo and 442.0 for the training-fold mean. The
    # penalty is almost inert at this sample size (396.5 at alpha = 1, 397.9 at
    # alpha = 32), so the fit is effectively a least-squares line; it is still
    # shrunk, and a larger corpus is free to move the penalty.
    variable WEIGHTS {
        {openingEsl  -129.19107981 0.01304076 0.01103008}
        {acpl        -115.08208412 32.81453704 15.75785895}
        {pieceRate15   53.84611322 0.64801668 0.15543611}
        {rate100      118.48745747 0.05678689 0.04563835}
        {middleEsl   -92.16700960 0.02876120 0.01775704}
    }
    variable INTERCEPT 1893.459722

    # The review's scale: the curve's own domain, clamped at the same ends. A
    # linear fit extrapolates past it on very bad and on flawless play, and a
    # rating below 300 is not one this ladder has a word for.
    variable FLOOR 300
    variable CEIL 2900

    # The estimator's own held-out residuals, in Elo: median absolute error and
    # the 90th percentile. This is the measured interval, not a figure borrowed
    # from the curve. Nothing in the report prints it yet -- the printed form is
    # the owner's decision (docs/performance-rating.md).
    variable INTERVAL {377 753}

    # The ratings the corpus actually covers: the lowest Lichess beginner game
    # the audit measured, and the highest rated game the fit saw. Outside it the
    # answer is an extrapolation, and any wording that shows the number has to
    # say so rather than imply a measurement.
    variable MEASURED {400 2785}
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

proc ::perfrating::weights {} {
    variable WEIGHTS
    return $WEIGHTS
}

proc ::perfrating::intercept {} {
    variable INTERCEPT
    return $INTERCEPT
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

# The moves of one side that carry an evaluation. A ply the pass has no verdict
# for is not a measured move: scored as a perfect one it would pull every
# estimate up. Every judged ply is counted, whatever its label -- the fit's
# features are computed over exactly the plies the pass evaluated, so the
# display has to count the same ones or the weights would be read at the wrong
# place on their axes.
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

# The per-move series every feature is built from: {move number, expected score
# given away, centipawn loss, SAN} for each measured own move, in order.
#
# The move number is the game's own (White's first move is 1 for both sides), so
# "own moves 1-10" means the opening whatever the pass did or did not judge. A
# hole in the evaluation series is not renumbered: a book ply is a move that was
# played, it simply carries no loss.
proc ::perfrating::ownMoves {moves side} {
    set at {}
    foreach m $moves {
        if {![dict exists $m ply]} { continue }
        dict set at [dict get $m ply] [dict get $m eval_before_white]
    }
    set out {}
    foreach m $moves {
        if {[dict get $m side] ne $side} { continue }
        if {![dict exists $m ply]} { continue }
        set ply [dict get $m ply]
        set before [dict get $m eval_before_white]
        if {$before eq ""} { continue }
        set after ""
        if {[dict exists $m eval_successor_white]} {
            set after [dict get $m eval_successor_white]
        }
        if {$after eq ""} {
            set next [expr {$ply + 1}]
            if {[dict exists $at $next]} { set after [dict get $at $next] }
        }
        if {$after eq ""} { continue }
        set eb [::accuracy::winPercent $before]
        set ea [::accuracy::winPercent $after]
        if {$side eq "black"} {
            set gap [expr {max(0.0, ($ea - $eb) / 100.0)}]
            set cp [expr {min(300, max(0, $after - $before))}]
            set num [expr {$ply / 2}]
        } else {
            set gap [expr {max(0.0, ($eb - $ea) / 100.0)}]
            set cp [expr {min(300, max(0, $before - $after))}]
            set num [expr {($ply + 1) / 2}]
        }
        set san ""
        if {[dict exists $m san]} { set san [dict get $m san] }
        lappend out [list $num $gap $cp $san]
    }
    return $out
}

# The five features the fit is on, plus `n`, the measured-move count. A feature
# with no moves to average is the empty string: it is missing, not zero, and the
# score reads a missing feature at the fit's own centre (weight times zero).
proc ::perfrating::features {moves side} {
    set own [ownMoves $moves $side]
    set n [llength $own]
    set feat [dict create n $n openingEsl "" acpl "" pieceRate15 "" rate100 "" middleEsl ""]
    if {$n == 0} { return $feat }
    set cpSum 0.0
    set opening 0.0
    set openingN 0
    set middle 0.0
    set middleN 0
    set big 0
    set late 0
    set latePiece 0
    foreach mv $own {
        lassign $mv num gap cp san
        set cpSum [expr {$cpSum + $cp}]
        if {$gap >= 0.10} { incr big }
        if {$num <= 10} {
            set opening [expr {$opening + $gap}]
            incr openingN
        }
        if {$num >= 11 && $num <= 30} {
            set middle [expr {$middle + $gap}]
            incr middleN
        }
        if {$num > 15} {
            incr late
            if {$san ne "" && [string first [string index $san 0] "NBRQ"] >= 0} {
                incr latePiece
            }
        }
    }
    dict set feat acpl [expr {$cpSum / $n}]
    dict set feat rate100 [expr {double($big) / $n}]
    if {$openingN} { dict set feat openingEsl [expr {$opening / $openingN}] }
    if {$middleN} { dict set feat middleEsl [expr {$middle / $middleN}] }
    if {$late} { dict set feat pieceRate15 [expr {double($latePiece) / $late}] }
    return $feat
}

# The rating a feature row suggests: the fitted line on the standardised
# features, clamped to the review's scale and rounded to the whole Elo the
# header prints. A feature the game could not measure contributes nothing, which
# is the training mean in standardised space -- the same thing the fit does with
# a missing value.
proc ::perfrating::score {feat} {
    variable WEIGHTS
    variable INTERCEPT
    variable FLOOR
    variable CEIL
    if {[dict get $feat n] == 0} { return "" }
    set sum $INTERCEPT
    foreach row $WEIGHTS {
        lassign $row key w mu sd
        if {![dict exists $feat $key]} { continue }
        set v [dict get $feat $key]
        if {$v eq ""} { continue }
        set sum [expr {$sum + $w * ($v - $mu) / $sd}]
    }
    if {$sum < $FLOOR} { set sum $FLOOR }
    if {$sum > $CEIL} { set sum $CEIL }
    return [expr {round($sum)}]
}

# The measured interval around an answer, in Elo: {median absolute error,
# 90th percentile}. Read from the shipped estimator's own held-out residuals.
proc ::perfrating::interval {} {
    variable INTERVAL
    return $INTERVAL
}

# What the number admits: the point estimate's measured interval. Nothing in the
# report prints it yet; the printed form is a decision for the owner.
proc ::perfrating::range {rating} {
    lassign [interval] median p90
    return [list [expr {$rating - $median}] [expr {$rating + $p90}]]
}

# Whether the corpus covered this rating at all. Outside the measured range an
# answer is an extrapolation of the fitted line, and any surface that shows it
# has to say so.
proc ::perfrating::measured {rating} {
    variable MEASURED
    lassign $MEASURED lo hi
    return [expr {$rating >= $lo && $rating <= $hi}]
}

# The rating, its measured interval, and whether the corpus covered it, in one
# dict -- the machinery a caller needs to word the number honestly.
proc ::perfrating::detailFor {moves side} {
    set rating [estimateFor $moves $side]
    if {$rating eq ""} { return "" }
    lassign [range $rating] low high
    return [dict create rating $rating low $low high $high measured [measured $rating]]
}

# The rating this side's play suggests, or "" when the pass measured none of
# its moves.
proc ::perfrating::estimateFor {moves side} {
    return [score [features $moves $side]]
}

# Expected score given away with these moves, in expected-score points (0..1
# scale, summed): the quantity every loss feature averages, over the fit's
# pairs.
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
