# The Game List window

The Game List (`Windows > Game List`, `Ctrl+L`) is one window for both a single
database and a view over several databases. It uses the merged-list engine
(`tcl/windows/merged.tcl` + `tcl/mergedlist.tcl`); the single-database window
`tcl/windows/gamelist.tcl` is gone, and the reusable `glist` treeview widget it
shared with the merge dialog lives in `tcl/windows/glist.tcl`. The retired
window's `::glist_ColOrder` / `ColWidth` / `ColAnchor` / `Sort` / `FindBar` /
`Layouts` option keys are no longer saved; the merge dialog's widget keeps its
own layout state in memory, and the Game List's layouts are the `::merged_*`
ones below.

## What it shows

- `Ctrl+L` opens the window on the database of the game on the board
  (`::curr_db` / `sc_base current`), as a one-source view.
- A search over several databases presents one merged view over all databases
  in the set. Rows carry the database they came from and each action applies to
  that row's database.
- Every sortable heading sorts the whole view: Database, Number, White, Black,
  ratings, result, moves, date, event, site, round, ECO, comments, variations,
  flags and the remaining legacy fields.
- The tree window's best-games list is this window over the tree's view and
  follows the tree's position filter (`::tree::best`, `::updateTreeFilter`).

## Columns and layouts

The 24 legacy fields plus the Database column are available with per-field
width, alignment and order. The header menu adds/removes fields, aligns them,
and manages named layouts: `Rating/Date`, `Date/Event`, `Full`, and saved
`Custom` layouts (save, rename, delete, reset). Column order, widths, anchors,
sort criteria and the find-bar state are persisted per layout through
`::options.store` (`::merged_ColOrder`, `::merged_ColWidth`,
`::merged_ColAnchor`, `::merged_Sort`, `::merged_FindBar`, `::merged_Layouts`).
Dragging a separator writes the width into the layout; dragging a heading
reorders columns; clicking a heading sorts (Ctrl-click adds a column).

## Find and filter

- The find bar (`Ctrl+F`) does text find next/previous and find-current-game.
- Its go button applies the free-text filter (`::merged::Awesome`): names in
  player/event/site, explicit fields (`player`, `white`, `black`, `event`,
  `site`, `eco`, `date`, `welo`, `belo`, `elo`, `gnum`), comparisons and ranges
  (`welo >2500`, `>2013`, `A00-B99`), `!` to exclude and `+` for OR. An empty
  expression resets the view's filter.
- Filter buttons reset or negate the view's filter and run board/position,
  header and material searches; the board-filter toggle composes the `tree`
  filter for the current position.
- The statistics button shows positional statistics for the board position
  under the list; clicking a move plays it and turns the positional filter on.
- Tournament and crosstable buttons open their windows for the selected game.

## Actions

Right-clicking a row offers Load Game, Open in PGN Viewer, Merge Game, Merge
Game in another database, Copy Game to another database, Batch annotate,
Publish to Lichess study, Strip (comments/non-annotation comments/variations/
all), Delete/Undelete selected, copy/export selected, export filter, copy games
to another database, and removal from the filter (this game, above, below,
selection), plus Find Bar and Find current game. Delete/undelete all in filter
is on the list menu/actions. Multi-page selection (`::mergedMultiSel`) is kept
across page redraws so an action covers selected games on other pages.
`Ctrl+C`/`Ctrl+V` copy and paste games through the keyboard clipboard.

## Window menu

There is one Window menu entry: `Game List` (`Ctrl+L`). The separate
`Merged game list` entry (`Ctrl+Shift+L`) and the `One list by default` toggle
are retired, and no per-database Game List windows are opened from a search over
several databases.

## Tests

- `tests/tcl/mergedlist.tcl` -- merged-list model, criteria, paging.
- `tests/tcl/merged_window.tcl` -- the Game List window: opening, columns and
  layouts, sorting, paging, find bar, free-text filter, filter/delete/export/
  copy actions, popup menu, multi-page selection, keyboard clipboard, positional
  filter/stats, tree best-games view, menus.
- `tests/tcl/game_list_search.tcl` -- free-text filter expressions.
- `tests/tcl/dbselect_set_target.tcl` -- views and the picker.
