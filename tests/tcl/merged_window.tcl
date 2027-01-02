# Copyright (C) 2026 David Crandall
# SPDX-License-Identifier: GPL-2.0-or-later
#
# merged_window.tcl -- the merged game list over real databases.
#
#   ./scidCommunity tests/tcl/merged_window.tcl
#   xvfb-run -a ./scidCommunity tests/tcl/merged_window.tcl   (no display)
#
# mergedlist.tcl (the model) proves the paging. This one proves the window
# built on it: that it opens over a selection, shows the union newest first,
# pages forward and back, and that a row loads from ITS OWN database rather
# than from whichever database happens to be current. It also proves the view
# model: every search presents a set's own window, two sets give two windows,
# a closed database is pruned rather than closing the set, and the pager and
# the columns follow the list.

set root [file normalize [file join [file dirname [info script]] .. ..]]
source [file join $root tcl start.tcl]
set ::autoLoadBases {}
# The window's own title and geometry are part of what is tested here, and a
# docked window has neither: it is a tab in the main window.
set ::windowsDock 0
# The startup layout may restore the docked Game List; these tests build their
# own windows undocked.
foreach w [dict values $::merged::views] { catch { ::win::closeWindow $w } }
update

set ::checks 0
proc check {label got expected} {
    incr ::checks
    if {$got ne $expected} { error "$label: expected '$expected', got '$got'" }
    puts "  ok   $label"
}

set dir [file normalize [file join [pwd] mergedwin-fixture]]
file delete -force $dir
file mkdir $dir
set ::scidBasesDir $dir

# Each game carries its own opening, so two searches can find different games.
proc writePgn {path games} {
    set fh [open $path w]
    set n 0
    foreach game $games {
        incr n
        lassign $game date white black moves
        puts $fh "\[Event \"Fixture $n\"\]\n\[Site \"Nowhere\"\]\n\[Date \"$date\"\]\n\[Round \"$n\"\]"
        puts $fh "\[White \"$white\"\]\n\[Black \"$black\"\]\n\[Result \"1-0\"\]\n"
        puts $fh "$moves 1-0\n"
    }
    close $fh
}
writePgn [file join $dir one.pgn] {
    {2020.05.01 Anderssen Adolf {1. e4 e5 2. Nf3 Nc6}}
    {2018.07.04 Carlsen Magnus {1. d4 d5 2. c4 e6}}
}
writePgn [file join $dir two.pgn] {
    {2019.06.20 Fischer Robert {1. d4 d5 2. c4 c6}}
    {2017.03.09 Ding Liren {1. e4 e5 2. Bc4 Nf6}}
}

# The selection the window opens over: both files, neither open yet.
set sel [dict create kind databases paths \
    [list [file join $dir one.pgn] [file join $dir two.pgn]]]
set ::merged::pagerMode auto
set ::merged::pagerCustom 100
set ::dbselect::lastSelection $sel

puts "\n== Ctrl+L opens the Game List on the board's database =="
set resolved [::dbselect::Resolve $sel]
set ids [dict get $resolved ids]
set boardBase [lindex $ids 0]
sc_base switch $boardBase
::merged::Open
update
set win .mergedWin
check "the window exists" [winfo exists $win] 1
set list $win.body.list
check "the Game List kept its legacy name" [string match "*Game List*" [wm title $win]] 1
check "Ctrl+L targets the board's database" [::merged::Bases $win] [list $boardBase]
check "a single database is a one-source view" [llength [$list children {}]] 2
destroy $win
# A multi-database view comes from a search or the selector, not from Ctrl+L.
::merged::OpenBases $ids
update
set win .mergedWin
set list $win.body.list
check "both files were opened for it" [llength [::merged::Bases]] 2
check "it lists every game" [llength [$list children {}]] 4

puts "\n== newest first, with each row's own database =="
set dates {}
set basenames {}
foreach id [$list children {}] {
    lassign [split $id ":"] base idx
    lappend dates [$list set $id date]
    lappend basenames [::file::BaseName $base]
}
check "the newest game is first" [lindex $dates 0] "2020.05.01"
check "the oldest is last" [lindex $dates end] "2017.03.09"
check "rows come from both databases" [llength [lsort -unique $basenames]] 2

puts "\n== a row loads from its own database =="
# Pick a row that is not the current database's, so a wrong base shows up.
set other ""
foreach id [$list children {}] {
    lassign [split $id ":"] base idx
    if {$base != [sc_base current]} { set other $id; break }
}
check "there is a row from another database" [expr {$other ne ""}] 1
lassign [split $other ":"] wantBase wantIdx
lassign [split $wantIdx "_"] wantGame wantPly
$list selection set $other
::merged::LoadGame $win
update idletasks
check "the switched-to database is the row's" [sc_base current] $wantBase
check "the loaded game is the row's" [sc_game number] $wantGame

puts "\n== sorting by another heading =="
set before [$list set [lindex [$list children {}] 0] white]
::merged::SortBy $win white
update idletasks
set names {}
foreach id [$list children {}] { lappend names [$list set $id white] }
# A heading sorts in its default direction first, like the single-database
# list (White ascending); clicking it again reverses it.
set expect [lsort -nocase $names]
if {[string index [::merged::Criteria] 1] eq "-"} { set expect [lreverse $expect] }
check "names come out in order" $names $expect
check "the criteria followed the heading" [::merged::Criteria] "w+"
::merged::SortBy $win white
check "clicking again reverses it" [::merged::Criteria] "w-"

puts "\n== paging =="
set ::merged::pagerMode custom
set ::merged::pagerCustom 2
::merged::PagerMode $win custom
update idletasks
set firstPage [lmap id [$list children {}] {lindex [split $id ":"] 1}]
check "a page holds two rows" [llength $firstPage] 2
::merged::Step $win 1
update idletasks
set secondPage [lmap id [$list children {}] {lindex [split $id ":"] 1}]
check "the next page is different rows" [expr {$secondPage ne $firstPage}] 1
::merged::Step $win -1
update idletasks
set backPage [lmap id [$list children {}] {lindex [split $id ":"] 1}]
check "Previous page returns the first page" $backPage $firstPage

puts "\n== the pager says which page this is =="
check "the first page is page 1 of 2" [$win.foot.pos cget -text] "Page 1 of 2"
::merged::Step $win 1
update idletasks
check "the second page says so" [$win.foot.pos cget -text] "Page 2 of 2"
# Issue #743: Next page on the last page used to show an empty page, and
# Previous then had to be pressed twice.
set lastPage [lmap id [$list children {}] {lindex [split $id ":"] 1}]
::merged::Step $win 1
update idletasks
check "Next page on the last page keeps its rows" \
    [lmap id [$list children {}] {lindex [split $id ":"] 1}] $lastPage
::merged::Step $win -1
update idletasks
check "and going back says so too" [$win.foot.pos cget -text] "Page 1 of 2"

puts "\n== the pager mode is an application option =="
# Sticky across views and across a restart: the mode is registered with the
# options writer, which is what carries it to the next start.
check "the mode is written to the options file" \
    [expr {[lsearch -exact $::autosave_opt ::merged::pagerMode] >= 0}] 1
check "and so is the custom size" \
    [expr {[lsearch -exact $::autosave_opt ::merged::pagerCustom] >= 0}] 1
::merged::PagerMode $win all
update idletasks
check "All games puts the whole result on one page" [::merged::PageSize $win] 4
check "and the list shows it" [llength [$list children {}]] 4
::merged::PagerMode $win custom
update idletasks
check "Custom returns to the chosen size" [::merged::PageSize $win] 2

puts "\n== Auto fits the list and follows a resize =="
# A page is as tall as the room under the heading: the heading holds no game, so
# counting it in asks for a row that is then clipped. The check is the arithmetic
# of it - the page fits, and one row more would not.
proc fitsPage {list rows} {
    set rh [::merged::RowHeight $list]
    set head [::merged::HeadingHeight $list]
    set h [winfo height $list]
    return [expr {$rows * $rh + $head <= $h && ($rows + 1) * $rh + $head > $h}]
}

# The widget a packed widget is laid out in: a geometry master is not a parent,
# and "the buttons have a row of their own" is a question about the master.
proc packMaster {w} {
    set info [pack info $w]
    set i [lsearch -exact $info -in]
    if {$i < 0 || $i + 1 >= [llength $info]} { return [winfo parent $w] }
    return [lindex $info [expr {$i + 1}]]
}
set ::merged::pagerMode auto
wm geometry $win 700x240
update
set small [::merged::PageSize $win]
check "Auto is the rows that fit" [expr {$small > 1}] 1
check "and the last row of the page is not clipped" \
    [fitsPage $list $small] 1
wm geometry $win 700x520
update
set tall [::merged::PageSize $win]
check "a taller list fits more rows" [expr {$tall > $small}] 1
check "and its page is not clipped either" [fitsPage $list $tall] 1

puts "\n== columns and layouts =="
# The 24 legacy fields plus the Database column, each with its layout width and
# anchor. A width the reader drags is written into the layout and survives a
# redraw; a named layout replaces order, widths, anchors, sort and find bar.
set layout [::merged::LayoutOf $win]
check "a fresh window starts with the legacy columns" \
    [lindex [$list cget -displaycolumns] 0] "db"
check "the White column has the layout's width" \
    [$list column white -width] [lindex $::merged_ColWidth($layout) 3]
check "Result is centred, as the legacy list had it" \
    [$list column result -anchor] [lindex $::merged_ColAnchor($layout) 1]
lset ::merged_ColWidth($layout) 3 300
$list column white -width 300
::merged::FitColumns $win
check "a dragged column keeps its width" [$list column white -width] 300
::merged::LayoutApply $win Full
update
check "a named layout changes the visible columns" \
    [expr {[lsearch -exact [$list cget -displaycolumns] "white"] > 0}] 1
check "and the full layout is sorted by Number" [::merged::Criteria] "N+"
::merged::LayoutApply $win DEFAULT
update
check "Defaults restores the built-in order" \
    [lindex [$list cget -displaycolumns] end] "num"
check "and the built-in sort" [::merged::Criteria] "d-"
# Layouts can be added, aligned and removed like the legacy headers.
set orderBefore [llength $::merged_ColOrder($layout)]
::merged::RemoveColumn $win site
check "removing a field takes it off the display order" \
    [llength $::merged_ColOrder($layout)] [expr {$orderBefore - 1}]
::merged::InsertColumn $win 10 date
check "adding a field puts it back" \
    [expr {[lsearch -exact $::merged_ColOrder($layout) 10] >= 0}] 1
::merged::SetColumnAnchor $win white e
check "aligning a field is remembered" \
    [$list column white -anchor] e

puts "\n== Database and Number headings sort =="
::merged::SortBy $win db
check "the Database heading orders the list" [::merged::Criteria] "x-"
update idletasks
set seen {}
foreach id [$list children {}] {
    set b [lindex [split $id ":"] 0]
    if {[llength $seen] == 0 || [lindex $seen end] ne $b} { lappend seen $b }
}
check "every database is one run of rows" [llength $seen] [llength [lsort -unique $seen]]
::merged::SortBy $win num
check "the Number heading sorts as the legacy list did" [::merged::Criteria] "N+"
update idletasks
set nums {}
foreach id [$list children {}] { lappend nums [$list set $id num] }
check "and the numbers come out in order" $nums [lsort -integer $nums]

puts "\n== actions take their row's database =="
# Delete the flag on a row that belongs to the other database, then read it back
# from that database: a merged action that fell back to the current database
# would flag the wrong game.
::merged::SortBy $win date
update idletasks
set id [lindex [$list children {}] 0]
lassign [::merged::Parts $id] targetBase targetGame targetPly
# Make a DIFFERENT database current first: an action that fell back to "the
# current database" would then flag the wrong game.
foreach b [sc_base list] {
    if {$b != $targetBase && [sc_base numGames $b] > 0} {
        ::file::SwitchToBase $b 0
        break
    }
}
check "the current database is not the row's" [expr {[sc_base current] != $targetBase}] 1
catch { ::game::Load 1 0 }
$list selection set $id
::merged::SetFlags $win set
update idletasks
check "the row's own game is flagged deleted" \
    [sc_base gameflag $targetBase $targetGame get del] 1
check "and the action did not switch databases under the reader" \
    [expr {[sc_base current] != $targetBase}] 1

# Copying out of the list must not move the reader.
set was [sc_base current]
set wasGame [sc_game number]
$list selection set [lindex [$list children {}] 0]
set text [::merged::Text [::merged::Selection $win]]
check "the selected game came out as PGN" \
    [expr {[string first "e4 e5" $text] >= 0}] 1
check "the reader is still where they were" [sc_base current] $was
check "and on the same game" [sc_game number] $wasGame

puts "\n== a row shows its game number, not the position in it =="
set any [lindex [$list children {}] 0]
lassign [::merged::Parts $any] nb ng np
check "the Number column is the game's number" [$list set $any num] $ng

puts "\n== an action redraws the page on screen =="
set page [lrange [$list children {}] 0 3]
set keep [lindex $page 1]
$list selection set $keep
::merged::SetFlags $win unset
check "the same page is drawn again" [lrange [$list children {}] 0 3] $page
check "and the row the reader had selected is still selected" \
    [expr {[lsearch -exact [$list selection] $keep] >= 0}] 1

# A search over several databases decides what to show, and it is the search
# that decides it: the presentation point is inside the run, so this drives the
# real run rather than a helper of its own.
puts "\n== a multi-database search decides what to show =="
set bothBases [::merged::Bases $win]
destroy $win

# The windows below drive the shared run, which reports through the window it is
# given and stops a search when that window is gone: each fake search window has
# to exist for a run to finish. It carries the two widgets the run writes to -
# the target frame's label, which says what the window searches, and the label
# that reports progress - because those are part of what a search does.
canvas .progbar -width 300 -height 20
ttk::button .progstop -text Stop
progressBarSet .progbar 301 21
rename ::search::progress_ ::search::progress_real
proc ::search::progress_ {w action} {}

proc ::search::fakeWindow {w selection} {
    if {![winfo exists $w]} {
        toplevel $w
        wm withdraw $w
        ttk::label $w.label -anchor w
        ttk::frame $w.refdb
        ttk::label $w.refdb.summary -anchor w
    }
    set ::search::target_($w) $selection
    set ::search::dbase_($w) [::search::openMembers_ $w]
    set ::search::filter_($w) dbfilter
    set ::search::filterOp_($w) reset
    set ::search::barWidget_($w) .progbar
    set ::search::barWidth_($w) 301
    set ::search::hideWidgets_($w) {}
    set ::search::atRest_($w) keep
    set ::search::stopWidget_($w) .progstop
    set ::search::labelWidget_($w) $w.label
    $w.refdb.summary configure -text [::search::targetDescription_ $w]
}

set bothPaths [list [file join $dir one.pgn] [file join $dir two.pgn]]
set dbSelection [dict create kind databases paths $bothPaths]
set fw .fakesearch
::search::fakeWindow $fw $dbSelection
proc ::search::testMovesA {} { return [list [list moves {e4 e5} wb 0]] }
proc ::search::testMovesB {} { return [list [list moves {d4 d5} wb 0]] }

set views [lsearch -all [winfo children .] .mergedWin*]
::search::runAll_ $fw ::search::testMovesA -temp 1
update
check "a multi-database search always opens one merged view" \
    [expr {[llength [lsearch -all [winfo children .] .mergedWin*]] == [llength $views] + 1}] 1
check "the search made its set" \
    [expr {[llength [::searchsets::List]] == 1}] 1
foreach s [::searchsets::List] { ::searchsets::Close $s }
update
# The default view is what the menu opens, and the sections below use it: the
# set views are the ones this harness goes on to test.
::merged::Open
update
set win .mergedWin
check "the menu opens the default view" [winfo exists $win] 1

# A search's result is a set, and the window adopts it: the next search refines
# what is on screen instead of searching the same databases again, and the next
# window starts there too.
puts "\n== the set a search makes becomes the window's target =="
foreach s [::searchsets::List] { ::searchsets::Close $s }
::search::fakeWindow $fw $dbSelection
::search::runAll_ $fw ::search::testMovesA -temp 1
set adopted [lindex [::searchsets::List] 0]
check "the search made a set" [expr {$adopted ne ""}] 1
# Read before the window is allowed to close: while it is open its next search
# refines the set it made, and once it closes its target goes with it - which is
# why the picker's memory below is checked as well.
check "the window now searches inside it" [::search::targetSet_ $fw] $adopted
check "and its label names the view it opened" \
    [$fw.refdb.summary cget -text] [::searchsets::Name $adopted]
update
# The label the window showed is gone with the window: a search that presents a
# result closes its own window, so what survives is the picker's memory.
check "and the view it opened is named by its number" \
    [lindex [split [::searchsets::Name $adopted] " "] 0] "View"
check "the selection the next window starts from is the set" \
    [dict get [::dbselect::LastOrDefault] id] $adopted
check "and it still carries the databases" \
    [llength [dict get [::dbselect::LastOrDefault] paths]] 2

# The "Search (new filter)" button is the same run with -newFilter: the child it
# makes is a refinement of the set on screen, so it knows the set it came from.
# The operation is AND: a reset search starts a chain of its own (that is what
# IGNORE means), and a chain is what this section is about.
set child ""
if {![winfo exists $fw]} {
    ::search::fakeWindow $fw $dbSelection
    # The run above adopted the set on the window it closed, so the window that
    # runs this one starts where the last reader left off.
    set ::search::target_($fw) \
        [dict create kind set id $adopted paths $bothPaths]
    ::search::targetChanged_ $fw
}
set ::search::filterOp_($fw) and
::search::runAll_ $fw ::search::testMovesB -newFilter 1
update
foreach s [::searchsets::List] {
    if {$s ne $adopted} { set child $s }
}
check "the new-filter search made a child set" [expr {$child ne ""}] 1
check "whose parent is the set it refined" \
    [dict get [::searchsets::Get $child] parent] $adopted
check "and whose chain has both steps" [llength [::search::chainOf_ $child]] 2
check "the window targets the child it just made" [::search::targetSet_ $fw] $child
foreach s [::searchsets::List] { ::searchsets::Close $s }
update


# The status counts the games the filters hold, not the databases' games.
puts "\n== the status counts results =="
::merged::Open
update
set sb [lindex [::merged::Bases $win] 0]
set allGames 0
foreach b [::merged::Bases $win] { incr allGames [sc_base numGames $b] }
sc_filter reset $sb dbfilter empty
::merged::Show $win redraw
set shown 0
foreach b [::merged::Bases $win] { incr shown [sc_filter count $b dbfilter] }
check "the filters hold fewer games than the databases" [expr {$shown < $allGames}] 1
check "and the status says so" \
    [string first "$shown games" [$win.foot.status cget -text]] \
    [string first "$shown games" "[llength [::merged::Bases $win]] databases, $shown games"]
sc_filter reset $sb dbfilter full

# A handle names whatever opened after its database closed: a row action must not
# land in that other database.
puts "\n== a row whose database changed is not acted on =="
destroy $win
::merged::Open
update
set sl $win.body.list
set rowIds [$sl children {}]
$sl selection set [lindex $rowIds 0]
set ::staleWarned 0
rename tk_messageBox _tk_messageBox_real
proc tk_messageBox {args} { incr ::staleWarned; return ok }
check "a row of an unchanged database is acted on" [llength [::merged::Selection $win]] 1
set b0 [lindex [::merged::Parts [lindex $rowIds 0]] 0]
# The row's database is identified by its file, not by the name it shows.
dict set ::merged::paths($win) $b0 "/somewhere/else.si4"
check "a row whose handle names another file is dropped" [llength [::merged::Selection $win]] 0
check "and the reader is told" $::staleWarned 1
rename tk_messageBox {}
rename _tk_messageBox_real tk_messageBox

puts "\n== every search presents a set, -temp or not =="
rename tk_messageBox _tk_real
proc tk_messageBox {args} { puts "messageBox: $args"; return ok }
# The CQL window passes -temp 1 (its result lives in a temporary filter until the
# query succeeds). Gating the view on that flag left the merged list frozen for
# every CQL search; this drives the same flag through the shared run.
destroy $win
# The fake search windows were built above, with the progress bar the shared run
# drives. Each search starts from the databases, so each makes a set of its own:
# a second search in the same window would refine the first one's set.
set w $fw
set cmdA ::search::testMovesA
set cmdB ::search::testMovesB
foreach pair [list [list .fakesearchA $cmdA] [list .fakesearchB $cmdB]] {
    lassign $pair fw2 cmd
    ::search::fakeWindow $fw2 $dbSelection
    ::search::runAll_ $fw2 $cmd -temp 1
    update
}
set sets [::searchsets::List]
check "the two searches made two sets" [llength $sets] 2
set firstSet [lindex $sets 0]
set secondSet [lindex $sets 1]
set w1 [::merged::WinFor $firstSet]
set w2 [::merged::WinFor $secondSet]
check "each set has a window" [expr {$w1 ne "" && $w2 ne ""}] 1
check "and they are different windows" [expr {$w1 ne $w2}] 1
set rows1 [$w1.body.list children {}]
set rows2 [$w2.body.list children {}]
check "the first search's view shows its own games" [llength $rows1] 2
check "the second search's view shows its own games" [llength $rows2] 2
check "the two views show different games" [expr {$rows1 ne $rows2}] 1
check "and neither is the older default list" [winfo exists $win] 0
rename tk_messageBox {}
rename _tk_real tk_messageBox

puts "\n== Negate after Remove keeps the removed games out =="
# A removal is a step of the chain, and Negate does not touch it: every search
# step is inverted and every join swapped, while the games the reader excluded
# one at a time stay excluded.
set invSet $firstSet
set invWin $w1
set gone [lindex [$invWin.body.list children {}] 0]
lassign [::merged::Parts $gone] gb gnum gply
$invWin.body.list selection set $gone
::merged::ExcludeSelection $invWin
update
check "the removal takes that game out of the list" \
    [expr {[lsearch -exact [$invWin.body.list children {}] $gone] < 0}] 1
check "and it is a step of the chain" \
    [llength [lsearch -all [lmap node [::searchsets::Stack $invSet] \
        {::stack::IsRemove $node}] 1]] 1
::merged::NegateStack $invWin
update
check "and Negate does not put it back" \
    [expr {[lsearch -exact [$invWin.body.list children {}] $gone] < 0}] 1
check "the removal is still in the chain, untouched" \
    [llength [lsearch -all [lmap node [::searchsets::Stack $invSet] \
        {::stack::IsRemove $node}] 1]] 1

puts "\n== a new-filter search over several databases ==="
# The result of a search over several databases is a set whatever the button
# says; what -newFilter changes is that the databases' own filters are left as
# they were. Both are emptied first, so a copy would show up as games.
set b1 [lindex $bothBases 0]
set b2 [lindex $bothBases 1]
sc_filter reset $b1 dbfilter empty
sc_filter reset $b2 dbfilter empty
# This window starts over from the databases, not from a set a previous section
# left behind.
::search::fakeWindow $w $dbSelection
set before [::searchsets::List]
::search::runAll_ $w ::search::testMovesA -newFilter 1
update
set newSet ""
foreach s [::searchsets::List] {
    if {[lsearch -exact $before $s] < 0} { set newSet $s }
}
check "the new-filter search made a set of its own" [expr {$newSet ne ""}] 1
check "holding what each database found" [::searchsets::Games $newSet] 2
check "and it did not touch the databases' own filters" \
    [list [sc_filter count $b1 dbfilter] [sc_filter count $b2 dbfilter]] {0 0}
set nv [::merged::WinFor $newSet]
check "the set's view is open" [expr {$nv ne ""}] 1
::merged::PagerMode $nv all
update
check "and lists the result" [llength [$nv.body.list children {}]] 2

# The view's databases are edited in the database picker itself: the same list a
# search uses, offered without the views tab, with the databases this view holds
# already ticked - and OK is off until the ticks stand for a different set,
# because editing a membership re-runs the view's stack in every member.
puts "\n== the databases dialog is the picker =="
writePgn [file join $dir three.pgn] {
    {2021.01.01 Tal Mikhail {1. e4 e5 2. Nf3 Nf6}}
    {2016.02.02 Karpov Anatoly {1. d4 Nf6 2. c4 e6}}
}
set third [file join $dir three.pgn]
check "the third file is not open" [::dbselect::IsOpen $third] 0

::merged::Membership $nv
update
set dw .dbselect
check "the dialog is the picker" [winfo exists $dw] 1
check "with no tab strip" [expr {![winfo exists $dw.nb]}] 1
set tv $dw.databases.tree
check "the list is the dialog's own" [winfo exists $tv] 1
check "the view's databases are ticked" [llength [::dbselect::SelectedKeys]] 2
check "and OK waits for a change" [$dw.foot.ok cget -state] disabled

set thirdKey [::dbselect::CanonKey $third]
check "the list offers a database that is not open" \
    [expr {[$tv exists $thirdKey] ? 1 : 0}] 1
::dbselect::Toggle $thirdKey
update
check "ticking one turns OK on" [$dw.foot.ok cget -state] normal
$dw.foot.ok invoke
update
check "the file that was not open is open now" [::dbselect::IsOpen $third] 1
check "and joined the view" [llength [::searchsets::Bases $newSet]] 3
set newBase [::dbselect::HandleForPath $third]
set src [lindex [lsort -integer -index 0 [::searchsets::Sources $newSet]] end]
check "brought to the view's own result" [sc_filter count [lindex $src 0] [lindex $src 1]] 1

::merged::Membership $nv
update
check "re-opened, it shows all three" [llength [::dbselect::SelectedKeys]] 3
::dbselect::Toggle $thirdKey
update
$dw.foot.ok invoke
update
check "unticking takes the database out again" \
    [llength [::searchsets::Bases $newSet]] 2
unset -nocomplain newBase

puts "\n== a database added to a set joins at the set's own result =="
# setA is one search (moves e4 e5); setB refines it (AND moves d4 d5), so it
# holds nothing. Bringing another database to setB replays both searches there,
# in the order they were made: replayed newest first, setA's reset would run
# last and replace the intersection with setA's games.
sc_filter reset $b1 dbfilter full
sc_filter reset $b2 dbfilter full
set setA [::searchsets::Create [list [list $b2 [sc_filter new $b2]]] {} "" \
    {reset {moves {e4 e5} wb 0} {} 0 0}]
set setB [::searchsets::Create [list [list $b2 [sc_filter new $b2]]] {} $setA \
    {and {moves {d4 d5} wb 0} {} 0 0}]
check "the chain replays the searches oldest first" \
    [lindex [::search::chainOf_ $setB] 0] {reset {moves {e4 e5} wb 0} {} 0 0}
set fa [::search::MemberFilter_ $setA $b1]
check "the added database holds the set's games" [sc_filter count $b1 $fa] 1
sc_filter release $b1 $fa
set fb [::search::MemberFilter_ $setB $b1]
check "and the refinement's, not the games the refinement excluded" \
    [sc_filter count $b1 $fb] 0
sc_filter release $b1 $fb
::searchsets::Close $setB
::searchsets::Close $setA
update

puts "\n== a database added to a view is searched over its own filter =="
# The reader narrowed the database before adding it: the view's searches run over
# what is left, as they did before the chain kept levels. An AND view only - a
# RESET view searches every game, and that is held above.
set gv [::searchsets::Create [list [list $b2 [sc_filter new $b2]]] {} "" \
    {and {moves {e4 e5} wb 0} {} 0 0} [dict create $b2 [sc_filter new $b2]]]
# b1 has never been in this view, so it has no levels of its own: the case a
# reader adding a database meets. The search matches in b1 when nothing is
# filtered out (checked below), so finding none means the filter was the ground.
sc_filter reset $b1 dbfilter empty
set gvNone [::search::MemberFilter_ $gv $b1]
check "with every game filtered out, the added database finds none" \
    [sc_filter count $b1 $gvNone] 0
sc_filter release $b1 $gvNone
::searchsets::Close $gv
update
set gv [::searchsets::Create [list [list $b2 [sc_filter new $b2]]] {} "" \
    {and {moves {e4 e5} wb 0} {} 0 0} [dict create $b2 [sc_filter new $b2]]]
sc_filter reset $b1 dbfilter full
set gvAll [::search::MemberFilter_ $gv $b1]
check "and with nothing filtered out it finds the games" \
    [expr {[sc_filter count $b1 $gvAll] > 0}] 1
sc_filter release $b1 $gvAll
::searchsets::Close $gv
update

puts "\n== a view is named by its databases and its number =="
set title [wm title $w2]
set setName [::searchsets::Name $secondSet]
check "the tab is titled by the view alone" $title \
    "scidCommunity: View [::searchsets::Number $secondSet]"
check "and the view names its databases before its number" $setName \
    "View [::searchsets::Number $secondSet] \u00b7 [::file::BaseName [lindex [::searchsets::Bases $secondSet] 0]] +1"

puts "\n== two views at the same time =="
# Presenting a set that already has a window raises it instead of duplicating it.
set mergedWins [lsearch -all [winfo children .] .mergedWin*]
::merged::Present $firstSet
update
check "presenting it again did not open a second window" \
    [lsearch -all [winfo children .] .mergedWin*] $mergedWins
check "the first view kept its window" [::merged::WinFor $firstSet] $w1
check "and the second is still open" [winfo exists $w2] 1
# Views are numbered as views, not as searches: a refine adds a step to the view
# it is in, so the next view to open takes the next free number and the reader
# counting windows never meets a gap.
check "two open views are numbered 1 and 2" \
    [lsort -integer [list $::merged::no($w1) $::merged::no($w2)]] {1 2}

puts "\n== closing a member database prunes it =="
set victim [lindex [::searchsets::Bases $secondSet] 0]
set survivor [lindex [::searchsets::Bases $secondSet] 1]
sc_base close $victim
::searchsets::BaseClosed $victim
update
check "the set is still there" \
    [expr {[lsearch -exact [::searchsets::List] $secondSet] >= 0}] 1
check "with the other database" [::searchsets::Bases $secondSet] $survivor
check "the view is still open" [winfo exists $w2] 1
set left {}
foreach id [$w2.body.list children {}] { lappend left [lindex [split $id ":"] 0] }
check "and lists only the database that is left" [lsort -unique $left] $survivor
check "its rows are that database's games" [llength [$w2.body.list children {}]] 1
# Both searches ran over both databases, so both sets held it: the prune is
# applied to every set that did, and every view of them stays open.
check "the set of the other view lost it too" [::searchsets::Bases $firstSet] $survivor
check "and its view is still open" [winfo exists $w1] 1

puts "\n== closing the last member closes the view =="
sc_base close $survivor
::searchsets::BaseClosed $survivor
update
check "the sets are gone" [::searchsets::List] {}
check "and their windows with them" \
    [expr {![winfo exists $w1] && ![winfo exists $w2]}] 1

puts "\n== a window's geometry is clamped to the screen =="
set sw [winfo screenwidth .]
set sh [winfo screenheight .]
set g [::win::clampGeometry "800x400+20000+20000"]
check "a window saved off the screen is brought back on it" \
    [expr {[regexp {^(\d+)x(\d+)\+(\d+)\+(\d+)$} $g -> gw gh gx gy]
        && $gx + $gw <= $sw && $gy + $gh <= $sh}] 1
set g [::win::clampGeometry "20000x20000+0+0"]
check "a window larger than the screen is cut to it" \
    [expr {[regexp {^(\d+)x(\d+)\+(\d+)\+(\d+)$} $g -> gw gh gx gy]
        && $gw <= $sw && $gh <= $sh}] 1
check "a geometry with no position is left alone" \
    [::win::clampGeometry "800x400"] "800x400"

puts "\n== the dialog that has just been built keeps its own size =="
# The first <Configure> a toplevel reports can arrive before it has been laid
# out, as 1x1. Remembering that would restore the window as a dot the next time
# it opened, so a window that is not sized yet is not remembered.
set rd2 .rememberDialog2
if {[winfo exists $rd2]} { destroy $rd2 }
::win::createDialog $rd2 10 -remember 1
ttk::label $rd2.body -text [::tr Search]
grid $rd2.body
update
check "the dialog is as big as what it holds, not a dot" \
    [expr {[winfo width $rd2] == [winfo reqwidth $rd2] \
        && [winfo width $rd2] > 1}] 1
destroy $rd2
update

# A search window is a dialog that remembers where it was: closed and opened
# again, it comes back at the size and place it had. A docked tab has no place of
# its own, so neither remembering nor restoring may move it.
puts "\n== a search window comes back where it was left =="
set rd .rememberDialog
::win::createDialog $rd 10 -remember 1
wm geometry $rd 640x300+120+90
update
check "the dialog's geometry is remembered while it is open" \
    $::winGeometry($rd) "640x300+120+90"
destroy $rd
update
::win::createDialog $rd 10 -remember 1
update
check "so it reopens at the size and place it had" [wm geometry $rd] "640x300+120+90"

set ::winGeometry($rd) "500x200+10+10"
rename ::win::isDocked ::win::isDocked_real
proc ::win::isDocked {w} { return [list .fdock_tab $w] }
wm geometry $rd 700x400+200+200
update
check "a docked window is not remembered" $::winGeometry($rd) "500x200+10+10"
check "and its stored geometry is not restored" [::win::restoreWinGeometry $rd] 0
check "which leaves it where it is" [wm geometry $rd] "700x400+200+200"
rename ::win::isDocked {}
rename ::win::isDocked_real ::win::isDocked
destroy $rd
update

puts "\n== a row says which database, not what kind of file =="
# The column shows the database's name; with none stored, its file name without
# the extension. Two files, one named by its extra description.
set named [sc_base create SCID4 [file join $dir caissabase_2022_12_24-13_26_31.si4]]
check "a database with no name shows its file name without the extension" \
    [::merged::NameOf $named] "caissabase_2022_12_24-13_26_31"
sc_base extra $named description {ChessBase 2022}
check "a database with a name shows the name" \
    [::merged::NameOf $named] "ChessBase 2022"
check "and the view's label names it too" \
    [string match "*ChessBase 2022*" \
        [::searchsets::Name [::searchsets::Create [list [list $named [sc_filter new $named]]] {}]]] 1
sc_base close $named

puts "\n== the Game List reaches parity with the legacy list =="
# Two fresh databases of known games: one Game List window, one database.
set eqdir [file join $dir eq]
file mkdir $eqdir
proc writeRich {path games} {
    set fh [open $path w]
    set n 0
    foreach g $games {
        incr n
        lassign $g date white black event site eco welo belo moves
        puts $fh "\[Event \"$event\"\]\n\[Site \"$site\"\]\n\[Date \"$date\"\]\n\[Round \"$n\"\]"
        puts $fh "\[White \"$white\"\]\n\[Black \"$black\"\]\n\[Result \"1-0\"\]"
        puts $fh "\[ECO \"$eco\"\]\n\[WhiteElo \"$welo\"\]\n\[BlackElo \"$belo\"\]\n"
        puts $fh "$moves 1-0\n"
    }
    close $fh
}
writeRich [file join $eqdir eqa.pgn] {
    {2020.05.01 Anderssen Adolf {Ruy Lopez} London C60 2500 2400 {1. e4 e5 2. Nf3 Nc6}}
    {2018.07.04 Carlsen Magnus {Ruy Lopez} London D30 2800 2700 {1. d4 d5 2. c4 e6}}
}
writeRich [file join $eqdir eqb.pgn] {
    {2019.06.20 Fischer Robert Sicilian {New York} B90 2700 2600 {1. e4 c5 2. Nf3 d6}}
    {2017.03.09 Ding Liren Sicilian Beijing E60 2400 2300 {1. d4 Nf6 2. c4 e6}}
}
sc_base open PGN [file join $eqdir eqa.pgn]
set eqA [sc_base current]
sc_base open PGN [file join $eqdir eqb.pgn]
set eqB [sc_base current]
foreach eb [list $eqA $eqB] {
    sc_filter reset $eb dbfilter full
    sc_base sortcache $eb create d-
}
if {[winfo exists .mergedWin]} { destroy .mergedWin }
sc_base switch $eqA
set ::merged::pagerMode all
::merged::Open
update
set eqw .mergedWin
set eql $eqw.body.list
check "the Game List opens as one database" [::merged::Bases $eqw] [list $eqA]
check "with every game of this database" [llength [$eql children {}]] 2
# The legacy column set is present: the fields the list shows include the ones
# the merged list did not have before.
set shown [$eql cget -displaycolumns]
check "the legacy fields are columns" \
    [expr {[lsearch -exact $shown site] >= 0 && [lsearch -exact $shown eco] >= 0 \
        && [lsearch -exact $shown comments] >= 0 && [lsearch -exact $shown rating] >= 0}] 1
check "the rating field shows the game's rating" \
    [expr {[$eql set [lindex [$eql children {}] 0] rating] ne ""}] 1

puts "\n== find bar, next/prev, find current, free-text filter =="
::merged::ShowFindBar $eqw 1
update
check "the find bar is shown" [winfo manager $eqw.find] pack
check "showing it is remembered in the layout" \
    [set ::merged_FindBar([::merged::LayoutOf $eqw])] 1
::merged::ShowFindBar $eqw toggle
check "the filter button hides it again" [winfo manager $eqw.find] ""
::merged::ShowFindBar $eqw 1
$eqw.find.text delete 0 end
$eqw.find.text insert 0 London
$eql selection set {}
set ::merged::multiSel($eqw) {}
::merged::FindAct $eqw 1
set firstFound [lindex [$eql selection] 0]
check "find next selects a matching game" [expr {$firstFound ne ""}] 1
check "whose site holds the text" [string first "London" [$eql set $firstFound site]] 0
::merged::FindAct $eqw 1
set secondFound [lindex [$eql selection] 0]
check "find next moves on" [expr {$secondFound ne $firstFound}] 1
::merged::FindAct $eqw 0
check "find previous goes back" [lindex [$eql selection] 0] $firstFound
$eqw.find.text delete 0 end
$eqw.find.text insert 0 Nobody
::merged::FindAct $eqw 1
check "a text not in the list marks the box" \
    [$eqw.find.text cget -style] Error.TEntry
$eqw.find.text configure -style {}
::game::Load 1 0
update
set rowOther [lindex [$eql children {}] end]
$eql selection set $rowOther
::merged::FindCurrentGame $eqw
check "find current game selects the board's game" \
    [lindex [$eql selection] 0] "$eqA:1_0"

# The free-text filter parses names, players, colours, ratings and negation.
proc eqRows {eql} { return [llength [$eql children {}]] }
set ::merged::pagerMode all
foreach {txt want} {
    Anderssen 1
    "player Carlsen" 1
    "white Anderssen" 1
    "welo >2600" 1
    "!Ruy" 0
} {
    ::merged::Awesome $eqw $txt
    update
    check "the filter '$txt' selects $want game(s) of this base" [eqRows $eql] $want
}
::merged::Awesome $eqw ""
update
check "an empty free-text filter resets the view" [eqRows $eql] 2
check "and the filter holds the database again" [sc_filter count $eqA dbfilter] 2

puts "\n== filter shortcuts act on the view =="
::merged::FilterNegate $eqw
update
check "Negate complements the database filter" [sc_filter count $eqA dbfilter] 0
::merged::FilterReset $eqw
update
check "Reset brings every game back" [sc_filter count $eqA dbfilter] 2
check "and the list shows them" [eqRows $eql] 2

puts "\n== remove from filter: this, above, below, selected =="
set idNew [lindex [$eql children {}] 0]
set idOld [lindex [$eql children {}] end]
::merged::RemoveRowFromFilter $eqw $idNew ""
check "remove this game takes one game out" [sc_filter count $eqA dbfilter] 1
::merged::FilterReset $eqw
::merged::RemoveRowFromFilter $eqw $idNew +
check "remove this game and below takes both" [sc_filter count $eqA dbfilter] 0
::merged::FilterReset $eqw
::merged::RemoveRowFromFilter $eqw $idOld -
check "remove the last game and above takes both" [sc_filter count $eqA dbfilter] 0
::merged::FilterReset $eqw
$eql selection set $idNew
set ::merged::multiSel($eqw) [list $idNew]
::merged::RemoveSelection $eqw
check "remove selected takes the selected game out" [sc_filter count $eqA dbfilter] 1
::merged::FilterReset $eqw
update

puts "\n== delete and undelete, selected and all in filter =="
$eql selection set $idNew
set ::merged::multiSel($eqw) [list $idNew]
::merged::SetFlags $eqw set
check "delete selected flags that game" [sc_base gameflag $eqA 1 get del] 1
::merged::SetFlags $eqw unset
::merged::SetFlagsAll $eqw set
check "delete all in filter flags both" \
    [list [sc_base gameflag $eqA 1 get del] [sc_base gameflag $eqA 2 get del]] {1 1}
::merged::SetFlagsAll $eqw unset
check "undelete all in filter clears both" \
    [list [sc_base gameflag $eqA 1 get del] [sc_base gameflag $eqA 2 get del]] {0 0}

puts "\n== multi-page selection applies to other pages =="
set ::merged::pagerCustom 1
::merged::PagerMode $eqw custom
update
set pageOne [lindex [$eql children {}] 0]
$eql selection set $pageOne
set ::merged::multiSel($eqw) [list $pageOne]
::merged::Step $eqw 1
update
set pageTwo [lindex [$eql children {}] 0]
check "the second page shows the other row" [expr {$pageTwo ne $pageOne}] 1
$eql selection set $pageTwo
set ::merged::multiSel($eqw) [list $pageOne $pageTwo]
check "the selection spans both pages" [llength [::merged::Selection $eqw]] 2
::merged::SetFlags $eqw set
check "and delete acts on both pages' games" \
    [list [sc_base gameflag $eqA 1 get del] [sc_base gameflag $eqA 2 get del]] {1 1}
::merged::SetFlagsAll $eqw unset
# Back to the first page before asking for the whole result on one page.
::merged::Step $eqw -1
::merged::PagerMode $eqw all
update
# Re-read the row ids after the redraw.
set rowsNow [$eql children {}]
check "all pages are shown again after the paged test" [llength $rowsNow] 2
set idNew [lindex $rowsNow 0]
set idOld [lindex $rowsNow end]

puts "\n== export selected and filter, copy to another base =="
rename tk_getSaveFile ::tk_getSaveFile_eq
set ::eqSave ""
proc tk_getSaveFile {args} { return $::eqSave }
rename tk_messageBox ::tk_messageBox_eq
proc tk_messageBox {args} { return ok }
set selFile [file join $eqdir sel.pgn]
set ::eqSave $selFile
$eql selection set $idNew
set ::merged::multiSel($eqw) [list $idNew]
::merged::Export $eqw
check "export selected writes the selected game" [file exists $selFile] 1
set fh [open $selFile r]; set selText [read $fh]; close $fh
check "with that game's players" [expr {[string first "Anderssen" $selText] >= 0}] 1
set fltFile [file join $eqdir filt.pgn]
set ::eqSave $fltFile
::merged::FilterExport $eqw
check "export filter writes the file" [file exists $fltFile] 1
set fh [open $fltFile r]; set fltText [read $fh]; close $fh
check "with every game of the filter" \
    [expr {[string first "Anderssen" $fltText] >= 0 && [string first "Carlsen" $fltText] >= 0}] 1
set target [sc_base create SCID4 [file join $eqdir target.si4]]
::merged::CopyGamesFilter $eqw $target
check "copy games copies every game of the view" [sc_base numGames $target] 2
$eql selection set $idNew
set ::merged::multiSel($eqw) [list $idNew]
::merged::CopyGamesTo $eqw $target
check "copy game to another base adds that game" [sc_base numGames $target] 3
rename tk_getSaveFile {}
rename ::tk_getSaveFile_eq tk_getSaveFile
rename tk_messageBox {}
rename ::tk_messageBox_eq tk_messageBox

puts "\n== the right-click menu offers the legacy actions =="
rename tk_popup ::tk_popup_eq
proc tk_popup {args} {}
$eql selection set $idNew
set ::merged::multiSel($eqw) [list $idNew]
set bb [$eql bbox $idNew]
if {[llength $bb] == 4} {
    ::merged::Popup $eqw 20 [expr {[lindex $bb 1] + 5}] 100 100
} else {
    ::merged::Popup $eqw 20 30 100 100
}
set eqLabels {}
for {set i 0} {$i <= [$eqw.menu index end]} {incr i} {
    catch { lappend eqLabels [$eqw.menu entrycget $i -label] }
}
foreach wantLabel [list [::tr LoadGame] [::tr MergedCopyPgn] [::tr PgnOpenInViewer] \
        [::tr MergeGame] [::tr GlistMergeGameInBase] [::tr CopyGameTo] \
        [::tr BatchAnnotate] [::tr EditStrip] [::tr Filter] \
        [::tr CopyGames] [::tr FindBar] [::tr FindCurrentGame]] {
    check "the menu has '$wantLabel'" [expr {[lsearch -exact $eqLabels $wantLabel] >= 0}] 1
}
rename tk_popup {}
rename ::tk_popup_eq tk_popup

puts "\n== Ctrl+C copies the selected game from the Game List =="
$eql selection set $idNew
set ::merged::multiSel($eqw) [list $idNew]
clipboard clear
::keyboard::gameClipboard copy $eql
set clipText [clipboard get]
check "the clipboard holds the selected game as PGN" \
    [expr {[string first "Anderssen" $clipText] >= 0}] 1
rename tk_messageBox ::tk_messageBox_eq
proc tk_messageBox {args} { return ok }
set beforePaste [sc_base numGames $eqA]
clipboard clear
clipboard append "\[Event \"Pasted\"\]\n\[White \"Pasted, One\"\]\n\[Black \"Two\"\]\n\[Result \"1-0\"\]\n\n1. e4 e5 1-0\n"
::keyboard::gameClipboard paste $eql
update
check "Ctrl+V pastes the clipboard game into the list's database" \
    [sc_base numGames $eqA] [expr {$beforePaste + 1}]
rename tk_messageBox {}
rename ::tk_messageBox_eq tk_messageBox

puts "\n== a multi-database view filters each database and ORs terms =="
::merged::OpenBases [list $eqA $eqB]
update
check "the view holds the games of both databases" [eqRows $eql] 5
::merged::Awesome $eqw "Ruy + Sicilian"
update
check "plus ORs the term groups over the view" [eqRows $eql] 4
::merged::Awesome $eqw Sicilian
update
check "one term filters every source" [eqRows $eql] 2
check "and leaves the other source empty" \
    [list [sc_filter count $eqA dbfilter] [sc_filter count $eqB dbfilter]] {0 2}
::merged::Awesome $eqw ""
update
check "an empty term restores every source" [eqRows $eql] 5

puts "\n== the free-text filter filters a view's chain =="
set sf [sc_filter new $eqA]
sc_filter copy $eqA $sf dbfilter
set sid [::searchsets::Create [list [list $eqA $sf]] {}]
::merged::Present $sid
update
set svw [::merged::WinFor $sid]
check "a view opens in the Game List over its one database" \
    [llength [$svw.body.list children {}]] 3
::merged::Awesome $svw Carlsen
update
check "a free-text term filters the view's games" \
    [llength [$svw.body.list children {}]] 1
check "and records one header step on its chain" \
    [llength [::searchsets::Stack $sid]] 1
check "whose label is Header" \
    [::stack::Label [::stack::StepOf [lindex [::searchsets::Stack $sid] 0]]] \
    [::tr StackHeader]
check "the remaining row is Carlsen's game" \
    [$svw.body.list set [lindex [$svw.body.list children {}] 0] white] "Carlsen"
::merged::Awesome $svw ""
update
check "clearing the term clears the chain" [llength [::searchsets::Stack $sid]] 0
check "and the view shows its database's filter again" \
    [llength [$svw.body.list children {}]] 3
::searchsets::Close $sid
update

puts "\n== positional filter and stats panel =="
sc_base switch $eqA
::merged::Open
update
check "Ctrl+L comes back to the board's database" [::merged::Bases $eqw] [list $eqA]
::game::Load 1 0
update
sc_move start
sc_move forward
update
::merged::ToggleStats $eqw
update
check "the stats button shows the panel" [set ::merged::statsOpen($eqw)] 1
check "and turns the positional filter on" [set ::merged::posMask($eqw)] 1
check "the tree filter narrows the list" [expr {[sc_filter count $eqA tree] < [sc_base numGames $eqA]}] 1
check "and the panel has one row per legal move" \
    [expr {[llength [::merged::StatsRows $eqw]] > 0}] 1
::game::Load 2 2
update
::updateTreeFilter $eqA
update
check "following the board moves the list to the new position's game" \
    [$eql set [lindex [$eql children {}] 0] white] "Carlsen"
set tbest .treeBestEq
::merged::OpenTreeBest $eqA $tbest "tree"
update
check "the tree's best-games list is a Game List over its view" \
    [winfo exists $tbest] 1
check "titled for the tree" [string match "*Best Tree Games*" [wm title $tbest]] 1
check "with the position's games" [llength [$tbest.body.list children {}]] 1
# ... and follows the board's position as it changes.
::game::Load 1 4
update
::updateTreeFilter $eqA
update
set tbrows [$tbest.body.list children {}]
check "following the board changes the tree's list" [llength $tbrows] 1
check "to the new position's game" \
    [$tbest.body.list set [lindex $tbrows 0] white] "Anderssen"
::merged::ToggleStats $eqw
::merged::ToggleBoardFilter $eqw
update
check "turning the board filter off restores the whole database" [eqRows $eql] 3
check "and the positional flag is off" [set ::merged::posMask($eqw)] 0
destroy $tbest
update

puts "\n== layouts save, rename and delete =="
::merged::LayoutSave $eqw
set savedLayout [lindex $::merged_Layouts end]
check "Save adds a Custom layout" [string match "Custom*" $savedLayout] 1
check "with the window's column order" \
    [llength $::merged_ColOrder($savedLayout)] \
    [llength $::merged_ColOrder([::merged::LayoutOf $eqw])]
::merged::LayoutRenameDo $savedLayout EqLayout
check "Rename keeps the layout under its new name" \
    [expr {[lsearch -exact $::merged_Layouts EqLayout] >= 0 \
        && [lsearch -exact $::merged_Layouts $savedLayout] < 0}] 1
rename tk_messageBox ::tk_messageBox_eq
proc tk_messageBox {args} { return yes }
::merged::LayoutDelete EqLayout
rename tk_messageBox {}
rename ::tk_messageBox_eq tk_messageBox
check "Delete removes it" \
    [expr {[lsearch -exact $::merged_Layouts EqLayout] < 0}] 1

puts "\n== one Window menu entry, Game List =="
if {[winfo exists .menu.windows]} {
    set winLabels {}
    for {set i 0} {$i <= [.menu.windows index end]} {incr i} {
        catch { lappend winLabels [.menu.windows entrycget $i -label] }
    }
    check "the menu has the Game List entry" \
        [expr {[lsearch -exact $winLabels [::tr WindowsGList]] >= 0}] 1
    check "and no separate Merged game list entry" \
        [expr {[lsearch -exact $winLabels "Merged game list"] < 0}] 1
    check "nor the One list by default toggle" \
        [expr {[lsearch -exact $winLabels "One list by default"] < 0}] 1
    set gi [.menu.windows index [::tr WindowsGList]]
    check "and its entry calls the merged opener" \
        [.menu.windows entrycget $gi -command] "::merged::Open"
}
check "Ctrl+L is the merged opener" [bind . <Control-l>] "::merged::Open"
check "the English catalogue is loaded" \
    [expr {[info exists ::menuLabel(E,WindowsGList)] \
        && [info exists ::translations(E,PresentationFrozen)]}] 1
check "the One list by default preference is gone" \
    [info exists ::merged::openOnMultiSearch] 0
check "and its language key is gone" \
    [info exists ::translations(E,MergedOneList)] 0
check "the New Game List language key is gone too" \
    [info exists ::translations(E,NewGameListWindow)] 0

puts "\n== opening a file opens its Game List =="
set third [file join $dir opened.si5]
set tmpBase [sc_base create SCID5 $third]
sc_base close $tmpBase
set openRc [::file::Open $third]
set newBase $::curr_db
update
set fwin .mergedWin
check "the file opened as a database" \
    [expr {$openRc == 0 && $newBase ne "" && [sc_base inUse $newBase]}] 1
check "its Game List is open" [winfo exists $fwin] 1
check "on the new database" [::merged::Bases $fwin] [list $newBase]
::file::Close $newBase
update
check "closing the database closes its Game List" [winfo exists $fwin] 0

puts "\n== File > Open keeps the autoload game on the built-in order =="
# The legacy Game List opened on its built-in order, so its autoload tag chose
# the game File > Open landed on unless the reader sorted the list. The merged
# list opens on its built-in order too (::merged::defaultSort) and keeps that
# rule: the autoload game stands while the order is the built-in one, and the
# list's first row wins once the reader chooses another order.
set autoloadPgn [file join $dir autoload.pgn]
writePgn $autoloadPgn {
    {1990.01.01 Ada Lovelace {1. e4 e5}}
    {2000.02.02 Ben Franklin {1. d4 d5}}
    {2010.03.03 Cyrano Berger {1. c4 e6}}
    {2020.04.04 Dee Rivers {1. Nf3 Nf6}}
}
set autoloadDb [file join $dir autoload.si5]
set ab [sc_base create SCID5 $autoloadDb]
sc_base import $ab $autoloadPgn
sc_base extra $ab autoload 3
sc_base close $ab
# Start from the built-in order, whatever the sections above left in the
# window's layout.
set autoLay [::merged::LayoutOf .mergedWin]
::merged::EnsureLayout $autoLay
set ::merged_Sort($autoLay) $::merged::defaultSort
set rc [::file::Open $autoloadDb]
set autoBase $::curr_db
update
check "the database opened" [expr {$rc == 0 && [sc_base inUse $autoBase]}] 1
check "the Game List is open on it" [::merged::Bases .mergedWin] [list $autoBase]
check "File > Open lands on the autoload game" [sc_game number] 3
# A chosen order still overrides the autoload tag with the list's first row.
::merged::SortBy .mergedWin num
update
check "the reader chose the Number order" [::merged::Criteria] "N+"
::file::Close $autoBase
update
set rc [::file::Open $autoloadDb]
set autoBase $::curr_db
update
check "the database reopened" [expr {$rc == 0 && [sc_base inUse $autoBase]}] 1
check "a chosen order lands on the list's first row" [sc_game number] 1
# Reset sort puts the list back on its built-in order, so the autoload tag is
# in charge again.
::merged::ResetSort .mergedWin
update
check "Reset sort returns to the built-in order" [::merged::Criteria] "d-"
::file::Close $autoBase
update
set rc [::file::Open $autoloadDb]
set autoBase $::curr_db
update
check "the database reopened again" [expr {$rc == 0 && [sc_base inUse $autoBase]}] 1
check "and its autoload game is back in charge" [sc_game number] 3
::file::Close $autoBase
update

puts "\n== a new-filter search on one database is a one-source view =="
foreach s [::searchsets::List] { ::searchsets::Close $s }
update
set oneSel [dict create kind databases paths [list [::dbselect::PathOf $b1]]]
::search::fakeWindow $fw $oneSel
sc_filter reset $b1 dbfilter empty
set before [::searchsets::List]
::search::runAll_ $fw ::search::testMovesA -newFilter 1
update
set oneSet ""
foreach s [::searchsets::List] {
    if {[lsearch -exact $before $s] < 0} { set oneSet $s }
}
check "the search made a set" [expr {$oneSet ne ""}] 1
set oneView [::merged::WinFor $oneSet]
check "and opened its one-source view" [expr {$oneView ne ""}] 1
check "with only that database" [::merged::Bases $oneView] [list $b1]
check "and the database's own filter untouched" [sc_filter count $b1 dbfilter] 0
foreach s [::searchsets::List] { ::searchsets::Close $s }
update

# Leave the fixture databases closed so the directory can be removed.
catch { destroy $eqw }
foreach eb [list $eqB $eqA $target] {
    if {[sc_base inUse $eb]} { sc_base close $eb }
}

foreach win [list $w1] { catch { destroy $win } }
destroy .progbar .progstop
file delete -force $dir
puts "\n$::checks checks, 0 failures"
exit 0
