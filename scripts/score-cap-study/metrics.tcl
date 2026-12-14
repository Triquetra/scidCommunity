# Copyright (C) 2026 David Crandall
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Metrics for the score-cap study, from the application's own arithmetic.
#
#   tclsh metrics.tcl <tools dir> <cap> <series.txt> <games out> <moves out>
#
# <cap> is 0 for no ceiling, else the ceiling in centipawns. The ceiling is
# applied to the *score*, before ::accuracy::winPercent reads it (the Lichess
# shape: scalachess ceils the cp, then the win curve reads the ceiled value). A
# mate encoding (|cp| >= ::movelabels::MATE_CP_THRESHOLD) is exempt from every
# ceiling, so the comparison isolates the centipawn range where a deep search's
# score is not a fact about the position.
#
# series.txt is what study.py writes, one game per block:
#
#   G <id> <band> <plies>
#   P <cp> <cp> ...                       White's perspective, one per position
#   M <side> <san> <isBest> <before> <after>
#
# `before` / `after` are the two ends of the move from the mover's point of
# view, mate-encoded.
#
# Output, one line per game and side:
#
#   <id> <band> <side> <cap> <accuracy> <acpl> <elo> <capped> <best> <excellent>
#      <good> <inaccuracy> <mistake> <blunder>
#
# and one line per judged move (plies past the book window, which is where the
# ladder reports):
#
#   <id> <ply> <san> <mover> <cap> <label>
#
# `capped` is how many of that side's moves had a score the ceiling clipped:
# the exposure of the figure to the ceiling on that game.

namespace eval ::capstudy {
    variable BOOK_PLIES 12
    variable LABELS {best excellent good inaccuracy mistake blunder}
}

proc ::capstudy::ceil {cp cap} {
    if {$cap <= 0} { return $cp }
    if {[::movelabels::isMate $cp]} { return $cp }
    if {$cp > $cap} { return $cap }
    if {$cp < -$cap} { return -$cap }
    return $cp
}

# ::reviewreport::sideSummary's ACPL: each move costs min(300, max(0, before -
# after)) in the mover's view, and the side's figure is the mean, rounded. The
# ends are ceiled first, which is the whole question the study asks.
proc ::capstudy::acpl {moves mover cap} {
    set cps {}
    foreach m $moves {
        lassign $m side san isBest before after
        if {$side ne $mover} { continue }
        set b [::capstudy::ceil $before $cap]
        set a [::capstudy::ceil $after $cap]
        lappend cps [expr {min(300, max(0, $b - $a))}]
    }
    if {![llength $cps]} { return 0 }
    set sum 0
    foreach x $cps { set sum [expr {$sum + $x}] }
    return [expr {round($sum / [llength $cps])}]
}

proc ::capstudy::emit {out mv id band moves cap} {
    variable BOOK_PLIES
    variable LABELS

    # ::accuracy::calculatePairs wants {side before after} in White's view.
    set pairs {}
    foreach m $moves {
        lassign $m side san isBest before after
        set wb [expr {$side eq "white" ? $before : -$before}]
        set wa [expr {$side eq "white" ? $after : -$after}]
        lappend pairs [list $side [::capstudy::ceil $wb $cap] \
                                  [::capstudy::ceil $wa $cap]]
    }
    if {[llength $pairs]} {
        lassign [::accuracy::calculatePairs $pairs] accW accB
    } else {
        set accW 0.0
        set accB 0.0
    }

    array set tallyW {}
    array set tallyB {}
    array set clipped {}
    foreach k $LABELS {
        set tallyW($k) 0
        set tallyB($k) 0
    }
    set clipped(white) 0
    set clipped(black) 0
    set ply 0
    foreach m $moves {
        lassign $m side san isBest before after
        incr ply
        if {$isBest} {
            set label best
        } else {
            set label [::movelabels::label $before $after 0]
        }
        if {$ply > $BOOK_PLIES} {
            if {$side eq "white"} {
                incr tallyW($label)
            } else {
                incr tallyB($label)
            }
            puts $mv [join [list $id $ply $san $side $cap $label $before $after] " "]
        }
        if {$cap > 0 && ![::movelabels::isMate $before] && abs($before) > $cap} {
            incr clipped($side)
        }
    }
    foreach side {white black} {
        if {$side eq "white"} {
            set acc $accW
            set t [array get tallyW]
            set n $clipped(white)
        } else {
            set acc $accB
            set t [array get tallyB]
            set n $clipped(black)
        }
        array set A $t
        set acpl [::capstudy::acpl $moves $side $cap]
        set elo [::reviewreport::estimateElo $acc $acpl]
        set row [list $id $band $side $cap [format %.6f $acc] $acpl $elo $n]
        foreach k $LABELS { lappend row $A($k) }
        puts $out [join $row " "]
    }
}

proc ::capstudy::main {argv} {
    lassign $argv toolsDir cap inPath gamesPath movesPath
    # review_report.tcl resolves its neighbours through the application's own
    # root variable, which tclsh does not have.
    if {![info exists ::scidTclDir]} {
        set ::scidTclDir [file dirname $toolsDir]
    }
    source [file join $toolsDir accuracy.tcl]
    source [file join $toolsDir move_labels.tcl]
    if {[catch {source [file join $toolsDir review_report.tcl]} err]} {
        puts stderr "review_report.tcl: $err"
        exit 1
    }

    set out [open $gamesPath w]
    set mv [open $movesPath w]
    set f [open $inPath r]
    set id ""
    set band ""
    set moves {}
    while {[gets $f line] >= 0} {
        set line [string trim $line]
        if {$line eq ""} { continue }
        set w [split $line]
        switch -- [lindex $w 0] {
            G {
                if {$id ne ""} {
                    ::capstudy::emit $out $mv $id $band $moves $cap
                }
                set id [lindex $w 1]
                set band [lindex $w 2]
                set moves {}
            }
            M {
                lappend moves [lrange $w 1 5]
            }
        }
    }
    if {$id ne ""} {
        ::capstudy::emit $out $mv $id $band $moves $cap
    }
    close $f
    close $out
    close $mv
}

::capstudy::main $argv
