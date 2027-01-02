#!/usr/bin/env wish
# Copyright (C) 2026 David Crandall
# SPDX-License-Identifier: GPL-2.0-or-later
#
# tree_open_gamelist_app.tcl -- a base opened as tree gets no Game List of its
# own, and closing a database closes the Game List that showed it.
#
#   xvfb-run -a ./scidCommunity tests/tcl/tree_open_gamelist_app.tcl
#
# Opening a base normally opens the Game List on it. Opening a base as tree
# leaves the Game List where it was; a Game List opened for the locked base
# closes when the database closes (unless it is the last docked list, which
# keeps its pane and shows the clipbase).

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

set root [file normalize [file join [file dirname [info script]] .. ..]]
cd $root
if {[catch {source -encoding utf-8 [file join $root tcl start.tcl]} err]} {
    puts "FAIL sourcing tcl/start.tcl -- $err"
    puts "\n0 checks, 1 failures"
    exit 1
}
update idletasks
# Every section below runs undocked except the docked one. The startup layout
# may restore the docked Game List; close it so File > Open creates the window
# below ::windowsDock 0.
set ::windowsDock 0
foreach w [dict values $::merged::views] { catch { ::win::closeWindow $w } }
update

# A modal ConfirmDiscard dialog would block the run; fail loudly instead.
proc bgerror {msg} { puts stderr "BGERROR: $msg"; exit 1 }
proc watchDialog {} {
    if {[winfo exists .confirmDiscard]} {
        puts stderr "FAIL unexpected ConfirmDiscard dialog"
        exit 1
    }
    after 100 watchDialog
}
after 100 watchDialog

# A fixture directory of its own, removed at the end.
close [file tempfile dir]
file delete $dir
file mkdir $dir

proc makeBase {name} {
    set base [sc_base create SCID5 [file join $::dir $name]]
    sc_base switch $base
    sc_game new
    sc_game tags set -white $name
    sc_game save 0
    return $base
}
set a [makeBase base_a]
set pathA [sc_base filename $a]
set b [makeBase base_b]
set pathB [sc_base filename $b]
::file::Close $b
::file::Close $a

proc gameList {} { return [::merged::WinFor default] }
proc listBases {} {
    set w [gameList]
    if {$w eq ""} { return {} }
    return [::merged::Bases $w]
}
proc listOn {base} {
    set w [gameList]
    if {$w eq ""} { return 0 }
    return [expr {[::merged::Bases $w] eq [list $base]}]
}
# Every Game List view still exists and shows a base in use.
proc listsSane {} {
    foreach key [dict keys $::merged::views] {
        set w [::merged::WinFor $key]
        if {$w eq ""} { return [list "missing $w" 0] }
        foreach base [::merged::Bases $w] {
            if {![sc_base inUse $base]} {
                return [list "$w shows closed base $base" 0]
            }
        }
    }
    return [list "" 1]
}

puts "opening a base normally"
checkEq "::file::Open opens base_a" [::file::Open $pathA] 0
set win [gameList]
check "the Game List window is open" [expr {$win ne "" && [winfo exists $win]}] 1
checkEq "it shows base_a" [listBases] [list $a]
lassign [::win::isDocked $win] dockNb
check "the Game List window is undocked" [expr {$dockNb eq ""}] $dockNb
checkEq "base_a is current" [sc_base current] $a

puts "\nopening a base as tree"
checkEq "::file::openBaseAsTree opens base_b" [::file::openBaseAsTree $pathB] 0
checkEq "base_a stays current" [sc_base current] $a
check "the tree window of base_b is open" [winfo exists .treeWin$b]
checkEq "the Game List still shows base_a" [listBases] [list $a]

puts "\nclosing the locked tree closes base_b and its Game List"
::merged::OpenBase $b
checkEq "the Game List shows base_b" [listBases] [list $b]
::tree::closeTree $b
check "the tree window is gone" [expr {![winfo exists .treeWin$b]}]
checkEq "base_b is closed" [sc_base inUse $b] 0
checkEq "the Game List that showed base_b is closed" [gameList] ""
checkEq "base_a stays current" [sc_base current] $a
lassign [listsSane] why sane
check "every Game List view exists and shows a base in use" $sane $why

puts "\nclosing a database that is not current closes its Game List"
checkEq "::file::Open reopens base_b" [::file::Open $pathB] 0
checkEq "the Game List shows base_b" [listBases] [list $b]
::file::SwitchToBase $a
::file::Close $b
checkEq "base_b is closed" [sc_base inUse $b] 0
checkEq "no Game List window shows base_b" [expr {[listBases] eq {}}] 1
checkEq "base_a stays current" [sc_base current] $a
lassign [listsSane] why sane
check "every Game List view exists and shows a base in use" $sane $why

puts "\na docked Game List stays on the clipbase with its pane"
set savedDock $::windowsDock
set ::windowsDock 1
checkEq "::file::Open reopens base_b docked" [::file::Open $pathB] 0
set win [gameList]
checkEq "the Game List shows base_b" [listBases] [list $b]
lassign [::win::isDocked $win] nb wnd
check "the Game List window is docked" [expr {$nb ne ""}] "$nb $wnd"
::file::SwitchToBase $a
::file::Close $b
checkEq "base_b is closed" [sc_base inUse $b] 0
checkEq "the last docked Game List stays open" [gameList] $win
checkEq "and shows the clipbase" [listBases] [list $::clipbase_db]
check "its tab is still in the notebook" \
    [expr {[lindex [::win::isDocked $win] 0] ne ""}] [lindex [::win::isDocked $win] 0]
checkEq "::file::Open reopens base_b" [::file::Open $pathB] 0
checkEq "the same Game List shows base_b" [gameList] $win
checkEq "on base_b" [listBases] [list $b]
checkEq "in the same pane" [lindex [::win::isDocked $win] 0] $nb
update
::file::Close $b
checkEq "closing base_b keeps the pane on the clipbase" [listBases] [list $::clipbase_db]
set ::windowsDock $savedDock

puts "\nswitching to a base does not move the Game List"
::merged::OpenBase $a
checkEq "the Game List shows base_a" [listBases] [list $a]
::file::SwitchToBase $::clipbase_db
checkEq "base_a's Game List stays on base_a" [listBases] [list $a]
::file::SwitchToBase $a
checkEq "and back on base_a it is unchanged" [listBases] [list $a]

::file::Close $a
lassign [listsSane] why sane
check "every Game List view exists and shows a base in use" $sane $why

file delete -force $dir
puts "\n$checks checks, $fails failures"
exit [expr {$fails ? 1 : 0}]
