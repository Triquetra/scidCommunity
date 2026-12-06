# Copyright (C) 2026 David Crandall
# SPDX-License-Identifier: GPL-2.0-or-later
#
# tree_sources.tcl -- the tree over a set's sources.
#
#   xvfb-run -a ./scidCommunity tests/tcl/tree_sources.tcl
#
# A set owns one filter per database, so the tree over a set is the sum of the
# per-database trees: for every source, the games the set holds there that
# reached the position on the board, and the moves they played from it, keyed by
# the move sequence. The checks here are that sum (against the per-database
# trees computed independently), that the aggregate follows the set - a refined
# set, a source replaced in place - rather than a snapshot taken when the window
# opened, and that games whose start position differs are accounted for the way
# the help says: they join at the ply where they reach the position, and a game
# that never reaches it is not in the tree at all.
#
# The one-database case is also the renderer's own proof: the aggregate over a
# single source must print exactly what sc_tree stats prints for that database,
# column for column, which pins the copied FIDE table and every rounding rule.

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

# The app runs this file instead of its own start.tcl, so the Tcl side of the
# program is loaded here: the set, the view and the tree under test are all Tcl.
set root [file normalize [file join [file dirname [info script]] .. ..]]
source [file join $root tcl start.tcl]
set ::autoLoadBases {}
set ::windowsDock 0

set dir [file normalize [file join [pwd] treesrc-fixture]]
file delete -force $dir
file mkdir $dir
set ::scidBasesDir $dir

set stem [file join $dir "scid_treesrc_[pid]"]

proc mkbase {name pgn} {
    global stem
    set file "${stem}_$name.pgn"
    set fd [open $file w]
    puts $fd $pgn
    close $fd
    set h [sc_base create SCID5 "${stem}_$name"]
    sc_base import $h $file
    return $h
}

# Base A: three games from the standard start.
set A [mkbase alpha {[Event "a1"]
[White "W1"]
[Black "B1"]
[WhiteElo "2400"]
[BlackElo "2200"]
[Date "2020.01.01"]
[Result "1-0"]

1. e4 e5 2. Nf3 Nc6 1-0

[Event "a2"]
[White "W2"]
[Black "B2"]
[WhiteElo "2000"]
[BlackElo "2100"]
[Date "2021.05.05"]
[Result "0-1"]

1. e4 c5 2. Nf3 d6 0-1

[Event "a3"]
[White "W3"]
[Black "B3"]
[Date "2019.03.03"]
[Result "1/2-1/2"]

1. d4 d5 2. c4 e6 1/2-1/2}]

# Base B: four games from the standard start, one that starts from the standard
# start written as a FEN (b4), and one that starts after 1.e4 (b5). b4 reaches
# the root at its own ply 0; b5 never reaches it from its start.
set B [mkbase beta {[Event "b1"]
[White "W1"]
[Black "B1"]
[WhiteElo "2300"]
[BlackElo "2200"]
[Date "2020.02.02"]
[Result "1-0"]

1. e4 e5 2. Nf3 Nf6 1-0

[Event "b2"]
[White "W4"]
[Black "B4"]
[Result "0-1"]

1. e4 e5 2. Bc4 Nc6 0-1

[Event "b3"]
[White "W5"]
[Black "B5"]
[Date "2018.06.06"]
[Result "1-0"]

1. d4 Nf6 2. c4 e6 1-0

[Event "b6"]
[White "W8"]
[Black "B8"]
[Result "1/2-1/2"]

1. c4 e5 2. Nc3 1/2-1/2

[Event "b4"]
[White "W6"]
[Black "B6"]
[Result "1/2-1/2"]
[SetUp "1"]
[FEN "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"]

1. e4 c5 2. Nf3 1/2-1/2

[Event "b5"]
[White "W7"]
[Black "B7"]
[Result "1-0"]
[SetUp "1"]
[FEN "rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1"]

1... e5 2. Nf3 1-0}]

checkEq "two fixture bases" "[sc_base numGames $A],[sc_base numGames $B]" "3,6"

# The root position: the standard start, in base A.
sc_base switch $A
sc_game load 1
sc_move start
checkEq "the board is at the standard start" "[sc_pos fen] [sc_pos side]" \
    "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1 white"

# Each database's source filter: every game, as an empty stack's set holds.
set fa [sc_filter new $A]
set fb [sc_filter new $B]
set setMain [::searchsets::Create [list [list $A $fa] [list $B $fb]]]
check "the set exists" [expr {[::searchsets::Get $setMain] ne ""}]
checkEq "the set names its two databases" [llength [::searchsets::Sources $setMain]] 2

# ---------------------------------------------------------------- the sum --
# The per-database trees, computed the way the single-database window does:
# a position search, then sc_filter treestats. Summed by move sequence.
proc perBaseCounts {base filter {depth 1}} {
    set pos [sc_filter new $base]
    sc_filter search $base $pos board nocache
    sc_filter and $base $pos $filter
    set out [dict create]
    foreach row [sc_filter treestats $base $pos $depth] {
        dict incr out [lindex $row 0] [lindex $row 1]
    }
    sc_filter release $base $pos
    return $out
}
proc aggrCounts {stats} {
    set out [dict create]
    foreach row [dict get $stats rows] { dict set out [dict get $row seq] [dict get $row n] }
    return $out
}
set sumA [perBaseCounts $A $fa]
set sumB [perBaseCounts $B $fb]
set expected [dict create]
foreach src [list $sumA $sumB] {
    foreach {seq n} $src { dict incr expected $seq $n }
}
checkEq "base A sees three games at the start" "[dict get $sumA e4],[dict get $sumA d4]" "2,1"
checkEq "base B sees six games at the start" \
    "[dict get $sumB e4],[dict get $sumB d4],[dict get $sumB c4]" "3,1,1"

set stats [::treesources::Stats $setMain]
check "the aggregate is not empty" [expr {[llength [dict get $stats rows]] > 0}]
checkEq "the aggregate is the sum of the per-base trees" [aggrCounts $stats] $expected
set got [aggrCounts $stats]
checkEq "e4 is counted five times" [dict get $got e4] 5
checkEq "d4 is counted twice" [dict get $got d4] 2
checkEq "c4 is counted once" [dict get $got c4] 1
checkEq "eight of the nine games reached the position" [dict get $stats n] 8
checkEq "the set holds all nine games" [dict get $stats games] 9
checkEq "both databases were read" [llength [dict get $stats bases]] 2

# Every column of a row is the sum of what the databases hold, not a copy of
# one of them: A's e4 games scored 1-0 and 0-1, B's 1-0, 0-1 and a draw.
set e4 {}
foreach row [dict get $stats rows] {
    if {[dict get $row seq] eq "e4"} { set e4 $row }
}
check "the e4 row is there" [expr {[llength $e4] > 0}]
checkEq "e4: five games, two white wins, one draw, two black wins" \
    "[dict get $e4 n],[dict get $e4 w],[dict get $e4 d],[dict get $e4 b]" "5,2,1,2"
checkEq "e4 scores 50% (2 + 0.5*1 of 5)" [::treesources::Score $e4] 500
checkEq "e4's ratings are summed over both databases" \
    "[dict get $e4 eloW],[dict get $e4 eloB],[dict get $e4 eloCount]" "6700,6500,3"

# ------------------------------------------------------------ the plies --
# Deeper rows are keyed by the whole sequence, added up the same way.
set stats2 [::treesources::Stats $setMain 2]
set sum2 [dict create]
foreach src [list [perBaseCounts $A $fa 2] [perBaseCounts $B $fb 2]] {
    foreach {seq n} $src { dict incr sum2 $seq $n }
}
set got2 [aggrCounts $stats2]
checkEq "the two-ply aggregate is the sum of the per-base trees" $got2 $sum2
checkEq "e4 e5 is three games over two databases" [dict get $got2 {e4 e5}] 3
checkEq "e4 c5 is two games over two databases" [dict get $got2 {e4 c5}] 2

# --------------------------------------------------- the moving position --
# After 1.e4 e5 the root is another position, and b5 - which starts there as a
# FEN - joins the same tree at its own first ply instead of being dropped or
# counted from its start.
sc_move forward
sc_move forward
checkEq "the board is after 1.e4 e5" "[sc_pos fen]" \
    "rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2"
set statsE5 [::treesources::Stats $setMain]
set sumE5 [dict create]
foreach src [list [perBaseCounts $A $fa] [perBaseCounts $B $fb]] {
    foreach {seq n} $src { dict incr sumE5 $seq $n }
}
checkEq "the aggregate follows the board" [aggrCounts $statsE5] $sumE5
set gotE5 [aggrCounts $statsE5]
checkEq "Nf3 is three games after 1.e4 e5" [dict get $gotE5 Nf3] 3
checkEq "four games reached the position after 1.e4 e5" [dict get $statsE5 n] 4
sc_move back
sc_move back

# --------------------------------------------------------- a game's base --
# A move only base B played still names base B, whatever database is current.
checkEq "the current database is A" [sc_base current] $A
set hit [::treesources::GameFor $setMain "c4"]
checkEq "the c4 game was found" [llength $hit] 3
if {[llength $hit] == 3} {
    lassign $hit base gnum ply
    checkEq "the game is in base B, the row's own database" $base $B
    check "the game number is one of B's games" [expr {$gnum >= 1 && $gnum <= 7}]
    check "the ply is the move's" [expr {$ply >= 1}]
}

# ------------------------------------------------------------- refinement --
# A refined set is a new set whose source carries the refinement's own filter:
# a header search here, whose filter says nothing about plies, so the tree can
# only be reading the position from its own search.
set fRefined [sc_filter new $B]
sc_filter search $B $fRefined header -filter RESET -white W1
checkEq "the refined filter holds one game of base B" [sc_filter count $B $fRefined] 1
set step [list header [list -filter RESET -white W1]]
set setRefined [::searchsets::Create [list [list $A $fa] [list $B $fRefined]] {} $setMain $step]
check "the refined set is a set of its own" [expr {$setRefined ne $setMain}]
set gotRefined [aggrCounts [::treesources::Stats $setRefined]]
checkEq "a refinement changes the aggregate" \
    "[dict get $gotRefined e4],[dict get $gotRefined d4]" "3,1"
checkEq "the refined aggregate is four of the nine games" \
    [dict get [::treesources::Stats $setRefined] n] 4
checkEq "the unrefined set still reads its own sources" [dict get $got e4] 5

# The same change made to a set in place, which is what an open window has to
# follow: the sources are re-read on every draw, so the aggregate moves with
# them instead of holding the result it was built with.
set before [dict get [::treesources::Stats $setMain] n]
checkEq "replacing a source in place is accepted" \
    [::searchsets::AddSource $setMain $B $fRefined] 1
set after [dict get [::treesources::Stats $setMain] n]
checkEq "the aggregate is re-read, not a snapshot" "$before->$after" "8->4"

# ------------------------------------------------ the single-database case --
# One source must print exactly what the backend prints for that database, which
# is what pins the renderer (its FIDE table, its roundings, its total row).
set fOne [sc_filter new $A]
set setOne [::searchsets::Create [list [list $A $fOne]]]
set oneText [::treesources::Render [::treesources::Stats $setOne]]
set pos [sc_filter new $A]
sc_filter search $A $pos board nocache
set backendText [sc_tree stats $A $pos 0 frequency 1]
sc_filter release $A $pos
checkEq "the one-database tree reads as sc_tree stats prints it" $oneText $backendText

# And the same after 1.e4, where the side to move is Black: the average rating,
# performance and win columns all read from Black's side, and the single
# database's tree is still the reference.
sc_move forward
set oneTextB [::treesources::Render [::treesources::Stats $setOne]]
set pos [sc_filter new $A]
sc_filter search $A $pos board nocache
set backendTextB [sc_tree stats $A $pos 0 frequency 1]
sc_filter release $A $pos
checkEq "the one-database tree with Black to move matches" $oneTextB $backendTextB
sc_move back

# ---------------------------------------------------------------- window --
# The set's view carries the button; the tree it opens shows the aggregate and
# redraws when the set changes under it.
set view [::merged::Present $setMain]
check "the set has a view" [expr {$view ne ""}]
check "the view has a Tree over the set button" [winfo exists $view.bar.tree]
set treeWin [::treesources::Make $setMain]
check "the tree window opened" [winfo exists $treeWin]
if {[winfo exists $treeWin]} {
    update
    set text [$treeWin.f.tl get 1.0 end]
    check "the tree window shows the e4 row" [expr {[string first ": e4 " $text] >= 0}]
    check "the tree window shows the total line" [expr {[string first "TOTAL" $text] >= 0}]
    check "the tree window says how many games reached the position" \
        [expr {[string first "4 of 4" [$treeWin.foot.status cget -text]] >= 0}] \
        [$treeWin.foot.status cget -text]
    # A source replaced in place redraws the open window. The filter it held when
    # it was replaced a moment ago has been given back, so this is a fresh one.
    set fbAgain [sc_filter new $B]
    sc_filter reset $B $fbAgain full
    ::searchsets::AddSource $setMain $B $fbAgain
    update
    check "the open window redrew with the new sources" \
        [expr {[string first "8 of 9" [$treeWin.foot.status cget -text]] >= 0}] \
        [$treeWin.foot.status cget -text]
    check "the redrawn window lists the d4 row again" \
        [expr {[string first ": d4 " [$treeWin.f.tl get 1.0 end]] >= 0}]
    catch { ::win::closeWindow $treeWin }
}
check "closing the tree window takes it off the open list" \
    [expr {[lsearch -exact [::treesources::Open] $setMain] < 0}]

# And the set going takes its tree with it: the last database closing closes the
# set, and the window that was showing it has nothing left to show.
set treeWin [::treesources::Make $setMain]
check "the tree reopens for the same set" \
    [expr {$treeWin ne "" && [winfo exists $treeWin]}]
foreach b [list $A $B] { catch { ::file::Close $b } }
update
check "the last database closing closed the set" \
    [expr {[::searchsets::Get $setMain] eq ""}]
check "the closed set took its tree with it" [expr {![winfo exists $treeWin]}]

foreach f [glob -nocomplain "${stem}*"] { catch { file delete -force $f } }

puts "\n$checks checks, $fails failures"
exit [expr {$fails ? 1 : 0}]
