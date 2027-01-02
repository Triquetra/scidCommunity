#!/usr/bin/env wish
# Copyright (C) 2026 Tommaso Bergamasco
# SPDX-License-Identifier: GPL-2.0-or-later
#
# game_list_search.tcl -- the search box of a game list finds a word in the names
# of the players, the event and the site; the free-text filter also reads
# numbers, dates, ECO ranges and ratings.
#
#   xvfb-run -a ./scidCommunity tests/tcl/game_list_search.tcl

set fails 0
set checks 0
proc checkEq {label got want} {
    incr ::checks
    if {$got eq $want} {
        puts "  ok   $label"
    } else {
        incr ::fails
        puts "  FAIL $label -- got '$got', want '$want'"
    }
}

set root [file normalize [file join [file dirname [info script]] .. ..]]
cd $root
if {[catch {source -encoding utf-8 [file join $root tcl start.tcl]} err]} {
    puts "FAIL sourcing tcl/start.tcl -- $err"
    puts "\n0 checks, 1 failures"
    exit 1
}
update idletasks

set base [sc_base create MEMORY game_list_search]
proc addGame {white black event site date welo belo eco} {
    sc_game new
    sc_game import "\
\[Event \"$event\"\]\n\[Site \"$site\"\]\n\[White \"$white\"\]\n\[Black \"$black\"\]\n\
\[Date \"$date\"\]\n\[WhiteElo \"$welo\"\]\n\[BlackElo \"$belo\"\]\n\[ECO \"$eco\"\]\n\n1.e4 *"
    sc_game save 0 $::base
}
sc_base switch $base
addGame "Rossi, Luca" "Bianchi, Marco" "Rapid" "Padova" 2025.01.01 2450 2350 C50
addGame "?" "?" "Torneo Chioggia: Morganti - LF" "Chioggia" 2026.01.01 0 0 A00
addGame "Morganti, Lionello" "Verdi, Ugo" "Torneo di Padova" "Venezia" 2026.01.01 2550 2400 B01
addGame "Verdi, Ugo" "Rossi, Luca" "Weekend" "Chioggia" 2025.01.01 2400 2300 E60

# The numbers of the games left in the list by the free-text filter.
::merged::Open
update
set w .mergedWin
# Game number order, so the results read as the legacy list's did.
::merged::SortBy $w num
proc found {text} {
    ::merged::Awesome $::w $text
    update
    set res {}
    foreach id [$::w.body.list children {}] {
        lappend res [lindex [::merged::Parts $id] 1]
    }
    return $res
}
checkEq "a player or the event" [found Morganti] {2 3}
checkEq "the event or the site" [found Chioggia] {2 4}
checkEq "case does not matter" [found chioggia] {2 4}
checkEq "each word may be in another field" [found "Verdi Chioggia"] 4
checkEq "with a year" [found "Chioggia 2026"] 2
checkEq "! excludes all three" [found "!Chioggia"] {1 3}
checkEq "! after a word" [found "Morganti !Venezia"] 2
checkEq "exact, in quotes" [found {"Morganti, Lionello"}] 3
checkEq "+ adds" [found "Venezia + Rapid"] {1 3}
checkEq "only a player" [found "player Morganti"] 3
checkEq "not a player" [found "player !Morganti"] {1 2 4}
checkEq "only the event" [found "event Padova"] 3
checkEq "only White" [found "white Verdi"] 4
checkEq "no name" [found Nobody] {}
checkEq "no text: all" [found ""] {1 2 3 4}
# Numbers and ranges: ratings, dates, ECO codes, game numbers.
checkEq "White rating above a number" [found "welo >2500"] {3}
checkEq "Black rating above a number" [found "belo >2360"] {3}
checkEq "a date" [found "2026.01.01"] {2 3}
checkEq "a date before" [found "<2025.06.01"] {1 4}
checkEq "an ECO range" [found "A00-B99"] {2 3}
checkEq "an ECO range after a word" [found "eco B00-C99"] {1 3}
checkEq "a game number" [found "gnum 3"] {3}

puts "\n$checks checks, $fails failures"
exit [expr {$fails ? 1 : 0}]
