# Copyright (C) 2026 David Crandall
# SPDX-License-Identifier: GPL-2.0-or-later
#
# What a ceiling can and cannot change, without any engine: the win curve's
# own saturation, and one move priced under each ceiling.
#
#   tclsh saturation.tcl > data/saturation.txt
#
# The curve is the application's (tcl/tools/accuracy.tcl), reached relative to
# this file, so the numbers are the ones the report's arithmetic uses.

set here [file dirname [info script]]
source [file join $here .. .. tcl tools accuracy.tcl]

puts "win percentage by score, from ::accuracy::winPercent:"
foreach cp {500 800 1000 1500 2000 3000 5000 8000 20000} {
    puts [format "  %6d  win%% %.4f" $cp [::accuracy::winPercent $cp]]
}

puts ""
puts "One move: the mover's own score falls from +8000 to +1000."
puts "  (a real collapse inside a won position, not noise)"
foreach cap {0 1000 2000} {
    set a 8000
    set b 1000
    if {$cap > 0} {
        if {$a > $cap} { set a $cap }
        if {$b > $cap} { set b $cap }
    }
    set wa [::accuracy::winPercent $a]
    set wb [::accuracy::winPercent $b]
    puts [format "  ceiling %4d: win %.4f -> %.4f (drop %.4f pts)  accuracy %.2f" \
        $cap $wa $wb [expr {$wa - $wb}] [::accuracy::moveAccuracy $wa $wb]]
}

puts ""
puts "The same two scores as hash noise: +8200 against +5085 (the 2026-12-05"
puts "shape, 3115 cp apart). What does that difference cost the win curve?"
foreach cap {0 1000 2000} {
    set a 8200
    set b 5085
    if {$cap > 0} {
        if {$a > $cap} { set a $cap }
        if {$b > $cap} { set b $cap }
    }
    puts [format "  ceiling %4d: win%% gap %.4f points" \
        $cap [expr {[::accuracy::winPercent $a] - [::accuracy::winPercent $b]}]]
}
