# Copyright (C) 2026 David Crandall
# SPDX-License-Identifier: GPL-2.0-or-later
#
# maint_base.tcl -- the maintenance window's database is the one it opened for.
#
#   tclsh tests/tcl/maint_base.tcl
#
# The window used to work on whatever database was current: it read ::curr_db
# back on every refresh, and its flag buttons asked for the current base. That
# makes "maintenance for this database" - the Databases window's tile menu -
# impossible to offer, because the window would show, and change, the database
# the reader switched to next.
#
# What is checked here is which database each button changes, with the databases
# stubbed: the window's own database for the buttons that apply to a whole
# database or its filter, and a refusal for the button that means the reader's
# current game while the reader is somewhere else. The window's widgets are not
# built - a Tk harness would draw them, and the question here is not layout - so
# Refresh is not exercised.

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

# ------------------------------------------------------------------ environment --
array set ::tr {
    readonly {read-only}
    NumDeletedGames {Deleted games}
    CompactDatabase {Compact database}
}
# maint.tcl asks for a label with tr, which language.tcl provides in the app.
proc tr {tag args} {
    if {[info exists ::tr($tag)]} { return $::tr($tag) }
    return $tag
}
set ::curr_db 1
set ::game 7
set ::calls {}
set ::notified {}
namespace eval ::notify {}
proc ::notify::DatabaseModified {base} { lappend ::notified $base }
proc busyCursor {args} {}
proc unbusyCursor {args} {}
proc updateBoard {args} {}
proc sc_game {sub args} {
    switch -- $sub {
        number { return $::game }
    }
    return ""
}
proc sc_base {sub args} {
    switch -- $sub {
        current { return $::curr_db }
        numGames { return 100 }
        isReadOnly { return 0 }
        filename { return "/bases/[lindex $args 0].si4" }
        stats { return {0 0 0} }
        extra { return {} }
        gameflag { lappend ::calls [join $args " "] }
    }
    return ""
}

source [file join $root tcl file maint.tcl]

# ----------------------------------------------------------------------- tests --
puts "\nthe flag buttons change the window's database"

# Opened from a tile: database 2's window, while the reader is in database 1.
set ::maint::base 2
set ::curr_db 1
set ::calls {}
set ::notified {}

::maint::SetGameFlags del filter 1
checkEq "a filter-wide flag goes to the window's database" [lindex $::calls 0] {2 dbfilter set del}
checkEq "and the database it changed is the one that is announced" $::notified 2

set ::calls {}
::maint::SetGameFlags mark all 0
checkEq "an all-games flag goes there too" [lindex $::calls 0] {2 all unset W}

puts "\nthe current game is the reader's, and the reader may be elsewhere"

# The window is database 2's and the reader is in database 1: there is no
# current game of database 2 to flag, and the button is disabled for exactly
# that reason. A stale binding must not get around it.
set ::calls {}
::maint::SetGameFlags del current 1
checkEq "nothing is flagged while the reader is in another database" $::calls {}

set ::curr_db 2
set ::game 7
set ::calls {}
::maint::SetGameFlags del current 1
checkEq "in its own database, the current game is flagged" [lindex $::calls 0] {2 7 set del}

# The reader is in the window's own database but has no game loaded.
set ::game 0
set ::calls {}
::maint::SetGameFlags del current 0
checkEq "no game on the board is not game 0" $::calls {}

puts "\nthe title names the database"

set ::tr(FileMaint) {Maintenance}
set ::maint::base 2
checkEq "the window's title names the database it is for" \
    [::maint::Title] {scidCommunity: Maintenance - 2.si4}

puts "\nthe window opens for a database, and re-points rather than toggling"

# The window is faked open, and Refresh with it: what is under test is which
# database OpenClose points the window at, not the widgets it then fills in.
proc winfo {sub args} { return 1 }
proc raise {w} { lappend ::raised $w }
proc destroy {w} { lappend ::destroyed $w }
rename ::maint::Refresh ::maint::Refresh_
proc ::maint::Refresh {} { incr ::refreshed }
set ::raised {}
set ::destroyed {}
set ::refreshed 0
set ::maintWin 1

set ::maint::base 5
::maint::OpenClose 3
checkEq "a tile's Maintenance re-points the window" $::maint::base 3
checkEq "and refreshes it rather than closing it" $::refreshed 1
checkEq "nothing was destroyed" $::destroyed {}
checkEq "and it was raised" $::raised .maintWin

set ::refreshed 0
set ::raised {}
::maint::OpenClose 3
checkEq "asking for the database it already shows only raises it" $::refreshed 0
checkEq "the window is still there" $::destroyed {}

::maint::OpenClose
checkEq "the toggle, which names no database, still closes it" $::destroyed .maintWin
checkEq "and clears the menu's checkbutton" $::maintWin 0

puts "\n$checks checks, $fails failures"
exit [expr {$fails ? 1 : 0}]
