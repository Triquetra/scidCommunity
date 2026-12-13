# Copyright (C) 2026 David Crandall
# SPDX-License-Identifier: GPL-2.0-or-later
#
# engine_threads_hash.tcl -- the engine window's CPUs and Hash survive a restart.
#
#   xvfb-run -a "$PWD/AppDir/usr/bin/scidCommunity" tests/tcl/engine_threads_hash.tcl
#
# The reader sets the engine window's CPUs and Hash; after a restart the window
# reads Stockfish's own defaults (1 CPU / 16 MB), while the depth and time limits
# he set are still there. Both controls land in ::enginecfg::setOption, and a UCI
# option used to reach engines.dat only when a config frame was closed: that save
# writes the window's whole snapshot, so it writes nothing when the frame is
# destroyed after the engine has gone, and it writes an older value when another
# window holds the same preset. 512 MB is not on the Hash menu at all, so the
# reader types it into the options panel - the path with no writer of its own.
#
# This harness drives the real window and a real (stub) UCI engine: the toolbar's
# CPUs menu for Threads, the options panel's own field for Hash, then a dying
# engine and a closed window, and finally a second process started from the
# engines.dat the first one left behind. Both the file and the buttons are read
# back - a label can show the engine's own default while the file is right,
# because ::enginewin::updateOptions paints what the engine answered.
#
# The stub engine is a Tcl script, so the harness runs where tclsh does.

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
    flush stdout
}
proc checkEq {label got want} {
    check $label [expr {$got eq $want}] "got '$got' want '$want'"
}

# A background error would otherwise open Tk's modal bgerror dialog, which no
# harness can dismiss. Reported, then read from the transcript.
proc bgerror {msg} { puts "  (background error: $msg)" ; flush stdout }

# The app itself: the binary runs this file, but its Tcl side is only the C++
# core until start.tcl is sourced. Every window harness does this, and it is what
# puts the engine window's own procs in reach.
set root [file normalize [file join [file dirname [info script]] .. ..]]
source [file join $root tcl start.tcl]
set ::autoLoadBases {}
set ::windowsDock 0

# ------------------------------------------------------------------ the scene --
# A private configuration directory: the harness writes its own engines.dat and
# never touches the reader's. The second process is given the first one's.
if {[info exists ::env(ENGINE_THREADS_HASH_DIR)]} {
    set ::tmpDir $::env(ENGINE_THREADS_HASH_DIR)
} else {
    set ::tmpDir [file join [pwd] "engine-threads-hash-[pid]"]
}
file mkdir $::tmpDir
set ::scidConfigDir $::tmpDir
set ::enginesFile [file join $::tmpDir engines.dat]
# One way out: every exit path removes the fixture, including a failed check that
# stops the script.
rename exit _exit_
proc exit {{code 0}} {
    catch { file delete -force $::tmpDir }
    _exit_ $code
}

set ::stubPath [file join $::tmpDir stub-engine.tcl]
set fh [open $::stubPath w]
puts $fh {#!/usr/bin/env tclsh
# A Stockfish-shaped UCI engine: the option rows Stockfish 19 advertises and the
# handshake/readyok answers the window's connect sequence waits for.
fconfigure stdout -buffering line
while {[gets stdin line] >= 0} {
    set line [string trim $line]
    switch -glob -- $line {
        "uci" {
            puts "id name Stubfish 19"
            puts "id author harness"
            puts "option name Threads type spin default 1 min 1 max 1024"
            puts "option name Hash type spin default 16 min 1 max 33554432"
            puts "option name Clear Hash type button"
            puts "option name MultiPV type spin default 1 min 1 max 500"
            puts "option name Ponder type check default false"
            puts "uciok"
            flush stdout
        }
        "isready" { puts "readyok" ; flush stdout }
        "go*"     { puts "bestmove e2e4" ; flush stdout }
        "quit"    { exit 0 }
    }
}}
close $fh
file attributes $::stubPath -permissions 0755
set ::tclsh [auto_execok tclsh]
if {$::tclsh eq ""} {
    puts "  FAIL tclsh is not on PATH: the stub engine cannot start"
    puts "\n1 checks, 1 failures"
    exit 1
}

# engines.dat as the app writes and reads it, for the one preset this harness
# starts. An empty string means the option has no stored row.
proc writePreset {file {threads ""} {hash ""}} {
    set rows {}
    if {$threads ne ""} { lappend rows [list Threads $threads] }
    if {$hash ne ""} { lappend rows [list Hash $hash] }
    set fh [open $file w]
    puts $fh "# Analysis engines list file for Scid [expr {[info exists ::scidVersion] ? $::scidVersion : "test"}] with UCI support"
    puts $fh ""
    puts $fh "engine {"
    puts $fh "  Name {Stubfish 19}"
    puts $fh "  Cmd  [list $::tclsh]"
    puts $fh "  Args [list [list $::stubPath]]"
    puts $fh "  Dir  {}"
    puts $fh "  Elo  0"
    puts $fh "  Time 0"
    puts $fh "  URL  {}"
    puts $fh "  UCI  1"
    puts $fh "  UCIoptions [list $rows]"
    puts $fh "  Limits {depth 22 movetime 60000}"
    puts $fh "}"
    puts $fh ""
    close $fh
}

# The presets as the app reads them: engines.dat is sourced by ::enginelist::read.
proc loadPresets {} {
    set ::engines(list) {}
    if {[catch { source $::enginesFile } err]} {
        puts "    (engines.dat did not load: $err)"
    }
}

# The rows engines.dat holds for the preset, read back from the file.
proc fileRows {} {
    loadPresets
    set entry ""
    catch { set entry [lsearch -exact -inline -index 0 $::engines(list) {Stubfish 19}] }
    if {$entry eq ""} { return "MISSING" }
    return [lindex $entry 8]
}

proc windowW {} { return .engineWin$::winId }
proc buttonText {which} { return "[[windowW].btn.$which cget -text]" }

# The app restores the windows the reader had open, connected to whatever preset
# they were on. This harness opens its own, so the restored ones are closed first.
proc closeEngineWindows {} {
    foreach w [lsort [winfo children .]] {
        if {![regexp {engineWin[0-9]+$} $w]} { continue }
        catch { destroy $w }
    }
    update
    set ::winId 1
    while {[winfo exists .engineWin$::winId]} { incr ::winId }
    return $::winId
}

proc waitForButton {which want {ms 20000}} {
    set steps [expr {$ms / 50}]
    for {set i 0} {$i < $steps} {incr i} {
        if {[buttonText $which] eq $want} { return 1 }
        update
        set ::__tick 0 ; after 50 {set ::__tick 1} ; vwait ::__tick
    }
    return [expr {[buttonText $which] eq $want}]
}

# ------------------------------------------------------ phase 1: set and close --
proc phaseOne {} {
    puts "\nthe window opens on a preset that stores no CPUs or Hash row"
    writePreset $::enginesFile
    loadPresets
    checkEq "the preset starts with no stored option rows" [fileRows] {}
    closeEngineWindows
    set id $::winId
    ::enginewin::Open $id {Stubfish 19}
    update
    check "the window exists" [winfo exists [windowW]]
    check "the engine's handshake settles the buttons" [waitForButton threads "1 CPU"]
    checkEq "the CPU button shows the engine's own default" [buttonText threads] "1 CPU"
    checkEq "and the Hash button" [buttonText hash] "16 MB"

    puts "\nthe CPUs menu is the toolbar's own entry"
    set menu [windowW].btn.menus.threads
    set menuIdx -1
    set last [$menu index end]
    if {$last eq ""} { set last -1 }
    for {set i 0} {$i <= $last} {incr i} {
        if {[$menu entrycget $i -label] eq "4 CPU"} { set menuIdx $i ; break }
    }
    check "the toolbar offers 4 CPUs" [expr {$menuIdx >= 0}]
    catch { $menu invoke $menuIdx }
    update
    checkEq "engines.dat holds the CPUs row at once" \
        [lsearch -exact -inline [fileRows] [list Threads 4]] [list Threads 4]
    check "the button follows the engine's reply" [waitForButton threads "4 CPU"]

    puts "\n512 MB is not on the Hash menu: the reader types it into the panel"
    set text [windowW].config.options.text
    set opts [lindex [set ::enginecfg::engConfig_$id] 8]
    set idx -1
    for {set i 0} {$i < [llength $opts]} {incr i} {
        if {[string equal -nocase [lindex $opts $i 0] "Hash"]} { set idx $i ; break }
    }
    check "the panel draws a Hash row" [expr {$idx >= 0 && [winfo exists $text.value$idx]}]
    if {$idx >= 0} {
        $text.value$idx set 512
        event generate $text.value$idx <FocusOut>
        update
    }
    checkEq "engines.dat holds the Hash row at once" \
        [lsearch -exact -inline [fileRows] [list Hash 512]] [list Hash 512]
    check "the Hash button follows the engine's reply" [waitForButton hash "512 MB"]
    checkEq "the CPU button still reads 4" [buttonText threads] "4 CPU"

    puts "\nthe window closes"
    # Nothing is saved on the way out. The app's exit destroys the window, and a
    # config frame's close is what used to write an engine option: that save is
    # off once the engine has gone (InfoDisconnected), so it writes nothing at
    # all there, and it writes the frame's own older snapshot when another window
    # holds the preset. The value has to be in the file already, which is what
    # this harness leaves behind for the second process to read.
    catch { ::engine::close $id }
    set rows [fileRows]
    checkEq "the file already holds Threads 4" \
        [lsearch -exact -inline $rows [list Threads 4]] [list Threads 4]
    checkEq "and Hash 512" [lsearch -exact -inline $rows [list Hash 512]] [list Hash 512]
    puts "  (engines.dat: $rows)"
}

# -------------------------------------- phase 2: a fresh start reads it back --
proc phaseTwo {} {
    puts "\na second process reads the same engines.dat"
    loadPresets
    checkEq "the file still holds both rows" [fileRows] {{Threads 4} {Hash 512}}

    closeEngineWindows
    ::enginewin::Open $::winId {Stubfish 19}
    update
    check "the CPU button reads what the file holds" [waitForButton threads "4 CPU"]
    checkEq "and the Hash button" [buttonText hash] "512 MB"
    checkEq "the live config agrees with the file" \
        [lmap e [lindex [set ::enginecfg::engConfig_$::winId] 8] {
            if {[::enginecfg::isReviewOption [lindex $e 0]]} continue
            if {[lindex $e 1] eq [lindex $e 3]} continue
            list [lindex $e 0] [lindex $e 1]
        }] {{Threads 4} {Hash 512}}
    catch { destroy [windowW] }
    update
}

if {[info exists ::env(ENGINE_THREADS_HASH_PHASE)] && $::env(ENGINE_THREADS_HASH_PHASE) eq "2"} {
    phaseTwo
    puts "\n$::checks checks, $::fails failures"
    exit [expr {$::fails ? 1 : 0}]
}

phaseOne
# The cold start the report is about: a second process, reading the file the
# first one left behind.
set logFile [file join $::tmpDir phase2.log]
set rc [catch {
    exec env ENGINE_THREADS_HASH_PHASE=2 ENGINE_THREADS_HASH_DIR=$::tmpDir \
        [info nameofexecutable] $::argv0 > $logFile 2>@1
} err]
set fh [open $logFile r]
set childOut [read $fh]
close $fh
puts $childOut
if {$rc} { puts "  (the second process failed: $err)" }
regexp {([0-9]+) checks, ([0-9]+) failures} $childOut -> cChecks cFails
if {![info exists cChecks]} {
    check "the second process reported its own count" 0 "it printed no count line"
} else {
    incr ::checks $cChecks
    incr ::fails $cFails
}
catch { file delete -force $::tmpDir }
puts "\n$::checks checks, $::fails failures"
exit [expr {$::fails ? 1 : 0}]
