# Copyright (C) 2026 Hugh Whelan
# SPDX-License-Identifier: GPL-2.0-or-later
#
# perf_rating.tcl -- the performance rating's pure calculations.
#
#   tclsh tests/tcl/perf_rating.tcl
#
# The rating is a plain ridge over five per-game features:
#
#   openingEsl    mean expected score given away on own moves 1-10
#   acpl          mean centipawn loss, capped at 300
#   pieceRate15   share of own moves after move 15 that moved a piece
#   rate100       share of own moves that gave away >= 0.10 expected score
#   middleEsl     mean expected score given away on own moves 11-30
#
# The features are computed from the expected score given away with the moves
# played:
#
#   E(p) = ::accuracy::winPercent(eval at p) / 100
#   d_i  = max(0, E(best at p_i) - E(position after the move played))
#
# and the fitted, standardised line turns them into a rating. Nothing here reads
# a rating from the game: the estimate is a function of the moves alone.

set fails 0
set checks 0
proc check {label cond {detail ""}} {
    incr ::checks
    if {$cond} {
        puts "  ok   $label"
    } else {
        incr ::fails
        if {$detail eq ""} { puts "  FAIL $label" } else { puts "  FAIL $label -- $detail" }
    }
}
proc checkEq {label got want} {
    check $label [expr {$got eq $want}] "got '$got' want '$want'"
}
proc near {a b {tol 0.005}} { expr {abs($a - $b) <= $tol} }

set root [file normalize [file join [file dirname [info script]] .. ..]]
source [file join $root tcl tools accuracy.tcl]
source [file join $root tcl tools perf_rating.tcl]

# winPercent -> cp, so a construction can state its losses in the units the
# card states them in: percentage points of expected score.
proc cpOf {wp} {
    if {$wp <= 0.0} { return -4000.0 }
    if {$wp >= 100.0} { return 4000.0 }
    return [expr {-log(100.0 / $wp - 1.0) / 0.00368208}]
}

# White's moves drop the win% by the given amounts, Black's hold it. `losses` is
# one entry per White move, in order; `sans` names the moves. The evaluations
# follow each move, and the successor evaluation is the next ply's `before`,
# exactly the series the engine pass writes.
proc gameOf {start losses {sans {}}} {
    set moves {}
    set wp $start
    set before [cpOf $wp]
    set ply 0
    set i 0
    foreach l $losses {
        set wp [expr {$wp - $l}]
        set after [cpOf $wp]
        incr ply
        set san ""
        if {$sans ne "" && $i < [llength $sans]} { set san [lindex $sans $i] }
        lappend moves [dict create ply $ply side white cp_loss 0 san $san \
            eval_before_white $before eval_after_white $after]
        # Black's move holds the score: no loss for Black.
        incr ply
        lappend moves [dict create ply $ply side black cp_loss 0 san "" \
            eval_before_white $after eval_after_white $after]
        set before $after
        incr i
    }
    return $moves
}

# The {side before after} pairs accuracy takes, from the report's move dicts.
proc pairsOf {moves} {
    set pairs {}
    foreach m $moves {
        set before [dict get $m eval_before_white]
        set after [dict get $m eval_after_white]
        if {$before eq "" || $after eq ""} { continue }
        lappend pairs [list [dict get $m side] $before $after]
    }
    return $pairs
}

# ── the fit ─────────────────────────────────────────────────────────────────
puts "\nthe fit"

set weights [::perfrating::weights]
check "the fit has five weights" [expr {[llength $weights] == 5}] [llength $weights]
set keys {}
set shaped 1
foreach row $weights {
    if {[llength $row] != 4} { set shaped 0 ; continue }
    lassign $row key coef mu sd
    lappend keys $key
    if {![string is double -strict $coef] || ![string is double -strict $mu]
        || ![string is double -strict $sd] || $sd <= 0} { set shaped 0 }
}
check "each row is {feature coefficient mean sd} with a positive spread" $shaped
checkEq "the five features the card fixed" $keys \
    {openingEsl acpl pieceRate15 rate100 middleEsl}
checkEq "the intercept centres the training corpus" \
    [expr {round([::perfrating::intercept])}] 1893

# Every key the fit uses is a feature the module computes, so a re-fit that adds
# a weight without adding its feature is caught here rather than in the report.
set featKeys {}
foreach k $keys { lappend featKeys $k }
set features [::perfrating::features [gameOf 50.0 [lrepeat 20 0.0]] white]
set missing {}
foreach k $featKeys {
    if {![dict exists $features $k]} { lappend missing $k }
}
check "every fitted feature is one the module computes" \
    [expr {[llength $missing] == 0}] $missing

# ── the features ────────────────────────────────────────────────────────────
puts "\nfeatures"

# A clean game: no move gives anything away, so every loss feature is zero and
# the ACPL is zero.
set clean [gameOf 50.0 [lrepeat 20 0.0]]
set cf [::perfrating::features $clean white]
checkEq "a game with no loss has no ACPL" [expr {round([dict get $cf acpl])}] 0
check "a game with no loss gives nothing away in the opening" \
    [near [dict get $cf openingEsl] 0.0 1e-9] [dict get $cf openingEsl]
check "and nothing in the middlegame" \
    [near [dict get $cf middleEsl] 0.0 1e-9] [dict get $cf middleEsl]
check "and no move is a big loss" [expr {[dict get $cf rate100] == 0.0}]

# The phases are the game's own move numbers: a loss on move 5 is opening, one
# on move 12 is middlegame, one on move 35 is neither.
set phasans {}
for {set i 1} {$i <= 40} {incr i} { lappend phasans e4 }
set phaseLosses [lrepeat 40 0.0]
lset phaseLosses 4 5.0       ;# move 5
lset phaseLosses 11 12.0     ;# move 12, also a >= 0.10 loss
lset phaseLosses 34 8.0      ;# move 35
set phaseGame [gameOf 50.0 $phaseLosses $phasans]
set pf [::perfrating::features $phaseGame white]
check "opening loss averages the first ten own moves only" \
    [near [dict get $pf openingEsl] [expr {0.05 / 10.0}] 1e-6] [dict get $pf openingEsl]
check "middlegame loss averages own moves 11-30 only" \
    [near [dict get $pf middleEsl] [expr {0.12 / 20.0}] 1e-6] [dict get $pf middleEsl]
check "a loss on move 35 is in neither phase" \
    [expr {[near [dict get $pf openingEsl] [expr {0.05 / 10.0}] 1e-6]
           && [near [dict get $pf middleEsl] [expr {0.12 / 20.0}] 1e-6]}]
check "only the >= 0.10 loss is counted at rate100" \
    [near [dict get $pf rate100] [expr {1.0 / 40.0}] 1e-9] [dict get $pf rate100]

# The moves-only feature counts piece moves among own moves after 15: five moves
# in this game, three of them pieces.
set sans {}
for {set i 1} {$i <= 20} {incr i} { lappend sans [expr {$i > 15 && $i % 2 == 0 ? "Nf3" : "e4"}] }
set lateGame [gameOf 50.0 [lrepeat 20 0.0] $sans]
set lf [::perfrating::features $lateGame white]
check "piece moves after move 15 are counted as a share of those moves" \
    [near [dict get $lf pieceRate15] 0.6 1e-9] [dict get $lf pieceRate15]
check "a game that ended before move 16 has no piece-rate feature" \
    [expr {[dict get [::perfrating::features [gameOf 50.0 [lrepeat 12 0.0]] white] pieceRate15] eq ""}]

# The evaluations are shared: Black's loss is the mirror image of White's, and a
# game where only White gave anything away leaves Black at zero.
set bf [::perfrating::features $phaseGame black]
check "the other side's ACPL is its own" [expr {round([dict get $bf acpl]) == 0}]
check "and its opening loss is its own" \
    [near [dict get $bf openingEsl] 0.0 1e-9] [dict get $bf openingEsl]

# ── the score ───────────────────────────────────────────────────────────────
puts "\nthe score"

# The line, computed here from the module's own data so the test does not
# restate the coefficients.
proc scoreOf {feat} {
    set sum [::perfrating::intercept]
    foreach row [::perfrating::weights] {
        lassign $row key w mu sd
        set v [dict get $feat $key]
        if {$v eq ""} { continue }
        set sum [expr {$sum + $w * ($v - $mu) / $sd}]
    }
    return $sum
}

set mid {n 40 openingEsl 0.02 acpl 40 pieceRate15 0.6 rate100 0.1 middleEsl 0.03}
checkEq "the score is the fitted line on the standardised features" \
    [::perfrating::score $mid] [expr {round([scoreOf $mid])}]

# A missing feature is missing, not zero: the module reads it at the fit's own
# centre, so dropping it from the row changes nothing.
set without [dict remove $mid acpl]
checkEq "a feature the game did not measure contributes nothing" \
    [::perfrating::score [dict replace $without acpl ""]] [::perfrating::score $without]

# The direction of each weight is what a reader would expect from a loss.
set worseAcpl [dict replace $mid acpl 60]
set cleaner [dict replace $mid openingEsl 0.010 acpl 20]
check "more centipawn loss never scores higher" \
    [expr {[::perfrating::score $worseAcpl] < [::perfrating::score $mid]}]
check "cleaner play never scores lower" \
    [expr {[::perfrating::score $cleaner] > [::perfrating::score $mid]}]

# The ends are the review's own scale, the curve's domain.
set hopeless [dict replace $mid openingEsl 5.0 acpl 900 rate100 1.0 middleEsl 5.0]
set flawless [dict replace $mid openingEsl 0.0 acpl 0 rate100 0.0 middleEsl 0.0 pieceRate15 1.0]
checkEq "a hopeless game is clamped to the floor" \
    [::perfrating::score $hopeless] $::perfrating::FLOOR
check "a flawless game scores above the fit's centre" \
    [expr {[::perfrating::score $flawless] > [::perfrating::intercept]}]
# The fitted line cannot express a 2900 game: even a game with nothing given
# away and a piece on every late move lands in the 2400s. The number is a
# description centred on the corpus, not a full-range scale -- which is why it
# carries an interval rather than a bare figure.
check "the line's own best case sits far below the ladder's top" \
    [expr {[::perfrating::score $flawless] < 2500}] [::perfrating::score $flawless]
checkEq "an input beyond the corpus still clamps at the ceiling" \
    [::perfrating::score [dict replace $mid pieceRate15 100.0]] $::perfrating::CEIL

checkEq "a side with no measured move has no estimate" \
    [::perfrating::estimateFor {} white] ""
check "every answer is a whole number" \
    [expr {[string is entier -strict [::perfrating::estimateFor $clean white]]}]

# ── the statistic ───────────────────────────────────────────────────────────
puts "\nstatistic"

# Forty one-point losses: ESL 0.40, and the app's accuracy for that game is
# 95.60 -- both figures the calibration card states.
set flat [gameOf 50.0 [lrepeat 40 1.0]]
check "forty 1% losses are 0.40 of expected score" \
    [near [::perfrating::esl $flat white] 0.40] [::perfrating::esl $flat white]
lassign [::accuracy::calculatePairs [pairsOf $flat]] accW accB
check "the flat game's accuracy is 95.60" [near $accW 95.60 0.005] $accW

# A decided position: E_best 0.05 -> E_after 0.03 is 0.02 of expected score
# given away. The ratio form would call it a 40% loss of a position worth
# almost nothing; the additive form is what the fit is on. The successor ply is
# in the list because that is where the rating reads the reached position from.
set decided {}
lappend decided [dict create ply 1 side white cp_loss 0 \
    eval_before_white [cpOf 5] eval_after_white [cpOf 5]]
lappend decided [dict create ply 2 side black cp_loss 0 \
    eval_before_white [cpOf 3] eval_after_white [cpOf 3]]
check "a 5% -> 3% position costs 0.02, not the 40% the ratio form reports" \
    [near [::perfrating::esl $decided white] 0.02 1e-6] [::perfrating::esl $decided white]

# The rating reads the reached position, not the verdict's pair: a move the root
# search ranked as the best (its `after` equals its `before`) still costs what
# the position it reached cost. Reading the pair instead would make every best
# move free and shift the whole axis.
set bestMove {}
lappend bestMove [dict create ply 1 side white cp_loss 0 \
    eval_before_white [cpOf 100] eval_after_white [cpOf 100]]
lappend bestMove [dict create ply 2 side black cp_loss 0 \
    eval_before_white [cpOf 0] eval_after_white [cpOf 0]]
check "a move the engine ranked best still costs what it reached" \
    [expr {[::perfrating::esl $bestMove white] > 0.10}] [::perfrating::esl $bestMove white]

# The last move of a game is counted too: it has no following move to read the
# reached position from, so the move carries that position's own evaluation.
set terminal {}
lappend terminal [dict create ply 1 side white cp_loss 0 \
    eval_before_white [cpOf 5] eval_after_white [cpOf 5] \
    eval_successor_white [cpOf 3]]
check "the last move is measured from the position it reached" \
    [near [::perfrating::esl $terminal white] 0.02 1e-6] \
    [::perfrating::esl $terminal white]

# Sides travel with the move, not with the ply: a hole in the collected list
# must not hand Black's moves to White.
set holed {}
lappend holed [dict create ply 1 side white cp_loss 0 \
    eval_before_white [cpOf 50] eval_after_white [cpOf 45]]
lappend holed [dict create ply 3 side white cp_loss 0 \
    eval_before_white [cpOf 45] eval_after_white [cpOf 40]]
lappend holed [dict create ply 4 side black cp_loss 0 \
    eval_before_white [cpOf 40] eval_after_white [cpOf 40]]
check "White's own moves are counted, holes and all" \
    [expr {[llength [::perfrating::measuredMoves $holed white]] == 2}]
check "a ply the pass did not judge is not a move for anyone" \
    [expr {[llength [::perfrating::measuredMoves $holed black]] == 1}]

# Book plies carry no evaluation: they are not measured moves and must not be
# scored as perfect ones.
set book {}
lappend book [dict create ply 1 side white cp_loss 0 \
    eval_before_white "" eval_after_white ""]
lappend book [dict create ply 2 side white cp_loss 0 \
    eval_before_white [cpOf 50] eval_after_white [cpOf 50]]
check "a book ply is not a measured move" \
    [expr {[llength [::perfrating::measuredMoves $book white]] == 1}]
check "a side with no measured move has no estimate" \
    [expr {[::perfrating::estimateFor [lrange $book 0 0] white] eq ""}]

# ── the measured interval ───────────────────────────────────────────────────
puts "\ninterval"

lassign [::perfrating::interval] median p90
check "the interval is a median and a p90 of the same residuals" \
    [expr {$median > 0 && $p90 > 0 && $median <= $p90}] [::perfrating::interval]
lassign [::perfrating::range 1900] low high
checkEq "the range puts the median error below the answer" \
    $low [expr {1900 - $median}]
checkEq "and the p90 above it" $high [expr {1900 + $p90}]
check "a rating inside the corpus's own range is a measurement" \
    [::perfrating::measured 1500]
check "a rating above it is an extrapolation" \
    [expr {![::perfrating::measured [expr {$::perfrating::CEIL}]]}]
check "so is one below it" [expr {![::perfrating::measured 320]}]

set d [::perfrating::detailFor $clean white]
checkEq "detailFor carries the rating" [dict get $d rating] [::perfrating::estimateFor $clean white]
checkEq "with its low end" [dict get $d low] [lindex [::perfrating::range [dict get $d rating]] 0]
checkEq "and its measured flag" [dict get $d measured] [::perfrating::measured [dict get $d rating]]

puts ""
if {$fails} {
    puts "$checks checks, $fails failures"
    exit 1
}
puts "$checks checks, 0 failures"
