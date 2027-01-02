########################################################################
### glist widget: the reusable game list treeview (the merge dialog).
#
# This file is part of Scid (Shane's Chess Information Database).
# Scid is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation.

##########################################################################
# June 2011: A new reusable and simplified gamelist widget
# glist.create
#   Create a gamelist widget
#   w: parent window of the gamelist widget
#   layout: a string name that will be assigned to columns layout.
#           layout will be saved and restored in successive glist.create calls.
proc glist.create {{w} {layout} {reset_layout false}} {
  # Default values
  if {! [info exists ::glist_ColOrder($layout)] || $reset_layout} {
    set ::glist_ColOrder($layout) {7 3 4 5 6 1 2 23 8 10 9 16 17 22 21 18 11 12 13 14 15 0}
  }
  if {! [info exists ::glist_ColWidth($layout)] || $reset_layout} {
    set ::glist_ColWidth($layout) {50 50 39 120 40 120 40 70 200 30 200 30 20 20 20 20 35 119 30 78 40 40 50 155}
  }
  if {! [info exists ::glist_ColAnchor($layout)] || $reset_layout} {
    set ::glist_ColAnchor($layout) {e c c w c w c w w e w c c c c c c c c c c c c w}
  }
  if {! [info exists ::glist_Sort($layout)] || $reset_layout} {
    set ::glist_Sort($layout) {0 +}
  }
  if {! [info exists ::glist_FindBar($layout)] || $reset_layout} {
    set ::glist_FindBar($layout) 0
  }

  ttk::treeview $w.glist -style Gamelist.Treeview -columns $::glist_Headers -show headings -selectmode extended
  $w.glist tag configure current -background steelBlue
  $w.glist tag configure fsmall -font font_Small
  $w.glist tag configure deleted -foreground #a5a2ac
  menu $w.glist.header_menu
  menu $w.glist.header_menu.addcol
  menu $w.glist.game_menu
  if {$::windowsOS} {
    bind $w.glist <App> "glist.popupmenu_ %W %x %y %X %Y $layout"
  } else {
    bind $w.glist <Menu> "glist.popupmenu_ %W %x %y %X %Y $layout"
  }
  bind $w.glist <2> "glist.popupmenu_ %W %x %y %X %Y $layout"
  bind $w.glist <3> "glist.popupmenu_ %W %x %y %X %Y $layout"
  bind $w.glist <ButtonRelease-1> "glist.release_ %W %x %y %s $layout"
  bind $w.glist <Double-ButtonRelease-1> "glist.doubleclick_ %W %x %y $layout"
  bind $w.glist <KeyPress-Up> {glist.movesel_ %W prev -1 0; break}
  bind $w.glist <KeyPress-Down> {glist.movesel_ %W next +1 end; break}
  bind $w.glist <KeyPress-Right> {continue}
  bind $w.glist <KeyPress-Left> {continue}
  bind $w.glist <KeyPress-Prior> {glist.ybar_ %W scroll -1 pages; break}
  bind $w.glist <KeyPress-Next> {glist.ybar_ %W scroll 1 pages; break}
  bind $w.glist <Control-Home> {glist.ybar_ %W moveto 0; break}
  bind $w.glist <Control-End> {glist.ybar_ %W moveto 1; break}
  bind $w.glist <KeyPress-Return> {
    lassign [split [lindex [%W selection] 0] "_"] idx ply
    if {$idx ne ""} {
      ::file::SwitchToBase $::glistBase(%W) 0
      ::game::Load $idx $ply
    }
    break
  }
  bind $w.glist <Delete> {
    if {[info exists ::glistMultiSel(%W)]} {
      set _all_sel $::glistMultiSel(%W)
    } else {
      set _all_sel [%W selection]
    }
    set updated 0
    foreach sel $_all_sel {
      lassign [split $sel "_"] idx ply
      if {$idx ne ""} {
        glist.delflag_ %W $idx
        set updated 1
      }
    }
    if {$updated} {
      set ::glistMultiSel(%W) {}
      glist.movesel_ %W next +1 end
    }
    break
  }
  bind $w.glist <Control-Delete> {
    if {[info exists ::glistMultiSel(%W)]} {
      set _all_sel $::glistMultiSel(%W)
    } else {
      set _all_sel [%W selection]
    }
    set updated 0
    foreach sel $_all_sel {
      lassign [split $sel "_"] idx ply
      if {$idx ne ""} {
        sc_filter remove $::glistBase(%W) $::glistFilter(%W) $idx
        set updated 1
      }
    }
    if {$updated} {
      set ::glistMultiSel(%W) {}
      glist.movesel_ %W next +1 end
      ::notify::DatabaseModified $::glistBase(%W)
    }
    break
  }
  bind $w.glist <Control-x> {
    if {[info exists ::glistMultiSel(%W)]} {
      set _all_sel $::glistMultiSel(%W)
    } else {
      set _all_sel [%W selection]
    }
    set updated 0
    foreach sel $_all_sel {
      lassign [split $sel "_"] idx ply
      if {$idx ne ""} {
        glist.delflag_ %W $idx
        set updated 1
      }
    }
    if {$updated} {
      set ::glistMultiSel(%W) {}
      glist.movesel_ %W next +1 end
    }
    break
  }
  bind $w.glist <Control-X> {
    if {[info exists ::glistMultiSel(%W)]} {
      set _all_sel $::glistMultiSel(%W)
    } else {
      set _all_sel [%W selection]
    }
    set updated 0
    foreach sel $_all_sel {
      lassign [split $sel "_"] idx ply
      if {$idx ne ""} {
        glist.delflag_ %W $idx
        set updated 1
      }
    }
    if {$updated} {
      set ::glistMultiSel(%W) {}
      glist.movesel_ %W next +1 end
    }
    break
  }
  bind $w.glist <Destroy> "glist.destroy_ $w.glist"

  # Persistent multi-selection store: game item IDs survive virtual scroll reloads.
  # Whatever changes the selection for the user updates it too.
  set ::glistMultiSel($w.glist) {}

  set i 0
  foreach col $::glist_Headers {
    $w.glist heading $col -text $::tr($col)
    $w.glist column $col -stretch 0 \
             -width [lindex $::glist_ColWidth($layout) $i]\
             -anchor [lindex $::glist_ColAnchor($layout) $i]
    incr i
  }
  $w.glist configure -displaycolumns $::glist_ColOrder($layout)

  autoscrollBars both $w $w.glist 1
  set ::glistYScroll($w.glist) [$w.glist cget -yscrollcommand]
  $w.glist configure -yscrollcommand "glist.yscroll_ $w.glist"
  $w.ybar configure -command "glist.ybar_ $w.glist"
  glist.bindWheel $w.glist
  bind $w.glist <$::COMMAND-f> "event generate $w <<FindBarShow>>"

  # Find widget
  ttk::frame $w.find
  ttk::frame $w.find.t
  ttk::label $w.find.size
  ttk::button $w.find.advanced -image ::icon::filter_adv -style Toolbutton -command [list apply {{glist} {
    ::search::header $::glistBase($glist) $::glistFilter($glist)
  }} $w.glist]
  ::utils::tooltip::Set "$w.find.advanced" "$::helpMessage($::language,SearchHeader)"
  ttk::button $w.find.reset -image ::icon::filter_reset -style Toolbutton -command "
    $w.find.text delete 0 end
	$w.find.filter invoke
  "
  ::utils::tooltip::Set "$w.find.reset" "$::helpMessage($::language,SearchReset)"
  ttk::label $w.find.t_text -text $::tr(Search)
  ttk::entry $w.find.text -width 20
  ttk::button $w.find.filter -image ::icon::filter_go -style Toolbutton \
    -command "glist.findgame_ $w awe"
  ttk::button $w.find.b1_text -image ::icon::arrow_down16 -style Toolbutton -command \
    "after cancel glist.findgame_ $w 1; after idle glist.findgame_ $w 1"
  ttk::button $w.find.b2_text -image ::icon::arrow_up16 -style Toolbutton -command \
    "after cancel glist.findgame_ $w 0; after idle glist.findgame_ $w 0"
  bind $w.find.text <Escape> "glist.showfindbar_ $w.glist $layout 0"
  bind $w.find.text <Return> "$w.find.filter invoke"
  bind $w.find.text <KeyPress-Down> "$w.find.b1_text invoke; break"
  bind $w.find.text <KeyPress-Up> "$w.find.b2_text invoke; break"
  #TODO: -from 0 -to 100
  #TODO: set scale position when normal ybar is used
  ttk::scale $w.find.scale -command "glist.ybar_ $w.glist moveto"
  grid $w.find.size $w.find.reset $w.find.advanced $w.find.t_text $w.find.text \
    $w.find.filter $w.find.b2_text $w.find.b1_text -in $w.find.t -padx 2
  grid $w.find.t -row 0 -column 1 -padx 6
  grid $w.find.scale -row 0 -column 3 -sticky ew
  grid columnconfigure $w.find 3 -weight 1
  set ::glistFindBar($w.glist) $w.find
  glist.showfindbar_ $w.glist $layout
  bind $w <<FindBarHide>> "glist.showfindbar_ $w.glist $layout 0"
  bind $w <<FindBarShow>> "glist.showfindbar_ $w.glist $layout 1"

  set ::glistLoaded($w.glist) 0
  set ::glistTotal($w.glist) 0
  set ::glistVisibleLn($w.glist) 0
  glist.sortInit_ $w.glist $layout
}

# glist.update
#   Retrieve values from database and update the widget
#   w: parent window of the gamelist (same value passed to for glist.create)
#   base: the database from which retrieve values
#   filter: returns only values in the specified filter
#   moveUp: reset glist to show the first results
proc glist.update {{w} {base} {filter} {moveUp 1}} {
  if {! [winfo exists $w.glist]} { return }

  set ::glistFilter($w.glist) $filter
  lassign [sc_filter sizes $base $filter] ::glistTotal($w.glist) n_games n_main_filter
  if {$moveUp == 1} {
    set ::glistFirst($w.glist) 0
    # Filter/search changed: clear stale persistent selection
    set ::glistMultiSel($w.glist) {}
  }

  if {$n_main_filter != $n_games && $n_main_filter != $::glistTotal($w.glist)} {
    set flt_text "([::utils::thousands $n_main_filter 100000]) -> "
  }
  append flt_text [::merged::FilterText $::glistTotal($w.glist) $n_games]
  $w.find.size configure -text $flt_text
  $w.find.reset configure \
    -state [expr {$n_main_filter eq $n_games ? "disabled" : "normal" }]

  glist.update_ $w.glist $base
}

# Apply a full layout (appearance and sorting) to a gamelist
# w: parent window of the gamelist (same value passed to for glist.create)
# layout: name of the current layout
# new_ly: name of the layout to apply (or DEFAULT)
proc glist.layout_apply {w layout new_ly} {
  if {$new_ly ne "DEFAULT"} {
    set ::glist_ColOrder($layout) $::glist_ColOrder($new_ly)
    set ::glist_ColWidth($layout) $::glist_ColWidth($new_ly)
    set ::glist_ColAnchor($layout) $::glist_ColAnchor($new_ly)
    set ::glist_Sort($layout) $::glist_Sort($new_ly)
    set ::glist_FindBar($layout) $::glist_FindBar($new_ly)
  }
  set base $::glistBase($w.glist)
  set filter $::glistFilter($w.glist)
  destroy {*}[winfo children $w]
  glist.create $w $layout [expr {$new_ly eq "DEFAULT"}]
  glist.update $w $base $filter
  glist.sortStore_ $w.glist $layout
}

# Save a full layout (appearance and sorting) as CustomN
# layout: name of the current layout
proc glist.layout_save {layout} {
  foreach elem [lsort -dictionary $::glist_Layouts] {
    regexp {^Custom(\d+)$} $elem -> n
  }
  set new_ly "Custom[incr n]"
  set ::glist_ColOrder($new_ly) $::glist_ColOrder($layout)
  set ::glist_ColWidth($new_ly) $::glist_ColWidth($layout)
  set ::glist_ColAnchor($new_ly) $::glist_ColAnchor($layout)
  set ::glist_Sort($new_ly) $::glist_Sort($layout)
  set ::glist_FindBar($new_ly) $::glist_FindBar($layout)
  lappend ::glist_Layouts "$new_ly"
}

proc glist.layout_rename {layout} {
  set w .glist_rename
  if {[winfo exists $w]} { destroy $w }
  win::createDialog $w
  wm title $w "[tr Rename] $layout"

  pack [ttk::label $w.msg -text "[tr Rename] $layout:"] -padx 10 -pady 5
  pack [ttk::entry $w.name] -padx 10 -pady 5 -fill x
  $w.name insert 0 $layout
  $w.name selection range 0 end
  focus $w.name

  set f [ttk::frame $w.buttons]
  pack $f -padx 10 -pady 10 -fill x

  ttk::button $f.ok -text [tr Save] -command [list glist.layout_rename_validate $w $layout]
  ttk::button $f.cancel -text [tr Cancel] -command [list destroy $w]
  pack $f.cancel $f.ok -side right -padx 5

  bind $w <Return> [list $f.ok invoke]
  bind $w <Escape> [list destroy $w]
}

proc glist.layout_rename_validate {w layout} {
  set new_ly [$w.name get]
  if {$new_ly eq {} || $new_ly eq $layout} {
    destroy $w
    return
  }
  # Validate the new name - only allow alphanumeric, underscore, and hyphen
  if {![regexp {^[A-Za-z0-9_-]+$} $new_ly]} {
    tk_messageBox -icon error -title scidCommunity -message "Invalid layout name. Only letters, numbers, underscore, and hyphen are allowed."
    return
  }
  glist.layout_rename_do $layout $new_ly
  destroy $w
}

proc glist.layout_rename_do {old new} {
  set idx [lsearch -exact $::glist_Layouts $old]
  if {$idx == -1} return
  if {[lsearch -exact $::glist_Layouts $new] != -1} {
    tk_messageBox -icon error -title scidCommunity -message [format $::tr(LayoutExists) $new]
    return
  }
  set ::glist_Layouts [lreplace $::glist_Layouts $idx $idx $new]
  set ::glist_ColOrder($new) $::glist_ColOrder($old)
  set ::glist_ColWidth($new) $::glist_ColWidth($old)
  set ::glist_ColAnchor($new) $::glist_ColAnchor($old)
  set ::glist_Sort($new) $::glist_Sort($old)
  set ::glist_FindBar($new) $::glist_FindBar($old)
  unset ::glist_ColOrder($old)
  unset ::glist_ColWidth($old)
  unset ::glist_ColAnchor($old)
  unset ::glist_Sort($old)
  unset ::glist_FindBar($old)
  options.write
}

proc glist.layout_delete {layout} {
  set msg [format $::tr(ConfirmDeleteLayout) $layout]
  set answer [tk_messageBox -title scidCommunity -icon question -type yesno -message $msg]
  if {$answer ne "yes"} return
  set idx [lsearch -exact $::glist_Layouts $layout]
  if {$idx == -1} return
  set ::glist_Layouts [lreplace $::glist_Layouts $idx $idx]
  unset ::glist_ColOrder($layout)
  unset ::glist_ColWidth($layout)
  unset ::glist_ColAnchor($layout)
  unset ::glist_Sort($layout)
  unset ::glist_FindBar($layout)
  options.write
}


##########################################################################
#private:

set glist_Headers {"GlistNumber" "GlistResult" "GlistLength" "GlistWhite" "GlistWElo"
                   "GlistBlack" "GlistBElo"  "GlistDate" "GlistEvent" "GlistRound"
                   "GlistSite" "GlistAnnos" "GlistComments" "GlistVars" "GlistDeleted"
                   "GlistFlags" "GlistECO" "GlistEndMaterial" "GlistStart" "GlistEDate"
                   "GlistYear" "GlistAverageElo" "GlistRating" "GlistMoveField" }

set glist_DefaultOrder {+ + - + - + - - + + + - - - - - + + - - - - - +}

set glist_SortShortcuts { "N" "r" "m" "w" "W"
                    "b" "B" "d" "e" "n"
                    "s" "A" "C" "V" "D"
                    "???" "o" "???" "???" "E"
                    "y" "R" "i" "???" }

proc glist.destroy_ {{w}} {
  after cancel "glist.loadvalues_ $w"
  if {[info exists ::glistSortCache($w)]} {
    catch { sc_base sortcache $::glistBase($w) release $::glistSortCache($w) }
    unset ::glistSortCache($w)
  }
  unset ::glistSortStr($w)
  unset -nocomplain ::glistBase($w)
  unset -nocomplain ::glistFilter($w)
  unset -nocomplain ::glistFirst($w)
  unset -nocomplain ::glistClickOp($w)
  unset ::glistVisibleLn($w)
  unset ::glistLoaded($w)
  unset ::glistTotal($w)
  unset ::glistYScroll($w)
  unset ::glistFindBar($w)
  unset -nocomplain ::glistMultiSel($w)
  # The accumulator is keyed on the widget path, and layout_apply destroys and
  # recreates $w.glist at that same path: a stale fraction would otherwise
  # carry over and make the recreated list scroll on its first small delta.
  unset -nocomplain ::glist::wheelAcc($w)
}

proc glist.update_ {{w} {base}} {
  if {! [info exists ::glistBase($w)] } {
    #Create a sortcache to speed up sorting
    sc_base sortcache $base create $::glistSortStr($w)
    set ::glistFirst($w) 0
    # New list: clear any stale persistent selection
    set ::glistMultiSel($w) {}
  } elseif {$::glistBase($w) != $base || $::glistSortCache($w) != $::glistSortStr($w)} {
    #Create a new sortcache
    catch { sc_base sortcache $::glistBase($w) release $::glistSortCache($w) }
    sc_base sortcache $base create $::glistSortStr($w)
    set ::glistFirst($w) 0
    # Base or sort changed: clear stale persistent selection
    set ::glistMultiSel($w) {}
  }
  set ::glistSortCache($w) $::glistSortStr($w)
  set ::glistBase($w) $base
  after cancel "glist.loadvalues_ $w"
  glist.loadvalues_ $w
}

proc glist.loadvalues_ {{w}} {
  if {[info exists ::glistMultiSel($w)]} {
    set saved_multi $::glistMultiSel($w)
  } else {
    set saved_multi {}
  }

  $w delete [$w children {}]
  set base $::glistBase($w)
  if {$base == [sc_base current]} {
    set current_game [sc_game number]
  } else {
    set current_game -1
  }
  set i 0
  set n $::glistVisibleLn($w)
  if {$n} { incr n } { set n 20 }
  set current_item ""
  foreach {idx line deleted} [sc_base gameslist $base $::glistFirst($w) $n \
                                        $::glistFilter($w) $::glistSortStr($w)] {
    if {[lindex $line 1] == "=-="} { set line [lreplace $line 1 1 "\u00BD-\u00BD"] }
    $w insert {} end -id $idx -values $line -tag fsmall
    if {$deleted == "D"} { $w item $idx -tag {fsmall deleted} }
    foreach {n ply} [split $idx "_"] {
      if {$n == $current_game} {
        $w item $idx -tag "[$w item $idx -tag] current"
        set current_item $idx
      }
    }
    incr i
  }
  set ::glistLoaded($w) $i

  # Restore whichever saved selections are visible on this page.
  if {$current_item != "" && [$w cget -selectmode] ne "browse"} {
    # (a list that selects a single game keeps the one that was chosen)
    # Current game is on this page — keep it selected plus any saved items also visible.
    set to_select [list $current_item]
    foreach item $saved_multi {
      if {$item ne $current_item && [$w exists $item]} {
        lappend to_select $item
      }
    }
    $w selection set $to_select
  } elseif {[llength $saved_multi] > 0} {
    # Restore whichever saved items are visible.
    set visible {}
    foreach item $saved_multi {
      if {[$w exists $item]} { lappend visible $item }
    }
    if {[llength $visible] > 0} {
      $w selection set $visible
    } else {
      $w selection set {}
    }
  } else {
    $w selection set {}
  }

  # Restore the persistent store unchanged — scrolling must never alter it.
  set ::glistMultiSel($w) $saved_multi

  glist.yscroll_ $w {*}[$w yview]
}

proc glist.showfindbar_ {{w} {layout} {show ""}} {
  if {$show ne ""} {
    set ::glist_FindBar($layout) $show
  }
  if {$::glist_FindBar($layout) == 0} {
    grid forget $::glistFindBar($w)
    focus $w
  } else {
    grid $::glistFindBar($w) -row 0 -columnspan 2 -sticky news
    focus $::glistFindBar($w).text
    $::glistFindBar($w).text selection range 0 end
  }
}

proc glist.findcurrentgame_ {{w} {gnum}} {
  set r [sc_base gamelocation $::glistBase($w) $::glistFilter($w) $::glistSortStr($w) $gnum]
  if {$r != "none"} {
    # Only scroll if the game is not already visible on the current page
    if {$r < $::glistFirst($w) || $r >= $::glistFirst($w) + $::glistVisibleLn($w)} {
      set ::glistFirst($w) $r
      glist.ybar_ $w scroll
    }
  }
}

proc glist.findgame_ {{w_parent} {dir}} {
  set w $w_parent.glist
  set w_entryT $w_parent.find.text
  set txt [$w_entryT get]
  $w_entryT configure -style {}
  if { $dir == "awe" } {
    set base $::glistBase($w)
    set filter [sc_filter compose $base $::glistFilter($w) ""]
    ::merged::AweSearch $base $filter "$txt"
    ::notify::filter $base $filter
    $w_entryT selection range 0 end
    return
  }
  if { $txt == "" } { return }
  busyCursor $w_parent
  update idletasks

  if { [string is integer $txt] } {
    set r [sc_base gamelocation $::glistBase($w) $::glistFilter($w) $::glistSortStr($w) $txt]
  } else {
    set gstart [expr int($::glistFirst($w))]
    foreach {n ply} [split [lindex [$w selection] 0] "_"] {
      if {$n != ""} {
        set gstart [sc_base gamelocation $::glistBase($w) $::glistFilter($w) $::glistSortStr($w) $n]
      }
    }
    if {$dir == "1"} { incr gstart }
    set r [sc_base gamelocation $::glistBase($w) $::glistFilter($w) $::glistSortStr($w) 0\
            $txt $gstart $dir]
  }
  if {$r == "none"} {
    $w_entryT configure -style Error.TEntry
  } else {
    if {$r >= [expr $::glistFirst($w) + $::glistVisibleLn($w)] || $r < $::glistFirst($w)} {
      set ::glistFirst($w) $r
      glist.ybar_ $w scroll
    }
    after idle "glist.select_ $w [expr $r +1]; set ::glistMultiSel($w) \[$w selection\]"
  }
  unbusyCursor $w_parent
}

proc glist.select_ {w {idx 0}} {
  if {$idx != "end" && $idx > 0} {
    set idx [expr int($idx - $::glistFirst($w) -1)]
  }
  $w selection set [lindex [$w children {}] $idx]
}

proc glist.filterReset_ {w} {
  set base $::glistBase($w)
  set f $::glistFilter($w)
  sc_filter reset $base $f full
  lassign [sc_filter components $base $f] f
  ::notify::filter $base $f
}

proc glist.filterNegate_ {w} {
  set base $::glistBase($w)
  set f $::glistFilter($w)
  sc_filter negate $base $f
  lassign [sc_filter components $base $f] f
  ::notify::filter $base $f
}

proc glist.filterExport_ {w} {
  set ftype {
     { {PGN} {.pgn} }
  }
  set fName [tk_getSaveFile -initialdir $::initialDir(base) \
                            -filetypes $ftype \
                            -typevariable ::gamelistExport \
                            -title [tr ToolsExpFilter] ]
  if {$fName == ""} { return }
  progressWindow "scidCommunity" "Exporting games..." $::tr(Cancel)
  if {[file extension $fName] == ""} { append fName ".pgn" }
  set err [catch {sc_filter export $::glistBase($w) $::glistFilter($w) \
                      $::glistSortStr($w) $fName $::gamelistExport }]
  closeProgressWindow
  if {$err && $::errorCode != $::ERROR::UserCancel} { ERROR::MessageBox }
}

proc glist.exportSelected_ {w} {
  set ftype {
     { {PGN} {.pgn} }
  }
  set fName [tk_getSaveFile -initialdir $::initialDir(base) \
                            -filetypes $ftype \
                            -typevariable ::gamelistExport \
                            -title "Export Selected Games" ]
  if {$fName == ""} { return }
  progressWindow "scidCommunity" "Exporting selected games..." $::tr(Cancel)
  if {[file extension $fName] == ""} { append fName ".pgn" }
  if {[info exists ::glistMultiSel($w)]} {
    set all_sel $::glistMultiSel($w)
  } else {
    set all_sel [$w selection]
  }
  set err [catch {
    set fp [open $fName w]
    set savedGameNum [sc_game number]
    foreach s $all_sel {
      lassign [split $s "_"] idx ply
      if {$idx ne ""} {
        sc_game load $idx
        set pgnStr [sc_game pgn -width 75 -symbols $::pgn::symbolicNags \
                -indentVar $::pgn::indentVars -indentCom $::pgn::indentComments \
                -space $::pgn::moveNumberSpaces -format plain -column $::pgn::columnFormat \
                -markCodes $::pgn::stripMarks]
        puts $fp $pgnStr
        puts $fp ""
      }
    }
    close $fp
    if {$savedGameNum > 0} { sc_game load $savedGameNum }
  }]
  closeProgressWindow
  if {$err && $::errorCode != $::ERROR::UserCancel} { ERROR::MessageBox }
}

# Copy the selected games of the list <w>, also those on other pages, as PGN.
proc glist.copySelected {w} {
  set sel $::glistMultiSel($w)
  if {[llength $sel] == 0} { set sel [$w selection] }
  if {[llength $sel] == 0} {
    # Not silently: at start-up the list can have the focus without a selection.
    ::pgn::showNotice [tr NoGameSelected]
    return
  }
  ::pgn::CopyGames $::glistBase($w) [lmap item $sel { lindex [split $item "_"] 0 }]
}

proc glist.movesel_ {{w} {cmd} {scroll} {select}} {
  set sel [$w selection]
  if {$sel == ""} { glist.select_ $w; return }
  set newsel [$w $cmd [lindex $sel end]]
  if {$newsel == "" || [$w bbox $newsel] == ""} {
    glist.ybar_ $w scroll $scroll
  }
  if {$newsel == ""} {
    after idle glist.select_ $w $select
    # clear persistent store when moving past the end
    set ::glistMultiSel($w) {}
  } else {
    $w selection set $newsel
    set ::glistMultiSel($w) [$w selection]
  }
}

proc glist.delflag_ {{w} {idx}} {
  sc_base gameflag $::glistBase($w) $idx invert del
  ::notify::DatabaseModified $::glistBase($w)
}

proc glist.doubleclick_ {{w} {x} {y} {layout}} {
  if {[$w identify region $x $y] ne "heading"} {
    foreach {idx ply} [split [$w identify item $x $y] "_"] {}
    if {[info exists idx]} {
      if {[info exists ::glistClickOp($w)]} {
        if {$::glistClickOp($w) == 1} {
          glist.delflag_ $w $idx;
          $w selection set {};
          return
        }
        if {$::glistClickOp($w) == 2} {
          glist.removeFromFilter_ $w $idx
          return
        }
      }
      ::file::SwitchToBase $::glistBase($w) 0
      ::game::Load $idx $ply
    }
  }
}

proc glist.removeFromFilter_ {{w} {idx} {dir ""}} {
  if {$dir == ""} {
    sc_filter remove $::glistBase($w) $::glistFilter($w) $idx
  } else {
    sc_filter remove $::glistBase($w) $::glistFilter($w) $idx $dir $::glistSortStr($w)
  }
  lassign [sc_filter components $::glistBase($w) $::glistFilter($w)] f
  ::notify::filter $::glistBase($w) $f
  if {$dir == "+"} { glist.ybar_ $w moveto 1.0 }
}

proc glist.popupmenu_ {{w} {x} {y} {abs_x} {abs_y} {layout}} {
  if {[$w identify region $x $y] != "heading" } {
    set item [$w identify item $x $y]
    if {$item ne "" && [lsearch -exact [$w selection] $item] == -1} {
      # Right-click on an unselected row: simulate a full left-click
      # (press + release) so the treeview's internal state machine is
      # left clean.  The release also fires glist.release_ which
      # updates glistMultiSel for us.
      event generate $w <ButtonPress-1> -x $x -y $y
      event generate $w <ButtonRelease-1> -x $x -y $y
    }
    # Use the full cross-page persistent selection for all menu actions.
    # Fall back to visible treeview selection if the store isn't initialized.
    if {[info exists ::glistMultiSel($w)] && [llength $::glistMultiSel($w)] > 0} {
      set sel $::glistMultiSel($w)
    } else {
      set sel [$w selection]
      if {[llength $sel] == 0} {
        event generate $w <ButtonPress-1> -x $x -y $y
        set sel [$w selection]
      }
    }
    # Capture the full selection list now as a Tcl literal for use in command strings.
    set sel_literal $sel
    set first_sel [lindex $sel 0]
    lassign [split $first_sel "_"] idx ply
    if {$idx ne ""} {
      if { [winfo exists $w.game_menu.merge] } { destroy $w.game_menu.merge }
      if { [winfo exists $w.game_menu.copy] } { destroy $w.game_menu.copy }
      if { [winfo exists $w.game_menu.filter] } { destroy $w.game_menu.filter }
      if { [winfo exists $w.game_menu.export] } { destroy $w.game_menu.export }
      if { [winfo exists $w.game_menu.strip] } { destroy $w.game_menu.strip }
      $w.game_menu delete 0 end
      #LOAD/BROWSE/MERGE GAME
      if {[llength $sel] == 1} {
        $w.game_menu add command -label $::tr(LoadGame) \
           -command "::file::SwitchToBase $::glistBase($w) 0; ::game::Load $idx $ply"
        $w.game_menu add command -label [tr PgnOpenInViewer] \
           -command "::pgnviewer::new $::glistBase($w) $idx $ply"
        $w.game_menu add command -label $::tr(MergeGame) \
           -command "mergeGame $::glistBase($w) $idx"
      }
      menu $w.game_menu.merge
      menu $w.game_menu.copy
      if {[llength $sel] == 1} {
        $w.game_menu add cascade -label $::tr(GlistMergeGameInBase) -menu $w.game_menu.merge
      }
      $w.game_menu add cascade -label $::tr(CopyGameTo) -menu $w.game_menu.copy
      if {[llength $sel] >= 1} {
        $w.game_menu add command -label $::tr(BatchAnnotate) \
           -command [list ::batch_annotate::config $::glistBase($w) $sel_literal]
      }
      # Publish the selected games as chapters of a Lichess study.
      set lichNums [::lichstudy::selectionNumbers $sel_literal]
      if {[llength $lichNums]} {
        $w.game_menu add separator
        $w.game_menu add command \
          -label [format [tr LichessStudyPublishGames] [llength $lichNums]] \
          -command [list ::lichstudy::publishGames $::glistBase($w) $lichNums]
      }
      menu $w.game_menu.strip
      $w.game_menu.strip add command -label [tr EditStripComments] \
        -command [list ::game::StripSelected $::glistBase($w) $sel_literal comments]
      $w.game_menu.strip add command -label [tr EditStripCommentsNotAnnos] \
        -command [list ::game::StripSelected $::glistBase($w) $sel_literal commentsnonag]
      $w.game_menu.strip add command -label [tr EditStripVars] \
        -command [list ::game::StripSelected $::glistBase($w) $sel_literal variations]
      $w.game_menu.strip add command -label [tr EditStripAll] \
        -command [list ::game::StripSelected $::glistBase($w) $sel_literal all]
      set stripLabel [tr EditStrip]
      if {[llength $sel] > 1} { set stripLabel "$stripLabel ([llength $sel])" }
      $w.game_menu add cascade -label $stripLabel -menu $w.game_menu.strip

      set is_del 1
      foreach s $sel {
        lassign [split $s "_"] i p
        if {$i ne ""} {
          if {[catch {sc_base gameflag $::glistBase($w) $i get del} flag] || !$flag} {
            set is_del 0; break
          }
        }
      }
      set label_base [expr {$is_del ? $::tr(UndeleteGame) : $::tr(DeleteGame) }]
      if {[llength $sel] > 1} { set label_base "$label_base ([llength $sel])" }
      # Embed the literal selection list into the command so it operates on ALL pages
      $w.game_menu add command -label $label_base \
        -command [list apply {{w sel_list} {
            foreach s $sel_list {
              lassign [split $s "_"] i p
              if {$i ne ""} { glist.delflag_ $w $i }
            }
            $w selection set {}
            set ::glistMultiSel($w) {}
          }} $w $sel_literal]

      $w.game_menu add separator
      menu $w.game_menu.filter
      $w.game_menu.filter add separator
      $w.game_menu.filter add command -label [tr SearchReset] \
        -command [list glist.filterReset_ $w]
      $w.game_menu.filter add command -label [tr SearchNegate] \
        -command [list glist.filterNegate_ $w]
      $w.game_menu.filter add separator
      if {[llength $sel] == 1} {
        $w.game_menu.filter add command -label $::tr(GlistRemoveGameAndAboveFromFilter) \
          -command "glist.removeFromFilter_ $w $idx -"
        $w.game_menu.filter add command -label $::tr(GlistRemoveThisGameFromFilter) \
          -command "glist.removeFromFilter_ $w $idx"
        $w.game_menu.filter add command -label $::tr(GlistRemoveGameAndBelowFromFilter) \
          -command "glist.removeFromFilter_ $w $idx +"
      } else {
        $w.game_menu.filter add command -label [tr GlistRemoveSelectedFromFilter] \
          -command [list apply {{w sel_list} {
              foreach s $sel_list {
                lassign [split $s "_"] i p
                if {$i ne ""} { sc_filter remove $::glistBase($w) $::glistFilter($w) $i }
              }
              lassign [sc_filter components $::glistBase($w) $::glistFilter($w)] f
              ::notify::filter $::glistBase($w) $f
            }} $w $sel_literal]
      }
      $w.game_menu.filter add separator
      $w.game_menu.filter add command -label $::tr(GlistDeleteAllGames) \
        -command "sc_base gameflag $::glistBase($w) $::glistFilter($w) set del; ::notify::DatabaseModified $::glistBase($w)"
      $w.game_menu.filter add command -label $::tr(GlistUndeleteAllGames) \
        -command "sc_base gameflag $::glistBase($w) $::glistFilter($w) unset del; ::notify::DatabaseModified $::glistBase($w)"
      $w.game_menu add cascade -label $::tr(Filter) -menu $w.game_menu.filter
      menu $w.game_menu.export
      $w.game_menu.export add command -label [tr ToolsExpFilter] \
        -command [list glist.filterExport_ $w]
      $w.game_menu.export add command -label [tr GlistExportSelected] \
        -command [list glist.exportSelected_ $w]
      $w.game_menu.export add separator
      $w.game_menu add cascade -label [tr CopyGames] -menu $w.game_menu.export

      foreach i [sc_base list] {
        if { [sc_base isReadOnly $i] } { continue }
        set fname [::file::BaseName $i]
        if {[llength $sel] == 1} {
          $w.game_menu.merge add command -label "$i $fname" \
            -command "::game::mergeInBase $::glistBase($w) $i $idx"
        }
        if { $i == $::glistBase($w) } { continue }
        $w.game_menu.copy add command -label "$i $fname" \
          -command [list apply {{w sel_list base_i} {
              foreach s $sel_list {
                lassign [split $s "_"] g_i p
                if {$g_i ne ""} { sc_base copygames $::glistBase($w) $g_i $base_i }
              }
              ::notify::DatabaseModified $base_i
            }} $w $sel_literal $i]
        $w.game_menu.export add command -label "$i $fname" \
          -command [list ::merged::CopyGamesFrom $::glistBase($w) $i]
      }

      $w.game_menu add separator
      $w.game_menu add checkbutton -variable ::glist_FindBar($layout) \
                   -label $::tr(FindBar) -command "glist.showfindbar_ $w $layout"
      if {$::glistBase($w) == [sc_base current] && [sc_game number] != 0} {
        $w.game_menu add command -label $::tr(FindCurrentGame) -command "glist.findcurrentgame_ $w [sc_game number]"
      } else {
        $w.game_menu add command -label $::tr(FindCurrentGame) -state disabled
      }

      tk_popup $w.game_menu $abs_x $abs_y
    }
  } else {
    set col [$w identify column $x $y]
    set col_idx [lsearch -exact $::glist_Headers [$w column $col -id] ]
    $w.header_menu delete 0 end

    #CHANGE ALIGNMENT
    set cur_a [lindex $::glist_ColAnchor($layout) $col_idx]
    if {$cur_a != "w"} {
      $w.header_menu add command -label $::tr(GlistAlignL) \
                     -command "$w column $col -anchor w; lset ::glist_ColAnchor($layout) $col_idx w"
    }
    if {$cur_a != "e"} {
      $w.header_menu add command -label $::tr(GlistAlignR) \
                     -command "$w column $col -anchor e; lset ::glist_ColAnchor($layout) $col_idx e"
    }
    if {$cur_a != "c"} {
      $w.header_menu add command -label $::tr(GlistAlignC) \
                     -command "$w column $col -anchor c; lset ::glist_ColAnchor($layout) $col_idx c"
    }

    #ADD/REMOVE COLUMN
    $w.header_menu add separator
    $w.header_menu.addcol delete 0 end
    set empty disabled
    set i 0
    foreach h $::glist_Headers {
      if {[lsearch -exact $::glist_ColOrder($layout) $i] == -1} {
        set empty normal
        $w.header_menu.addcol add command -label $::tr($h) -command "glist.insertcol_ $w $layout $i $col"
      }
      incr i
    }
    $w.header_menu add cascade -label $::tr(GlistAddField) -menu $w.header_menu.addcol -state $empty
    $w.header_menu add command -label $::tr(GlistDeleteField) -command "glist.removecol_ $w $layout $col"

    #RESET SORT
    $w.header_menu add separator
    $w.header_menu add command -label $::tr(ResetSort) -command "glist.sort_ $w 0 $layout 1"

    #LAYOUTS
    destroy $w.header_menu.layouts
    menu $w.header_menu.layouts
    $w.header_menu.layouts add command -label $::tr(Save) -command [list glist.layout_save $layout]
    $w.header_menu.layouts add separator
    $w.header_menu.layouts add command -label $::tr(Defaults) \
      -command [list glist.layout_apply [winfo parent $w] $layout DEFAULT]
    if {[info exists ::glist_Layouts]} {
      set idx 0
      foreach elem $::glist_Layouts {
        if {$elem in {RatingDate DateEvent Full}} {
          $w.header_menu.layouts add command -label $elem \
            -command [list glist.layout_apply [winfo parent $w] $layout $elem]
        } else {
          set sub [menu $w.header_menu.layouts.m$idx -tearoff 0]
          $sub add command -label $elem -state disabled -font font_Bold
          $sub add separator
          $sub add command -label [tr Apply] -command [list glist.layout_apply [winfo parent $w] $layout $elem]
          $sub add command -label [tr Rename] -command [list glist.layout_rename $elem]
          $sub add command -label [tr Delete] -command [list glist.layout_delete $elem]
          $w.header_menu.layouts add cascade -label $elem -menu $sub
          incr idx
        }
      }
    }
    $w.header_menu add cascade -label "Layouts" -menu $w.header_menu.layouts

    #BARS
    $w.header_menu add separator
    $w.header_menu add checkbutton -variable ::glist_FindBar($layout) \
                   -label $::tr(FindBar) -command "glist.showfindbar_ $w $layout"

    tk_popup $w.header_menu $abs_x $abs_y
  }
}

# Sorting
proc glist.sortInit_ {w {layout}} {
  set ::glistSortStr($w) ""
  set i 0
  foreach {c dir} $::glist_Sort($layout) {
    set arrow_idx [expr $i *2]
    if {$dir == "-"} { incr arrow_idx }
    $w heading $c -image ::glist_Arrows($arrow_idx)
    append ::glistSortStr($w) [lindex $::glist_SortShortcuts $c] $dir
    incr i
  }
}

proc glist.sortClickEvent_ {w x y event_state layout} {
  set col [$w identify column $x $y]
  set col_idx [lsearch -exact $::glist_Headers [$w column $col -id] ]
  if {"???" == [lindex $::glist_SortShortcuts $col_idx]} {
    # TODO: notify the user that the column cannot be used for sorting
    return
  }
  set clear 1
  lassign $::glist_Sort($layout) i1 s1 i2
  if {$::macOS} { set ctrl_mask 0x0c } { set ctrl_mask 0x04 }
  set control_click [expr {$event_state & $ctrl_mask}]
  if {$control_click || ($i1 eq $col_idx && $i2 eq "")} {
    set clear 0
  }
  glist.sort_ $w $col_idx $layout $clear
}

proc glist.sort_ {{w} {col_idx} {layout} {clear 0}} {
  if {[lindex $::glist_Sort($layout) 0] == 0 && $col_idx != 0} { set clear 1; }
  if {$clear} {
    foreach {c dir} $::glist_Sort($layout) { $w heading $c -image "" }
    set ::glist_Sort($layout) {}
  }

  set exists [lsearch -exact $::glist_Sort($layout) $col_idx ]
  if {$exists == -1} {
    set order [lindex $::glist_DefaultOrder $col_idx]
    lappend ::glist_Sort($layout) $col_idx $order
  } else {
    incr exists
    if {[lindex $::glist_Sort($layout) $exists ] == "+"} {
      lset ::glist_Sort($layout) $exists {-}
    } else {
      lset ::glist_Sort($layout) $exists {+}
    }
  }
  busyCursor $w
  update idletasks
  glist.sortInit_ $w $layout
  glist.update_ $w $::glistBase($w)
  glist.sortStore_ $w $layout
  unbusyCursor $w
}

proc glist.sortStore_ {w layout} {
  set file [sc_base filename $::glistBase($w)]
  if {[info exists ::recentSort]} {
    set idx [lsearch -exact $::recentSort $file]
    if {$idx != -1} {
      set ::recentSort [lreplace $::recentSort $idx [expr $idx +1] ]
    }
    while {[llength $::recentSort] > 20} {
      set ::recentSort [lreplace $::recentSort 0 1]
    }
  }
  lappend ::recentSort $file $::glist_Sort($layout)
}

# Scrollbar
## Mouse wheel speed for the game list.
##
## bindMouseWheel (misc.tcl) turns one wheel notch into a single row, and every
## notch makes "glist.loadvalues_" re-query the visible window through
## "sc_base gameslist" - so one row per notch reads as a stuck list on a large
## database. glist.ybar_ already understands "scroll N units"; only the binding
## has to change, and only for game-list widgets: the board uses the same
## binding for its move Back/Forward and keeps it.

options.store ::glistWheelRows 3

namespace eval ::glist {
    variable wheelAcc
    array set wheelAcc {}
}

# Rows moved per notch: the Options value, clamped to something sane.
proc glist.wheelRows {} {
    set n 3
    catch { set n $::glistWheelRows }
    if {![string is integer -strict $n] || $n < 1} { set n 1 }
    if {$n > 10} { set n 10 }
    return $n
}

# dir: -1 = towards the top, +1 = towards the bottom
proc glist.wheelScroll {w dir} {
    catch { glist.ybar_ $w scroll [expr {$dir * [glist.wheelRows]}] units }
}

# win32 reports %D as +/-120 per notch, or a multiple when the wheel is spun
# fast. Precision touchpads send fractions of a notch, which the core binding
# truncates to zero and drops - hence the per-widget accumulator.
proc glist.wheel {w delta} {
    if {![info exists ::glist::wheelAcc($w)]} { set ::glist::wheelAcc($w) 0 }
    set ::glist::wheelAcc($w) [expr {$::glist::wheelAcc($w) + $delta}]
    set notch [expr {int($::glist::wheelAcc($w) / 120.0)}]
    if {$notch == 0} { return }
    set ::glist::wheelAcc($w) [expr {$::glist::wheelAcc($w) - $notch * 120}]
    glist.wheelScroll $w [expr {-$notch}]
}

# aqua delivers a small direction value, not a 120-unit delta.
proc glist.wheelDir {w delta} {
    glist.wheelScroll $w [expr {-$delta}]
}

# Tk 8.7+/9 reports high-resolution touchpads as <TouchpadScroll>, with dx in the
# high 16 bits of %D and dy in the low 16 (TIP 684). Tk 8.6, which the Windows
# build links, never sends it - there a touchpad arrives as <MouseWheel> with a
# fractional %D, which glist.wheel already accumulates. Without this binding a
# touchpad does nothing at all on a Tk 9 build.
proc glist.tkPrecise {} {
    if {[catch {package require Tk} v]} { return 0 }
    # vcompare, not vsatisfies: a bare "8.7" requirement bounds the major, so
    # "vsatisfies 9.0 8.7" is 0 and the binding would never register on Tk 9.
    if {[catch {package vcompare $v 8.7} cmp]} { return 0 }
    return [expr {$cmp >= 0}]
}

# Precise deltas per row. Windows reports them on the same 120-scale as the
# wheel, macOS in points; 20 is a deliberate compromise and is the one number to
# change if a swipe feels too slow or too fast on a real device.
set ::glist::precisePerRow 20

proc glist.precise {w packed} {
    set dy [expr {$packed & 0xFFFF}]
    if {$dy >= 0x8000} { set dy [expr {$dy - 0x10000}] }
    if {$dy == 0} { return }
    if {![info exists ::glist::wheelAcc($w)]} { set ::glist::wheelAcc($w) 0 }
    set ::glist::wheelAcc($w) [expr {$::glist::wheelAcc($w) + $dy}]
    # Truncate towards zero on both sides: Tcl's integer division floors, so a
    # negative accumulator of half a row would scroll while a positive one of the
    # same size would not.
    set acc $::glist::wheelAcc($w)
    set rows [expr {$acc > 0
        ? int($acc / $::glist::precisePerRow)
        : -int(-$acc / $::glist::precisePerRow)}]
    if {$rows == 0} { return }
    set ::glist::wheelAcc($w) [expr {$::glist::wheelAcc($w) - $rows * $::glist::precisePerRow}]
    glist.wheelScroll $w [expr {-$rows}]
}

proc glist.bindWheel {bindtag} {
    # "break" matters: ttk::treeview has its own <TouchpadScroll> class binding on
    # Tk 9, and without it the list would scroll twice.
    if {[glist.tkPrecise]} {
        catch { bind $bindtag <TouchpadScroll> {glist.precise %W %D ; break} }
    }
    switch -- [tk windowingsystem] {
        x11 {
            bind $bindtag <Button-4> {glist.wheelScroll %W -1 ; break}
            bind $bindtag <Button-5> {glist.wheelScroll %W +1 ; break}
            bind $bindtag <MouseWheel> {glist.wheel %W %D ; break}
        }
        aqua {
            bind $bindtag <MouseWheel> {glist.wheelDir %W %D ; break}
        }
        default {
            bind $bindtag <MouseWheel> {glist.wheel %W %D ; break}
        }
    }
}

proc glist.ybar_ {w cmd {n 0} {units ""}} {
  if { $cmd == "-1" || $cmd == "+1" } {
    #MouseWheel
    set n $cmd
    set units "units"
    set cmd scroll
  }
  if { $cmd == "scroll" || $cmd == "moveto"} {
    if {$cmd == "moveto"} {
      set ::glistFirst($w) [expr { int(ceil($n * $::glistTotal($w))) }]
    } else {
      if {$units == "pages"} {
        set ::glistFirst($w) [expr { $::glistFirst($w) + $n * $::glistVisibleLn($w) }]
      } else {
        set ::glistFirst($w) [expr { $::glistFirst($w) + $n }]
      }
    }

    set d [expr { $::glistTotal($w) - $::glistVisibleLn($w) }]
    if {$::glistFirst($w) > $d } { set ::glistFirst($w) $d }
    if { $::glistFirst($w) < 0 } { set ::glistFirst($w) 0 }

    after cancel glist.loadvalues_ $w
    after idle glist.loadvalues_ $w
  }
}

proc glist.yscroll_ {w first last} {
  # TODO: find a better way to prevent yview from moving the view off 0.0
  if {$first != 0} { return [$w yview moveto 0.0] }

  if {$last == 0} { return }

  if {$first == 0 && $last == 1} {
    if {$::glistFirst($w) + $::glistLoaded($w) < $::glistTotal($w)} {
      # Load more games
      set ::glistVisibleLn($w) \
          [expr { 2 * max($::glistLoaded($w), $::glistVisibleLn($w), 50) }]
      after cancel "glist.loadvalues_ $w"
      after idle "glist.loadvalues_ $w"
      return
    }
    if {$::glistFirst($w) == 0} {
      set ::glistVisibleLn($w) $::glistLoaded($w)
      return [{*}$::glistYScroll($w) $first $last]
    }
  }
  if {$::glistTotal($w) != 0} {
    set ::glistVisibleLn($w) [expr { int($::glistLoaded($w) * $last) }]
    set tot [expr { double($::glistTotal($w)) }]
    set first [expr { $::glistFirst($w) / $tot }]
    set last [expr { ($::glistFirst($w) + $::glistVisibleLn($w) ) / $tot }]
  }
  {*}$::glistYScroll($w) $first $last
}

#Drag and drop and changes in column's layout
proc glist.insertcol_ {{w} {layout} {col} {after}} {
  set b [expr [string trimleft $after {#}]]
  set ::glist_ColOrder($layout) [linsert $::glist_ColOrder($layout) $b $col]
  $w configure -displaycolumns $::glist_ColOrder($layout)
}

proc glist.removecol_ {{w} {layout} {col}} {
  set d [expr [string trimleft $col {#}] -1]
  set ::glist_ColOrder($layout) [lreplace $::glist_ColOrder($layout) $d $d]
  $w configure -displaycolumns $::glist_ColOrder($layout)
}

proc glist.release_ {{w} {x} {y} {event_state} {layout}} {
  if {$::ttk::treeview::State(pressMode) eq "resize"} {
    set col_id [$w column $::ttk::treeview::State(resizeColumn) -id]
    set i [lsearch -exact $::glist_Headers $col_id]
    if {$i != -1} {
      lset ::glist_ColWidth($layout) $i [$w column $::ttk::treeview::State(resizeColumn) -width]
    }
  } elseif {[$w identify region $x $y] eq "heading"} {
    set from $::ttk::treeview::State(activeHeading)
    if {$from ne ""} {
      set to [$w identify column $x $y]
      if {$from != $to} {
        set from [expr {[string range $from 1 end] -1}]
        set to [expr {[string range $to 1 end] -1}]
        set val [lindex $::glist_ColOrder($layout) $from]
        set ::glist_ColOrder($layout) [lreplace $::glist_ColOrder($layout) $from $from]
        set ::glist_ColOrder($layout) [linsert $::glist_ColOrder($layout) $to $val]
        $w configure -displaycolumns $::glist_ColOrder($layout)
      } else {
        glist.sortClickEvent_ $w $x $y $event_state $layout
      }
    }
  }
  ttk::treeview::Release $w $x $y
  # Merge the current-page selection into the cross-page persistent store.
  # Strategy: only keep off-screen items if Ctrl or Shift is being held.
  # A plain click should reset the entire selection, including off-screen items.
  if {[info exists ::glistMultiSel($w)]} {
    set isShift [expr {$event_state & 1}]
    set isCtrl [expr {$event_state & 4}]

    if {!$isShift && !$isCtrl} {
      # Plain click: reset the store to only the current selection.
      set ::glistMultiSel($w) [$w selection]
    } else {
      # Ctrl or Shift click: maintain off-screen selections.
      set off_screen {}
      foreach item $::glistMultiSel($w) {
        if {![$w exists $item]} {
          lappend off_screen $item
        }
      }
      # glist.loadvalues_ implicitly adds the currently loaded game to the
      # tree selection (e.g. after pressing Return).  Without filtering,
      # a subsequent Ctrl/Shift click would silently include that loaded
      # game in the persistent multi-selection, so the context menu would
      # operate on one more game than the user actually clicked.  Drop the
      # loaded game from both the tree selection and the persistent store
      # unless the user explicitly clicked on it now or had it selected
      # before this click.
      if {$::glistBase($w) == [sc_base current]} {
        set current_game [sc_game number]
        set clicked_item [$w identify item $x $y]
        set to_drop {}
        foreach item [$w selection] {
          lassign [split $item "_"] n ply
          if {$n == $current_game && $item ne $clicked_item && \
              [lsearch -exact $::glistMultiSel($w) $item] == -1} {
            lappend to_drop $item
          }
        }
        if {[llength $to_drop] > 0} {
          $w selection remove $to_drop
        }
      }
      set ::glistMultiSel($w) [concat $off_screen [$w selection]]
    }
  }
}

image create bitmap ::glist_Arrows(0) -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x00, 0x03, 0x00, 0x02, 0x00, 0x02, 0x00, 0x02, 0x10, 0x02,
       0x38, 0x07, 0x7c, 0x00, 0xfe, 0x00, 0x00, 0x00 };
}
image create bitmap ::glist_Arrows(1) -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x00, 0x03, 0x00, 0x02, 0x00, 0x02, 0x00, 0x02, 0xfe, 0x02,
       0x7c, 0x07, 0x38, 0x00, 0x10, 0x00, 0x00, 0x00 };
}
image create bitmap ::glist_Arrows(2) -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x80, 0x03, 0x00, 0x04, 0x00, 0x04, 0x00, 0x02, 0x08, 0x01,
       0x9c, 0x07, 0x3e, 0x00, 0x7f, 0x00, 0x00, 0x00 };
}
image create bitmap ::glist_Arrows(3) -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x80, 0x03, 0x00, 0x04, 0x00, 0x04, 0x00, 0x02, 0x7f, 0x01,
       0xbe, 0x07, 0x1c, 0x00, 0x08, 0x00, 0x00, 0x00 };
}
image create bitmap ::glist_Arrows(4) -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x80, 0x03, 0x00, 0x04, 0x00, 0x04, 0x00, 0x03, 0x08, 0x04,
       0x9c, 0x07, 0x3e, 0x00, 0x7f, 0x00, 0x00, 0x00 };
}
image create bitmap ::glist_Arrows(5) -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x80, 0x03, 0x00, 0x04, 0x00, 0x04, 0x00, 0x03, 0x7f, 0x04,
       0xbe, 0x03, 0x1c, 0x00, 0x08, 0x00, 0x00, 0x00 };
}
image create bitmap ::glist_Arrows(6) -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x00, 0x02, 0x00, 0x03, 0x00, 0x03, 0x80, 0x02, 0x88, 0x07,
       0x1c, 0x02, 0x3e, 0x00, 0x7f, 0x00, 0x00, 0x00 };
}
image create bitmap ::glist_Arrows(7) -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x00, 0x02, 0x00, 0x03, 0x00, 0x03, 0x80, 0x02, 0xff, 0x07,
       0x3e, 0x02, 0x1c, 0x00, 0x08, 0x00, 0x00, 0x00 };
}
image create bitmap ::glist_Arrows(8) -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x80, 0x07, 0x80, 0x00, 0x80, 0x03, 0x00, 0x04, 0x08, 0x04,
       0x9c, 0x03, 0x3e, 0x00, 0x7f, 0x00, 0x00, 0x00 };
}
image create bitmap ::glist_Arrows(9) -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x80, 0x07, 0x80, 0x00, 0x80, 0x03, 0x00, 0x04, 0x7f, 0x04,
       0xbe, 0x03, 0x1c, 0x00, 0x08, 0x00, 0x00, 0x00 };
}
image create bitmap ::glist_Arrows(10) -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x00, 0x07, 0x80, 0x00, 0x80, 0x00, 0x80, 0x03, 0x88, 0x04,
       0x1c, 0x07, 0x3e, 0x00, 0x7f, 0x00, 0x00, 0x00 };
}
image create bitmap ::glist_Arrows(11) -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x00, 0x07, 0x80, 0x01, 0x80, 0x00, 0x80, 0x07, 0xff, 0x04,
       0x3e, 0x03, 0x1c, 0x00, 0x08, 0x00, 0x00, 0x00 };
}
image create bitmap ::glist_Arrows(12) -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x80, 0x07, 0x00, 0x04, 0x00, 0x02, 0x00, 0x02, 0x08, 0x02,
       0x1c, 0x01, 0x3e, 0x00, 0x7f, 0x00, 0x00, 0x00 };
}
image create bitmap ::glist_Arrows(13) -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x80, 0x07, 0x00, 0x04, 0x00, 0x02, 0x00, 0x02, 0x7f, 0x02,
       0x3e, 0x01, 0x1c, 0x00, 0x08, 0x00, 0x00, 0x00 };
}
image create bitmap ::glist_Arrows(14) -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x00, 0x03, 0x80, 0x04, 0x80, 0x04, 0x00, 0x03, 0x88, 0x04,
       0x9c, 0x07, 0x3e, 0x00, 0x7f, 0x00, 0x00, 0x00 };
}
image create bitmap ::glist_Arrows(15) -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x00, 0x03, 0x80, 0x04, 0x80, 0x04, 0x00, 0x03, 0xff, 0x04,
       0xbe, 0x07, 0x1c, 0x00, 0x08, 0x00, 0x00, 0x00 };
}
image create bitmap ::glist_Arrows(16) -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x00, 0x03, 0x80, 0x04, 0x80, 0x07, 0x00, 0x04, 0x08, 0x06,
       0x9c, 0x03, 0x3e, 0x00, 0x7f, 0x00, 0x00, 0x00 };
}
image create bitmap ::glist_Arrows(17) -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x00, 0x03, 0x80, 0x04, 0x80, 0x07, 0x00, 0x04, 0x7f, 0x06,
       0xbe, 0x03, 0x1c, 0x00, 0x08, 0x00, 0x00, 0x00 };
}

##########################################################################
