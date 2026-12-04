# Copyright (C) 2026 David Crandall
# SPDX-License-Identifier: GPL-2.0-or-later
#
# batch_annotate_bases.tcl -- one batch over a selection that spans databases.
#
#   tclsh tests/tcl/batch_annotate_bases.tcl
#
# The batch is built around one current database: the pipes, the eval maps and
# the writer all assume it, and that is what makes them coherent. A selection
# taken in the merged list spans databases, so the run is a pass per database -
# one dialog, one total, one progress board, and the writer untouched.
#
# What this harness drives is that structure, with the databases and the engines
# stubbed: the plan (which passes, which games, which databases are left out and
# why), the order the games are handed out in, the base each game is written to,
# the total the pane reports, and the closing message. The analysis itself is the
# existing batch harness's subject, and the writer's is Game Review's.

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
proc ::options.store {args} {}

# ------------------------------------------------------------------ environment --
# Tk is not here: the dialog, the progress pane and the message box are recorded
# rather than drawn.
namespace eval ::ttk {}
proc ::ttk::label {args} {}
proc ::ttk::button {args} {}
namespace eval ::win {}
proc ::win::createDialog {w} {}
proc ::setTitle {w title} {}
proc pack {args} {}
proc destroy {w} {}
proc winfo {sub args} { return 0 }
proc update {args} {}
proc busyCursor {args} {}
proc unbusyCursor {args} {}
set ::messages {}
proc tk_messageBox {args} {
    set msg ""
    catch { set msg [dict get [list {*}$args] -message] }
    lappend ::messages $msg
    return ok
}

# The catalogue, as far as this run reads it.
array set ::tr {
    BatchComplete          {Batch Annotation Complete!}
    BatchGames             {games}
    BatchProcessed         {processed}
    BatchUnscoredPlies     {plies with no verdict: %s}
    BatchNotAnnotated      {Not annotated: %s}
    BatchCouldNotOpen      {could not be opened}
    readonly               {read-only}
    BatchProgress          {Batch Annotate Progress}
    BatchInitializingEngines {Initializing engines}
    BatchCancel            {Cancel}
    BatchCancelled         {Batch Annotation Cancelled}
}

# The review pieces the batch calls. Its subject here is the pass structure, so
# the content of one game's pass is the smallest thing that still walks the real
# path: one position to search, no book, no verifier, the writer called straight
# through.
namespace eval ::review {}
proc ::review::effective {cfg} {
    return [dict create mpv 3 depth 12 movetime "" threads "" hash ""]
}
proc ::review::mainLineMap {uci} { return [dict create plies {}] }
proc ::review::plan {plies {start 0}} { return {} }
proc ::review::get {name} { return 0 }
proc ::review::verifier {} { return "" }
namespace eval ::enginewin {}
proc ::enginewin::reviewBook {} { return "" }
namespace eval ::reviewdriver {}
proc ::reviewdriver::sides {map} { return {} }
proc ::reviewdriver::refineContext {map {bookEnd 0}} { return {} }
proc ::reviewdriver::planPositions {map search} {
    return [list [list 0 "position startpos"]]
}
# No verifier configured: the writer is reached straight through, exactly as it
# is when Review Settings leaves the verifier Off.
proc ::reviewdriver::verifyWrite {p results write} {
    {*}$write $results {}
    return 0
}
proc ::reviewdriver::verified {results corrections} { return $results }
proc ::reviewdriver::writeResults {p results} {
    lappend ::stub::written [list [dict get $p base] $::stub::game]
    return [dict create written 0 failed 0 errors {}]
}
namespace eval ::enginelimits {}
proc ::enginelimits::goLimits {cfg} { return "depth 12" }
namespace eval ::reviewprogress {}
proc ::reviewprogress::begin {fields} {
    lappend ::stub::begins [dict get $fields total]
    return token-1
}
proc ::reviewprogress::finish {token} {}
proc ::reviewprogress::setSpec {token spec {done ""} {total ""} {game ""}} {
    lappend ::stub::specs [list $game $done $total]
    return 1
}
namespace eval ::notify {}
proc ::notify::DatabaseModified {args} {}
proc ::notify::GameChanged {args} {}
proc ::notify::DatabaseChanged {args} {}

# ------------------------------------------------------------------- databases --
# Four databases in the selection, and one the reader is looking at:
#   1  Normal.si4    4 games, 3 of them selected
#   2  Second.si4    5 games, 2 of them selected
#   4  Locked.si4    3 games, read-only
#   6  Gone.si4      1 game, cannot be read
#   3  Reader.si4    where the reader is; not in the selection
namespace eval ::stub {
    variable count {1 4 2 5 3 0 4 3 6 0}
    variable names {1 Normal.si4 2 Second.si4 3 Reader.si4 4 Locked.si4 6 Gone.si4}
    variable base 3
    variable game 0
    variable stack {}
    variable written {}
    variable loaded {}
    variable begins {}
    variable specs {}
    variable replies {}
    variable chan ""
}
proc sc_base {sub args} {
    set unreadable [expr {[lindex $args 0] eq "6"}]
    switch -- $sub {
        current   { return $::stub::base }
        list      { return {1 2 3 4 6} }
        switch {
            if {[lindex $args 0] eq "6"} { error "invalid baseId" }
            set ::stub::base [lindex $args 0]
            return $::stub::base
        }
        numGames {
            if {$unreadable} { error "invalid baseId" }
            return [dict get $::stub::count [lindex $args 0]]
        }
        isReadOnly {
            if {$unreadable} { error "invalid baseId" }
            return [expr {[lindex $args 0] eq "4"}]
        }
        filename { return "/bases/[dict get $::stub::names [lindex $args 0]]" }
    }
    return ""
}
proc sc_game {sub args} {
    switch -- $sub {
        current { return $::stub::game }
        push {
            lappend ::stub::stack [list $::stub::base $::stub::game]
            return
        }
        pop {
            lassign [lindex $::stub::stack end] b g
            set ::stub::stack [lrange $::stub::stack 0 end-1]
            set ::stub::base $b
            set ::stub::game $g
            return
        }
        load {
            set ::stub::game [lindex $args 0]
            lappend ::stub::loaded [list $::stub::base $::stub::game]
            return
        }
        save {
            lappend ::stub::saved [list $::stub::base [lindex $args 0]]
            return
        }
        UCI_mainLine { return {} }
    }
    return ""
}

# --------------------------------------------------------------------- engines --
# The transport is stubbed the way the existing batch harness stubs it: open
# answers a channel, gets answers the queue, and the readable callback is driven
# by hand because there is no event loop in tclsh.
set ::windowsOS 0
namespace eval ::enginecfg {}
proc ::enginecfg::get {name} {
    return [list $name tclsh {} {} 0 1800 {} 1 {} {} {}]
}
rename open ::testopen
rename gets ::testgets
rename eof ::testeof
proc open {args} {
    # The engine's channel is a real file so puts/close behave; nothing reads it
    # back - the replies come from the queue.
    set path ""
    set tf [file tempfile path]
    close $tf
    set ::stub::chanpath $path
    set ::stub::chan [::testopen $path w+]
    return $::stub::chan
}
proc gets {chan args} {
    if {$chan eq $::stub::chan} {
        if {![llength $::stub::replies]} { return -1 }
        set line [lindex $::stub::replies 0]
        set ::stub::replies [lrange $::stub::replies 1 end]
        if {[llength $args]} {
            upvar 1 [lindex $args 0] linevar
            set linevar $line
            return [string length $line]
        }
        return $line
    }
    return [::testgets $chan {*}$args]
}
proc eof {chan} {
    if {$chan eq $::stub::chan} { return 0 }
    return [::testeof $chan]
}
proc fileevent {chan mode script} { return }

source [file join $root tcl tools batch_annotate.tcl]

# ----------------------------------------------------------------------- tests --
puts "\nthe plan: one pass per database, and the ones left out named"

set selection [list \
    [list 1 {1_0 3_0 4_0}] \
    [list 2 {2_0 5_0}] \
    [list 4 {1_0 2_0}] \
    [list 6 {1_0}]]
set plan [::batch_annotate::Plan $selection]
checkEq "the passes are the databases that can be written, in order" \
    [dict get $plan runs] {{1 {1 3 4}} {2 {2 5}}}
checkEq "the total is every game of the selection that can run" \
    [dict get $plan total] 5
set skipped [dict get $plan skipped]
checkEq "the read-only database is left out" [llength $skipped] 2
checkEq "and named, with why" [lindex $skipped 0] {4 Locked.si4 read-only}
checkEq "so is the one that cannot be read" [lindex $skipped 1] \
    {6 Gone.si4 {could not be opened}}

puts "\na selection that is not a game of its database is not a game of the run"

set plan [::batch_annotate::Plan [list [list 1 {1_0 0_0 99_0 2_0}]]]
checkEq "the games past the database are dropped" [dict get $plan runs] {{1 {1 2}}}
checkEq "and the total counts what is left" [dict get $plan total] 2

puts "\nnothing to annotate still names what was left out"

set ::messages {}
set ::batch_annotate::selection [list [list 4 {1_0}] [list 6 {1_0}]]
::batch_annotate::start .batchConfig
checkEq "no engine, one message" [llength $::messages] 1
check "the message names both databases" \
    [expr {[string first "Locked.si4 (read-only)" [lindex $::messages 0]] >= 0
           && [string first "Gone.si4 (could not be opened)" [lindex $::messages 0]] >= 0}] 1

puts "\none dialog, one run: every database's games, in turn"

set ::messages {}
set ::stub::written {}
set ::stub::saved {}
set ::stub::loaded {}
set ::stub::specs {}
set ::stub::begins {}
set ::stub::base 3
set ::batch_annotate::instances 1
set ::batch_annotate::selection $selection
set ::batch_annotate::engine_name Stub
set ::stub::replies {uciok readyok}
::batch_annotate::start .batchConfig

# The run is one pipe at a time and there is no event loop: each answer is fed
# by hand, and one answer can carry the run on to the next game, and past the
# last game of a database into the next pass.
set guard 0
while {[llength $::batch_annotate::pipes]} {
    if {[incr guard] > 200} { break }
    foreach p $::batch_annotate::pipes {
        set state $::batch_annotate::engine_state($p)
        if {$state in {done dead}} { continue }
        set ::stub::replies [list {bestmove e2e4}]
        ::batch_annotate::read_engine $p
    }
}

checkEq "the run ended rather than hung" [llength $::batch_annotate::pipes] 0
checkEq "the pane was given the whole selection as its total" $::stub::begins 5
checkEq "the run's total is the whole selection" $::batch_annotate::total_games 5
checkEq "every game of every writable database was annotated" \
    $::stub::written {{1 1} {1 3} {1 4} {2 2} {2 5}}
checkEq "and saved into the database it was read from" \
    $::stub::saved {{1 1} {1 3} {1 4} {2 2} {2 5}}
# Each game is loaded twice - once to read it, once to write it back - so the
# check is the order they were taken in, not the number of loads.
set reads {}
foreach l $::stub::loaded {
    if {[lsearch -exact $reads $l] < 0} { lappend reads $l }
}
checkEq "the games were taken from their own database, in pass order" \
    $reads {{1 1} {1 3} {1 4} {2 2} {2 5}}

set seqs {}
set totals {}
foreach spec $::stub::specs {
    lassign $spec game done total
    if {[lsearch -exact $seqs $game] < 0} { lappend seqs $game }
    if {[lsearch -exact $totals $total] < 0} { lappend totals $total }
}
checkEq "the header numbers the games across the whole selection" $seqs {1 2 3 4 5}
checkEq "and every one of them says of how many" $totals 5

checkEq "one completion message" [llength $::messages] 1
set msg [lindex $::messages 0]
check "it reports the games it annotated" \
    [expr {[string first "5 games processed" $msg] >= 0}] $msg
check "and names the read-only database" \
    [expr {[string first "Locked.si4 (read-only)" $msg] >= 0}] $msg
check "and the one it could not open" \
    [expr {[string first "Gone.si4 (could not be opened)" $msg] >= 0}] $msg

puts "\nthe reader's database is the one they are left in"

checkEq "the run borrowed two databases and put the reader back" \
    $::stub::base 3

puts "\nevery catalogue carries the new strings"

# A key added to English and left out of a catalogue is a blank label in that
# language. checklangs.tcl is not part of CI, so the keys this feature added are
# checked here, where they are used.
set missing {}
foreach path [lsort [glob -nocomplain -directory [file join $root tcl lang] *.tcl]] {
    set name [file tail $path]
    if {$name in {checklangs.tcl propagatelang.tcl removedeadlang.tcl removetoken.tcl}} {
        continue
    }
    set fh [::testopen $path r]
    fconfigure $fh -encoding utf-8
    set text [read $fh]
    close $fh
    foreach key {BatchNotAnnotated BatchCouldNotOpen BatchCouldNotWrite} {
        if {[string first $key $text] < 0} { lappend missing "$name:$key" }
    }
}
checkEq "no catalogue is missing a key" $missing ""

puts "\n$checks checks, $fails failures"
exit [expr {$fails ? 1 : 0}]
