###
### windows/merged.tcl: the Game List over one or more databases.
###
### The window owns a source list (base + filter per database) and takes every
### row's database from the row itself, so no action can be applied to the wrong
### base by falling back to "the current database". Paging, ordering and the
### cursor live in ::mergedlist; this file is the list, the headings and the
### actions.
###
### A view is what the window shows, and there is one per set: the set's id is
### the view's identity, its sources are the set's own {base filter} pairs, and
### it lives and dies with the set. The key "default" is the list the menu opens
### over the databases the last selection names; it is not the result of a
### search, so it has no set - but it is still a view, with its own window.
###

namespace eval ::merged {
    # key -> window path. The key is a set id, "default", or "tree:<path>".
    variable views [dict create]
    # The default view, and the window the menu entry opens.
    variable win .mergedWin
    # Row ids are "<base>:<gamenum>_<ply>".
    #
    # Columns are the fields sc_base gameslist returns in ginfo (the legacy
    # game-list columns) plus the Database column this window adds at the end:
    # index -> {tag headingKey sortShortcut defaultDirection}. "x" is the merge's
    # own criterion for the Database column: it orders by the name each row's
    # database is displayed under (::mergedlist::Compare).
    variable fields {
        0  {num         GlistNumber     N  +}
        1  {result      GlistResult     r  +}
        2  {moves       GlistLength     m  -}
        3  {white       GlistWhite      w  +}
        4  {welo        GlistWElo       W  -}
        5  {black       GlistBlack      b  +}
        6  {belo        GlistBElo       B  -}
        7  {date        GlistDate       d  -}
        8  {event       GlistEvent      e  +}
        9  {round       GlistRound      n  +}
        10 {site        GlistSite       s  +}
        11 {annos       GlistAnnos      A  -}
        12 {comments    GlistComments   C  -}
        13 {variations  GlistVars       V  -}
        14 {deleted     GlistDeleted    D  -}
        15 {flags       GlistFlags      "" -}
        16 {eco         GlistECO        o  +}
        17 {endmaterial GlistEndMaterial "" -}
        18 {start       GlistStart      "" -}
        19 {edate       GlistEDate      E  -}
        20 {year        GlistYear       y  -}
        21 {avgelo      GlistAverageElo R  -}
        22 {rating      GlistRating     i  -}
        23 {movetype    GlistMoveField  "" +}
        24 {db          Database        x  -}
    }
    # The order the treeview's own -columns list uses: every field, fixed.
    variable allTags {}
    for {set _i 0} {$_i <= 24} {incr _i} {
        lappend allTags [lindex [dict get $fields $_i] 0]
    }
    variable tagIndex [dict create]
    for {set _i 0} {$_i <= 24} {incr _i} {
        dict set tagIndex [lindex [dict get $fields $_i] 0] $_i
    }
    # The defaults a fresh per-window layout starts from: the legacy game
    # list's own first layout, with the Database column in front. defaultSort
    # is this list's built-in order: Reset sort and the Defaults layout return
    # to it, and File > Open compares the layout's order against it.
    variable defaultOrder {24 7 3 4 5 6 1 2 23 8 10 9 16 17 22 21 18 11 12 13 14 15 0}
    variable defaultWidths {50 50 39 120 40 120 40 70 200 30 200 30 20 20 20 20 35 119 30 78 40 40 50 155 100}
    variable defaultAnchors {e c c w c w c w w e w c c c c c c c c c c c c w w}
    variable defaultSort {7 -}
    # How many games a page holds: rows that fit the list (auto), the whole
    # result (all), or a number the reader chose (custom). The mode is an
    # application option, so every view and every start uses the same one.
    variable pagerMode auto
    variable pagerCustom 100
}

::options.store ::merged::pagerMode auto
::options.store ::merged::pagerCustom 100
# Game-list layouts. RatingDate, DateEvent and Full are the legacy presets;
# any other name is a reader's saved layout. Per-window layouts are "ly$win".
::options.store ::merged_Layouts {RatingDate DateEvent Full}
::options.store ::merged_ColOrder(RatingDate) \
    {24 7 1 2 3 4 5 6 23 22 8 9 10 11 12 13 14 15 16 0}
::options.store ::merged_ColWidth(RatingDate) \
    {50 50 50 120 40 120 40 80 200 30 200 30 20 20 20 20 35 50 30 100 40 40 50 140 100}
::options.store ::merged_ColAnchor(RatingDate) \
    {e c c w c w c w w e w c c c c c c c c c c c c w w}
::options.store ::merged_Sort(RatingDate) {22 - 7 -}
::options.store ::merged_FindBar(RatingDate) 0
::options.store ::merged_ColOrder(DateEvent) {24 7 3 4 5 6 1 23 8 9 10 0}
::options.store ::merged_ColWidth(DateEvent) \
    {50 50 50 120 40 120 40 80 145 30 112 30 20 20 20 20 35 50 30 100 40 40 50 153 100}
::options.store ::merged_ColAnchor(DateEvent) \
    {e c c w c w c w w e w c c c c c c c c c c c c w w}
::options.store ::merged_Sort(DateEvent) {7 - 8 - 9 -}
::options.store ::merged_FindBar(DateEvent) 0
::options.store ::merged_ColOrder(Full) \
    {24 20 7 3 4 5 6 1 2 23 8 19 10 9 16 17 22 21 18 11 12 13 14 15 0}
::options.store ::merged_ColWidth(Full) \
    {50 50 39 120 40 120 40 70 200 30 200 30 20 20 20 20 35 119 30 78 40 40 50 155 100}
::options.store ::merged_ColAnchor(Full) \
    {e c c w c w c w w e w c c c c c c c c c c c c w w}
::options.store ::merged_Sort(Full) {0 +}
::options.store ::merged_FindBar(Full) 0
# Store the reader's saved layouts too.
::options.store ::merged_ColOrder
::options.store ::merged_ColWidth
::options.store ::merged_ColAnchor
::options.store ::merged_Sort
::options.store ::merged_FindBar

# ::merged::Retarget w setId
#   Points an open view at the set that refines the one it shows. The window, its
#   geometry and its sort order stay; the sources, the title and the rows come
#   from the new set.
proc ::merged::Retarget {w setId} {
    variable views
    set old [::merged::KeyOf $w]
    if {$old eq ""} { return "" }
    if {$old eq $setId} { return $w }
    dict unset views $old
    dict set views $setId $w
    # The window's old name belonged to the view it was showing, not to the new
    # one; only a caller that names the new view (the tree find-games list) sets
    # a title again.
    unset -nocomplain ::merged::title($w)
    # A new result is where the column widths are measured from scratch.
    unset -nocomplain ::merged::over($w)
    ::merged::Sync $w 1
    ::win::makeVisible $w
    return $w
}

# ::merged::ChainView setId
#   The window that holds another set of the same view, or "" when the set stands
#   alone. It answers with a window, not with a set: it is passed straight to
#   ::merged::Retarget, which takes the window and the set it should show.
#   A view's number belongs to the view and is carried down the chain it refines,
#   so two sets of one chain answer to the same number; the set the view is
#   mapped for is the first of them that has a window.
proc ::merged::ChainView {setId} {
    variable views
    set no [::searchsets::Number $setId]
    if {$no eq ""} { return "" }
    foreach key [dict keys $views] {
        if {$key eq "default" || $key eq $setId} { continue }
        if {[::searchsets::Get $key] eq ""} { continue }
        if {[::searchsets::Number $key] ne $no} { continue }
        set w [::merged::WinFor $key]
        if {$w ne ""} { return $w }
    }
    return ""
}

# ::merged::NoOf key
#   The number of the view showing a set, or "" when none is. A view's number is
#   its own: a refine keeps it, and a new-filter search that forks the chain
#   takes the next free one, so the name a reader learned stays on the window.
proc ::merged::NoOf {key} {
    set w [::merged::WinFor $key]
    if {$w eq ""} { return "" }
    if {![info exists ::merged::no($w)]} { return "" }
    return $::merged::no($w)
}

# ::merged::FreeNo key
#   The number a new view takes: the lowest one no open view answers to. Views
#   are counted as views, not as searches - a refine adds a step to a view
#   without making another one, and a search that does make one opens View 2, not
#   View 3 - so a reader counting windows never meets a gap.
proc ::merged::FreeNo {key} {
    variable views
    set used {}
    # Every number a live set already answers to, and every one an open window
    # shows: a number is never given twice while its view is still around.
    if {[llength [info commands ::searchsets::Carried]]} {
        foreach id [::searchsets::List] {
            set n [::searchsets::Carried $id]
            if {$n ne ""} { lappend used $n }
        }
    }
    foreach k [dict keys $views] {
        set w [dict get $views $k]
        if {![winfo exists $w]} { continue }
        if {[info exists ::merged::no($w)]} { lappend used $::merged::no($w) }
    }
    set n 1
    while {[lsearch -exact $used $n] >= 0 || [winfo exists .mergedWin$n]} { incr n }
    return $n
}

# ::merged::PathFor key
#   The widget path a view uses. The default view keeps the name the menu and
#   the tests know; a set's window carries the set's number, so it is the same
#   path every time that set is presented.
proc ::merged::PathFor {key} {
    variable win
    if {$key eq "default"} { return $win }
    return ".mergedWin[::searchsets::Number $key]"
}

# ::merged::WinFor key
#   The window of a view, or "" when it has none open.
proc ::merged::WinFor {key} {
    variable views
    if {![dict exists $views $key]} { return "" }
    set w [dict get $views $key]
    if {![winfo exists $w]} {
        dict unset views $key
        return ""
    }
    return $w
}

# ::merged::KeyOf w
#   The view a window shows: a set id, "default", or "" when the window is not
#   a view (any more).
proc ::merged::KeyOf {w} {
    variable views
    foreach {key path} $views {
        if {$path eq $w} { return $key }
    }
    return ""
}

# ::merged::SetOf w
#   The set a view shows, or "" for the default view.
proc ::merged::SetOf {w} {
    set key [::merged::KeyOf $w]
    if {$key eq "default" || $key eq "" || [string match "tree:*" $key]} { return "" }
    return $key
}

# ::merged::Open
#   The Window > Game List entry (Ctrl+L): the list on the database the board
#   is on (::curr_db / sc_base current). An open Game List is retargeted to that
#   database; a multi-database view comes from a search result or the database
#   selector. With no database open (the command-line harnesses) the last
#   database selection is used instead.
proc ::merged::Open {} {
    set base ""
    catch { set base [sc_base current] }
    if {$base ne "" && [sc_base inUse $base]} {
        ::merged::OpenBase $base
        return
    }
    set w [::merged::WinFor default]
    if {$w ne ""} {
        ::win::makeVisible $w
        return
    }
    set selection [::dbselect::LastOrDefault]
    set paths [expr {[dict exists $selection paths] ? [dict get $selection paths] : {}}]
    if {![llength $paths]} {
        tk_messageBox -parent . -icon info -title scidCommunity \
            -message [::tr DBSelectNone]
        return
    }
    # Resolve answers a dict, not a list: lassign would take the keys.
    set resolved [::dbselect::Resolve $selection]
    set ids [dict get $resolved ids]
    ::search::reportOpenFailures_ . [dict get $resolved failed]
    if {[llength $ids]} { ::merged::OpenBases $ids }
}

# ::merged::OpenBase base
#   Opens the Game List on one database, or retargets the open default view to
#   it. This is the one way an opener names its database: File > Open/New, the
#   switcher's per-database entry, downloads and the single-database openers all
#   come here, so the Game List is one window for the database it shows.
proc ::merged::OpenBase {base} {
    if {$base eq "" || ![sc_base inUse $base]} { return "" }
    set w [::merged::WinFor default]
    if {$w ne "" && [::merged::Bases $w] eq [list $base]} {
        ::win::makeVisible $w
        return $w
    }
    ::merged::OpenBases [list $base]
    set w [::merged::WinFor default]
    if {$w ne ""} { ::win::makeVisible $w }
    return $w
}

# ::merged::OpenBases bases
#   Builds the default view - or rebuilds it over new databases - and shows the
#   first page. Its sources are each database's own filter, because there is no
#   set to hold filters of its own.
proc ::merged::OpenBases {bases} {
    set sources {}
    foreach base $bases {
        lappend sources [list $base dbfilter [sc_base numGames $base]]
    }
    set w [::merged::WinFor default]
    if {$w eq ""} { set w [::merged::Build default] }
    # The sort caches belong to the databases the list held, not to the ones it
    # is about to hold: released here, because the criteria may not change and
    # Recreate reads the new list by then.
    ::merged::ReleaseCaches $w
    set ::merged::sources($w) $sources
    set ::merged::names($w) [dict create]
    set ::merged::paths($w) [dict create]
    foreach src $sources {
        set b [lindex $src 0]
        catch { dict set ::merged::names($w) $b [::merged::NameOf $b] }
        catch { dict set ::merged::paths($w) $b [::dbselect::PathOf $b] }
    }
    ::merged::Retitle default
    ::merged::DrawStrip $w
    ::merged::Recreate $w
}

# ::merged::Present setId ?newView?
#   The one place a search's result reaches the list, whichever dialog ran it.
#   A set without a view gets one; a set that already has one is raised rather
#   than opened twice. With `newView` the result is a list of its own even when
#   it refines a set that has a view open: asking for a new filter is asking for
#   the old result to stay where it is and the new one to show beside it.
proc ::merged::Present {setId {newView 0}} {
    if {[::searchsets::Get $setId] eq ""} { return "" }
    set w ""
    if {!$newView} { set w [::merged::WinFor $setId] }
    if {$w eq "" && !$newView} {
        # A refinement belongs to the view that shows the set it refines. The
        # chain behind a view grows with every step; the view is what the reader
        # is looking at, so it stays and shows the new result rather than being
        # left behind while a second window opens beside it.
        set parent ""
        catch { set parent [dict get [::searchsets::Get $setId] parent] }
        if {$parent ne ""} {
            set pw [::merged::WinFor $parent]
            if {$pw ne ""} { set w [::merged::Retarget $pw $setId] }
        }
        if {$w eq ""} {
            # No window on the set it refines: the chain it belongs to is still
            # the chain of a view that is open, and its number says which. A
            # refine stays in the view it was made in even when the set the view
            # was showing is no longer the set the window is mapped for.
            set chainWin [::merged::ChainView $setId]
            if {$chainWin ne ""} { set w [::merged::Retarget $chainWin $setId] }
        }
    }
    if {$w eq ""} { set w [::merged::Build $setId] }
    if {$w eq ""} { return "" }
    # A new result is where the column widths are measured from scratch: a drag
    # override was the reader's answer to the previous result, not to this one.
    unset -nocomplain ::merged::over($w)
    ::merged::Sync $w 1
    ::win::makeVisible $w
    return $w
}

# ::merged::Alive win
#   Whether the view still means what it did. A set can go stale behind the
#   window's back - a database closed without the close hook having run - and its
#   filters then belong to no database: anything that would read them takes the
#   view down first instead of asking for games that are not there.
proc ::merged::Alive {win} {
    set id [::merged::SetOf $win]
    if {$id eq ""} { return 1 }
    if {[::searchsets::Get $id] ne ""} { return 1 }
    ::merged::Drop $win
    return 0
}

# ::merged::Sync w
#   Re-reads the view's sources from its set and redraws. A set that has gone -
#   its last database closed, or it was closed under the window - takes its view
#   with it.
proc ::merged::Sync {w {force 0}} {
    set id [::merged::SetOf $w]
    if {$id eq ""} { return }
    if {[::searchsets::Get $id] eq ""} {
        ::merged::Drop $w
        return
    }
    set sources {}
    foreach src [::searchsets::Sources $id] {
        lassign $src base filter
        set total 0
        catch { set total [sc_filter count $base $filter] }
        lappend sources [list $base $filter $total]
    }
    if {![llength $sources]} {
        ::merged::Drop $w
        return
    }
    # Nothing changed for this view - another window's search, or a notification
    # for another view: the reader keeps their page.
    set same [expr {!$force && [info exists ::merged::sources($w)]
                    && $::merged::sources($w) eq $sources}]
    set ::merged::sources($w) $sources
    # A chain that changed while the sources stood still still has to be drawn:
    # a walk stopped after the edit was stored leaves the new steps over the old
    # results, and the chips have to say so before a click is taken on them.
    catch {
        set chainNow [::searchsets::Stack $id]
        if {$same && (![info exists ::merged::chain($w)] ||
                      $::merged::chain($w) ne $chainNow)} { set same 0 }
        set ::merged::chain($w) $chainNow
    }
    set ::merged::names($w) [dict create]
    set ::merged::paths($w) [dict create]
    foreach src $sources {
        set b [lindex $src 0]
        catch { dict set ::merged::names($w) $b [::merged::NameOf $b] }
        catch { dict set ::merged::paths($w) $b [::dbselect::PathOf $b] }
    }
    ::merged::Retitle $id
    if {$same} { return }
    ::merged::DrawStrip $w
    ::merged::Recreate $w
}

# ::merged::SyncViews
#   What a set changing means to the views: the sources are re-read, and a set
#   that has gone lets its window go. Bound to <<NotifySearchSets>>.
proc ::merged::SyncViews {} {
    # Every window gets the notification and each has this bound: once per burst.
    if {[info exists ::merged::syncPending]} { return }
    set ::merged::syncPending [after idle ::merged::SyncViewsNow]
}

proc ::merged::SyncViewsNow {} {
    variable views
    unset -nocomplain ::merged::syncPending
    foreach key [dict keys $views] {
        if {$key eq "default"} { continue }
        set w [::merged::WinFor $key]
        if {$w eq ""} { continue }
        ::merged::Sync $w
    }
}

# ::merged::LastDocked_ w
#   Whether the default Game List window is the last Game List view open and is
#   docked. Closing it would take its pane out of the layout, and the next
#   database opened would land in another pane; it is kept on the clipbase
#   instead.
proc ::merged::LastDocked_ {w} {
    variable views
    foreach key [dict keys $views] {
        if {$key eq "default" || [string match "tree:*" $key]} { continue }
        if {[::merged::WinFor $key] ne ""} { return 0 }
    }
    if {[::merged::WinFor default] ne $w} { return 0 }
    return [expr {[lindex [::win::isDocked $w] 0] ne ""}]
}

# ::merged::PruneClosed win
#   Takes closed databases out of a view. Answers 1 when the view still shows
#   something and the caller may redraw it, 0 when it redrew it itself or
#   dropped the window. A tree's best-games list on a closed database goes with
#   it. The default Game List on nothing but the closed database closes, unless
#   it is the last docked list: then it shows the clipbase so its pane stays.
proc ::merged::PruneClosed {win} {
    set key [::merged::KeyOf $win]
    if {$key eq ""} { return 0 }
    if {[string match "tree:*" $key]} {
        foreach b [::merged::Bases $win] {
            if {[catch { sc_base inUse $b } ok] || !$ok} {
                ::merged::Drop $win
                return 0
            }
        }
        return 1
    }
    if {$key ne "default"} { return 1 }
    set keep {}
    set dropped 0
    foreach src [expr {[info exists ::merged::sources($win)] ? $::merged::sources($win) : {}}] {
        set b [lindex $src 0]
        if {[catch { sc_base inUse $b } ok] || !$ok} { set dropped 1; continue }
        lappend keep $src
    }
    if {!$dropped} { return 1 }
    if {![llength $keep]} {
        if {[::merged::LastDocked_ $win]} {
            set keep [list [list $::clipbase_db dbfilter [sc_base numGames $::clipbase_db]]]
        } else {
            ::merged::Drop $win
            return 0
        }
    }
    ::merged::ReleaseCaches $win
    set ::merged::sources($win) $keep
    set ::merged::names($win) [dict create]
    set ::merged::paths($win) [dict create]
    foreach src $keep {
        set b [lindex $src 0]
        catch { dict set ::merged::names($win) $b [::merged::NameOf $b] }
        catch { dict set ::merged::paths($win) $b [::dbselect::PathOf $b] }
    }
    ::merged::Retitle default
    ::merged::DrawStrip $win
    ::merged::Recreate $win
    return 0
}

# ::merged::Refresh ?follow?
#   Redraws every Game List view from its filters and titles it again: what a
#   change to the databases the list reads, or to the interface language, needs
#   without losing the page the reader is on. Views whose database closed are
#   pruned first. With follow 2 - a game loaded on the board - the board's game
#   is brought into view in the views that hold its database.
proc ::merged::Refresh {{follow 0}} {
    variable views
    variable fields
    foreach key [dict keys $views] {
        set w [::merged::WinFor $key]
        if {$w eq ""} { continue }
        if {![::merged::PruneClosed $w]} { continue }
        ::merged::Retitle $key
        if {[winfo exists $w.body.list]} {
            foreach idx [lsort -integer [dict keys $fields]] {
                lassign [dict get $fields $idx] tag heading sc dir
                catch { $w.body.list heading $tag -text [::tr $heading] }
            }
        }
        set grew 0
        set srcs {}
        foreach src [expr {[info exists ::merged::sources($w)] ? $::merged::sources($w) : {}}] {
            lassign $src base filter bound
            if {[catch { sc_filter count $base $filter } live] == 0 && $live != $bound} {
                lappend srcs [list $base $filter $live]
                set grew 1
            } else {
                lappend srcs $src
            }
        }
        if {$grew} {
            set ::merged::sources($w) $srcs
            catch { ::merged::Recreate $w }
        } else {
            catch { ::merged::Show $w redraw }
        }
    }
    if {$follow == 2} { ::merged::FollowGame }
}

# ::merged::GameChanged ?follow?
#   ::notify::GameChanged reaches the lists here. The rows may show the game the
#   reader just touched (a delete flag, an edited name), so each view redraws
#   its page; follow 2 also finds the board's game in the list.
proc ::merged::GameChanged {{follow 0}} {
    ::merged::Refresh $follow
}

# ::merged::FollowGame
#   Brings the board's game into view in every Game List view that holds the
#   game's database.
proc ::merged::FollowGame {} {
    variable views
    set base ""
    catch { set base [sc_base current] }
    set gnum 0
    catch { set gnum [sc_game number] }
    if {$base eq "" || $gnum == 0} { return }
    foreach key [dict keys $views] {
        set w [::merged::WinFor $key]
        if {$w eq ""} { continue }
        if {[string match "tree:*" $key]} { continue }
        if {[lsearch -exact [::merged::Bases $w] $base] < 0} { continue }
        ::merged::FindCurrentGame $w
    }
}

# ::merged::Retitle key
#   The window says what it lists: the Game List (the legacy name) on its
#   databases, a view by its number, or a tree's best-games list.
proc ::merged::Retitle {key} {
    set w [::merged::WinFor $key]
    if {$w eq ""} { return }
    # A view is titled by itself - "View 7" - because that is what a tab has room
    # for and what the picker and the target line show in full ("View 7 ·
    # megabase +3"). The default list and the tree's best-games list are lists
    # on databases, not search results, so they keep their names.
    # A caller that owns the window's name (the tree's find-games list) sets
    # its title here and keeps it across later retitles.
    if {[info exists ::merged::title($w)] && $::merged::title($w) ne ""} {
        ::setTitle $w $::merged::title($w)
    } elseif {$key eq "default"} {
        set bases [lmap src $::merged::sources($w) {lindex $src 0}]
        set name [::merged::BasesName $bases]
        set hint [::tr WindowsGList]
        if {$name ne ""} {
            ::setTitle $w "scidCommunity: $hint \u2014 $name"
        } else {
            ::setTitle $w "scidCommunity: $hint"
        }
    } elseif {[string match "tree:*" $key]} {
        set bases [lmap src $::merged::sources($w) {lindex $src 0}]
        set name [::merged::BasesName $bases]
        set hint [::tr TreeBestGames]
        if {$name ne ""} {
            ::setTitle $w "scidCommunity: $hint: $name"
        } else {
            ::setTitle $w "scidCommunity: $hint"
        }
    } else {
        # The window's own number, not the number the set would answer with: a
        # refine keeps the one it has.
        set n [::searchsets::Number $key]
        if {[info exists ::merged::no($w)]} { set n $::merged::no($w) }
        set name [format [::tr MergedViewTitle] $n]
        ::setTitle $w "scidCommunity: $name"
    }
    if {[winfo exists $w.strip.dbs]} {
        $w.strip.dbs configure -text \
            [format [::tr MergedDatabases] [llength $::merged::sources($w)]]
    }
}

# ::merged::BasesName bases
#   "megabase +3": the first database and how many more there are.
proc ::merged::BasesName {bases} {
    if {![llength $bases]} { return "" }
    set name ""
    catch { set name [::file::BaseName [lindex $bases 0]] }
    if {$name eq ""} { set name [format "%s %s" [::tr Database] [lindex $bases 0]] }
    set rest [expr {[llength $bases] - 1}]
    if {$rest > 0} { append name " +$rest" }
    return $name
}

# ::merged::StripFont w
#   The font the strip draws with: the program's regular one when it is there.
proc ::merged::StripFont {w} {
    # The text of the list below it: a strip that draws smaller than the games
    # it describes reads as a caption, not as a row of controls.
    set f ""
    catch { set f [ttk::style lookup Treeview -font] }
    if {$f ne "" && ![catch {font actual $f}]} { return $f }
    if {[info exists ::font_Regular]} { return $::font_Regular }
    return TkDefaultFont
}

# ::merged::StripSized name font delta
#   A font like `font` by `delta` points, made once and reused by every redraw.
proc ::merged::StripSized {name font delta} {
    # `font actual` on a name that does not exist does not raise: Tk reads it as a
    # font description and answers with a fallback, so asking it here never made the
    # font. The names it has are the answer.
    if {[lsearch -exact [font names] $name] < 0} {
        set size [expr {max(7, [font actual $font -size] + $delta)}]
        font create $name -family [font actual $font -family] -size $size
    }
    return $name
}

# ::merged::RemovedHere id games
#   The games of a removal step that this view takes out: the ones named in a
#   database the view holds. Counted with the same key EvalSeq matches on, so the
#   chip says what the view did rather than what the step names.
proc ::merged::RemovedHere {id games} {
    set keys {}
    foreach src [::searchsets::Sources $id] {
        lappend keys [::stack::DbKey [lindex $src 0]]
    }
    set out {}
    foreach game $games {
        if {[lsearch -exact $keys [lindex $game 0]] >= 0} { lappend out $game }
    }
    return $out
}

# ::merged::StripColors
#   The strip is drawn, not styled, so its colours come from the theme it is
#   drawn in: the frame's background for the line, the tree's for the chips, and
#   a shade between both for the edges. A theme that answers none of them gets
#   the plain widget colours.
proc ::merged::StripColors {} {
    set bg ""
    foreach cls {TFrame TLabel} {
        if {$bg ne ""} break
        catch { set bg [ttk::style lookup $cls -background] }
    }
    if {$bg eq ""} { catch { set bg [. cget -background] } }
    if {$bg eq ""} { set bg white }
    set fg ""
    foreach cls {TLabel Treeview TButton} {
        if {$fg ne ""} break
        catch { set fg [ttk::style lookup $cls -foreground] }
    }
    if {$fg eq ""} { set fg black }
    set chip ""
    catch { set chip [ttk::style lookup Treeview -background] }
    if {$chip eq "" || $chip eq $bg} {
        set chip [::merged::Shade $bg [expr {[::merged::IsDark $bg] ? 18 : -10}]]
    }
    set edge [::merged::Shade $chip [expr {[::merged::IsDark $chip] ? 30 : -35}]]
    set mute [::merged::Shade $fg [expr {[::merged::IsDark $bg] ? -60 : 70}]]
    set accent ""
    catch { set accent [ttk::style lookup Treeview -selectbackground] }
    if {$accent eq ""} { set accent $edge }
    return [list $bg $fg $chip $edge $mute $accent]
}

# ::merged::IsDark colour
proc ::merged::IsDark {colour} {
    if {![regexp {^\#(..)(..)(..)$} $colour -> r g b]} { return 0 }
    return [expr {0.299 * [expr {"0x$r"}] + 0.587 * [expr {"0x$g"}] \
        + 0.114 * [expr {"0x$b"}] < 128}]
}

# ::merged::Shade colour delta
#   `colour` moved `delta` steps toward white (positive) or black (negative).
proc ::merged::Shade {colour delta} {
    if {![regexp {^\#(..)(..)(..)$} $colour -> r g b]} { return $colour }
    set out "#"
    foreach part [list $r $g $b] {
        set v [expr {"0x$part" + $delta}]
        if {$v < 0} { set v 0 }
        if {$v > 255} { set v 255 }
        append out [format %02x $v]
    }
    return $out
}

# ::merged::StripRound cv x1 y1 x2 y2 r args
#   A rounded rectangle as one canvas item, so a chip is a single hit target.
#   A smoothed polygon is what a canvas has for this: its corners come out
#   round and it takes a fill and an outline like any other shape.
proc ::merged::StripRound {cv x1 y1 x2 y2 r args} {
    set pts {}
    foreach {x y} [list \
        [expr {$x1 + $r}] $y1 [expr {$x2 - $r}] $y1 \
        $x2 [expr {$y1 + $r}] \
        $x2 [expr {$y2 - $r}] \
        [expr {$x2 - $r}] $y2 [expr {$x1 + $r}] $y2 \
        $x1 [expr {$y2 - $r}] \
        $x1 [expr {$y1 + $r}]] {
        lappend pts $x $y
    }
    return [eval [list $cv create polygon] $pts \
        [list -smooth 1 -splinesteps 12 -width 1] $args]
}

# ::merged::ColorDistance a b
#   How far apart two colours are, 0 (the same) to 765. Used where two colours
#   have to be told apart rather than merely differ.
proc ::merged::ColorDistance {a b} {
    if {![regexp {^\#(..)(..)(..)$} $a -> ar ag ab]} { return 0 }
    if {![regexp {^\#(..)(..)(..)$} $b -> br bg bb]} { return 0 }
    return [expr {abs("0x$ar" - "0x$br") + abs("0x$ag" - "0x$bg") \
        + abs("0x$ab" - "0x$bb")}]
}

# ::merged::StripCounts id
#   How many games the set held after each step, summed over its databases. A
#   position whose filter cannot be read has no count, and its chip shows none.
proc ::merged::StripCounts {id} {
    set counts {}
    set total [::stack::Count [::searchsets::Chain $id]]
    for {set i 1} {$i <= $total} {incr i} {
        lappend counts [::merged::StepCount $id $i]
    }
    return $counts
}

# ::merged::StepCount id leaf
#   How many games the chain has found after step `leaf`, in every database the
#   view holds, or "" when that cannot be counted. Counting walks the level the
#   step left behind, so it is as cheap as reading a filter - but on a large
#   database it is not free, and the Edit stack dialog asks for one step at a
#   time for that reason.
proc ::merged::StepCount {id leaf} {
    set bases [::searchsets::Bases $id]
    set total [::stack::Count [::searchsets::Chain $id]]
    set sum 0
    foreach base $bases {
        set stored ""
        if {$leaf == $total} {
            # The set's own result: the number was read when the sources were
            # written, and again after an edit changed them.
            set stored [::searchsets::Count $id $base]
            if {$stored ne ""} { incr sum $stored; continue }
            set filter ""
            foreach src [::searchsets::Sources $id] {
                if {[lindex $src 0] == $base} { set filter [lindex $src 1] }
            }
        } else {
            # A step inside a bracket leaves its own filter, and the chain's
            # result up to that point is not that filter: the bracket has not been
            # joined with what came before it yet, so the chip says nothing.
            if {![::stack::LeafEndsElement [::searchsets::Chain $id] $leaf]} {
                return ""
            }
            set entry [lindex [::searchsets::Levels $id $base] $leaf]
            # Only this set's own level carries the number it found: a level
            # inherited from the set this one refined names a filter it reads
            # and does not own, and its third field is that filter.
            set stored ""
            switch -- [lindex $entry 0] {
                own { set stored [lindex $entry 2] }
                ref {
                    if {[llength $entry] > 3} { set stored [lindex $entry 3] }
                }
            }
            if {$stored ne ""} { incr sum $stored; continue }
            set filter [::stack::LevelFilter $base $entry]
        }
        if {$filter eq "" || [catch {sc_filter count $base $filter} n]} {
            return ""
        }
        incr sum $n
    }
    return $sum
}

# ::merged::StripTokens id
#   The strip as tokens, each {kind text leaf path count applied mark}:
#     step <text> <leaf> <path> <count> <applied> <mark>
#                                        a search or a removal, clickable, with
#                                        an x to drop it; `applied` is 0 for a
#                                        step the view has walked past, which is
#                                        drawn muted; `mark` says what stands at
#                                        its left - `inv` a step that is
#                                        inverted, `not` one that is not, and
#                                        `remove` a removal, which is never
#                                        inverted
#     op   <text> ""     <path> ""             the operator the step joins with
#     paren <text> ""    ""     ""             a bracket
#   The `leaf` field is the step's evaluation position, which a narrow window
#   counts when it hides some; the path is what an edit needs to name the node.
proc ::merged::StripTokens {id} {
    set stack [::searchsets::Stack $id]
    set counts [::merged::StripCounts $id]
    set ::merged::stripLeaf_($id) 0
    set reached [::stack::Count [::searchsets::Chain $id]]
    return [::merged::StripNodes $id $stack $counts {} $reached]
}

# ::merged::StripNodes id nodes counts ?prefix?
#   The tokens of one node list. Every step's operator is drawn before it, the
#   first included - it is applied, so it has to be visible. A bracket's is its
#   first member's, drawn before the bracket's own row.
proc ::merged::StripNodes {id nodes counts {prefix {}} {reached -1}} {
    set out {}
    set i 0
    foreach node $nodes {
        set path [concat $prefix [list $i]]
        if {[::stack::IsGroup $node]} {
            # The bracket's own operator, drawn unless the bracket is the first
            # member of another: then the outer bracket already carries it.
            if {$prefix eq "" || $i > 0} {
                lappend out [list op [string toupper [::stack::JoinOp $node]] "" $path ""]
            }
            lappend out [list paren "(" "" "" ""]
            lappend out {*}[::merged::StripNodes $id \
                [::stack::Members $node] $counts $path $reached]
            lappend out [list paren ")" "" "" ""]
        } else {
            # Every step shows the operator it is joined with - the chain's first
            # too, since the reader sets it there and it is applied. The first
            # member of a bracket is the exception: its operator IS the bracket's,
            # already drawn on the bracket's own row, and drawing it again reads as
            # two.
            if {$prefix eq "" || $i > 0} {
                lappend out [list op [string toupper [::stack::JoinOp $node]] "" $path ""]
            }
            incr ::merged::stripLeaf_($id)
            set leaf $::merged::stripLeaf_($id)
            set count [lindex $counts [expr {$leaf - 1}]]
            set text ""
            if {![::stack::IsRemove $node]} {
                set text [::stack::Label [::stack::StepOf $node]]
            }
            # Every chip carries a mark at its left: the sign when a step can be
            # inverted, and the removal's own sign for the step that cannot.
            set mark "not"
            if {[::stack::IsRemove $node]} {
                set mark "remove"
                # Only the games this view has: a removal step names games in every
                # database it was made in, and the ones in databases this view does
                # not hold are not games it removed.
                set text [::stack::RemoveLabel \
                    [::merged::RemovedHere $id [::stack::RemovedGames $node]]]
            } elseif {[::stack::Inverted $node]} {
                set mark "inv"
            }
            set applied [expr {$reached < 0 || $leaf <= $reached}]
            lappend out [list step $text $leaf $path $count $applied $mark]
        }
        incr i
    }
    return $out
}

# ::merged::StripTarget stack path
#   The path an operator edit on this node has to reach: a group has no operator
#   of its own, so its join operator is its first member's, recursively.
proc ::merged::StripTarget {stack path} {
    set node [::stack::Get $stack $path]
    if {$node eq "" || ![::stack::IsGroup $node]} { return $path }
    return [::merged::StripTarget $stack [concat $path {0}]]
}

# ::merged::StripToggleOp win path
#   Flips the operator the step at `path` joins with, and replays from there.
proc ::merged::StripToggleOp {win path} {
    set id [::merged::SetOf $win]
    if {$id eq ""} { return }
    set stack [::searchsets::Stack $id]
    set path [::merged::StripTarget $stack $path]
    set node [::stack::Get $stack $path]
    if {$node eq "" || [::stack::IsRemove $node]} { return }
    set op [::stack::JoinOp $node]
    set op [expr {$op eq "or" ? "and" : "or"}]
    ::merged::StripEdit $win [::stack::Replace $stack $path \
        [::stack::WithOp $node $op]]
}

# ::merged::StripToggleInvert win path
#   Turns the step at `path` over: the mark at its left goes from faint to solid
#   and the chain is re-run from that step. A removal is never inverted - the
#   games it names were taken out one at a time - so its mark is not a control.
#   An edit is the end of walking: the view shows the whole chain again, from
#   the step that changed.
proc ::merged::StripToggleInvert {win path} {
    set id [::merged::SetOf $win]
    if {$id eq ""} { return }
    set stack [::searchsets::Stack $id]
    set node [::stack::Get $stack $path]
    if {$node eq "" || [::stack::IsGroup $node] || [::stack::IsRemove $node]} {
        return
    }
    set out [::stack::Replace $stack $path \
        [::stack::WithInverted $node [expr {[::stack::Inverted $node] ? 0 : 1}]]]
    ::merged::StripEdit $win $out
}

# ::merged::StripWalk win leaf
#   Walks the chain to a point: the view shows the result of the first `leaf`
#   searches, and the ones after it stay in the chain, drawn muted. Nothing is
#   deleted - clicking the last step applies the whole chain again - so the
#   strip can be walked back and forth to see what each step did.
proc ::merged::StripWalk {win leaf} {
    set id [::merged::SetOf $win]
    if {$id eq ""} { return }
    set stack [::searchsets::Stack $id]
    set total [::stack::Count $stack]
    if {$total < 1} { return }
    set cur [::searchsets::Cursor $id]
    set now [expr {$cur eq "" ? $total : $cur}]
    if {$leaf >= $total} {
        if {$cur eq ""} { return }
        # The whole chain again: the steps that were walked past are run once
        # more, from the first of them.
        set want ""
        set start [expr {$now + 1}]
    } else {
        if {$leaf == $now} { return }
        # Going down costs nothing: the level the walk stops at is still live
        # and the ones above it are released. Coming back up runs the steps
        # that were walked past.
        set want $leaf
        set start [expr {$now + 1}]
    }
    ::searchsets::SetCursor $id $want
    set short [::searchsets::Chain $id]
    if {[catch {::stack::ApplyEdits $id $short $start 0} msg opts]} {
        # A Stop leaves the sources where they were, so the walk is undone with
        # them: the line must not show a result that was never applied.
        ::searchsets::SetCursor $id $cur
        if {[dict exists $opts -errorcode] &&
            [dict get $opts -errorcode] eq $::ERROR::UserCancel} {
            ::merged::DrawStrip $win
            return
        }
        ERROR::MessageBox $msg
        ::merged::DrawStrip $win
        return
    }
    ::notify::SearchSetsChanged
    ::merged::Sync $win
    ::merged::DrawStrip $win
    return
}

# ::merged::StripDropStep win path
#   Takes the step at `path` out of the chain and replays what is left of it.
proc ::merged::StripDropStep {win path} {
    set id [::merged::SetOf $win]
    if {$id eq ""} { return }
    set stack [::searchsets::Stack $id]
    set out [::stack::Delete $stack $path]
    if {$out eq $stack} { return }
    ::merged::StripEdit $win $out
}

# ::merged::StripEdit win stack
#   Writes an edit made on the strip and replays from the step that changed. A
#   Stop keeps the chain the reader asked for, with the databases it managed to
#   bring to it, exactly as the dialog's Apply does.
proc ::merged::StripEdit {win stack} {
    set id [::merged::SetOf $win]
    if {$id eq ""} { return }
    if {[catch {::stack::ApplyEdits $id $stack} msg opts]} {
        if {[dict exists $opts -errorcode] &&
            [dict get $opts -errorcode] eq $::ERROR::UserCancel} {
            ::merged::DrawStrip $win
            return
        }
        ERROR::MessageBox $msg
    }
    ::notify::SearchSetsChanged
    ::merged::Sync $win
    ::merged::DrawStrip $win
    return
}

# ::merged::DrawStrip win
#   Draws the chain of the view on one line: chips for the steps with the
#   operator each joins with in front of it, brackets around a group, and the
#   games the reader removed as a chip of their own. Everything on the line is a
#   control: the operator flips on a click, the x on a chip drops that step, and
#   the chip itself opens the chain for more.
#   The default view is not the result of a search and has no chain, so it has
#   no strip.
proc ::merged::DrawStrip {win} {
    if {![winfo exists $win.strip]} { return }
    set strip $win.strip
    set id [::merged::SetOf $win]
    if {$id eq "" || [::searchsets::Get $id] eq ""} {
        # No chain: the row stays (the databases button lives there), the
        # drawing goes, and so does the way into a chain that is not there.
        pack forget $strip.rows
        pack forget $strip.edit
        return
    }
    pack $strip -fill x -side top
    pack $strip.edit -side right -padx {6 4} -pady 2
    pack $strip.rows -side left -fill x -expand 1 -padx {2 2}
    set ::merged::strip($win) [::merged::StripTokens $id]
    unset -nocomplain ::merged::shown_($win)
    # Fit decides what the line holds, and draws it: a strip that has not been
    # given a width yet shows all of it, and the Configure that follows fits it.
    ::merged::FitStrip $win
}

# ::merged::DrawStripNow win
#   The drawing half: lays out the tokens that FitStrip says are visible.
proc ::merged::DrawStripNow {win} {
    set strip $win.strip
    set cv $strip.rows
    if {![winfo exists $cv]} { return }
    $cv delete all
    set tokens $::merged::strip($win)
    if {![llength $tokens]} { return }
    lassign [::merged::StripColors] bg fg chipBg edge mute accent
    $cv configure -background $bg
    set font [::merged::StripFont $cv]
    set small [::merged::StripSized ::mergedStripSmall $font -1]
    set bold [::merged::StripSized ::mergedStripBold $font 0]
    catch { font configure $bold -weight bold }
    if {![info exists ::merged::stripBoldDone]} {
        set ::merged::stripBoldDone 1
    }
    set lead 0
    if {[info exists ::merged::shown_($win)]} {
        set lead [lindex $::merged::shown_($win) 0]
        if {$lead eq ""} { set lead 0 }
    }
    set hidden 0
    set walkMark 0
    for {set i 0} {$i < $lead} {incr i} {
        if {[lindex $tokens $i 0] eq "step"} { incr hidden }
    }
    set pad 4
    set x 6
    set hgt [winfo height $cv]
    if {$hgt <= 1} { set hgt 26 }
    set mid [expr {$hgt / 2}]
    set h 22
    set top [expr {$mid - $h / 2}]
    set bottom [expr {$top + $h}]
    if {$hidden > 0} {
        set text [format [::tr StackEarlier] $hidden]
        set tw [font measure $small $text]
        set tag "more"
        ::merged::StripRound $cv $x $top [expr {$x + $tw + 10}] $bottom 5 \
            -fill $chipBg -outline $edge -tags [list $tag more]
        $cv create text [expr {$x + 5}] $mid -text $text -anchor w \
            -font $small -fill $fg -tags [list $tag more]
        $cv bind $tag <Button-1> [list ::merged::StripAct $win open {}]
        $cv bind $tag <Enter> [list $cv configure -cursor hand2]
        $cv bind $tag <Leave> [list $cv configure -cursor ""]
        incr x [expr {$tw + 10 + [::merged::StripGap]}]
    }
    set i 0
    foreach token $tokens {
        incr i
        if {$i <= $lead} { continue }
        lassign $token kind text leaf path count applied mark
        if {$applied eq ""} { set applied 1 }
        if {$kind eq "paren"} {
            $cv create text $x $mid -text $text -anchor w \
                -font $bold -fill $mute
            incr x [expr {[font measure $bold $text] + 4}]
            continue
        }
        if {$kind eq "op"} {
            set tag "op$i"
            set tw [font measure $small $text]
            ::merged::StripRound $cv $x $top [expr {$x + $tw + 8}] $bottom 5 \
                -fill $bg -outline $edge -tags [list $tag op]
            $cv create text [expr {$x + 4}] $mid -text $text -anchor w \
                -font $small -fill $fg -tags [list $tag op]
            # The operator before a removal is drawn but is not a control: a
            # removal subtracts in place, and StripToggleOp leaves it alone.
            set removal 0
            catch {
                set removal [::stack::IsRemove [::stack::Get \
                    [::searchsets::Stack [::merged::SetOf $win]] $path]]
            }
            # A removal's operator is not a control either, and a canvas keeps a
            # tag's bindings after the items carrying it are gone: a chain that
            # redraws a removal where a search used to be would hand it that
            # search's action. Cleared, like the invert mark below.
            if {!$removal} {
                $cv bind $tag <Button-1> [list ::merged::StripAct $win op $path]
                $cv bind $tag <Enter> [list $cv configure -cursor hand2]
                $cv bind $tag <Leave> [list $cv configure -cursor ""]
            } else {
                $cv bind $tag <Button-1> {}
                $cv bind $tag <Enter> {}
                $cv bind $tag <Leave> {}
            }
            incr x [expr {$tw + 8 + [::merged::StripGap]}]
            continue
        }
        # A step - a search or a removal: a chip, a mark at its left, and an x
        # of its own. A step the view has walked past is not part of the result,
        # and saying so takes more than a quieter colour: it is drawn hollow with
        # a dashed outline, its text is muted, it carries no count, and the line
        # is divided before it, so the applied part and the rest cannot be
        # mistaken for each other.
        set unapplied [expr {!$applied}]
        if {$unapplied && !$walkMark} {
            # The line is divided where the result stops: everything left of
            # this mark is applied, everything right of it is not.
            set walkMark 1
            $cv create line [expr {$x + 2}] [expr {$top - 5}] \
                [expr {$x + 2}] [expr {$bottom + 5}] \
                -fill $mute -dash {2 3} -width 1 -tags [list walkmark]
            incr x 9
        }
        set ctext $text
        set tw [font measure $font $ctext]
        set cw 0
        set hasCount [expr {$count ne "" && $applied}]
        if {$hasCount} { set cw [font measure $small [::utils::thousands $count 100000]] }
        # The mark is room the chip has to leave for itself, on every chip: the
        # text of one chip then lines up with the next whether or not a step of
        # the chain is inverted.
        set mw [::merged::StripMarkWidth $small]
        set width [expr {$tw + 14 + 16 + $mw}]
        if {$hasCount} { set width [expr {$width + 6 + $cw}] }
        set tag "c$i"
        if {$unapplied} {
            # Square and dashed, so it cannot be mistaken for a chip that is
            # applied even where the theme's two fills are close: a canvas
            # polygon takes no dash, so the walked-past chip is a rectangle.
            $cv create rectangle [expr {$x + 1}] $top \
                [expr {$x + $width - 1}] $bottom \
                -fill $bg -outline $mute -dash {3 3} -width 1 \
                -tags [list $tag chip unapplied]
        } else {
            ::merged::StripRound $cv $x $top [expr {$x + $width}] $bottom 5 \
                -fill $chipBg -outline $edge -tags [list $tag chip]
        }
        # The mark at the chip's left: faint when the step is upright, solid
        # when it is inverted, and the removal's own sign on a step that is
        # never inverted. It carries its own tag and nothing else, so a click on
        # it is a click on the mark and not on the chip that walks the chain.
        set mkx [expr {$x + 7}]
        set mkT [list ${tag}inv]
        # The state of a step has to be legible without close reading, so an
        # inverted step carries a filled badge: the glyph is knocked out of the
        # text colour rather than tinted. Upright steps keep a faint glyph in the
        # same place, so every chip's text starts at the same column and there is
        # always something to aim at.
        if {$mark eq "remove"} {
            $cv create text $mkx $mid -text "\u2296" -anchor w -font $small \
                -fill $mute -tags $mkT
        } elseif {$mark eq "inv"} {
            if {$unapplied} {
                $cv create rectangle [expr {$x + 4}] [expr {$mid - 6}] \
                    [expr {$x + 3 + $mw}] [expr {$mid + 6}] -outline $mute \
                    -fill $bg -tags $mkT
                $cv create text $mkx $mid -text "\u00ac" -anchor w -font $small \
                    -fill $mute -tags $mkT
            } else {
                $cv create rectangle [expr {$x + 4}] [expr {$mid - 6}] \
                    [expr {$x + 3 + $mw}] [expr {$mid + 6}] -outline $fg \
                    -fill $fg -tags $mkT
                $cv create text $mkx $mid -text "\u00ac" -anchor w -font $small \
                    -fill $bg -tags $mkT
            }
        } else {
            $cv create text $mkx $mid -text "\u00ac" -anchor w -font $small \
                -fill $mute -tags $mkT
        }
        # A removal's mark is not a control: there is nothing to invert there.
        # Its tag is cleared rather than left alone, because a canvas keeps a
        # tag's bindings after the items that carried it are gone: a chain that
        # redraws a removal where a search used to be would otherwise hand it
        # that search's action.
        if {$mark ne "remove"} {
            $cv bind ${tag}inv <Button-1> [list ::merged::StripAct $win invert $path]
            $cv bind ${tag}inv <Enter> [list $cv configure -cursor hand2]
            $cv bind ${tag}inv <Leave> [list $cv configure -cursor ""]
        } else {
            $cv bind ${tag}inv <Button-1> {}
            $cv bind ${tag}inv <Enter> {}
            $cv bind ${tag}inv <Leave> {}
        }
        set ink [expr {$applied ? $fg : $mute}]
        $cv create text [expr {$x + 7 + $mw}] $mid -text $ctext -anchor w \
            -font $font -fill $ink -tags [list $tag chip]
        if {$hasCount} {
            $cv create text [expr {$x + 7 + $mw + $tw + 6}] $mid \
                -text [::utils::thousands $count 100000] -anchor w \
                -font $small -fill $mute -tags [list $tag chip]
        }
        set xm [expr {$x + $width - 12}]
        $cv create text $xm $mid -text "\u00d7" -anchor c -font $small \
            -fill $mute -tags [list ${tag}x x]
        if {$kind eq "step"} {
            $cv bind $tag <Button-1> [list ::merged::StripAct $win walk $leaf]
        } else {
            $cv bind $tag <Button-1> [list ::merged::StripAct $win open {}]
        }
        $cv bind $tag <Enter> [list $cv configure -cursor hand2]
        $cv bind $tag <Leave> [list $cv configure -cursor ""]
        $cv bind ${tag}x <Button-1> [list ::merged::StripAct $win dropstep $path]
        $cv bind ${tag}x <Enter> [list $cv configure -cursor hand2]
        $cv bind ${tag}x <Leave> [list $cv configure -cursor ""]
        incr x [expr {$width + [::merged::StripGap]}]
    }
    return
}

# ::merged::StripGap
#   The pixels the line leaves after a chip. One number for the drawing and the
#   fit, because a fit that guesses it differently clips the end of the chain.
proc ::merged::StripGap {} {
    return 6
}

# ::merged::StripMarkWidth small
#   The room a chip's mark takes at its left. One width for every mark, so the
#   labels of a chain line up whether a step is inverted, upright or a removal.
proc ::merged::StripMarkWidth {small} {
    set w [font measure $small "\u00ac"]
    set w2 [font measure $small "\u2296"]
    return [expr {(($w > $w2) ? $w : $w2) + 4}]
}

# ::merged::StripAct win action arg
#   What a click on the line does. Every drawn thing carries its own action as
#   a canvas binding on its tag, so a click finds what it landed on however the
#   line is scrolled, refitted or redrawn - there is no coordinate arithmetic
#   to get wrong, and nothing to keep in step with the drawing.
proc ::merged::StripAct {win action arg} {
    switch -- $action {
        open     { ::merged::EditStack $win }
        walk     { ::merged::StripWalk $win $arg }
        op       { ::merged::StripToggleOp $win $arg }
        invert   { ::merged::StripToggleInvert $win $arg }
        dropstep { ::merged::StripDropStep $win $arg }
    }
}

# ::merged::StripWidths tokens font small
#   What each token costs on the line, in pixels: the drawn widths, because the
#   line is drawn and nothing asks a widget how wide it would like to be.
proc ::merged::StripWidths {tokens font small} {
    set out {}
    set markW [::merged::StripMarkWidth $small]
    foreach token $tokens {
        lassign $token kind text leaf path count
        switch -- $kind {
            step {
                set w [expr {[font measure $font $text] + 30 + $markW}]
                if {$count ne ""} {
                    incr w [expr {[font measure $small \
                        [::utils::thousands $count 100000]] + 6}]
                }
            }
            op   { set w [expr {[font measure $small $text] + 14}] }
            default { set w [expr {[font measure $font $text] + 10}] }
        }
        # DrawStripNow steps over the gap after every chip, so a chip costs its
        # own width and the gap that follows it; a fit that leaves the gap out
        # keeps too many and runs the first of them under the edge.
        lappend out [expr {$w + [::merged::StripGap]}]
    }
    return $out
}

# ::merged::FitStrip win
#   A strip longer than the line shows the tail that fits. When something has to
#   be left out, the line starts with an "… N earlier" chip that opens the
#   chain - a search that is not drawn has no controls left on the line - and
#   that chip costs the room it takes, so it is counted twice: once as if it
#   were there, once not, until the answer stops changing.
proc ::merged::FitStrip {win} {
    if {![info exists ::merged::strip($win)]} { return }
    set strip $win.strip
    if {![winfo exists $strip.rows]} { return }
    set tokens $::merged::strip($win)
    if {![llength $tokens]} {
        # An empty chain draws nothing, and the line that was there goes with
        # it: leaving the last drawing up would leave chips for searches that
        # are no longer in the chain.
        ::merged::DrawStripNow $win
        return
    }
    set font [::merged::StripFont $strip]
    set small [::merged::StripSized ::mergedStripSmall $font -1]
    set widths [::merged::StripWidths $tokens $font $small]
    set width [winfo width $strip]
    if {$width <= 1} {
        if {![info exists ::merged::shown_($win)]} {
            set ::merged::shown_($win) {0}
            ::merged::DrawStripNow $win
        }
        return
    }
    set btnW [expr {[winfo reqwidth $strip.edit] + 12}]
    # The line is packed between two buttons: the databases on the left and Edit
    # on the right. Both take room off the canvas, and a fit that counts only
    # one of them puts the tail chips past the end, which is the end the reader
    # is working from.
    set dbsW 0
    if {[winfo exists $strip.dbs]} { set dbsW [expr {[winfo reqwidth $strip.dbs] + 6}] }
    set avail [expr {$width - $btnW - $dbsW - 10}]

    # A walked line is divided before the first step it has not applied, and the
    # divider takes room of its own: a fit that leaves it out puts the last chip
    # under the edge.
    set setId ""
    catch { set setId [::merged::SetOf $win] }
    if {$setId ne ""} {
        set cur ""
        catch { set cur [::searchsets::Cursor $setId] }
        if {$cur ne ""} { incr avail -9 }
    }
    set morePx [expr {[font measure $small [format [::tr StackEarlier] 99]] + 22}]
    # The count chip is room the line has to leave: it is reserved by the fit,
    # not taken off the width as well, or the chip in front of it is the one that
    # gets cut off by the button that ends the line.
    set first [::merged::StripFirst $tokens $widths $avail 0]
    if {$first > 0} {
        set first [::merged::StripFirst $tokens $widths $avail $morePx]
    }
    if {[info exists ::merged::shown_($win)] &&
        [lindex $::merged::shown_($win) 0] eq $first} {
        return
    }
    set ::merged::shown_($win) [list $first]
    ::merged::DrawStripNow $win
}

# ::merged::StripFirst tokens widths avail ?leadWidth?
#   The index of the first token that fits when the line is laid out from the
#   end, `leadWidth` pixels being reserved for the count in front of it.
proc ::merged::StripFirst {tokens widths avail {leadWidth 0}} {
    set used $leadWidth
    set first [llength $tokens]
    for {set i [expr {[llength $tokens] - 1}]} {$i >= 0} {incr i -1} {
        set w [lindex $widths $i]
        if {$used + $w > $avail} { break }
        incr used $w
        set first $i
    }
    # Nothing fits: the line shows the count alone rather than a chip cut off by
    # the button that ends the line, so no token is drawn.
    return $first
}
# ---------------------------------------------------------------- layouts --
# Each window has a layout name ("ly$win"); the named presets RatingDate,
# DateEvent and Full and the reader's saved CustomN layouts live beside it in
# the ::merged_* option arrays, indexed by field index.

# ::merged::LayoutOf win
proc ::merged::LayoutOf {win} {
    return "ly$win"
}

# ::merged::EnsureLayout layout
#   Gives a layout every field it needs: a column order, a width and an anchor
#   for each column, a sort list and the find-bar flag.
proc ::merged::EnsureLayout {layout} {
    variable defaultOrder
    variable defaultWidths
    variable defaultAnchors
    variable defaultSort
    if {![info exists ::merged_ColOrder($layout)]} {
        set ::merged_ColOrder($layout) $defaultOrder
    }
    foreach {arr default} [list ColWidth $defaultWidths ColAnchor $defaultAnchors] {
        set name "::merged_${arr}($layout)"
        if {![info exists $name]} {
            set $name $default
        }
        set vals [set $name]
        for {set i 0} {$i <= 24} {incr i} {
            if {$i >= [llength $vals]} { lappend vals [lindex $default $i] }
        }
        set $name [lrange $vals 0 24]
    }
    if {![info exists ::merged_Sort($layout)]} { set ::merged_Sort($layout) $defaultSort }
    set sort {}
    foreach {idx dir} $::merged_Sort($layout) {
        if {[dict exists $::merged::fields $idx] && ($dir eq "+" || $dir eq "-")} {
            lappend sort $idx $dir
        }
    }
    set ::merged_Sort($layout) $sort
    if {![info exists ::merged_FindBar($layout)]} { set ::merged_FindBar($layout) 0 }
    set order {}
    foreach idx $::merged_ColOrder($layout) {
        if {[string is integer -strict $idx] && [dict exists $::merged::fields $idx]
                && [lsearch -exact $order $idx] < 0} {
            lappend order $idx
        }
    }
    if {![llength $order]} { set order $defaultOrder }
    set ::merged_ColOrder($layout) $order
}

# ::merged::DisplayTags layout
#   The column tags the layout shows, in order.
proc ::merged::DisplayTags {layout} {
    set out {}
    foreach idx $::merged_ColOrder($layout) {
        lappend out [lindex [dict get $::merged::fields $idx] 0]
    }
    return $out
}

# ::merged::ShowSortHeads win
#   Marks each sorted column with the arrow of its position and direction.
proc ::merged::ShowSortHeads {win} {
    set list $win.body.list
    if {![winfo exists $list]} { return }
    foreach pair [::merged::TagIndexList] {
        catch { $list heading [lindex $pair 1] -image "" }
    }
    set layout [::merged::LayoutOf $win]
    ::merged::EnsureLayout $layout
    set pos 0
    foreach {idx dir} $::merged_Sort($layout) {
        set tag [lindex [dict get $::merged::fields $idx] 0]
        set n [expr {$pos * 2 + ($dir eq "-" ? 1 : 0)}]
        if {$n <= 17 && ![catch { image width ::merged::arrow$n }]} {
            catch { $list heading $tag -image ::merged::arrow$n }
        }
        incr pos
    }
}

proc ::merged::TagIndexList {} {
    set out {}
    for {set i 0} {$i <= 24} {incr i} {
        lappend out [list $i [lindex [dict get $::merged::fields $i] 0]]
    }
    return $out
}

# ::merged::ApplyLayout win
#   Puts the window's layout on the treeview: the visible columns in their
#   order, each column's width and anchor, and the sort arrows.
proc ::merged::ApplyLayout {win} {
    set list $win.body.list
    if {![winfo exists $list]} { return }
    set layout [::merged::LayoutOf $win]
    ::merged::EnsureLayout $layout
    catch { $list configure -displaycolumns [::merged::DisplayTags $layout] }
    for {set i 0} {$i <= 24} {incr i} {
        set tag [lindex [dict get $::merged::fields $i] 0]
        $list column $tag -width [lindex $::merged_ColWidth($layout) $i] \
            -anchor [lindex $::merged_ColAnchor($layout) $i] -stretch 0
    }
    ::merged::ShowSortHeads $win
}

# ::merged::Build key
#   Creates the window of a view and returns its path.
proc ::merged::Build {key} {
    variable views
    variable fields
    variable win

    set tree [string match "tree:*" $key]
    if {$key eq "default"} {
        set w [::merged::PathFor $key]
    } elseif {$tree} {
        set w [string range $key 5 end]
    } else {
        set w .mergedWin[::merged::FreeNo $key]
        set ::merged::no($w) [string range $w 10 end]
        # The number is the view's, and it is written on the set so that the
        # window keeps its name across a refine, a close and a reopen.
        catch { ::searchsets::SetNumber $key $::merged::no($w) }
    }
    if {[winfo exists $w]} { destroy $w }

    ::win::createWindow $w "[::tr WindowsGList]" 800x400

    # One row over the games: the databases the list holds, the chain that
    # made it, and the way into the chain. A tree's best-games list is a list
    # on its own databases and has no row of its own.
    if {!$tree} {
        set strip [ttk::frame $w.strip]
        pack $strip -fill x -side top
        ttk::button $strip.dbs -text [format [::tr MergedDatabases] 0] \
            -command [list ::merged::Membership $w]
        pack $strip.dbs -side left -padx {6 4} -pady 2
        ttk::button $strip.edit -text "[::tr StackEdit]\u2026" \
            -command [list ::merged::EditStack $w]
        pack $strip.edit -side right -padx {6 4} -pady 2
        canvas $strip.rows -height 28 -highlightthickness 0 -borderwidth 0 \
            -yscrollincrement 1
        pack $strip.rows -side left -fill x -expand 1 -padx {2 2}
        bind $strip <Configure> [list ::merged::FitStrip $w]
    }

    # The search and filter shortcuts of the legacy Game List: the filter
    # buttons act on the view the reader is looking at.
    if {!$tree} {
        set sb [ttk::frame $w.search -padding {4 2 2 2}]
        pack $sb -fill x -side top
        ttk::button $sb.rfilter -image tb_rfilter \
            -command [list ::merged::FilterReset $w]
        ttk::button $sb.bsearch -image tb_bsearch \
            -command [list ::merged::SearchShortcut $w board]
        ttk::button $sb.hsearch -image tb_hsearch \
            -command [list ::merged::SearchShortcut $w header]
        ttk::button $sb.msearch -image tb_msearch \
            -command [list ::merged::SearchShortcut $w material]
        ttk::button $sb.tmt -image tb_tmt -command ::tourney::toggle
        ttk::button $sb.crosst -image tb_crosst -command ::crosstab::Open
        ttk::button $sb.filter -image tb_search_on \
            -command [list ::merged::ShowFindBar $w toggle]
        ttk::button $sb.stats -image tb_Stats \
            -command [list ::merged::ToggleStats $w]
        ttk::button $sb.boardFilter -image tb_BoardMask \
            -command [list ::merged::ToggleBoardFilter $w]
        ttk::button $sb.export -image tb_gl_filter_export \
            -command [list ::merged::ExportMenu $w $sb.export]
        foreach b {rfilter bsearch hsearch msearch tmt crosst filter stats boardFilter export} {
            pack $sb.$b -side left -padx 1
        }
        ::utils::tooltip::Set "$sb.rfilter" "$::helpMessage($::language,SearchReset)"
        ::utils::tooltip::Set "$sb.bsearch" "$::helpMessage($::language,SearchCurrent)"
        ::utils::tooltip::Set "$sb.hsearch" "$::helpMessage($::language,SearchHeader)"
        ::utils::tooltip::Set "$sb.msearch" "$::helpMessage($::language,SearchMaterial)"
        ::utils::tooltip::Set "$sb.tmt" "$::helpMessage($::language,WindowsTmt)"
        ::utils::tooltip::Set "$sb.crosst" "$::helpMessage($::language,ToolsCross)"
        ::utils::tooltip::Set "$sb.filter" [::tr ChangeFilter]
        ::utils::tooltip::Set "$sb.stats" [::tr ShowHideStatistic]
        ::utils::tooltip::Set "$sb.boardFilter" [::tr BoardFilter]
        ::utils::tooltip::Set "$sb.export" [::tr ToolsExpFilter]
    }

    set f [ttk::frame $w.body]
    pack $f -fill both -expand 1

    # The find bar, hidden unless the layout asks for it.
    if {!$tree} {
        ttk::frame $w.find
        ttk::frame $w.find.t
        ttk::label $w.find.size
        ttk::button $w.find.advanced -image ::icon::filter_adv -style Toolbutton \
            -command [list ::merged::SearchShortcut $w header]
        ::utils::tooltip::Set "$w.find.advanced" "$::helpMessage($::language,SearchHeader)"
        ttk::button $w.find.reset -image ::icon::filter_reset -style Toolbutton \
            -command [list apply {{w} {
                $w.find.text delete 0 end
                $w.find.filter invoke
            }} $w]
        ::utils::tooltip::Set "$w.find.reset" "$::helpMessage($::language,SearchReset)"
        ttk::label $w.find.t_text -text [::tr Search]
        ttk::entry $w.find.text -width 20
        ttk::button $w.find.filter -image ::icon::filter_go -style Toolbutton \
            -command [list ::merged::FindAct $w awe]
        ttk::button $w.find.b1_text -image ::icon::arrow_down16 -style Toolbutton \
            -command [list ::merged::FindAct $w 1]
        ttk::button $w.find.b2_text -image ::icon::arrow_up16 -style Toolbutton \
            -command [list ::merged::FindAct $w 0]
        bind $w.find.text <Escape> [list ::merged::ShowFindBar $w 0]
        bind $w.find.text <Return> [list $w.find.filter invoke]
        bind $w.find.text <KeyPress-Down> "$w.find.b1_text invoke; break"
        bind $w.find.text <KeyPress-Up> "$w.find.b2_text invoke; break"
        ttk::scale $w.find.scale -command [list ::merged::FindScale $w]
        grid $w.find.size $w.find.reset $w.find.advanced $w.find.t_text $w.find.text \
            $w.find.filter $w.find.b2_text $w.find.b1_text -in $w.find.t -padx 2
        grid $w.find.t -row 0 -column 0 -sticky w -padx 4
        grid $w.find.scale -row 0 -column 1 -sticky ew
        grid columnconfigure $w.find 1 -weight 1
    }

    # The positional statistics panel, shown on demand.
    if {!$tree} {
        ttk::frame $w.stats -padding {0 5 6 2}
        ttk::frame $w.stats.b -borderwidth 2 -relief groove
        grid $w.stats.b -sticky news
        grid rowconfigure $w.stats 0 -weight 1
        grid columnconfigure $w.stats 0 -weight 1
        ttk_canvas $w.stats.b.c -highlightthickness 0
        autoscrollBars y $w.stats.b $w.stats.b.c
    }
    canvas $w.progress

    ttk::treeview $f.list -columns $::merged::allTags -show headings \
        -selectmode extended
    foreach idx [lsort -integer [dict keys $fields]] {
        lassign [dict get $fields $idx] tag heading sc dir
        $f.list heading $tag -text [::tr $heading]
    }
    ttk::scrollbar $f.ys -orient vertical -command [list $f.list yview]
    $f.list configure -yscrollcommand [list $f.ys set]
    grid $f.list -row 0 -column 0 -sticky nsew
    grid $f.ys -row 0 -column 1 -sticky ns
    grid rowconfigure $f 0 -weight 1
    grid columnconfigure $f 0 -weight 1

    ttk::frame $w.foot
    pack $w.foot -fill x -side bottom
    ttk::label $w.foot.status -anchor w
    ttk::label $w.foot.pos -anchor e
    ttk::button $w.foot.prev -text [::tr MergedPrev] -command [list ::merged::Step $w -1]
    ttk::button $w.foot.next -text [::tr MergedNext] -command [list ::merged::Step $w 1]
    ttk::menubutton $w.foot.mode -text [::tr MergedPagerAuto] -direction above
    menu $w.foot.mode.menu -tearoff 0
    $w.foot.mode configure -menu $w.foot.mode.menu
    $w.foot.mode.menu add command -label [::tr MergedPagerAuto] \
        -command [list ::merged::PagerMode $w auto]
    $w.foot.mode.menu add command -label [::tr MergedPagerAll] \
        -command [list ::merged::PagerMode $w all]
    $w.foot.mode.menu add command -label [::tr MergedPagerCustomAsk] \
        -command [list ::merged::AskRows $w]
    pack $w.foot.status -side left -padx 6
    pack $w.foot.mode $w.foot.next $w.foot.pos $w.foot.prev -side right -padx 4

    dict set views $key $w
    if {$key eq "default"} { set win $w }
    catch { wm protocol $w WM_DELETE_WINDOW [list ::merged::closeView $w] }

    # A <Destroy> binding on a toplevel also runs for every child that is
    # destroyed (the toplevel is in a child's bindtags), so it says which
    # widget went: redrawing the strip destroys its chips, and that must not
    # take the window and its set with it.
    bind $w <Destroy> [list ::merged::Forgot %W $w]
    # A set that changes - a member added or pruned, a set closed - redraws its
    # views. A closed database's hook runs before this event is handled, so the
    # pruning is already in the set when the window re-reads it.
    bind $w <<NotifySearchSets>> [list ::merged::SyncViews]
    bind $w <<NotifyFilter>> [list apply {{w} {
        lassign %d dbase filter
        ::merged::OnFilter $w $dbase $filter
    }} $w]
    bind $f.list <Double-1> [list ::merged::LoadGame $w]
    bind $f.list <Return> [list ::merged::LoadGame $w]
    bind $f.list <Prior> [list ::merged::Step $w -1]
    bind $f.list <Next> [list ::merged::Step $w 1]
    bind $f.list <Button-$::MB3> [list ::merged::Popup $w %x %y %X %Y]
    bind $f.list <ButtonPress-1> [list ::merged::Press $w %x %y]
    bind $f.list <ButtonRelease-1> [list ::merged::Release $w %x %y %s]
    bind $f.list <Delete> [list ::merged::ToggleDelete $w]
    bind $f.list <Control-x> [list ::merged::ToggleDelete $w]
    bind $f.list <Control-X> [list ::merged::ToggleDelete $w]
    bind $f.list <Control-Delete> [list ::merged::RemoveSelection $w]
    bind $f.list <$::COMMAND-f> [list ::merged::ShowFindBar $w toggle]
    bind $f.list <Control-f> [list ::merged::ShowFindBar $w toggle]
    bind $w <Control-l> ::merged::Open
    # Auto fits the list as the window is resized, and the columns are measured
    # again: a wider window is a taller page.
    bind $f.list <Configure> [list ::merged::Resized $w]
    catch { ::keyboard::bindGameClipboard $w }

    set layout [::merged::LayoutOf $w]
    ::merged::EnsureLayout $layout
    set ::merged::sources($w) {}
    set ::merged::names($w) {}
    set ::merged::paths($w) {}
    set ::merged::page($w) 100
    set ::merged::state($w) [::mergedlist::Create {} [::merged::Criteria $w] 100]
    set ::merged::multiSel($w) {}
    set ::merged::follow($w) 0
    set ::merged::posMask($w) 0
    set ::merged::statsOpen($w) 0
    ::merged::ApplyLayout $w
    if {!$tree} { ::merged::ShowFindBar $w [expr {$::merged_FindBar($layout) ? 1 : 0}] 1 }
    return $w
}

# ::merged::Drop w
#   Takes the window down without closing its set: the set is already gone (or
#   was never there).
proc ::merged::Drop {w} {
    variable views
    set key [::merged::KeyOf $w]
    if {$key eq ""} { return }
    dict unset views $key
    ::merged::ReleaseCaches $w
    # `chain` and `shown_` are what the line was drawn from, and `strip` is what
    # it draws: with the window gone they are state nothing can reach again.
    foreach arr {sources names paths state page rows over crit held size no chain shown_ strip multiSel follow posMask statsOpen findTxt title} {
        unset -nocomplain ::merged::${arr}($w)
    }
    catch { destroy $w }
}

# ::merged::Forgot eventWidget w
#   The window is gone. Its set goes with it: a set with no view would keep its
#   filters alive with nothing on screen to show or close them. A child
#   destroyed by a redraw reaches this binding too (`eventWidget` is not `w`),
#   and is ignored.
proc ::merged::Forgot {eventWidget w} {
    if {$eventWidget ne $w} { return }
    variable views
    set key [::merged::KeyOf $w]
    if {$key eq ""} { return }
    dict unset views $key
    ::merged::ReleaseCaches $w
    # `chain` and `shown_` are what the line was drawn from, and `strip` is what
    # it draws: with the window gone they are state nothing can reach again.
    foreach arr {sources names paths state page rows over crit held size no chain shown_ strip multiSel follow posMask statsOpen findTxt title} {
        unset -nocomplain ::merged::${arr}($w)
    }
    if {$key ne "default"} { catch { ::searchsets::CloseChain $key } }
}

# ::merged::closeView w
#   The window's close control. The set goes with the window, as it does for
#   every other way a window disappears (see Forgot).
proc ::merged::closeView {w} {
    ::win::closeWindow $w
}

# ::merged::CriteriaOf sort
#   The sort criteria string for a sort list - the sort columns in order, each
#   as its shortcut letter and direction.
proc ::merged::CriteriaOf {sort} {
    variable fields
    set out ""
    foreach {idx dir} $sort {
        if {![dict exists $fields $idx]} { continue }
        set sc [lindex [dict get $fields $idx] 2]
        if {$sc eq ""} { continue }
        append out $sc $dir
    }
    if {![::mergedlist::Sortable $out]} { set out "d-" }
    return $out
}

# ::merged::Criteria ?win?
#   The sort criteria string for the window's layout.
proc ::merged::Criteria {{win ""}} {
    if {$win eq ""} { set win [::merged::WinFor default] }
    if {$win eq ""} { set win $::merged::win }
    set layout [::merged::LayoutOf $win]
    ::merged::EnsureLayout $layout
    return [::merged::CriteriaOf $::merged_Sort($layout)]
}

# ::merged::SortBy win tag ?add?
#   Clicking a heading orders the list by it; clicking the same heading again
#   reverses it. With `add` (Ctrl-click) the heading joins the columns already
#   sorted on. A column with no criterion does not sort.
proc ::merged::SortBy {win tag {add 0}} {
    variable fields
    variable tagIndex
    if {![dict exists $tagIndex $tag]} { return }
    set idx [dict get $tagIndex $tag]
    lassign [dict get $fields $idx] _ _ sc defDir
    if {$sc eq ""} { return }
    set layout [::merged::LayoutOf $win]
    ::merged::EnsureLayout $layout
    set sort $::merged_Sort($layout)
    set pos -1
    for {set i 0} {$i < [llength $sort]} {incr i 2} {
        if {[lindex $sort $i] == $idx} { set pos $i; break }
    }
    if {$pos >= 0} {
        set dir [lindex $sort [expr {$pos + 1}]]
        lset sort [expr {$pos + 1}] [expr {$dir eq "-" ? "+" : "-"}]
    } else {
        if {!$add} { set sort {} }
        lappend sort $idx $defDir
    }
    set ::merged_Sort($layout) $sort
    ::merged::ShowSortHeads $win
    ::merged::Recreate $win
}

# ::merged::EffectiveSources win
#   The sources the list is read from, with the positional (tree) mask put on
#   each database's filter when the reader turned the board filter on. The
#   stored sources stay the view's own filters.
proc ::merged::EffectiveSources {win} {
    set out {}
    set pos [expr {[info exists ::merged::posMask($win)] && $::merged::posMask($win)}]
    foreach src [expr {[info exists ::merged::sources($win)] ? $::merged::sources($win) : {}}] {
        lassign $src base filter total
        if {$pos} {
            set hasTree 0
            catch {
                lassign [sc_filter components $base $filter] main mask
                if {$main eq "tree" || $mask eq "tree"} { set hasTree 1 }
            }
            if {!$hasTree} {
                catch { set filter [sc_filter compose $base $filter "tree"] }
            }
            catch { set total [sc_base numGames $base] }
        }
        lappend out [list $base $filter $total]
    }
    return $out
}

# ::merged::Recreate win
#   New criteria means new sort caches: one per database, released when the
#   window closes. Then the first page.
proc ::merged::Recreate {win} {
    if {![::merged::Alive $win]} { return }
    set crit [::merged::Criteria $win]
    if {![::mergedlist::Sortable $crit]} { set crit "d-" }
    set fetch [::mergedlist::FetchCriteria $crit]
    # A reference is kept while its database and criterion are unchanged - taking
    # it again would be a leak, and giving it up would rebuild the whole cache on
    # every refresh. Entries for databases that left or a criterion that changed
    # are released; only the missing ones are created.
    set want [::merged::Bases $win]
    if {[info exists ::merged::held($win)]} {
        dict for {base held} $::merged::held($win) {
            if {[lsearch -exact $want $base] < 0 || $held ne $fetch} {
                catch { sc_base sortcache $base release $held }
                dict unset ::merged::held($win) $base
            }
        }
    }
    foreach base $want {
        if {[info exists ::merged::held($win)] && [dict exists $::merged::held($win) $base]} {
            continue
        }
        if {![catch { sc_base sortcache $base create $fetch }]} {
            dict set ::merged::held($win) $base $fetch
        }
    }
    set ::merged::crit($win) $fetch
    set ::merged::page($win) [::merged::PageSize $win]
    set ::merged::multiSel($win) {}
    set ::merged::state($win) [::mergedlist::Create [::merged::EffectiveSources $win] \
        $crit $::merged::page($win)]
    ::merged::Show $win page
}

# ::merged::Bases ?win?
proc ::merged::Bases {{win ""}} {
    if {$win eq ""} { set win [::merged::WinFor default] }
    if {$win eq "" || ![info exists ::merged::sources($win)]} { return {} }
    return [lmap src $::merged::sources($win) {lindex $src 0}]
}

# ::merged::SortOf base
#   The sort order, filter and chosen flag of the Game List showing `base`, as
#   {sortStr filter chosen}, or "" when no default view holds the database. The
#   board's previous/next game steps and the Menu's state follow the list's
#   order when it is open. `chosen` is whether that order's criteria differ
#   from the list's built-in one (::merged::defaultSort): File > Open takes the
#   list's first row only then, and leaves a database's autoload tag in charge
#   otherwise, as the legacy Game List did while it stayed on its built-in sort.
proc ::merged::SortOf {base} {
    set w [::merged::WinFor default]
    if {$w eq ""} { return "" }
    set bases [::merged::Bases $w]
    if {[lsearch -exact $bases $base] < 0} { return "" }
    set filter "dbfilter"
    foreach src [expr {[info exists ::merged::sources($w)] ? $::merged::sources($w) : {}}] {
        if {[lindex $src 0] == $base} { set filter [lindex $src 1]; break }
    }
    set crit [::mergedlist::FetchCriteria [::merged::Criteria $w]]
    if {![::mergedlist::Sortable $crit]} { set crit "" }
    set builtin [::merged::CriteriaOf $::merged::defaultSort]
    set chosen [expr {$crit ne "" && $crit ne $builtin}]
    return [list $crit $filter $chosen]
}

# ::merged::Total win
#   How many games the view holds now: the filters' games, not the databases'.
#   Each source keeps the count it was built with as the page's bound (a filter
#   can grow while the window is open and must still page in full), so the live
#   count is read from the filters here.
proc ::merged::Total {win} {
    if {![info exists ::merged::sources($win)]} { return 0 }
    set n 0
    foreach src [::merged::EffectiveSources $win] {
        lassign $src base filter bound
        if {[catch { sc_filter count $base $filter } live]} { set live $bound }
        incr n $live
    }
    return $n
}

# ::merged::Step win dir
proc ::merged::Step {win dir} {
    if {$dir > 0} {
        ::merged::Show $win page
    } else {
        ::merged::Show $win previous
    }
}

# ::merged::Show win op
#   Runs a cursor operation and draws what it returned. "previous" is a cursor
#   rather than a page, so the page is produced from it. A "page" past the
#   last one, or a "previous" from the first, draws nothing and leaves the page
#   on screen as it was.
proc ::merged::Show {win op} {
    if {![::merged::Alive $win]} { return }
    set state $::merged::state($win)
    set size [::merged::PageSize $win]
    set ::merged::page($win) $size
    if {$op eq "page"} {
        # Next page past the last one finds no rows. Taking that empty page
        # would push a cursor on the back stack, so Previous would need an
        # extra press to return (issue #743). An empty page is kept only as
        # the first page of a search that matched nothing.
        set had [llength [dict get $state back]]
        lassign [::mergedlist::Page $state $size] rows next
        if {![llength $rows] && $had} { return }
        set state $next
    } elseif {$op eq "redraw"} {
        # The page on screen again, from where it started: what an action that
        # changed the data under the list needs, so it does not jump a page on.
        lassign [::mergedlist::Page [::mergedlist::Rewind $state] $size] rows state
    } else {
        set prev [::mergedlist::Previous $state]
        if {![llength $prev]} { return }
        set state $prev
        lassign [::mergedlist::Page $state $size] rows state
    }
    set ::merged::state($win) $state
    set ::merged::rows($win) $rows
    ::merged::Draw $win $rows
}

# ::merged::Resized win
#   The list changed size. Auto's page is defined by that size, so it is
#   recomputed and the page on screen is produced again from the row it starts
#   at; the columns are measured again as well.
proc ::merged::Resized {win} {
    if {![info exists ::merged::state($win)]} { return }
    set list $win.body.list
    set size "[winfo width $list]x[winfo height $list]"
    if {[info exists ::merged::size($win)] && $::merged::size($win) eq $size} { return }
    set ::merged::size($win) $size
    if {$::merged::pagerMode eq "auto"} {
        ::merged::Repage $win
    } else {
        ::merged::Draw $win [expr {[info exists ::merged::rows($win)] ? $::merged::rows($win) : {}}]
    }
}

# ::merged::Repage win
#   Produces the page on screen again with the size it should now have, without
#   losing the reader's place: the row the page starts at is where it starts at.
proc ::merged::Repage {win} {
    if {![info exists ::merged::state($win)]} { return }
    if {![::merged::Alive $win]} { return }
    set size [::merged::PageSize $win]
    set ::merged::page($win) $size
    set state [dict replace [::mergedlist::Rewind $::merged::state($win)] page $size]
    lassign [::mergedlist::Page $state $size] rows state
    set ::merged::state($win) $state
    set ::merged::rows($win) $rows
    ::merged::Draw $win $rows
}

# ::merged::PageSize win
#   How many rows the next page holds: the rows that fit (auto), the whole
#   result (all), or the reader's number (custom).
proc ::merged::PageSize {win} {
    switch -- $::merged::pagerMode {
        all {
            set n [::merged::Total $win]
            return [expr {$n > 0 ? $n : 1}]
        }
        custom {
            return [expr {$::merged::pagerCustom > 0 ? $::merged::pagerCustom : 100}]
        }
        default {
            return [::merged::AutoRows $win]
        }
    }
}

# ::merged::AutoRows win
#   The rows that fit the list as it is now. The list's height includes the
#   heading row, which holds no game: a page counted from the whole height asks
#   for one row more than fits and the last of them is clipped. Before the window
#   is mapped there is no height to read, and the old default is used until the
#   first resize.
proc ::merged::AutoRows {win} {
    set list $win.body.list
    set h 0
    catch { set h [winfo height $list] }
    if {$h <= 1} { return 100 }
    set rh [::merged::RowHeight $list]
    set n [expr {int(floor(($h - [::merged::HeadingHeight $list]) / double($rh)))}]
    if {$n < 1} { set n 1 }
    return $n
}

# ::merged::HeadingHeight list
#   How much of the list's height the heading takes. The first row is drawn
#   immediately below it, so the y of that row's box is the heading's height.
#   A list with no row in it gives nothing to measure, and the heading is about
#   as tall as a row: a page sized now (a view that opened empty and is refined
#   to a result) must not count the heading as one of its rows.
proc ::merged::HeadingHeight {list} {
    set first [lindex [$list children {}] 0]
    if {$first eq ""} { return [::merged::RowHeight $list] }
    set box {}
    catch { set box [$list bbox $first] }
    # A row scrolled out of view has no box: the heading is about a row tall.
    if {[llength $box] != 4} { return [::merged::RowHeight $list] }
    set y [lindex $box 1]
    return [expr {$y > 0 ? $y : 0}]
}

# ::merged::RowHeight list
#   One row's height in the list: the height of a row it holds, or the style's
#   row height when it holds none.
proc ::merged::RowHeight {list} {
    set first [lindex [$list children {}] 0]
    if {$first ne ""} {
        set box [$list bbox $first]
        if {[llength $box] == 4 && [lindex $box 3] > 1} { return [lindex $box 3] }
    }
    set rh 0
    catch { set rh [ttk::style lookup Treeview -rowheight] }
    if {$rh < 1} {
        set rh [expr {[font metrics [::merged::FontOf $list] -linespace] + 2}]
    }
    return [expr {$rh > 0 ? $rh : 20}]
}

# ::merged::PagerMode win mode
#   The reader picked a pager mode. It is an application option: every view and
#   the next start use it too.
proc ::merged::PagerMode {win mode} {
    set ::merged::pagerMode $mode
    # Every view uses the mode, so every open one is paged by it.
    set wins $win
    foreach key [dict keys $::merged::views] {
        set w [dict get $::merged::views $key]
        if {$w ne $win && [winfo exists $w]} { lappend wins $w }
    }
    foreach w $wins {
        if {[info exists ::merged::state($w)]} { ::merged::Repage $w }
    }
}

# ::merged::AskRows win
#   Asks for a page size and switches to it. Nothing is changed on Cancel or on
#   anything that is not a positive number.
proc ::merged::AskRows {win} {
    set d .mergedRows
    if {[winfo exists $d]} { destroy $d }
    ::win::createDialog $d
    wm title $d "scidCommunity: [::tr MergedPagerCustomAsk]"
    ttk::label $d.label -text [::tr MergedPagerRows]
    ttk::entry $d.entry -width 10
    $d.entry insert 0 $::merged::pagerCustom
    ttk::button $d.ok -text OK -command [list ::merged::AskRowsDone $win $d]
    ttk::button $d.cancel -text [::tr Cancel] -command [list destroy $d]
    grid $d.label -row 0 -column 0 -columnspan 2 -sticky w -pady {0 6}
    grid $d.entry -row 1 -column 0 -sticky w
    grid $d.ok $d.cancel -row 2 -column 0 -columnspan 2 -sticky e -pady {8 0}
    bind $d <Return> [list ::merged::AskRowsDone $win $d]
    bind $d <Escape> [list destroy $d]
    focus $d.entry
    grab $d
}

# ::merged::AskRowsDone win dialog
proc ::merged::AskRowsDone {win d} {
    set text [string trim [$d.entry get]]
    set n 0
    if {[catch {scan $text %d n}]} { set n 0 }
    if {$n > 0} {
        set ::merged::pagerCustom $n
        ::merged::PagerMode $win custom
    }
    destroy $d
}

# ::merged::FontOf list ?heading?
#   The font the list (or its headings) is drawn in, for measuring a column.
proc ::merged::FontOf {list {heading 0}} {
    set style [expr {$heading ? "Treeview.Heading" : "Treeview"}]
    set font ""
    catch { set font [ttk::style lookup $style -font] }
    if {$font eq ""} { catch { set font [ttk::style lookup Treeview -font] } }
    if {$font eq ""} { set font TkDefaultFont }
    return $font
}

# ::merged::Draw win rows
proc ::merged::Draw {win rows} {
    variable fields
    set list $win.body.list
    # Re-selecting what survives the redraw keeps the keyboard where it was: an
    # action on a row must not also clear the selection the user just made.
    set keep [$list selection]
    set pageIds {}
    foreach row $rows { lappend pageIds "[lindex $row 0]:[lindex $row 1]" }
    $list delete [$list children {}]
    foreach row $rows {
        lassign $row base idx ginfo deleted
        set id "$base:$idx"
        set vals {}
        for {set i 0} {$i <= 24} {incr i} {
            if {$i == 24} {
                lappend vals [::file::BaseName $base]
            } elseif {$i == 1 && [lindex $ginfo 1] eq "=-="} {
                lappend vals "\u00bd-\u00bd"
            } else {
                lappend vals [lindex $ginfo $i]
            }
        }
        $list insert {} end -id $id -values $vals
        if {$deleted eq "D"} { $list item $id -tags deleted }
    }
    # Restore the persistent multi-page selection where it is visible on this
    # page; without one, whatever the reader had selected and survived the
    # redraw stays selected.
    set ms [expr {[info exists ::merged::multiSel($win)] ? $::merged::multiSel($win) : {}}]
    set sel {}
    if {[llength $ms]} {
        foreach id $pageIds {
            if {[lsearch -exact $ms $id] >= 0} { lappend sel $id }
        }
    } else {
        foreach id $keep {
            if {[$list exists $id]} { lappend sel $id }
        }
    }
    if {[llength $sel]} { $list selection set $sel }

    ::merged::UpdatePager $win
    ::merged::UpdateFilterState $win

    # The games the list holds are the filters' games, not the databases': a
    # search that matched a subset must say so. (The source's own total stays the
    # database size - it only bounds a page - so a filter that grows while the
    # window is open is still paged in full.)
    $win.foot.status configure -text [format [::tr MergedStatus] \
        [llength $::merged::sources($win)] [::merged::Total $win] [llength $rows]]
    if {[info exists ::merged::statsOpen($win)] && $::merged::statsOpen($win)} {
        catch { ::merged::UpdateStats $win }
    }
}

# ::merged::UpdatePager win
#   The pager's own line and the mode control say what page this is and how many
#   rows a page holds.
proc ::merged::UpdatePager {win} {
    set total [::merged::Total $win]
    set size [expr {[info exists ::merged::page($win)] ? $::merged::page($win) : 100}]
    set pages 1
    if {$size > 0} { set pages [expr {int(ceil(double($total) / $size))}] }
    if {$pages < 1} { set pages 1 }
    set cur 1
    if {[info exists ::merged::state($win)]} {
        # The cursor stack holds the start of the page on screen and of each
        # page before it, so its length is the page number.
        catch { set cur [llength [dict get $::merged::state($win) back]] }
    }
    if {$cur < 1} { set cur 1 }
    if {$cur > $pages} { set cur $pages }
    $win.foot.pos configure -text [format [::tr MergedPagerPage] $cur $pages]
    switch -- $::merged::pagerMode {
        all { $win.foot.mode configure -text [::tr MergedPagerAll] }
        custom { $win.foot.mode configure -text \
            [format [::tr MergedPagerCustom] $size] }
        default { $win.foot.mode configure -text \
            [format [::tr MergedPagerAuto] $size] }
    }
}

# ::merged::Press win x y / ::merged::Release win x y state
#   A drag on a column separator gives that column the width the reader chose;
#   dragging a heading moves the column; a click on a heading orders the list
#   by it (Ctrl-click adds it to the columns already sorting). Each of those
#   is remembered in the window's layout.
proc ::merged::Press {win x y} {
    set list $win.body.list
    set ::merged::pressRegion($win) ""
    set ::merged::pressTag($win) ""
    set ::merged::pressColumn($win) ""
    catch { set ::merged::pressRegion($win) [$list identify region $x $y] }
    catch { set ::merged::pressColumn($win) [$list identify column $x $y] }
    if {$::merged::pressColumn($win) ne ""} {
        catch { set ::merged::pressTag($win) \
            [$list column $::merged::pressColumn($win) -id] }
    }
}

proc ::merged::Release {win x y {state 0}} {
    variable tagIndex
    set list $win.body.list
    if {[info exists ::merged::pressRegion($win)]} {
        set region $::merged::pressRegion($win)
        set tag [expr {[info exists ::merged::pressTag($win)] ? $::merged::pressTag($win) : ""}]
        set layout [::merged::LayoutOf $win]
        ::merged::EnsureLayout $layout
        if {$region eq "separator" && $tag ne "" && [dict exists $tagIndex $tag]} {
            set idx [dict get $tagIndex $tag]
            lset ::merged_ColWidth($layout) $idx [$list column $tag -width]
        } elseif {$region eq "heading" && $tag ne "" && [dict exists $tagIndex $tag]} {
            set from $::ttk::treeview::State(activeHeading)
            set col [$list identify column $x $y]
            if {$from ne "" && $col ne ""} {
                if {$from ne $col} {
                    set fromIdx ""
                    set toIdx ""
                    catch {
                        set fromIdx [dict get $tagIndex [$list column $from -id]]
                        set toIdx [dict get $tagIndex [$list column $col -id]]
                    }
                    if {$fromIdx ne "" && $toIdx ne ""} {
                        set order $::merged_ColOrder($layout)
                        set fp [lsearch -exact $order $fromIdx]
                        set tp [lsearch -exact $order $toIdx]
                        if {$fp >= 0 && $tp >= 0} {
                            set order [lreplace $order $fp $fp]
                            set order [linsert $order $tp $fromIdx]
                            set ::merged_ColOrder($layout) $order
                            ::merged::ApplyLayout $win
                        }
                    }
                } else {
                    set ctrl 0
                    if {!$::macOS} { set ctrl [expr {$state & 0x04}] } else { set ctrl [expr {$state & 0x0c}] }
                    ::merged::SortBy $win $tag [expr {$ctrl ? 1 : 0}]
                }
            }
        }
        unset -nocomplain ::merged::pressRegion($win)
        unset -nocomplain ::merged::pressColumn($win)
        unset -nocomplain ::merged::pressTag($win)
    }
    catch { ttk::treeview::Release $list $x $y }
    # Keep the cross-page selection in step with the click: a plain click
    # starts a new selection, Ctrl or Shift keeps the games selected on other
    # pages and adds the ones selected on this one.
    if {[info exists ::merged::multiSel($win)]} {
        set isShift [expr {$state & 1}]
        set isCtrl [expr {$state & 4}]
        if {!$isShift && !$isCtrl} {
            set ::merged::multiSel($win) [$list selection]
        } else {
            set off {}
            foreach item $::merged::multiSel($win) {
                if {![$list exists $item]} { lappend off $item }
            }
            set ::merged::multiSel($win) [concat $off [$list selection]]
        }
    }
}

# ::merged::FitColumns win
#   Puts the layout's column widths and anchors back on the treeview. A drag
#   has already been written into the layout by Release, so it is not lost.
proc ::merged::FitColumns {win} {
    ::merged::ApplyLayout $win
}

# ::merged::ReleaseCaches win
#   Releases the sort caches the window created for its databases.
proc ::merged::ReleaseCaches {win} {
    if {[info exists ::merged::held($win)]} {
        dict for {base crit} $::merged::held($win) {
            catch { sc_base sortcache $base release $crit }
        }
    }
    unset -nocomplain ::merged::held($win)
    unset -nocomplain ::merged::crit($win)
}

# ::merged::Parts id
#   A row id "<base>:<gamenum>_<ply>" as a {base gamenum ply} triple. Rows are
#   passed around as ids on purpose: a list of one triple reads back as three
#   scalars, so a triple-list cannot survive a Tcl round trip.
proc ::merged::Parts {id} {
    lassign [split $id ":"] base idx
    lassign [split $idx "_"] gnum ply
    return [list $base $gnum $ply]
}

# ::merged::NameOf base
#   The file a database handle names now, or "" when it names nothing.
proc ::merged::NameOf {base} {
    # The database's own name, or its file name without the extension: a row
    # says which database a game came from, not what kind of file that is.
    if {[catch {::file::BaseName $base} name]} { return "" }
    return $name
}

# ::merged::Selection win
#   The selected row ids: the rows selected on the page on screen and the rows
#   selected on other pages (the persistent multi-page selection), less the rows
#   whose database was closed (and its handle perhaps given to another) since
#   the window opened: an action on those would land in the wrong database.
proc ::merged::Selection {win} {
    # The persistent selection carries the reader's click order and every row
    # chosen on pages that are not on screen; the toolbar selection is what is
    # visible, added when it is not already named.
    set seen {}
    if {[info exists ::merged::multiSel($win)]} {
        foreach id $::merged::multiSel($win) {
            if {[lsearch -exact $seen $id] < 0} { lappend seen $id }
        }
    }
    foreach id [$win.body.list selection] {
        if {[lsearch -exact $seen $id] < 0} { lappend seen $id }
    }
    set keep {}
    set stale 0
    foreach id $seen {
        set base [lindex [::merged::Parts $id] 0]
        # The database's file, not its displayed name: two databases can carry
        # the same name, and a handle that was closed can be given to another.
        set same 0
        if {[info exists ::merged::paths($win)] && [dict exists $::merged::paths($win) $base]} {
            set was [dict get $::merged::paths($win) $base]
            catch { set same [expr {[::dbselect::PathOf $base] eq $was}] }
        }
        if {$same} {
            lappend keep $id
        } else {
            set stale 1
        }
    }
    if {$stale} {
        tk_messageBox -parent $win -icon warning -type ok -title scidCommunity \
            -message [::tr MergedStaleDatabase]
    }
    return $keep
}

# ::merged::LoadGame win
#   Loads the game the selected row names, from the database the row names.
proc ::merged::LoadGame {win} {
    set sel [::merged::Selection $win]
    if {![llength $sel]} { return }
    lassign [::merged::Parts [lindex $sel 0]] base gnum ply
    ::file::SwitchToBase $base 0
    catch { ::game::Load $gnum $ply }
}

# ::merged::PgnOf base gnum
#   One game as PGN text. sc_game reads the current database, so that is set
#   first; the caller puts it back.
proc ::merged::PgnOf {base gnum} {
    if {[sc_base current] != $base} { ::file::SwitchToBase $base 0 }
    # push/pop keep the base's current game, its unsaved edits and its number:
    # a bare load would replace the reader's game with the row's.
    sc_game push
    try {
        sc_game load $gnum
        return [sc_game pgn -width 75 -symbols $::pgn::symbolicNags \
            -indentVar $::pgn::indentVars -indentCom $::pgn::indentComments \
            -space $::pgn::moveNumberSpaces -format plain -column $::pgn::columnFormat \
            -markCodes $::pgn::stripMarks]
    } finally {
        sc_game pop
    }
}

# ::merged::Text rows
#   The PGN text of several rows, in list order, with the current database and
#   game put back afterwards: copying out of a merged list must not move the
#   reader to another database.
proc ::merged::Text {rows} {
    set was [sc_base current]
    set out {}
    try {
        foreach id $rows {
            lassign [::merged::Parts $id] base gnum ply
            lappend out [::merged::PgnOf $base $gnum]
        }
    } finally {
        catch { ::file::SwitchToBase $was 0 }
    }
    return $out
}

# ::merged::SetFlags win cmd
#   Delete (cmd=set) or undelete (cmd=unset) the selected rows, each in its own
#   database.
proc ::merged::SetFlags {win cmd} {
    set ids [::merged::Selection $win]
    if {![llength $ids]} { return }
    set touched {}
    set failed 0
    set why ""
    foreach id $ids {
        lassign [::merged::Parts $id] base gnum ply
        if {[catch { sc_base gameflag $base $gnum $cmd del } err]} {
            # A read-only database refuses the flag: say so rather than redraw as
            # though it had worked.
            incr failed
            set why $err
        }
        lappend touched $base
    }
    if {$failed} {
        tk_messageBox -parent $win -icon warning -type ok -title scidCommunity \
            -message [format [::tr MergedFlagFailed] $failed [llength $ids] $why]
    }
    set ::merged::multiSel($win) {}
    foreach base [lsort -unique $touched] { catch { ::notify::DatabaseModified $base } }
    ::merged::Show $win redraw
}

# ::merged::Export win
#   The selected games to one PGN file, in the order the list shows them.
proc ::merged::Export {win} {
    set rows [::merged::Selection $win]
    if {![llength $rows]} { return }
    set fName [tk_getSaveFile -initialdir $::initialDir(base) \
        -filetypes {{ {PGN} {.pgn} }} -title [::tr GlistExportSelected]]
    if {$fName eq ""} { return }
    if {[file extension $fName] eq ""} { append fName ".pgn" }
    progressWindow scidCommunity [::tr GlistExportSelected] [::tr Cancel]
    set err [catch {
        set fp [open $fName w]
        try {
            foreach text [::merged::Text $rows] {
                puts $fp $text
                puts $fp ""
            }
        } finally {
            close $fp
        }
    }]
    closeProgressWindow
    if {$err && $::errorCode ne $::ERROR::UserCancel} { ERROR::MessageBox }
}

# ::merged::Popup win x y absX absY
#   The right-click menu of a row; over a heading it is the header menu that
#   configures the column and the layout.
proc ::merged::Popup {win x y absX absY} {
    set list $win.body.list
    set region ""
    catch { set region [$list identify region $x $y] }
    if {$region eq "heading"} {
        set col ""
        catch { set col [$list identify column $x $y] }
        if {$col eq ""} { return }
        set tag ""
        catch { set tag [$list column $col -id] }
        if {$tag ne ""} { ::merged::HeaderPopup $win $tag $absX $absY }
        return
    }
    set item ""
    catch { set item [$list identify row $x $y] }
    if {$item ne "" && [lsearch -exact [$list selection] $item] < 0} {
        $list selection set $item
        set ::merged::multiSel($win) [list $item]
    }
    set sel [::merged::Selection $win]
    if {![llength $sel]} { return }
    set n [llength $sel]
    lassign [::merged::SelectionByBase $win] bases byBase
    set firstId [lindex $sel 0]
    lassign [::merged::Parts $firstId] fBase fGnum fPly

    set m $win.menu
    if {![winfo exists $m]} {
        menu $m -tearoff 0
    }
    $m delete 0 end
    foreach sub {merge copy strip filter exp} {
        if {[winfo exists $m.$sub]} { destroy $m.$sub }
    }
    if {$n == 1} {
        $m add command -label [::tr LoadGame] -command [list ::merged::LoadGame $win]
        $m add command -label [::tr MergedCopyPgn] -command [list ::merged::Copy $win]
        $m add command -label [::tr PgnOpenInViewer] \
            -command [list ::pgnviewer::new $fBase $fGnum $fPly]
        $m add command -label [::tr MergeGame] \
            -command [list mergeGame $fBase $fGnum]
    }
    menu $m.merge -tearoff 0
    menu $m.copy -tearoff 0
    if {$n == 1} {
        foreach i [sc_base list] {
            if {[sc_base isReadOnly $i]} { continue }
            $m.merge add command -label "$i [::file::BaseName $i]" \
                -command [list ::game::mergeInBase $fBase $i $fGnum]
        }
        $m add cascade -label [::tr GlistMergeGameInBase] -menu $m.merge
    }
    foreach i [sc_base list] {
        if {[sc_base isReadOnly $i]} { continue }
        set any 0
        foreach b $bases { if {$b != $i} { set any 1; break } }
        if {!$any} { continue }
        $m.copy add command -label "$i [::file::BaseName $i]" \
            -command [list ::merged::CopyGamesTo $win $i]
    }
    $m add cascade -label [::tr CopyGameTo] -menu $m.copy
    if {$n >= 1} {
        $m add command -label [::tr BatchAnnotate] \
            -command [list ::merged::BatchAnnotate $win]
    }
    set lichEntries 0
    foreach b $bases {
        set items [dict get $byBase $b]
        set nums [::lichstudy::selectionNumbers $items]
        if {![llength $nums]} { continue }
        if {!$lichEntries} { $m add separator }
        set label [format [::tr LichessStudyPublishGames] [llength $nums]]
        if {[llength $bases] > 1} {
            set label "[::file::BaseName $b]: $label"
        }
        $m add command -label $label \
            -command [list ::lichstudy::publishGames $b $nums]
        incr lichEntries
    }
    menu $m.strip -tearoff 0
    foreach {label key} [list \
        EditStripComments comments \
        EditStripCommentsNotAnnos commentsnonag \
        EditStripVars variations \
        EditStripAll all] {
        $m.strip add command -label [::tr $label] \
            -command [list ::merged::StripSelection $win $key]
    }
    set stripLabel [::tr EditStrip]
    if {$n > 1} { set stripLabel "$stripLabel ($n)" }
    $m add cascade -label $stripLabel -menu $m.strip

    set is_del 1
    foreach id $sel {
        lassign [::merged::Parts $id] b g p
        if {[catch { sc_base gameflag $b $g get del } flag] || !$flag} {
            set is_del 0
            break
        }
    }
    set delLabel [expr {$is_del ? [::tr UndeleteGame] : [::tr DeleteGame]}]
    if {$n > 1} { set delLabel "$delLabel ($n)" }
    $m add command -label $delLabel \
        -command [list ::merged::SetFlags $win [expr {$is_del ? "unset" : "set"}]]

    $m add separator
    menu $m.filter -tearoff 0
    $m.filter add command -label [::tr SearchReset] \
        -command [list ::merged::FilterReset $win]
    $m.filter add command -label [::tr SearchNegate] \
        -command [list ::merged::FilterNegateAction $win]
    $m.filter add separator
    if {$n == 1} {
        $m.filter add command -label [::tr GlistRemoveGameAndAboveFromFilter] \
            -command [list ::merged::RemoveRowFromFilter $win $firstId -]
        $m.filter add command -label [::tr GlistRemoveThisGameFromFilter] \
            -command [list ::merged::RemoveRowFromFilter $win $firstId ""]
        $m.filter add command -label [::tr GlistRemoveGameAndBelowFromFilter] \
            -command [list ::merged::RemoveRowFromFilter $win $firstId +]
    } else {
        $m.filter add command -label [::tr GlistRemoveSelectedFromFilter] \
            -command [list ::merged::RemoveSelection $win]
    }
    $m.filter add separator
    $m.filter add command -label [::tr GlistDeleteAllGames] \
        -command [list ::merged::SetFlagsAll $win set]
    $m.filter add command -label [::tr GlistUndeleteAllGames] \
        -command [list ::merged::SetFlagsAll $win unset]
    $m add cascade -label [::tr Filter] -menu $m.filter

    menu $m.exp -tearoff 0
    $m.exp add command -label [::tr ToolsExpFilter] \
        -command [list ::merged::FilterExport $win]
    $m.exp add command -label [::tr GlistExportSelected] \
        -command [list ::merged::Export $win]
    $m.exp add separator
    foreach i [sc_base list] {
        if {[sc_base isReadOnly $i]} { continue }
        if {[lsearch -exact [::merged::Bases $win] $i] >= 0} { continue }
        $m.exp add command -label "$i [::file::BaseName $i]" \
            -command [list ::merged::CopyGamesFilter $win $i]
    }
    $m add cascade -label [::tr CopyGames] -menu $m.exp

    $m add separator
    $m add checkbutton -variable ::merged_FindBar([::merged::LayoutOf $win]) \
        -label [::tr FindBar] -command [list ::merged::ShowFindBar $win]
    set base ""
    catch { set base [sc_base current] }
    set gnum 0
    catch { set gnum [sc_game number] }
    if {$gnum != 0 && [lsearch -exact [::merged::Bases $win] $base] >= 0} {
        $m add command -label [::tr FindCurrentGame] \
            -command [list ::merged::FindCurrentGame $win]
    } else {
        $m add command -label [::tr FindCurrentGame] -state disabled
    }
    tk_popup $m $absX $absY
}

# ::merged::NegateStack win
#   The right-click Negate: the chain turned over by De Morgan's dual, every
#   search step inverted and every join swapped. A second Negate is the chain it
#   started from. The games the reader removed stay removed - they are steps of
#   the chain and Negate does not touch them. This is a property of the view's
#   chain, not an operation on a database's filter.
proc ::merged::NegateStack {win} {
    set id [::merged::SetOf $win]
    if {$id eq ""} {
        tk_messageBox -parent $win -icon info -title scidCommunity \
            -message [::tr MergedNoSet]
        return
    }
    ::merged::StripEdit $win [::stack::Negate [::searchsets::Stack $id]]
}

# ::merged::ExcludeSelection win
#   The selected rows as a removal step of the view's chain: the games the
#   reader picks stop being part of the result, and the step stays in the chain
#   where a fork inherits it and where it can be dropped again.
proc ::merged::ExcludeSelection {win} {
    set id [::merged::SetOf $win]
    if {$id eq ""} {
        tk_messageBox -parent $win -icon info -title scidCommunity \
            -message [::tr MergedNoSet]
        return
    }
    set rows [::merged::Selection $win]
    if {![llength $rows]} { return }
    set games {}
    foreach id2 $rows {
        lassign [::merged::Parts $id2] base gnum ply
        lappend games [list $base $gnum]
    }
    # The full stored chain, for the same reason the other chain actions use it:
    # StripEdit publishes what it is given, so a chain cut at the walk cursor would
    # delete the steps past it. The removal is appended after them and only it is
    # re-run - and, like every other edit to the chain, publishing it ends the walk:
    # the reader is shown the whole chain without those games, not the step they
    # were looking at.
    ::merged::StripEdit $win \
        [concat [::searchsets::Stack $id] [list [::stack::RemoveStep $games]]]
}

# ::merged::Membership win
#   The view's databases, edited in the database picker itself: the same list,
#   the same rows, offered without the views tab, with the databases the view
#   already holds ticked. OK makes the ticked set the view's membership: a
#   database that is new to the view joins and has the view's stack applied
#   inside it, an unticked one leaves and its filters go back.
proc ::merged::Membership {win} {
    set id [::merged::SetOf $win]
    if {$id eq ""} {
        tk_messageBox -parent $win -icon info -title scidCommunity \
            -message [::tr MergedNoSet]
        return
    }
    set paths {}
    foreach base [::searchsets::Bases $id] {
        catch { lappend paths [::dbselect::PathOf $base] }
    }
    set ::merged::memberTarget [dict create kind databases paths $paths]
    ::dbselect::Open ::merged::memberTarget -parent $win -tabs databases \
        -select $paths -requirechange 1 -remember 0 \
        -title [format "%s \u00b7 %s" [::tr MergedMembersTitle] \
                    [format [::tr MergedViewTitle] [::searchsets::Number $id]]] \
        -command [list ::merged::MembershipApply $win $id]
}

# ::merged::MembershipApply win id
#   What the picker's OK means here: the ticks it left behind are the view's
#   databases. Arrivals first, because a departure can empty the set, and with it
#   the stack an arrival has to replay; the notification each one sends redraws
#   the view. An arrival that cannot join (a file that will not open, a replay
#   that fails or is stopped) is reported where it fails and holds the departures
#   back; arrivals that had already joined stay, so the view may end up with
#   some of what was asked for.
proc ::merged::MembershipApply {win id} {
    if {[::searchsets::Get $id] eq ""} { return }
    set chosen {}
    foreach path [dict get $::merged::memberTarget paths] {
        lappend chosen [::dbselect::CanonKey $path]
    }
    set held {}
    foreach base [::searchsets::Bases $id] {
        set path ""
        catch { set path [::dbselect::PathOf $base] }
        lappend held $base $path
    }
    # Arrivals first. A database leaving can be the set's last one, and the set
    # going takes with it the stack an arrival has to replay.
    set failed 0
    foreach path [dict get $::merged::memberTarget paths] {
        set key [::dbselect::CanonKey $path]
        set member 0
        foreach {base was} $held {
            if {[::dbselect::CanonKey $was] eq $key} { set member 1; break }
        }
        if {$member} { continue }
        # A file that is not open is opened here, as a search opens one, and the
        # stack is replayed into the database it turned out to be.
        set resolved [::dbselect::Resolve [dict create kind databases paths [list $path]]]
        set ids [dict get $resolved ids]
        if {![llength $ids]} {
            ::search::reportOpenFailures_ $win [dict get $resolved failed]
            set failed 1
            continue
        }
        set base [lindex $ids 0]
        set filter [::search::MemberFilter_ $id $base]
        if {$filter eq ""} { set failed 1; continue }
        if {![::searchsets::AddSource $id $base $filter]} {
            catch { sc_filter release $base $filter }
        }
    }
    # What the ticks did not keep goes now, with the stack already replayed into
    # what they added.
    # A member that could not join holds the departures back: they would
    # otherwise take the last database, and the view with it, for nothing.
    if {!$failed && [::searchsets::Get $id] ne ""} {
        foreach {base path} $held {
            if {[lsearch -exact $chosen [::dbselect::CanonKey $path]] < 0} {
                ::searchsets::PruneSource $id $base 1
            }
        }
    }
}

# ---------------------------------------------------- find bar and filters --

# ::merged::FilterText filterSz gameSz
#   How the legacy game list described a filter: "no games", "all / N" or
#   "n / N".
proc ::merged::FilterText {filterSz gameSz} {
    if {$gameSz == 0} { return [::tr noGames] }
    if {$gameSz == $filterSz} {
        return "[::tr all] / [::utils::thousands $gameSz 100000]"
    }
    return "[::utils::thousands $filterSz 100000] / [::utils::thousands $gameSz 100000]"
}

# ::merged::FilterTextOf ?base?
#   The filter text of a database's own filter, as the graphs, the piece tracker
#   and the switcher show it: "all / N" or "n / N".
proc ::merged::FilterTextOf {{base ""}} {
    if {$base eq ""} {
        catch { set base [sc_base current] }
    }
    set filterSz 0
    set gameSz 0
    if {$base ne ""} {
        catch { lassign [sc_filter sizes $base dbfilter] filterSz gameSz }
    }
    return [::merged::FilterText $filterSz $gameSz]
}

# ::merged::UpdateFilterState win
#   Keeps the find bar's size and reset control and the toolbar's show filter
#   flag in step with what the view holds.
proc ::merged::UpdateFilterState {win} {
    if {![info exists ::merged::sources($win)]} { return }
    if {[winfo exists $win.find.size]} {
        set total 0
        foreach src [::merged::EffectiveSources $win] {
            set base [lindex $src 0]
            if {![catch { sc_base numGames $base } n]} { incr total $n }
        }
        set shown [::merged::Total $win]
        $win.find.size configure -text [::merged::FilterText $shown $total]
        $win.find.reset configure -state [expr {$shown == $total ? "disabled" : "normal"}]
        if {[winfo exists $win.search.filter]} {
            set im [expr {$shown == $total ? "tb_search_on" : "tb_search_off"}]
            $win.search.filter configure -image $im
        }
    }
    if {[winfo exists $win.search.export]} {
        catch { $win.search.export configure -state \
            [expr {[::merged::Total $win] > 0 ? "normal" : "disabled"}] }
    }
    if {[winfo exists $win.search.boardFilter]} {
        set on [expr {[info exists ::merged::posMask($win)] && $::merged::posMask($win)}]
        catch { $win.search.boardFilter configure -image tb_BoardMask }
        if {$on} { catch { $win.search.boardFilter state pressed } }
    }
}

# ::merged::ShowFindBar win ?show?
#   Shows or hides the find bar; with `show` empty it redraws the state the
#   layout asks for, with "toggle" it flips it.
proc ::merged::ShowFindBar {win {show ""} {nofocus 0}} {
    set layout [::merged::LayoutOf $win]
    ::merged::EnsureLayout $layout
    if {$show eq "toggle"} {
        set show [expr {$::merged_FindBar($layout) ? 0 : 1}]
    }
    if {$show ne ""} { set ::merged_FindBar($layout) [expr {$show ? 1 : 0}] }
    if {![winfo exists $win.find]} { return }
    if {$::merged_FindBar($layout)} {
        if {[winfo manager $win.find] eq ""} {
            catch { pack $win.find -fill x -side top -before $win.body }
        }
        if {!$nofocus} {
            catch { focus $win.find.text }
            catch { $win.find.text selection range 0 end }
        }
    } else {
        catch { pack forget $win.find }
        if {!$nofocus} { catch { focus $win.body.list } }
    }
}

# ::merged::FindAct win dir
#   The find bar's go button (dir "awe": the free-text filter) and its next
#   (1) and previous (0) buttons: finds the next row whose White, Black, Event
#   or Site holds the text, or the game numbered by an integer.
proc ::merged::FindAct {win dir} {
    set entry $win.find.text
    set txt [$entry get]
    catch { $entry configure -style {} }
    if {$dir eq "awe"} {
        ::merged::Awesome $win $txt
        catch { $entry selection range 0 end }
        return
    }
    if {$txt eq ""} { return }
    catch { busyCursor $win }
    set found ""
    if {[string is integer -strict $txt]} {
        set found [::merged::FindByNumber $win $txt]
    } else {
        set found [::merged::FindByText $win $txt $dir]
    }
    if {$found eq ""} {
        catch { $entry configure -style Error.TEntry }
    } else {
        ::merged::SeekRow $win $found
    }
    catch { unbusyCursor $win }
}

# ::merged::RowId row
#   A mergedlist row as the treeview's row id.
proc ::merged::RowId {row} {
    return "[lindex $row 0]:[lindex $row 1]"
}

# ::merged::ScanRows win body
#   Calls body with each row id of the view, in the view's order, one page at
#   a time. body's result `break` stops the scan.
proc ::merged::ScanRows {win body} {
    set size 200
    set state [::mergedlist::Create [::merged::EffectiveSources $win] \
        [::merged::Criteria $win] $size]
    set idx 0
    while {1} {
        lassign [::mergedlist::Page $state $size] rows state
        if {![llength $rows]} { break }
        foreach row $rows {
            if {[uplevel 1 [list apply [list {idx id} $body] $idx [::merged::RowId $row]]] eq "break"} {
                return $idx
            }
            incr idx
        }
    }
    return $idx
}

# ::merged::RowMatches row text
proc ::merged::RowMatches {row text} {
    set ginfo [lindex $row 2]
    foreach i {3 5 8 10} {
        if {[string first [string tolower $text] [string tolower [lindex $ginfo $i]]] >= 0} {
            return 1
        }
    }
    return 0
}

# ::merged::FindByText win text dir
#   The row id of the next (dir 1) or previous (dir 0) row matching `text`,
#   starting from the current selection, or "".
proc ::merged::FindByText {win text dir} {
    set sel [lindex [$win.body.list selection] 0]
    if {$sel eq ""} {
        set s [lindex [::merged::Selection $win] 0]
        if {$s ne ""} { set sel $s }
    }
    set matches {}
    set cur -1
    set size 200
    set state [::mergedlist::Create [::merged::EffectiveSources $win] \
        [::merged::Criteria $win] $size]
    set idx 0
    while {1} {
        lassign [::mergedlist::Page $state $size] rows state
        if {![llength $rows]} { break }
        foreach row $rows {
            set id [::merged::RowId $row]
            if {$id eq $sel} { set cur $idx }
            if {[::merged::RowMatches $row $text]} { lappend matches [list $idx $id] }
            incr idx
        }
    }
    if {$dir > 0} {
        foreach m $matches {
            if {[lindex $m 0] > $cur} { return [lindex $m 1] }
        }
    } else {
        set pick ""
        foreach m $matches {
            if {[lindex $m 0] < $cur} { set pick [lindex $m 1] } else { break }
        }
        return $pick
    }
    return ""
}

# ::merged::FindByNumber win gnum
#   The first row of the view whose game number is `gnum`, or "".
proc ::merged::FindByNumber {win gnum} {
    set size 200
    set state [::mergedlist::Create [::merged::EffectiveSources $win] \
        [::merged::Criteria $win] $size]
    while {1} {
        lassign [::mergedlist::Page $state $size] rows state
        if {![llength $rows]} { break }
        foreach row $rows {
            lassign [::merged::Parts [::merged::RowId $row]] base g p
            if {$g == $gnum} { return [::merged::RowId $row] }
        }
    }
    return ""
}

# ::merged::FindGameRow win base gnum
#   The row id of `base`'s game `gnum`, or "" when the view does not hold it.
proc ::merged::FindGameRow {win base gnum} {
    set size 200
    set state [::mergedlist::Create [::merged::EffectiveSources $win] \
        [::merged::Criteria $win] $size]
    while {1} {
        lassign [::mergedlist::Page $state $size] rows state
        if {![llength $rows]} { break }
        foreach row $rows {
            lassign [::merged::Parts [::merged::RowId $row]] b g p
            if {$b == $base && $g == $gnum} { return [::merged::RowId $row] }
        }
    }
    return ""
}

# ::merged::SeekRow win id
#   Shows the page holding row `id` and selects it.
proc ::merged::SeekRow {win id} {
    set size [::merged::PageSize $win]
    if {$size < 1} { set size 100 }
    set state [::mergedlist::Create [::merged::EffectiveSources $win] \
        [::merged::Criteria $win] $size]
    while {1} {
        lassign [::mergedlist::Page $state $size] rows next
        if {![llength $rows]} { return 0 }
        set ids {}
        foreach row $rows { lappend ids [::merged::RowId $row] }
        if {[lsearch -exact $ids $id] >= 0} {
            set ::merged::state($win) $next
            set ::merged::rows($win) $rows
            set ::merged::multiSel($win) [list $id]
            catch { $win.body.list selection set {} }
            ::merged::Draw $win $rows
            return 1
        }
        set state $next
    }
}

# ::merged::FindCurrentGame win
#   The right-click entry: puts the list on the current board game when the
#   view holds it.
proc ::merged::FindCurrentGame {win} {
    set base ""
    catch { set base [sc_base current] }
    set gnum 0
    catch { set gnum [sc_game number] }
    if {$base eq "" || $gnum == 0} { return }
    if {[lsearch -exact [::merged::Bases $win] $base] < 0} { return }
    set id [::merged::FindGameRow $win $base $gnum]
    if {$id ne ""} { ::merged::SeekRow $win $id }
}

# ::merged::FindScale win value
#   The find bar's slider: goes to the part of the view the fraction names.
proc ::merged::FindScale {win value} {
    if {![info exists ::merged::sources($win)]} { return }
    set total [::merged::Total $win]
    if {$total < 1} { return }
    set target [expr {int(round($value * ($total - 1)))}]
    if {[info exists ::merged::scaleBusy($win)]} { return }
    set ::merged::scaleBusy($win) 1
    try {
        set size [::merged::PageSize $win]
        if {$size < 1} { set size 100 }
        set state [::mergedlist::Create [::merged::EffectiveSources $win] \
            [::merged::Criteria $win] $size]
        set seen 0
        while {1} {
            lassign [::mergedlist::Page $state $size] rows next
            if {![llength $rows]} { break }
            if {$seen + [llength $rows] > $target} {
                set ::merged::state($win) $next
                set ::merged::rows($win) $rows
                set ::merged::multiSel($win) {}
                ::merged::Draw $win $rows
                break
            }
            incr seen [llength $rows]
            set state $next
        }
    } finally {
        unset -nocomplain ::merged::scaleBusy($win)
    }
}

# ---- the free-text filter parser ("Awesome") ----
# Copied from the legacy game list: white carlsen, welo >2500, >2013,
# A00-B99, gnum 2000, + for OR. It builds the arguments of a header search.
proc ::merged::AweInit {} {
    global awe_guess awe_min awe_max
    set awe_guess {}
    set awe_min(-gnum) {0}
    set awe_max(-gnum) {999999999}
    set awe_min(-welo) {0}
    set awe_max(-welo) {3999}
    set awe_min(-belo) {0}
    set awe_max(-belo) {3999}
    set awe_min(-elo)  {0}
    set awe_max(-elo)  {3999}
    set awe_min(-eco)  {A00}
    set awe_max(-eco)  {E99z4}
    set awe_min(-date) {0000.00.00}
    set awe_max(-date) {2047.12.31}

    set ranged {}
    lappend ranged [list "-date" {(?:[0-9]{4}[.](?:0[0-9]|1[0-2])[.](?:[0-2][0-9]|3[0-1]))} ]
    lappend ranged [list "-date" {(?:1[8-9](?!00)[0-9]{2}|20(?!00)[0-9]{2})} ]
    lappend ranged [list "-elo" {(?:(?:[1-3][0-9]{3})|0)} ]
    lappend ranged [list "-gnum" {(?:[0-9]+)} ]
    lappend ranged [list "-eco" {(?:[A-E][0-9]{2}(?:[a-z](?:[1-4])?)?)} ]

    foreach guess $ranged {
        set prefix {^(?:(.*?)\s+)??(}
        set suffix {)(?:\s+(.*))?$}
        set r {[<>!]?}
        append r [lindex $guess 1]
        lappend awe_guess [list [lindex $guess 0] "$prefix$r$suffix"]
        set r {[!]?}
        append r [lindex $guess 1]
        append r {(?:-}
        append r [lindex $guess 1]
        append r {)?}
        lappend awe_guess [list [lindex $guess 0] "$prefix$r$suffix"]
    }
    lappend awe_guess [list "-name" \
      {^(?:(.*?)\s+)??([!]?[_,%"[:alnum:]]+)(?:\s+(.*))?$} ]
}

proc ::merged::AweGuess {txt} {
    global awe_guess
    if {![info exists awe_guess]} { ::merged::AweInit }
    regsub -all {(^|\s)>\s} $txt { >} txt
    regsub -all {(^|\s)<\s} $txt { <} txt
    regsub -all {(^|\s)!\s} $txt { !} txt
    regsub -all {(".*?) (.*?")} $txt {\1%%\2} txt
    set param(0) ""
    set val(0) ""
    set extra(0) "$txt"
    for {set np 1} {
      [regexp \
        {^(?:(.*?)\s+)??(gnum|player|white|black|welo|belo|elo|eco|date|event|site|variant)\s+(.+?)(?:\s+(.*))?$} \
        $extra([expr $np -1]) -> extra([expr $np -1]) param($np) val($np) extra($np) \
      ]
    } {incr np} {}
    set res {}
    for {set i 0} {$i < $np} { incr i} {
        if {$param($i) != ""} {
            lappend res [list "-$param($i)" $val($i)]
        }
        if {$extra($i) == ""} { continue }
        foreach guess $awe_guess {
            if {[regexp [lindex $guess 1] $extra($i) -> prefix value suffix]} {
                lappend res [list [lindex $guess 0] $value]
                set param($np) ""
                set extra($np) $prefix
                incr np
                set param($np) ""
                set extra($np) $suffix
                incr np
                break
            }
        }
    }
    return $res
}

proc ::merged::AweParse {txt} {
    global awe_min awe_max
    set res {}
    foreach op [::merged::AweGuess $txt] {
        set param [lindex $op 0]
        set value [lindex $op 1]
        regsub -all {%%} $value { } value
        catch {
            regsub {^<} $value "$awe_min($param) " value
            regsub {^>} $value "$awe_max($param) " value
            regsub {(\w*?\d+)-(\w*?\d+)} $value {\1 \2} value
        }
        set not ""
        if {[regsub {^!} $value {} value]} { set not "!" }
        if {$param eq "-name"} {
            set or [expr {$not eq "" ? "|" : "!"}]
            lappend res -player$not $value -event$or $value -site$or $value
        } else {
            lappend res $param$not $value
        }
    }
    return $res
}

# ::merged::AweGroups txt
#   The OR groups of the free-text filter: the text split on " + ".
proc ::merged::AweGroups {txt} {
    set out {}
    foreach {dummy sub} [regexp -all -inline {(.+?)(?:\s\+\s|$)} $txt] {
        lappend out $sub
    }
    if {![llength $out]} { lappend out $txt }
    return $out
}

# ::merged::AweSearch base filter txt
#   Leaves in the filter the games that match txt, without telling the windows:
#   the free-text expression applied to one database filter, for a caller that
#   is not a Game List view (the merge dialog's filter box).
proc ::merged::AweSearch {base filter txt} {
    if {$txt eq ""} {
        catch { sc_filter reset $base $filter full }
        return
    }
    catch { sc_filter reset $base $filter empty }
    foreach sub [::merged::AweGroups $txt] {
        progressWindow scidCommunity "[::tr HeaderSearch]..." [::tr Cancel]
        set err [catch {
            sc_filter search $base $filter header -filter OR {*}[::merged::AweParse $sub]
        }]
        closeProgressWindow
        if {$err} {
            if {$::errorCode ne $::ERROR::UserCancel} { ERROR::MessageBox }
            break
        }
    }
}

# ::merged::Awesome win txt
#   Applies the free-text filter to the view the reader is looking at: the
#   database's own filter for the default view, the chain of the view for a
#   search result.
proc ::merged::Awesome {win txt} {
    set id [::merged::SetOf $win]
    set groups {}
    if {$txt ne ""} { set groups [::merged::AweGroups $txt] }
    if {$id eq ""} {
        foreach src [::merged::EffectiveSources $win] {
            lassign $src base filter
            ::merged::AweSearch $base $filter $txt
            set main $filter
            catch { lassign [sc_filter components $base $filter] main }
            catch { ::notify::filter $base $main }
        }
        ::merged::Recreate $win
        return
    }
    # A search view: the expression becomes the chain, one header step for
    # each OR group, the groups joined with OR.
    if {$txt eq ""} {
        ::merged::StripEdit $win {}
        return
    }
    set stack {}
    set i 0
    foreach sub $groups {
        set options [concat [list header] [::merged::AweParse $sub]]
        set node [::stack::Step [expr {$i == 0 ? "and" : "or"}] \
            [list "and" $options "" 0 0] 0]
        lappend stack $node
        incr i
    }
    ::merged::StripEdit $win $stack
}

# ------------------------------------------------- window and selection glue --

# ::merged::WindowAt widget
#   The merged list window a widget belongs to, or "".
proc ::merged::WindowAt {widget} {
    foreach key [dict keys $::merged::views] {
        set path [dict get $::merged::views $key]
        if {$widget eq $path || [string first "$path." $widget] == 0} {
            if {[winfo exists $path]} { return $path }
        }
    }
    return ""
}

# ::merged::SelectionByBase win
#   The selected rows grouped by their database: {bases {base {gnum_ply ...}}},
#   in selection order. The items are in the game-list form the shared actions
#   take (gnum_ply).
proc ::merged::SelectionByBase {win} {
    set d [dict create]
    set order {}
    foreach id [::merged::Selection $win] {
        lassign [::merged::Parts $id] base gnum ply
        set item "${gnum}_${ply}"
        if {![dict exists $d $base]} {
            dict set d $base {}
            lappend order $base
        }
        dict lappend d $base $item
    }
    return [list $order $d]
}

# ::merged::OnFilter win dbase filter
#   A database's filter changed: a view showing that database through that
#   filter (or a composed filter it is part of) redraws.
proc ::merged::OnFilter {win dbase filter} {
    if {![info exists ::merged::sources($win)]} { return }
    set match 0
    foreach src $::merged::sources($win) {
        lassign $src base f
        if {$base != $dbase} { continue }
        if {$filter eq $f} { set match 1; break }
        set comps {}
        catch { set comps [sc_filter components $base $f] }
        if {[lsearch -exact $comps $filter] >= 0} { set match 1; break }
        if {[info exists ::merged::posMask($win)] && $::merged::posMask($win) \
                && $filter eq "tree"} { set match 1; break }
    }
    if {$match} { ::merged::Recreate $win }
}

# ::merged::DatabaseModified dbase
#   A database's games changed (flags, imports): the views that hold it redraw
#   the page they show and recount their status.
proc ::merged::DatabaseModified {dbase} {
    foreach key [dict keys $::merged::views] {
        set w [::merged::WinFor $key]
        if {$w eq ""} { continue }
        if {[lsearch -exact [::merged::Bases $w] $dbase] < 0} { continue }
        # The source's bound is the filter's count when it was read: games
        # added to the database move it, and the page has to be built again
        # from the new bound (a flag change does not, and keeps the page).
        set grew 0
        set srcs {}
        foreach src [expr {[info exists ::merged::sources($w)] ? $::merged::sources($w) : {}}] {
            lassign $src base filter bound
            if {$base == $dbase && [catch { sc_filter count $base $filter } live] == 0 && $live != $bound} {
                lappend srcs [list $base $filter $live]
                set grew 1
            } else {
                lappend srcs $src
            }
        }
        if {$grew} {
            set ::merged::sources($w) $srcs
            catch { ::merged::Retitle $key }
            catch { ::merged::Recreate $w }
            continue
        }
        catch { ::merged::Show $w redraw }
        if {[info exists ::merged::statsOpen($w)] && $::merged::statsOpen($w)} {
            catch { ::merged::UpdateStats $w }
        }
    }
}

# ::merged::Copy win
#   The selected games to the clipboard as PGN text.
proc ::merged::Copy {win} {
    set rows [::merged::Selection $win]
    if {![llength $rows]} {
        ::pgn::showNotice [::tr NoGameSelected]
        return
    }
    clipboard clear
    clipboard append [join [::merged::Text $rows] "\n"]
    set n [llength $rows]
    ::pgn::showNotice [expr {$n == 1 ? [::tr GameCopied] : [format [::tr GamesCopied] $n]}]
}

# ::merged::ImportClipboard win
#   Pastes the clipboard games into the view's database (the default Game List
#   is one database; a view's games are added to the board's database).
proc ::merged::ImportClipboard {win} {
    set base ""
    set bases [::merged::Bases $win]
    if {[llength $bases] == 1} {
        set base [lindex $bases 0]
    } else {
        catch { set base [sc_base current] }
    }
    if {$base eq ""} { return }
    set first [expr {[sc_base numGames $base] + 1}]
    lassign [importPgnText [::utils::getClipboardText] $base 0] count msg
    if {$count == 0} {
        if {$msg ne ""} {
            tk_messageBox -type ok -icon info -title "scidCommunity" -message $msg
        }
        return
    }
    set ids {}
    for {set i 0} {$i < $count} {incr i} { lappend ids "${base}:[expr {$first + $i}]_0" }
    if {[lsearch -exact $bases $base] >= 0 && [llength $ids]} {
        set id [lindex $ids 0]
        if {[::merged::FindGameRow $win $base [expr {$first}]] ne ""} {
            ::merged::SeekRow $win $id
            set ::merged::multiSel($win) $ids
            set want {}
            foreach iid $ids {
                if {[lsearch -exact [lmap r $::merged::rows($win) {::merged::RowId $r}] $iid] >= 0} {
                    lappend want $iid
                }
            }
            if {[llength $want]} { $win.body.list selection set $want }
        }
    }
    ::pgn::showNotice [expr {$count == 1 ? [::tr GamePasted] : [format [::tr GamesPasted] $count]}]
    if {$msg ne ""} {
        importLogWindow .ipgnWin [::tr ImportPGN]
        .ipgnWin.text configure -state normal
        .ipgnWin.text insert end $msg
        importLogDone .ipgnWin
    }
}

# ::merged::CopyGamesTo win target
#   Copies the selected games to another database, each from its own database.
proc ::merged::CopyGamesTo {win target} {
    set moved 0
    foreach id [::merged::Selection $win] {
        lassign [::merged::Parts $id] base gnum ply
        if {$base == $target} { continue }
        if {[catch { sc_base copygames $base $gnum $target } err]} {
            ERROR::MessageBox $err
            continue
        }
        set moved 1
    }
    if {$moved} { ::notify::DatabaseModified $target }
}

# ::merged::CopyGamesFilter win target
#   Copies every game the view holds to another database, in one go.
proc ::merged::CopyGamesFilter {win target} {
    set sources [::merged::EffectiveSources $win]
    set nGamesToCopy 0
    foreach src $sources {
        lassign $src base filter
        catch { incr nGamesToCopy [sc_filter count $base $filter] }
    }
    set fromName [::merged::BasesName [::merged::Bases $win]]
    set targetName [::file::BaseName $target]
    set targetReadOnly [sc_base isReadOnly $target]
    set err ""
    if {$nGamesToCopy == 0} {
        set err "$::tr(CopyErrSource) $::tr(CopyErrNoGames)."
    } elseif {$targetReadOnly} {
        set err "$::tr(CopyErrTarget) ($targetName) $::tr(CopyErrReadOnly)."
    }
    if {$err != ""} {
        tk_messageBox -type ok -icon info -title "scidCommunity" \
            -message "$::tr(CopyErr) \n\"$fromName\" -> \"$targetName\": \n$err"
        return
    }
    if {$target != $::clipbase_db} {
        set confirm [tk_messageBox -type "okcancel" -icon question \
            -title "scidCommunity: $::tr(CopyGames)" \
            -message [subst $::tr(CopyConfirm)]]
        if {$confirm != "ok"} { return }
    }
    progressWindow "scidCommunity" "$::tr(CopyGames)..." $::tr(Cancel)
    set err [catch {
        foreach src $sources {
            lassign $src base filter
            sc_base copygames $base $filter $target
        }
    } result]
    closeProgressWindow
    if {$err} { ERROR::MessageBox "$result" }
    ::notify::DatabaseModified $target
}

# ::merged::CopyGamesFrom srcBase dstBase ?filter? ?ask?
#   Copies a database filter's games to another database in one go: the menu's
#   Copy all games, the database switcher's drag-copy and the opening report's
#   clipbase copy all come here. Its filter is the source database's own unless
#   the caller names one.
proc ::merged::CopyGamesFrom {srcBase dstBase {filter "dbfilter"} {ask 1}} {
    set fromName [::file::BaseName $srcBase]
    set targetName [::file::BaseName $dstBase]
    set nGamesToCopy [sc_filter count $srcBase $filter]
    set targetReadOnly [sc_base isReadOnly $dstBase]
    set err ""
    if {$nGamesToCopy == 0} {
        set err "$::tr(CopyErrSource) $::tr(CopyErrNoGames)."
    } elseif {$targetReadOnly} {
        set err "$::tr(CopyErrTarget) ($targetName) $::tr(CopyErrReadOnly)."
    }
    if {$err ne ""} {
        tk_messageBox -type ok -icon info -title "scidCommunity" \
            -message "$::tr(CopyErr) \n\"$fromName\" -> \"$targetName\": \n$err"
        return
    }
    # If copying to the clipbase, do not bother asking for confirmation:
    if {$ask && $dstBase != $::clipbase_db} {
        set confirm [tk_messageBox -type "okcancel" -icon question \
            -title "scidCommunity: $::tr(CopyGames)" \
            -message [subst $::tr(CopyConfirm)]]
        if {$confirm ne "ok"} { return }
    }
    progressWindow "scidCommunity" "$::tr(CopyGames)..." $::tr(Cancel)
    set copyErr [catch { sc_base copygames $srcBase $filter $dstBase } result]
    closeProgressWindow
    if {$copyErr} { ERROR::MessageBox "$result" }
    ::notify::DatabaseModified $dstBase
}

# ::merged::ClearClipbase
#   The Edit > Reset entry: empties the clipbase and refreshes the views that
#   hold it.
proc ::merged::ClearClipbase {} {
    sc_clipbase clear
    ::notify::DatabaseModified $::clipbase_db
    if {[sc_base current] == $::clipbase_db} { ::notify::GameChanged }
}

# ::merged::StripSelection win type
#   Strips comments or variations from the selected games, each in its own
#   database.
proc ::merged::StripSelection {win type} {
    lassign [::merged::SelectionByBase $win] bases byBase
    foreach b $bases {
        ::game::StripSelected $b [dict get $byBase $b] $type
    }
}

# ::merged::BatchAnnotate win
#   Runs Batch annotate on the selected games, per database.
proc ::merged::BatchAnnotate {win} {
    lassign [::merged::SelectionByBase $win] bases byBase
    foreach b $bases {
        ::batch_annotate::config $b [dict get $byBase $b]
    }
}

# ::merged::ExportMenu win btn
#   The toolbar's export button: export the view's games or the selected ones,
#   and copy the view's games to another database.
proc ::merged::ExportMenu {win btn} {
    set m $win.exportmenu
    if {[winfo exists $m]} { destroy $m }
    menu $m -tearoff 0
    $m add command -label [::tr ToolsExpFilter] \
        -command [list ::merged::FilterExport $win]
    $m add command -label [::tr GlistExportSelected] \
        -command [list ::merged::Export $win]
    $m add separator
    foreach i [sc_base list] {
        if {[sc_base isReadOnly $i]} { continue }
        if {[lsearch -exact [::merged::Bases $win] $i] >= 0} { continue }
        $m add command -label "$i [::file::BaseName $i]" \
            -command [list ::merged::CopyGamesFilter $win $i]
    }
    update idletasks
    set x [winfo rootx $btn]
    set y [winfo rooty $btn]
    set bh [winfo height $btn]
    set mh [winfo reqheight $m]
    if {$y >= $mh} { incr y -$mh } { incr y $bh }
    tk_popup $m $x $y
}

# ::merged::FilterExport win
#   Exports every game the view holds, in the order the list shows, to one
#   PGN file.
proc ::merged::FilterExport {win} {
    set fName [tk_getSaveFile -initialdir $::initialDir(base) \
        -filetypes {{ {PGN} {.pgn} }} -title [::tr ToolsExpFilter]]
    if {$fName eq ""} { return }
    if {[file extension $fName] eq ""} { append fName ".pgn" }
    progressWindow "scidCommunity" "[::tr ToolsExpFilter]..." $::tr(Cancel)
    set err [catch {
        set fp [open $fName w]
        try {
            set size 200
            set state [::mergedlist::Create [::merged::EffectiveSources $win] \
                [::merged::Criteria $win] $size]
            while {1} {
                lassign [::mergedlist::Page $state $size] rows state
                if {![llength $rows]} { break }
                set ids {}
                foreach row $rows { lappend ids [::merged::RowId $row] }
                foreach text [::merged::Text $ids] {
                    puts $fp $text
                    puts $fp ""
                }
                if {[info exists ::progressCanvas(cancel)] && $::progressCanvas(cancel)} {
                    error "cancelled" "" $::ERROR::UserCancel
                }
            }
        } finally {
            close $fp
        }
    }]
    closeProgressWindow
    if {$err && $::errorCode ne $::ERROR::UserCancel} { ERROR::MessageBox }
}

# ::merged::ResetFilter base filter
#   Resets one database filter to every game and tells the windows, the way the
#   legacy game list's Reset shortcut did.
proc ::merged::ResetFilter {base filter} {
    catch { sc_filter reset $base $filter full }
    set main $filter
    catch { lassign [sc_filter components $base $filter] main }
    catch { ::notify::filter $base $main }
}

# ::merged::NegateFilter base filter
#   Complements one database filter and tells the windows.
proc ::merged::NegateFilter {base filter} {
    catch { sc_filter negate $base $filter }
    set main $filter
    catch { lassign [sc_filter components $base $filter] main }
    catch { ::notify::filter $base $main }
}

# ::merged::ResetDatabaseFilter ?base?
#   The Search menu's Reset: the database's own filter back to every game.
proc ::merged::ResetDatabaseFilter {{base ""}} {
    if {$base eq ""} { catch { set base [sc_base current] } }
    if {$base eq ""} { return }
    ::merged::ResetFilter $base dbfilter
}

# ::merged::FilterReset win
#   The reset filter shortcut: the database's filter back to every game for the
#   default view, the chain cleared for a search view.
proc ::merged::FilterReset {win} {
    set id [::merged::SetOf $win]
    if {$id ne ""} {
        ::merged::StripEdit $win {}
        return
    }
    foreach src [expr {[info exists ::merged::sources($win)] ? $::merged::sources($win) : {}}] {
        lassign $src base filter
        catch { sc_filter reset $base $filter full }
        set main $filter
        catch { lassign [sc_filter components $base $filter] main }
        catch { ::notify::filter $base $main }
    }
    ::merged::Recreate $win
}

# ::merged::FilterNegate win
#   The negate filter shortcut: the database's filter complemented for the
#   default view, the chain turned over for a search view.
proc ::merged::FilterNegate {win} {
    set id [::merged::SetOf $win]
    if {$id ne ""} {
        ::merged::NegateStack $win
        return
    }
    foreach src [expr {[info exists ::merged::sources($win)] ? $::merged::sources($win) : {}}] {
        lassign $src base filter
        catch { sc_filter negate $base $filter }
        set main $filter
        catch { lassign [sc_filter components $base $filter] main }
        catch { ::notify::filter $base $main }
    }
    ::merged::Recreate $win
}

proc ::merged::FilterNegateAction {win} {
    if {[::merged::SetOf $win] ne ""} {
        ::merged::NegateStack $win
    } else {
        ::merged::FilterNegate $win
    }
}

# ::merged::SetFlagsAll win cmd
#   Delete or undelete every game the view holds, in each source database.
proc ::merged::SetFlagsAll {win cmd} {
    set bases {}
    foreach src [::merged::EffectiveSources $win] {
        lassign $src base filter
        if {[catch { sc_base gameflag $base $filter $cmd del } err]} {
            tk_messageBox -parent $win -icon warning -type ok \
                -title scidCommunity -message $err
            continue
        }
        lappend bases $base
    }
    foreach base [lsort -unique $bases] {
        catch { ::notify::DatabaseModified $base }
    }
    ::merged::Show $win redraw
}

# ::merged::ToggleDelete win
#   The Delete key: turns the delete flag of every selected game over, then
#   moves the selection on to the next row so a second press marks the next
#   game (and a press at the end of the list does not turn the last one back).
proc ::merged::ToggleDelete {win} {
    set ids [::merged::Selection $win]
    if {![llength $ids]} { return }
    set bases {}
    foreach id $ids {
        lassign [::merged::Parts $id] base gnum ply
        if {[catch { sc_base gameflag $base $gnum invert del } err]} {
            tk_messageBox -parent $win -icon warning -type ok \
                -title scidCommunity -message $err
            continue
        }
        lappend bases $base
    }
    set rowIds [lmap r [expr {[info exists ::merged::rows($win)] ? $::merged::rows($win) : {}}] \
        { ::merged::RowId $r }]
    set lastPos -1
    foreach id $ids {
        set p [lsearch -exact $rowIds $id]
        if {$p > $lastPos} { set lastPos $p }
    }
    set next ""
    if {$lastPos >= 0 && $lastPos + 1 < [llength $rowIds]} {
        set next [lindex $rowIds [expr {$lastPos + 1}]]
    }
    set ::merged::multiSel($win) {}
    foreach base [lsort -unique $bases] {
        catch { ::notify::DatabaseModified $base }
    }
    if {![winfo exists $win]} { return }
    ::merged::Show $win redraw
    catch { $win.body.list selection set {} }
    if {$next ne "" && [$win.body.list exists $next]} {
        $win.body.list selection set $next
        set ::merged::multiSel($win) [list $next]
    }
}

# ::merged::ExcludeIds win ids
#   Appends a removal step naming rows `ids` to the view's chain.
proc ::merged::ExcludeIds {win ids} {
    set id [::merged::SetOf $win]
    if {$id eq ""} {
        tk_messageBox -parent $win -icon info -title scidCommunity \
            -message [::tr MergedNoSet]
        return
    }
    set games {}
    foreach rid $ids {
        lassign [::merged::Parts $rid] base gnum ply
        lappend games [list $base $gnum]
    }
    if {![llength $games]} { return }
    ::merged::StripEdit $win \
        [concat [::searchsets::Stack $id] [list [::stack::RemoveStep $games]]]
}

# ::merged::RemoveSelection win
#   Removes the selected rows from the view: a removal step of the chain for a
#   search view, a sc_filter remove on the database's own filter for the
#   default view.
proc ::merged::RemoveSelection {win} {
    set rows [::merged::Selection $win]
    if {![llength $rows]} { return }
    if {[::merged::SetOf $win] ne ""} {
        ::merged::ExcludeIds $win $rows
        return
    }
    set touched {}
    foreach rid $rows {
        lassign [::merged::Parts $rid] base gnum ply
        set filter ""
        foreach src $::merged::sources($win) {
            if {[lindex $src 0] == $base} { set filter [lindex $src 1]; break }
        }
        if {$filter eq ""} { continue }
        catch { sc_filter remove $base $filter $gnum }
        lappend touched [list $base $filter]
    }
    foreach pair [lsort -unique $touched] {
        lassign $pair base filter
        set main $filter
        catch { lassign [sc_filter components $base $filter] main }
        catch { ::notify::filter $base $main }
    }
    set ::merged::multiSel($win) {}
    ::merged::Recreate $win
}

# ::merged::RemoveRowFromFilter win id dir
#   Removes one row, or every row above (-) or below (+) it in the current
#   order, from the view.
proc ::merged::RemoveRowFromFilter {win id dir} {
    if {[::merged::SetOf $win] eq ""} {
        lassign [::merged::Parts $id] base gnum ply
        set filter ""
        foreach src $::merged::sources($win) {
            if {[lindex $src 0] == $base} { set filter [lindex $src 1]; break }
        }
        if {$filter eq ""} { return }
        if {$dir eq ""} {
            catch { sc_filter remove $base $filter $gnum }
        } else {
            set crit [::mergedlist::FetchCriteria [::merged::Criteria $win]]
            catch { sc_filter remove $base $filter $gnum $dir $crit }
        }
        set main $filter
        catch { lassign [sc_filter components $base $filter] main }
        catch { ::notify::filter $base $main }
        set ::merged::multiSel($win) {}
        ::merged::Recreate $win
        return
    }
    if {$dir eq ""} {
        ::merged::ExcludeIds $win [list $id]
        return
    }
    # A search view: find where the row is in the order and take the rows
    # above or below it as one removal step.
    set size 200
    set state [::mergedlist::Create [::merged::EffectiveSources $win] \
        [::merged::Criteria $win] $size]
    set all {}
    while {1} {
        lassign [::mergedlist::Page $state $size] rows state
        if {![llength $rows]} { break }
        foreach row $rows { lappend all [::merged::RowId $row] }
    }
    set pos [lsearch -exact $all $id]
    if {$pos < 0} { return }
    if {$dir eq "-"} {
        set take [lrange $all 0 $pos]
    } else {
        set take [lrange $all $pos end]
    }
    ::merged::ExcludeIds $win $take
}

# ::merged::SearchShortcut win kind
#   The board, header and material search buttons: open the search window on
#   the view's database and filter.
proc ::merged::SearchShortcut {win kind} {
    set base ""
    set filter "dbfilter"
    if {[info exists ::merged::sources($win)] && [llength $::merged::sources($win)]} {
        lassign [lindex $::merged::sources($win) 0] base filter
    }
    switch -- $kind {
        board    { ::search::board    $base $filter }
        header   { ::search::header   $base $filter }
        material { ::search::material $base }
    }
}

# ------------------------------------------------ positional stats panel --

# ::merged::StatsRows win
#   The move statistics of the view's games, summed over its sources.
proc ::merged::StatsRows {win} {
    set acc [dict create]
    foreach src [::merged::EffectiveSources $win] {
        lassign $src base filter
        set stats {}
        catch { set stats [sc_filter treestats $base $filter] }
        foreach row $stats {
            lassign $row move nt nw nd nb avg perf rated toMove
            set key [list $move $toMove]
            if {![dict exists $acc $key]} {
                dict set acc $key [list $move 0 0 0 0 0.0 0.0 0 $toMove]
            }
            lassign [dict get $acc $key] m tot w d b a p r tm
            set wt [expr {$rated > 0 ? $rated : $nt}]
            if {$wt < 1} { set wt 1 }
            set tot [expr {$tot + $nt}]
            set w [expr {$w + $nw}]
            set d [expr {$d + $nd}]
            set b [expr {$b + $nb}]
            set r [expr {$r + $rated}]
            set a [expr {($a * ($r - $rated) + $avg * $wt) / ($r - $rated + $wt)}]
            set p [expr {($p * ($r - $rated) + $perf * $wt) / ($r - $rated + $wt)}]
            dict set acc $key [list $m $tot $w $d $b $a $p $r $tm]
        }
    }
    set out {}
    foreach k [dict keys $acc] { lappend out [dict get $acc $k] }
    return $out
}

# ::merged::ToggleStats win
#   Shows or hides the positional statistics panel; opening it turns the
#   positional filter on, as the legacy list did.
proc ::merged::ToggleStats {win} {
    if {![info exists ::merged::statsOpen($win)]} { return }
    if {!$::merged::statsOpen($win)} {
        set ::merged::statsOpen($win) 1
        catch { $win.search.stats state pressed }
        if {[winfo exists $win.stats]} {
            catch { pack $win.stats -side left -fill y -before $win.body }
        }
        if {![info exists ::merged::posMask($win)] || !$::merged::posMask($win)} {
            catch { ::merged::ToggleBoardFilter $win }
        }
        ::merged::UpdateStats $win
    } else {
        set ::merged::statsOpen($win) 0
        catch { $win.search.stats state !pressed }
        catch { pack forget $win.stats }
    }
}

# ::merged::StatsMove win san
#   A click on a move in the stats panel: play it on the board and, if the
#   board cannot take it, turn the positional filter on.
proc ::merged::StatsMove {win san} {
    set on [expr {[info exists ::merged::posMask($win)] && $::merged::posMask($win)}]
    if {![addSanMove $san] && !$on} {
        ::merged::ToggleBoardFilter $win
    }
}

# ::merged::UpdateStats win
#   Draws the statistics panel: one line per legal move with the number of
#   games, the white/draw/black bar and the performance badge.
proc ::merged::UpdateStats {win} {
    if {![info exists ::merged::statsOpen($win)] || !$::merged::statsOpen($win)} { return }
    if {![winfo exists $win.stats.b.c]} { return }
    set stats [::merged::StatsRows $win]
    set lineH [expr {round(1.8 * [font metrics font_Regular -linespace])}]
    set rectW [expr {round([font metrics font_Regular -ascent] * 0.5)}]
    set rectB [expr {[font metrics font_Regular -descent] + int($rectW * 0.25)}]
    set rectH [expr {$rectW + $rectB}]
    incr rectW 4
    set moveW 0
    foreach move $stats {
        set m [font measure font_Regular "..[lindex $move 0]"]
        set n [font measure font_Italic [lindex $move 1]]
        set s [expr {$m + $n + int($rectW * 2)}]
        if {$s > $moveW} { set moveW $s }
    }
    set barW [expr {$moveW + 6}]
    set percW [expr {[font measure font_Small 99%] / 2}]
    set winW [expr {$barW + 10 * $percW + 4}]
    set ::merged::lastStatsW($win) $winW
    set coeff [expr {$percW / 10.0}]
    set line $lineH
    set c $win.stats.b.c
    $c delete all
    set i_add 0
    foreach move $stats {
        lassign $move moveSAN n_totgames n_white n_draw n_black avgElo performance n_ratedgames toMove
        set pColor "#707070"
        set perfCmd ""
        if {$n_ratedgames > 5} {
            set rate [expr {$performance - $avgElo}]
            if {$rate > 150} { set pColor "#47a148" }
            if {$rate < -150} { set pColor "#f40000" }
            set perfCmd "tk_messageBox -message"
            lappend perfCmd [format {Performance: %.0f (%+.0f)} $performance $rate]
        }
        $c create rectangle 4 [expr {$line - $rectH}] $rectW [expr {$line - $rectB}] \
            -fill $pColor -outline "" -tag perf$i_add
        $c bind perf$i_add <ButtonPress-1> $perfCmd
        $c bind add$i_add <ButtonPress-1> [list ::merged::StatsMove $win $moveSAN]
        set label $moveSAN
        if {$toMove eq "B"} { set label "..$label" }
        ttk_create $c text [expr {int($rectW * 1.5)}] $line -anchor sw \
            -text $label -font font_Regular -tag add$i_add
        incr i_add
        ttk_create $c text $moveW $line -anchor se \
            -text $n_totgames -fill "#707070" -font font_Italic
        set barh1 [expr {$line - 2 * $rectB}]
        set barh2 [expr {$line - $rectB}]
        set n_tot [expr {$n_white + $n_draw + $n_black}]
        if {$n_tot != 0} {
            set p_white [expr {100.0 * $n_white / $n_tot}]
            set p_draw [expr {100.0 * $n_draw / $n_tot}]
            set p_black [expr {100.0 - $p_white - $p_draw}]
            if {$n_tot > 99} {
                set t_white "[expr {round($p_white)}]%"
                set t_draw "[expr {round($p_draw)}]%"
                set t_black "[expr {round($p_black)}]%"
            } else {
                set t_white "$n_white "
                set t_draw "$n_draw "
                set t_black "$n_black "
            }
            set w1 [expr {round($barW + $coeff * $p_white)}]
            $c create rectangle $barW $barh1 $w1 $barh2 -fill white -outline ""
            set dr [expr {round($w1 + $coeff * $p_draw)}]
            $c create rectangle $w1 $barh1 $dr $barh2 -fill "#707070" -outline ""
            set loss [expr {$barW + $percW * 10}]
            $c create rectangle $dr $barh1 $loss $barh2 -fill black -outline ""
            $c create rectangle $barW $barh1 $loss $barh2 -outline "#808080"
            ttk_create $c text [expr {$barW + $percW * 3}] $barh1 \
                -font font_Small -anchor se -text "$t_white"
            ttk_create $c text [expr {$barW + $percW * 6}] $barh1 \
                -font font_Small -anchor se -text "$t_draw"
            ttk_create $c text [expr {$barW + $percW * 9}] $barh1 \
                -font font_Small -anchor se -text "$t_black"
        }
        incr line $lineH
    }
    incr line -$lineH
    $c configure -scrollregion [list 0 0 $winW $line] -width $winW
}

# ---------------------------------------------- the positional filter --

# ::merged::listTreeBases ?base?
#   The databases whose tree filter a view follows (the board filter toggle and
#   the tree's best-games list), for ::updateTreeFilter.
proc ::merged::listTreeBases {{base ""}} {
    set out {}
    foreach key [dict keys $::merged::views] {
        set w [::merged::WinFor $key]
        if {$w eq ""} { continue }
        set follow 0
        if {[info exists ::merged::follow($w)] && $::merged::follow($w)} { set follow 1 }
        if {[info exists ::merged::posMask($w)] && $::merged::posMask($w)} { set follow 1 }
        if {!$follow} { continue }
        foreach src [expr {[info exists ::merged::sources($w)] ? $::merged::sources($w) : {}}] {
            lassign $src b f
            if {$base ne "" && $b != $base} { continue }
            if {[winfo exists $w.search.boardFilter]} {
                catch { $w.search.boardFilter configure -image tb_BoardMaskBusy }
            }
            lappend out [list $b $f "$w.progress 100 100"]
        }
    }
    return $out
}

# ::merged::ToggleBoardFilter win
#   The board filter button: follows the board's position filter for this
#   view's databases, by composing the tree mask on each source's filter.
proc ::merged::ToggleBoardFilter {win} {
    if {![info exists ::merged::posMask($win)]} { return }
    if {!$::merged::posMask($win)} {
        set ::merged::posMask($win) 1
        catch { $win.search.boardFilter state pressed }
        foreach b [::merged::Bases $win] {
            catch { ::updateTreeFilter $b }
        }
        catch { ::merged::Recreate $win }
    } else {
        set ::merged::posMask($win) 0
        catch { $win.search.boardFilter state !pressed }
        catch { ::cancelUpdateTreeFilter "$win.progress 100 100" }
        foreach src [expr {[info exists ::merged::sources($win)] ? $::merged::sources($win) : {}}] {
            lassign $src b f
            set main $f
            catch { lassign [sc_filter components $b $f] main }
            catch { ::notify::filter $b $main }
        }
        catch { $win.search.boardFilter configure -image tb_BoardMask }
        catch { ::merged::Recreate $win }
    }
}

# ::merged::OpenTreeBest baseNumber w filter
#   The tree's best-games list as a Game List over the tree's own view: one
#   source database with the tree position filter (or the database filter
#   masked by it), following the board as the tree does.
proc ::merged::OpenTreeBest {baseNumber w {filter "tree"}} {
    set base $baseNumber
    set key "tree:$w"
    if {[winfo exists $w]} { destroy $w }
    set win [::merged::Build $key]
    set ::merged::sources($win) [list [list $base $filter [sc_base numGames $base]]]
    set ::merged::names($win) [dict create]
    set ::merged::paths($win) [dict create]
    catch { dict set ::merged::names($win) $base [::merged::NameOf $base] }
    catch { dict set ::merged::paths($win) $base [::dbselect::PathOf $base] }
    set ::merged::follow($win) 1
    set ::merged::posMask($win) 1
    ::merged::Retitle $key
    ::merged::Recreate $win
    return $win
}

# ------------------------------------------------ header menu and layouts --

# ::merged::HeaderPopup win tag absX absY
#   The heading's own right-click menu: alignment, adding and removing a
#   field, resetting the sort, the named layouts and the find bar.
proc ::merged::HeaderPopup {win tag absX absY} {
    variable fields
    variable tagIndex
    if {![dict exists $tagIndex $tag]} { return }
    set idx [dict get $tagIndex $tag]
    set layout [::merged::LayoutOf $win]
    ::merged::EnsureLayout $layout
    set m $win.header_menu
    if {[info exists ::merged::headerMenu($win)] && [winfo exists $::merged::headerMenu($win)]} {
        catch { destroy $::merged::headerMenu($win) }
    }
    set m .mergedHeaderMenu[incr ::merged::menuSeq]
    menu $m -tearoff 0
    set ::merged::headerMenu($win) $m
    set cur [lindex $::merged_ColAnchor($layout) $idx]
    foreach {a key} {w GlistAlignL e GlistAlignR c GlistAlignC} {
        if {$cur ne $a} {
            $m add command -label [::tr $key] \
                -command [list ::merged::SetColumnAnchor $win $tag $a]
        }
    }
    $m add separator
    menu $m.addcol -tearoff 0
    set empty 1
    for {set i 0} {$i <= 24} {incr i} {
        if {[lsearch -exact $::merged_ColOrder($layout) $i] >= 0} { continue }
        set empty 0
        set label [::tr [lindex [dict get $fields $i] 1]]
        $m.addcol add command -label $label \
            -command [list ::merged::InsertColumn $win $i $tag]
    }
    $m add cascade -label [::tr GlistAddField] -menu $m.addcol \
        -state [expr {$empty ? "disabled" : "normal"}]
    $m add command -label [::tr GlistDeleteField] \
        -command [list ::merged::RemoveColumn $win $tag]
    $m add separator
    $m add command -label [::tr ResetSort] -command [list ::merged::ResetSort $win]
    menu $m.layouts -tearoff 0
    $m.layouts add command -label [::tr Save] -command [list ::merged::LayoutSave $win]
    $m.layouts add separator
    $m.layouts add command -label [::tr Defaults] \
        -command [list ::merged::LayoutApply $win DEFAULT]
    set lidx 0
    foreach elem $::merged_Layouts {
        if {$elem in {RatingDate DateEvent Full}} {
            $m.layouts add command -label $elem \
                -command [list ::merged::LayoutApply $win $elem]
        } else {
            set sub $m.layouts.m$lidx
            menu $sub -tearoff 0
            $sub add command -label $elem -state disabled -font font_Bold
            $sub add separator
            $sub add command -label [::tr Apply] \
                -command [list ::merged::LayoutApply $win $elem]
            $sub add command -label [::tr Rename] \
                -command [list ::merged::LayoutRenameDialog $elem]
            $sub add command -label [::tr Delete] \
                -command [list ::merged::LayoutDelete $elem]
            $m.layouts add cascade -label $elem -menu $sub
            incr lidx
        }
    }
    $m add cascade -label [::tr Layouts] -menu $m.layouts
    $m add separator
    $m add checkbutton -variable ::merged_FindBar($layout) \
        -label [::tr FindBar] -command [list ::merged::ShowFindBar $win]
    tk_popup $m $absX $absY
}

proc ::merged::SetColumnAnchor {win tag anchor} {
    set idx [dict get $::merged::tagIndex $tag]
    set layout [::merged::LayoutOf $win]
    ::merged::EnsureLayout $layout
    lset ::merged_ColAnchor($layout) $idx $anchor
    catch { $win.body.list column $tag -anchor $anchor }
}

proc ::merged::InsertColumn {win newIdx afterTag} {
    set layout [::merged::LayoutOf $win]
    ::merged::EnsureLayout $layout
    set order $::merged_ColOrder($layout)
    set afterIdx [dict get $::merged::tagIndex $afterTag]
    set pos [lsearch -exact $order $afterIdx]
    if {$pos < 0} { set pos [expr {[llength $order] - 1}] }
    set order [linsert $order [expr {$pos + 1}] $newIdx]
    set ::merged_ColOrder($layout) $order
    ::merged::ApplyLayout $win
}

proc ::merged::RemoveColumn {win tag} {
    set layout [::merged::LayoutOf $win]
    ::merged::EnsureLayout $layout
    set idx [dict get $::merged::tagIndex $tag]
    set order $::merged_ColOrder($layout)
    set pos [lsearch -exact $order $idx]
    if {$pos >= 0} {
        set order [lreplace $order $pos $pos]
        set ::merged_ColOrder($layout) $order
        ::merged::ApplyLayout $win
    }
}

# ::merged::ResetSort win
#   Puts the list back in its built-in order (::merged::defaultSort), the order
#   a fresh window opens on.
proc ::merged::ResetSort {win} {
    set layout [::merged::LayoutOf $win]
    ::merged::EnsureLayout $layout
    set ::merged_Sort($layout) $::merged::defaultSort
    ::merged::ShowSortHeads $win
    ::merged::Recreate $win
}

# ::merged::LayoutSave win
#   Saves the window's layout as CustomN.
proc ::merged::LayoutSave {win} {
    set layout [::merged::LayoutOf $win]
    ::merged::EnsureLayout $layout
    set n 0
    foreach elem [lsort -dictionary $::merged_Layouts] {
        if {[regexp {^Custom([0-9]+)$} $elem -> c]} { set n $c }
    }
    set new "Custom[incr n]"
    set ::merged_ColOrder($new) $::merged_ColOrder($layout)
    set ::merged_ColWidth($new) $::merged_ColWidth($layout)
    set ::merged_ColAnchor($new) $::merged_ColAnchor($layout)
    set ::merged_Sort($new) $::merged_Sort($layout)
    set ::merged_FindBar($new) $::merged_FindBar($layout)
    lappend ::merged_Layouts $new
}

# ::merged::LayoutApply win newLy
#   Applies a named layout to the window, or DEFAULT for the built-in one.
proc ::merged::LayoutApply {win newLy} {
    set layout [::merged::LayoutOf $win]
    ::merged::EnsureLayout $layout
    if {$newLy ne "DEFAULT"} {
        ::merged::EnsureLayout $newLy
        set ::merged_ColOrder($layout) $::merged_ColOrder($newLy)
        set ::merged_ColWidth($layout) $::merged_ColWidth($newLy)
        set ::merged_ColAnchor($layout) $::merged_ColAnchor($newLy)
        set ::merged_Sort($layout) $::merged_Sort($newLy)
        set ::merged_FindBar($layout) $::merged_FindBar($newLy)
    } else {
        set ::merged_ColOrder($layout) $::merged::defaultOrder
        set ::merged_ColWidth($layout) $::merged::defaultWidths
        set ::merged_ColAnchor($layout) $::merged::defaultAnchors
        set ::merged_Sort($layout) $::merged::defaultSort
        set ::merged_FindBar($layout) 0
    }
    ::merged::ApplyLayout $win
    catch { ::merged::ShowFindBar $win }
    ::merged::Recreate $win
}

proc ::merged::LayoutRenameDialog {layout} {
    set w .mergedLayoutRename
    if {[winfo exists $w]} { destroy $w }
    ::win::createDialog $w
    wm title $w "[::tr Rename] $layout"
    pack [ttk::label $w.msg -text "[::tr Rename] $layout:"] -padx 10 -pady 5
    pack [ttk::entry $w.name] -padx 10 -pady 5 -fill x
    $w.name insert 0 $layout
    $w.name selection range 0 end
    focus $w.name
    set f [ttk::frame $w.buttons]
    pack $f -padx 10 -pady 10 -fill x
    ttk::button $f.ok -text [::tr Save] \
        -command [list ::merged::LayoutRenameValidate $w $layout]
    ttk::button $f.cancel -text [::tr Cancel] -command [list destroy $w]
    pack $f.cancel $f.ok -side right -padx 5
    bind $w <Return> [list $f.ok invoke]
    bind $w <Escape> [list destroy $w]
}

proc ::merged::LayoutRenameValidate {w layout} {
    set new_ly [$w.name get]
    if {$new_ly eq {} || $new_ly eq $layout} {
        destroy $w
        return
    }
    if {![regexp {^[A-Za-z0-9_-]+$} $new_ly]} {
        tk_messageBox -icon error -title scidCommunity \
            -message [::tr LayoutInvalidName]
        return
    }
    ::merged::LayoutRenameDo $layout $new_ly
    destroy $w
}

proc ::merged::LayoutRenameDo {old new} {
    set idx [lsearch -exact $::merged_Layouts $old]
    if {$idx == -1} { return }
    if {[lsearch -exact $::merged_Layouts $new] != -1} {
        tk_messageBox -icon error -title scidCommunity \
            -message [format $::tr(LayoutExists) $new]
        return
    }
    set ::merged_Layouts [lreplace $::merged_Layouts $idx $idx $new]
    foreach arr {ColOrder ColWidth ColAnchor Sort FindBar} {
        set src "::merged_${arr}($old)"
        set dst "::merged_${arr}($new)"
        set $dst [set $src]
        unset $src
    }
    options.write
}

proc ::merged::LayoutDelete {layout} {
    set msg [format $::tr(ConfirmDeleteLayout) $layout]
    set answer [tk_messageBox -title scidCommunity -icon question -type yesno -message $msg]
    if {$answer ne "yes"} { return }
    set idx [lsearch -exact $::merged_Layouts $layout]
    if {$idx == -1} { return }
    set ::merged_Layouts [lreplace $::merged_Layouts $idx $idx]
    foreach arr {ColOrder ColWidth ColAnchor Sort FindBar} {
        unset -nocomplain "::merged_${arr}($layout)"
    }
    options.write
}
# Sort arrows for the headings.
namespace eval ::merged {}
image create bitmap ::merged::arrow0 -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x00, 0x03, 0x00, 0x02, 0x00, 0x02, 0x00, 0x02, 0x10, 0x02,
       0x38, 0x07, 0x7c, 0x00, 0xfe, 0x00, 0x00, 0x00 };
}
image create bitmap ::merged::arrow1 -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x00, 0x03, 0x00, 0x02, 0x00, 0x02, 0x00, 0x02, 0xfe, 0x02,
       0x7c, 0x07, 0x38, 0x00, 0x10, 0x00, 0x00, 0x00 };
}
image create bitmap ::merged::arrow2 -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x80, 0x03, 0x00, 0x04, 0x00, 0x04, 0x00, 0x02, 0x08, 0x01,
       0x9c, 0x07, 0x3e, 0x00, 0x7f, 0x00, 0x00, 0x00 };
}
image create bitmap ::merged::arrow3 -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x80, 0x03, 0x00, 0x04, 0x00, 0x04, 0x00, 0x02, 0x7f, 0x01,
       0xbe, 0x07, 0x1c, 0x00, 0x08, 0x00, 0x00, 0x00 };
}
image create bitmap ::merged::arrow4 -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x80, 0x03, 0x00, 0x04, 0x00, 0x04, 0x00, 0x03, 0x08, 0x04,
       0x9c, 0x07, 0x3e, 0x00, 0x7f, 0x00, 0x00, 0x00 };
}
image create bitmap ::merged::arrow5 -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x80, 0x03, 0x00, 0x04, 0x00, 0x04, 0x00, 0x03, 0x7f, 0x04,
       0xbe, 0x03, 0x1c, 0x00, 0x08, 0x00, 0x00, 0x00 };
}
image create bitmap ::merged::arrow6 -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x00, 0x02, 0x00, 0x03, 0x00, 0x03, 0x80, 0x02, 0x88, 0x07,
       0x1c, 0x02, 0x3e, 0x00, 0x7f, 0x00, 0x00, 0x00 };
}
image create bitmap ::merged::arrow7 -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x00, 0x02, 0x00, 0x03, 0x00, 0x03, 0x80, 0x02, 0xff, 0x07,
       0x3e, 0x02, 0x1c, 0x00, 0x08, 0x00, 0x00, 0x00 };
}
image create bitmap ::merged::arrow8 -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x80, 0x07, 0x80, 0x00, 0x80, 0x03, 0x00, 0x04, 0x08, 0x04,
       0x9c, 0x03, 0x3e, 0x00, 0x7f, 0x00, 0x00, 0x00 };
}
image create bitmap ::merged::arrow9 -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x80, 0x07, 0x80, 0x00, 0x80, 0x03, 0x00, 0x04, 0x7f, 0x04,
       0xbe, 0x03, 0x1c, 0x00, 0x08, 0x00, 0x00, 0x00 };
}
image create bitmap ::merged::arrow10 -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x00, 0x07, 0x80, 0x00, 0x80, 0x00, 0x80, 0x03, 0x88, 0x04,
       0x1c, 0x07, 0x3e, 0x00, 0x7f, 0x00, 0x00, 0x00 };
}
image create bitmap ::merged::arrow11 -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x00, 0x07, 0x80, 0x01, 0x80, 0x00, 0x80, 0x07, 0xff, 0x04,
       0x3e, 0x03, 0x1c, 0x00, 0x08, 0x00, 0x00, 0x00 };
}
image create bitmap ::merged::arrow12 -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x80, 0x07, 0x00, 0x04, 0x00, 0x02, 0x00, 0x02, 0x08, 0x02,
       0x1c, 0x01, 0x3e, 0x00, 0x7f, 0x00, 0x00, 0x00 };
}
image create bitmap ::merged::arrow13 -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x80, 0x07, 0x00, 0x04, 0x00, 0x02, 0x00, 0x02, 0x7f, 0x02,
       0x3e, 0x01, 0x1c, 0x00, 0x08, 0x00, 0x00, 0x00 };
}
image create bitmap ::merged::arrow14 -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x00, 0x03, 0x80, 0x04, 0x80, 0x04, 0x00, 0x03, 0x88, 0x04,
       0x9c, 0x07, 0x3e, 0x00, 0x7f, 0x00, 0x00, 0x00 };
}
image create bitmap ::merged::arrow15 -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x00, 0x03, 0x80, 0x04, 0x80, 0x04, 0x00, 0x03, 0xff, 0x04,
       0xbe, 0x07, 0x1c, 0x00, 0x08, 0x00, 0x00, 0x00 };
}
image create bitmap ::merged::arrow16 -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x00, 0x03, 0x80, 0x04, 0x80, 0x07, 0x00, 0x04, 0x08, 0x06,
       0x9c, 0x03, 0x3e, 0x00, 0x7f, 0x00, 0x00, 0x00 };
}
image create bitmap ::merged::arrow17 -foreground DodgerBlue3 -data {
    #define arrows_width 12
    #define arrows_height 10
    static unsigned char arrows_bits[] = {
       0x00, 0x00, 0x00, 0x03, 0x80, 0x04, 0x80, 0x07, 0x00, 0x04, 0x7f, 0x06,
       0xbe, 0x03, 0x1c, 0x00, 0x08, 0x00, 0x00, 0x00 };
}
