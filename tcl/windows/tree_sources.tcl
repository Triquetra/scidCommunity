###
### windows/tree_sources.tcl: the Tree window over a set's sources.
###
### The single-database Tree (windows/tree.tcl) reads one database's "tree"
### filter: the games there that reached the position on the board, and the
### moves played from it.
###
### A view spans several databases and the set owns one filter per source, so
### the tree here is the sum of the per-source trees: for each source, a
### position search finds the games the set holds there that reached the
### position - the filter it leaves carries, per game, the ply at which the
### position was reached - and the move statistics of every source are added up
### by move sequence. Nothing is copied into a scratch database and nothing is
### cached: the rows are recomputed from the set's sources whenever the set
### changes or the board moves, which is what keeps the tree on the set rather
### than on a snapshot of it.
###
### The root is the position, not a ply. A game that starts from a different
### position joins the tree at the ply where it reaches the position on the
### board, and a game that never reaches it is not in the tree at all. Games
### with different start positions therefore do share a root and there is no
### second tree to show: the position a game started from only decides whether
### it arrives, not what it contributes. (The position search compares the
### pieces and the side to move, not the castling rights - the same rule the
### single-database tree follows.)
###

namespace eval ::treesources {
    # set id -> window path. The tree lives and dies with its set.
    variable wins [dict create]
    # The order the rows are shown in, shared by every set tree so two windows
    # side by side cannot disagree about what "sorted" means.
    variable order frequency

    # FIDE table 8.1a (a fractional score in 0.01 steps -> rating difference),
    # mirroring src/tree.h: the performance rating is the average opponent
    # rating plus this difference, and there is no way to ask the backend for a
    # single entry. tests/tcl/tree_sources.tcl pins this copy to the rows the
    # backend prints for one database, so the two cannot drift apart silently.
    variable fideDiff {
        -800 -677 -589 -538 -501 -470 -444 -422 -401 -383 -366
        -351 -336 -322 -309 -296 -284 -273 -262 -251 -240 -230
        -220 -211 -202 -193 -184 -175 -166 -158 -149 -141 -133
        -125 -117 -110 -102 -95 -87 -80 -72 -65 -57 -50 -43
        -36 -29 -21 -14 -7 0 7 14 21 29 36 43 50 57 65
        72 80 87 95 102 110 117 125 133 141 149 158 166 175
        184 193 202 211 220 230 240 251 262 273 284 296 309
        322 336 351 366 383 401 422 444 470 501 538 589 677 800
    }
}

# ::treesources::PathFor setId
#   The widget path of a set's tree. The single-database tree is .treeWin<N>,
#   so a set's is .treeSetWin<N>: the same number in both is not a collision.
proc ::treesources::PathFor {setId} {
    return ".treeSetWin[::searchsets::Number $setId]"
}

# ::treesources::SetOf w
#   The set a tree window shows, or "" when it shows none (any more).
proc ::treesources::SetOf {w} {
    if {![info exists ::treesources::setOf($w)]} { return "" }
    return $::treesources::setOf($w)
}

# ::treesources::Title setId
proc ::treesources::Title {setId} {
    set name [::searchsets::Name $setId]
    if {$name eq ""} { return "scidCommunity: [::tr TreeSourcesTitle]" }
    return [format "scidCommunity: %s \u2014 %s" [::tr TreeSourcesTitle] $name]
}

# ::treesources::Stats setId ?moveDepth?
#   The aggregate over the set's sources, as numbers:
#     rows   one dict per move sequence
#     n      the games the rows hold (the games that reached the position)
#     games  the games the set holds, summed over its sources
#     bases  the databases that were read
#   A row holds seq, n, w, d, b (counts), eloW, eloB, eloCount, yearSum,
#   yearCount, lenSum, lenCount (the sums every displayed average is made
#   from), color (the side to move, "W"/"B") and eco.
proc ::treesources::Stats {setId {moveDepth 1}} {
    if {[::searchsets::Get $setId] eq ""} { return {} }
    set rows [dict create]
    set games 0
    set bases {}
    foreach src [::searchsets::Sources $setId] {
        lassign $src base filter
        if {[catch { sc_filter count $base $filter } held]} {
            # The database has gone under the window: the set prunes it and
            # this tree is refreshed again, so skip the pair here rather than
            # failing the whole aggregate for one source.
            continue
        }
        incr games $held
        lappend bases $base
        # A failure here is a real one (a database that closed between the count
        # and the search leaves the window showing it, and the set's next change
        # redraws), so it is not swallowed into a silently partial aggregate.
        foreach row [::treesources::SourceRows $base $filter $moveDepth] {
            if {[llength $row] < 16} { continue }
            lassign $row seq n w d b dummyAvgElo dummyPerf eloCount color eco \
                yearSum yearCount lenSum lenCount eloW eloB
            if {![dict exists $rows $seq]} {
                dict set rows $seq [dict create seq $seq n 0 w 0 d 0 b 0 \
                    eloW 0 eloB 0 eloCount 0 yearSum 0 yearCount 0 \
                    lenSum 0 lenCount 0 color $color eco $eco empty 0]
            }
            set r [dict get $rows $seq]
            # The root position and the sequence are the same in every source,
            # so the colour cannot disagree and the ECO can only be missing
            # where a source has no book.
            if {[dict get $r eco] eq "" && $eco ne ""} { dict set r eco $eco }
            if {[dict get $r color] eq "?" && $color ne "?"} { dict set r color $color }
            foreach {key value} [list n $n w $w d $d b $b eloW $eloW eloB $eloB \
                    eloCount $eloCount yearSum $yearSum yearCount $yearCount \
                    lenSum $lenSum lenCount $lenCount] {
                dict incr r $key $value
            }
            dict set rows $seq $r
        }
    }
    set list {}
    set reached 0
    foreach seq [dict keys $rows] {
        set r [dict get $rows $seq]
        incr reached [dict get $r n]
        lappend list $r
    }
    return [dict create rows $list n $reached games $games bases $bases]
}

# ::treesources::SourceRows base filter ?moveDepth?
#   One database's tree, restricted to the games the set holds there that
#   reached the position on the board: the position search writes the ply it
#   found, the AND with the set's own filter keeps that ply for the set's games
#   only, and the tree statistics read the result.
proc ::treesources::SourceRows {base filter {moveDepth 1}} {
    set out {}
    set pos ""
    try {
        set pos [sc_filter new $base]
        # No cache: the cached tree filter belongs to the single-database tree,
        # which another window may be using for another position.
        sc_filter search $base $pos board nocache
        sc_filter and $base $pos $filter
        set out [sc_filter treestats $base $pos $moveDepth]
    } finally {
        if {$pos ne ""} { catch { sc_filter release $base $pos } }
    }
    return $out
}

# ::treesources::Score row
#   The score from White's side, 0-1000, as the tree window prints it.
proc ::treesources::Score {row} {
    set games [expr {[dict get $row w] + [dict get $row d] + [dict get $row b]}]
    if {$games == 0} { return 500 }
    return [expr {(1000 * [dict get $row w] + 500 * [dict get $row d]) / $games}]
}

# ::treesources::AvgElo row
#   The average rating of the side to move, or 0 when no game is rated. The
#   total row has no move and the backend reads it as Black's (src/tree.h).
proc ::treesources::AvgElo {row} {
    set count [dict get $row eloCount]
    if {$count == 0} { return 0 }
    set sum [expr {[dict get $row color] eq "W"
                   ? [dict get $row eloW] : [dict get $row eloB]}]
    return [expr {int(double($sum) / $count)}]
}

# ::treesources::Perf row
#   The performance rating of the side to move, or 0 when fewer than ten games
#   are rated (the backend's threshold, so a row of three games shows nothing).
proc ::treesources::Perf {row} {
    set count [dict get $row eloCount]
    if {$count < 10} { return 0 }
    set points [expr {([::treesources::Score $row] + 5) / 10}]
    set opponents [dict get $row eloB]
    # A row of moves is scored from the side that made them; the total row has
    # no move to tell the side by, and the backend leaves its score as White's.
    if {[dict get $row color] ne "W" && ![dict get $row empty]} {
        set points [expr {100 - $points}]
        set opponents [dict get $row eloW]
    }
    return [expr {int(double($opponents) / $count
                     + [lindex $::treesources::fideDiff $points])}]
}

# ::treesources::AvgLen row
proc ::treesources::AvgLen {row} {
    set count [dict get $row lenCount]
    if {$count == 0} { return 0 }
    return [expr {[dict get $row lenSum] / $count}]
}

# ::treesources::AvgYear row
proc ::treesources::AvgYear {row} {
    set count [dict get $row yearCount]
    if {$count == 0} { return 0 }
    return [expr {int(double([dict get $row yearSum]) / $count)}]
}

# ::treesources::DrawPct row
proc ::treesources::DrawPct {row} {
    set games [dict get $row n]
    if {$games == 0} { return 0 }
    return [expr {int(100.0 * [dict get $row d] / $games)}]
}

# ::treesources::WinPct row
#   The share of the games the side to move won, in hundredths of a percent.
proc ::treesources::WinPct {row} {
    set games [expr {[dict get $row w] + [dict get $row d] + [dict get $row b]}]
    if {$games == 0} { return 0 }
    set wins [expr {[dict get $row color] eq "W" ? [dict get $row w] : [dict get $row b]}]
    return [expr {10000 * $wins / $games}]
}

# ::treesources::Totals rows
#   The sums the total line shows: the same fields, added up. It carries no
#   sequence, and color B with empty 1 says so - the backend's total row has no
#   move to read a side from and reads it the same way.
proc ::treesources::Totals {rows} {
    set total [dict create seq "" n 0 w 0 d 0 b 0 eloW 0 eloB 0 eloCount 0 \
        yearSum 0 yearCount 0 lenSum 0 lenCount 0 color B eco "" empty 1]
    foreach row $rows {
        foreach key {n w d b eloW eloB eloCount yearSum yearCount lenSum lenCount} {
            dict incr total $key [dict get $row $key]
        }
    }
    return $total
}

# ::treesources::Compare order a b
#   The tree window's orders, with the backend's tie-break (the move sequence)
#   so the same aggregate always prints the same way.
proc ::treesources::Compare {order a b} {
    switch -- $order {
        alpha { set cmp [string compare [dict get $a seq] [dict get $b seq]] }
        eco   { set cmp [string compare [dict get $a eco] [dict get $b eco]] }
        score {
            # Best for the side to move first: a higher White score when White
            # is to move, a lower one when Black is.
            set cmp [expr {[::treesources::Score $b] - [::treesources::Score $a]}]
            if {[dict get $a color] ne "W"} { set cmp [expr {-$cmp}] }
        }
        default {
            set cmp [expr {[dict get $b n] - [dict get $a n]}]
        }
    }
    if {$cmp == 0} { return [string compare [dict get $a seq] [dict get $b seq]] }
    return $cmp
}

# ::treesources::Rows stats ?order?
#   The aggregate's rows in the order the window shows them.
proc ::treesources::Rows {stats {order ""}} {
    if {$order eq ""} { set order $::treesources::order }
    set rows [dict get $stats rows]
    if {![llength $rows]} { return {} }
    return [lsort -command [list ::treesources::Compare $order] $rows]
}

# ::treesources::Rule
#   The line between the moves and the total, as the backend prints it.
proc ::treesources::Rule {} {
    return "________________________________________________________________________________________________________"
}

# ::treesources::Columns row decimalPoint
#   The score, average Elo, performance, length, year, draws and win columns of
#   one line, in the tree window's fixed widths.
proc ::treesources::Columns {row dp} {
    set score [::treesources::Score $row]
    set out [format "  %3d%1s%1d%%" [expr {$score / 10}] $dp [expr {$score % 10}]]
    foreach value [list [::treesources::AvgElo $row] [::treesources::Perf $row] \
            [::treesources::AvgLen $row] [::treesources::AvgYear $row]] {
        if {$value == 0} {
            append out "      "
        } else {
            append out [format "  %4d" $value]
        }
    }
    append out [format "  %3d%%" [::treesources::DrawPct $row]]
    set win [::treesources::WinPct $row]
    append out [format "     %3d%1s%02d%%" [expr {$win / 100}] $dp [expr {$win % 100}]]
    return $out
}

# ::treesources::Lines stats ?order?
#   The window's lines as {kind text sequence row}: a title, one move row per
#   sequence, the rule, and the total. The text is the tree window's own layout
#   (the same widths sc_tree stats prints), so a row reads the same whichever
#   databases it was summed from.
proc ::treesources::Lines {stats {order ""}} {
    if {$order eq ""} { set order $::treesources::order }
    set lines [list [list title [::tr TreeTitleRow] "" {}]]
    set rows [::treesources::Rows $stats $order]
    if {![llength $rows]} { return $lines }
    set dp [sc_info decimal]
    set total [dict get $stats n]
    set index 0
    foreach row $rows {
        set n [dict get $row n]
        set permille [expr {$total > 0 ? 1000 * $n / $total : 0}]
        set line [format "%2d: %-25s %-5s %7d:%3d%1s%1d%%" [incr index] \
            [dict get $row seq] [dict get $row eco] $n \
            [expr {$permille / 10}] $dp [expr {$permille % 10}]]
        append line [::treesources::Columns $row $dp]
        lappend lines [list move $line [dict get $row seq] $row]
    }
    lappend lines [list rule [::treesources::Rule] "" {}]
    set line [format "%-32s    %7d:100%1s0%%" "[::tr TreeTotal]:" $total $dp]
    append line [::treesources::Columns [::treesources::Totals $rows] $dp]
    lappend lines [list total $line "" {}]
    return $lines
}

# ::treesources::Render stats ?order?
#   The lines as one text, exactly the shape sc_tree stats returns: what the
#   rows are, without a window to put them in.
proc ::treesources::Render {stats {order ""}} {
    set out {}
    set first 1
    foreach line [::treesources::Lines $stats $order] {
        if {!$first} { append out "\n" }
        set first 0
        append out [lindex $line 1]
    }
    if {[llength [dict get $stats rows]]} { append out "\n" }
    return $out
}

# ::treesources::Make setId
#   Opens the tree of a set, or raises the one it already has.
proc ::treesources::Make {setId} {
    variable wins
    if {[::searchsets::Get $setId] eq ""} { return "" }
    set w [::treesources::PathFor $setId]
    if {[winfo exists $w]} {
        ::win::makeVisible $w
        ::treesources::Refresh $w
        return $w
    }
    if {![::win::createWindow $w [::treesources::Title $setId] 490x560]} {
        return ""
    }
    dict set wins $setId $w
    set ::treesources::setOf($w) $setId
    set ::tree(autorefresh$w) 1

    set bar $w.bar
    ttk::frame $bar
    pack $bar -fill x -side top
    ttk::menubutton $bar.sort -text [::tr TreeSortFreq] -direction below
    menu $bar.sort.menu -tearoff 0
    $bar.sort configure -menu $bar.sort.menu
    foreach {label value} [list TreeSortAlpha alpha TreeSortECO eco \
            TreeSortFreq frequency TreeSortScore score] {
        $bar.sort.menu add radiobutton -label [::tr $label] -value $value \
            -variable ::treesources::order \
            -command [list ::treesources::OrderChanged $w $bar.sort]
    }
    pack $bar.sort -side left -padx 6 -pady 4
    ttk::checkbutton $bar.auto -text [::tr TreeOptStartStop] \
        -variable ::tree(autorefresh$w) -command [list ::treesources::Refresh $w]
    pack $bar.auto -side left -padx 6
    ttk::button $bar.close -text [::tr Close] -command [list ::win::closeWindow $w]
    pack $bar.close -side right -padx 6 -pady 4

    set f $w.f
    autoscrollText y $f $f.tl Treeview
    $f.tl configure -wrap none -exportselection 1 -font font_Fixed
    $f.tl tag configure head -foreground darkBlue
    $f.tl tag configure greenfg -foreground SeaGreen
    $f.tl tag configure redfg -foreground red
    # The rows are drawn once per refresh; the text is the window, not an
    # editor, so the keys that would change it are taken out (as the
    # single-database tree does, keeping the widget in its normal state so the
    # colour tags show).
    foreach key {<Key> <BackSpace> <Delete>} { bind $f.tl $key {break} }

    ttk::frame $w.foot
    pack $w.foot -fill x -side bottom
    ttk::label $w.foot.status -anchor w
    ttk::label $w.foot.hint -anchor w -foreground gray40 -text [::tr TreeSourcesHint]
    pack $w.foot.status -side top -fill x -padx 6
    pack $w.foot.hint -side top -fill x -padx 6

    bind $w <Destroy> [list ::treesources::Forgot $w]
    bind $w <<NotifySearchSets>> [list ::treesources::Refresh $w]
    ::treesources::Refresh $w
    return $w
}

# ::treesources::OrderChanged w menubutton
proc ::treesources::OrderChanged {w menubutton} {
    switch -- $::treesources::order {
        alpha { $menubutton configure -text [::tr TreeSortAlpha] }
        eco   { $menubutton configure -text [::tr TreeSortECO] }
        score { $menubutton configure -text [::tr TreeSortScore] }
        default { $menubutton configure -text [::tr TreeSortFreq] }
    }
    ::treesources::Refresh $w
}

# ::treesources::Forgot w
#   The window is gone; nothing is left to refresh.
proc ::treesources::Forgot {w} {
    variable wins
    set setId [::treesources::SetOf $w]
    if {$setId ne "" && [dict exists $wins $setId] && [dict get $wins $setId] eq $w} {
        dict unset wins $setId
    }
    unset -nocomplain ::treesources::setOf($w)
    unset -nocomplain ::treesources::busy($w)
    unset -nocomplain ::treesources::pending($w)
    unset -nocomplain ::tree(autorefresh$w)
}

# ::treesources::Open
#   The set ids whose tree is open.
proc ::treesources::Open {} {
    variable wins
    set out {}
    foreach {setId w} $wins {
        if {[winfo exists $w]} { lappend out $setId }
    }
    return $out
}

# ::treesources::BoardChanged
#   The position on the board moved: every set tree is a tree of that position,
#   so they are all recomputed - after the event that reported the move, so a
#   click on a row that played a move can finish before the rows change.
proc ::treesources::BoardChanged {} {
    variable wins
    if {![llength $wins]} { return }
    foreach {setId w} $wins {
        if {[winfo exists $w]} { after idle [list ::treesources::Refresh $w] }
    }
}

# ::treesources::Refresh w
#   Re-reads the set's sources and redraws. A set that has gone - its last
#   database closed, or it was closed under the window - takes its tree with it.
proc ::treesources::Refresh {w} {
    if {![winfo exists $w]} { return }
    set setId [::treesources::SetOf $w]
    if {$setId eq ""} { return }
    if {[::searchsets::Get $setId] eq ""} {
        catch { ::win::closeWindow $w }
        return
    }
    if {![info exists ::tree(autorefresh$w)] || !$::tree(autorefresh$w)} { return }
    # The statistics pump the event loop (a search reports progress), so a
    # second refresh can arrive while this one runs: run it once more afterwards
    # rather than nesting.
    if {[info exists ::treesources::busy($w)] && $::treesources::busy($w)} {
        set ::treesources::pending($w) 1
        return
    }
    set ::treesources::busy($w) 1
    set ::treesources::pending($w) 0
    try {
        set depth 1
        catch { set depth $::tree(moveDepth) }
        ::treesources::Status $w [::tr TreeSourcesBusy]
        update idletasks
        ::treesources::Show $w [::treesources::Stats $setId $depth]
        ::setTitle $w [::treesources::Title $setId]
    } on error {msg options} {
        ::treesources::Status $w $msg
    } finally {
        set ::treesources::busy($w) 0
    }
    if {$::treesources::pending($w)} {
        set ::treesources::pending($w) 0
        after idle [list ::treesources::Refresh $w]
    }
}

# ::treesources::Status w text
proc ::treesources::Status {w text} {
    if {![winfo exists $w.foot.status]} { return }
    $w.foot.status configure -text $text
}

# ::treesources::Show w stats
#   Draws the aggregate. Each move line carries the sequence it names, so a
#   click plays it and a double click loads a game that played it.
proc ::treesources::Show {w stats} {
    set t $w.f.tl
    if {![winfo exists $t]} { return }
    if {![llength $stats]} {
        # The set went while its sources were being read; the next change closes
        # the window.
        ::treesources::Status $w [::tr TreeSourcesNone]
        return
    }
    $t configure -state normal
    $t delete 1.0 end
    foreach tag [$t tag names] {
        if {[string match "srcrow*" $tag]} { $t tag delete $tag }
    }
    set index 0
    foreach line [::treesources::Lines $stats] {
        lassign $line kind text sequence row
        switch -- $kind {
            move {
                set tag "srcrow[incr index]"
                $t insert end "$text\n" [list $tag]
                $t tag bind $tag <Button-1> [list ::treesources::Play $w $sequence]
                $t tag bind $tag <Double-Button-1> \
                    [list ::treesources::LoadSequence $w $sequence]
                $t tag bind $tag <Button-$::MB3> \
                    [list ::treesources::Popup $w $sequence %X %Y]
                $t tag bind $tag <Enter> [list $t configure -cursor hand2]
                $t tag bind $tag <Leave> [list $t configure -cursor xterm]
                ::treesources::Colour $t $tag "end - 1 lines" $row
            }
            title {
                $t insert end "$text\n" head
            }
            default {
                $t insert end "$text\n"
            }
        }
    }
    if {![llength [dict get $stats rows]]} {
        ::treesources::Status $w [::tr TreeSourcesNone]
    } else {
        ::treesources::Status $w [format [::tr TreeSourcesReached] \
            [::utils::thousands [dict get $stats n] 100000] \
            [::utils::thousands [dict get $stats games] 100000] \
            [llength [dict get $stats bases]]]
    }
}

# ::treesources::Colour t tag index row
#   The score is green when the move did better than the average and red when
#   it did worse, by the rule the single-database tree uses for the same column.
proc ::treesources::Colour {t tag index row} {
    if {![llength $row]} { return }
    if {[dict get $row n] < $::tree::scoreHighlight_MinGames} { return }
    set success [expr {[::treesources::Score $row] / 10.0}]
    set bonus $::tree::scoreHighlight_WhiteExpectedScoreBonus
    set margin $::tree::scoreHighlight_Margin
    set colour ""
    if {[dict get $row color] eq "W"} {
        if {$success > 50 + $bonus + $margin} { set colour greenfg }
        if {$success < 50 + $bonus - $margin} { set colour redfg }
    } else {
        if {$success < 50 - $bonus - $margin} { set colour greenfg }
        if {$success > 50 - $bonus + $margin} { set colour redfg }
    }
    if {$colour eq ""} { return }
    $t tag add $colour "$index + 51 chars" "$index + 58 chars"
}

# ::treesources::Play w sequence
#   Plays the row's move - or its whole sequence, when the tree shows more than
#   one half-move - on the board, as clicking a move in the single-database
#   tree does.
proc ::treesources::Play {w sequence} {
    if {![winfo exists $w]} { return }
    foreach move [split $sequence " "] {
        if {$move eq ""} { continue }
        if {[catch { addSanMove $move }]} { break }
    }
}

# ::treesources::Popup w sequence absX absY
proc ::treesources::Popup {w sequence absX absY} {
    set m $w.menu
    if {![winfo exists $m]} {
        menu $m -tearoff 0
        $m add command -label [::tr TreeSourcesLoad]
    }
    $m entryconfigure 0 -command [list ::treesources::LoadSequence $w $sequence]
    tk_popup $m $absX $absY
}

# ::treesources::GameFor setId sequence
#   A game in any of the set's databases that played this sequence from the
#   position, as {base game ply}: the position after the moves is searched in
#   each database, restricted to the games the set holds there, and the first
#   game of the first database that has one is returned.
proc ::treesources::GameFor {setId sequence} {
    if {[::searchsets::Get $setId] eq ""} { return {} }
    if {[catch { sc_game push copyfast }]} { return {} }
    set hit {}
    try {
        foreach move [split $sequence " "] {
            if {$move ne ""} { sc_move addSan $move }
        }
        foreach src [::searchsets::Sources $setId] {
            lassign $src base filter
            set pos ""
            try {
                set pos [sc_filter new $base]
                sc_filter search $base $pos board nocache
                sc_filter and $base $pos $filter
                if {[sc_filter count $base $pos] == 0} { continue }
                lassign [sc_base gameslist $base 0 1 $pos N+] id dummyLine dummyDeleted
                lassign [split $id "_"] gnum ply
                set hit [list $base $gnum $ply]
                break
            } on error {msg options} {
                # A database that closed under the window is not this row's.
                continue
            } finally {
                if {$pos ne ""} { catch { sc_filter release $base $pos } }
            }
        }
    } finally {
        catch { sc_game pop }
    }
    return $hit
}

# ::treesources::LoadSequence w sequence
#   Loads a game that played this move, from the database the game is in (not
#   from whichever database happens to be current), and goes to the move.
proc ::treesources::LoadSequence {w sequence} {
    set setId [::treesources::SetOf $w]
    set hit [::treesources::GameFor $setId $sequence]
    if {![llength $hit]} {
        ::treesources::Status $w [::tr TreeSourcesNoGame]
        return
    }
    lassign $hit base gnum ply
    ::file::SwitchToBase $base 0
    catch { ::game::Load $gnum $ply }
}
