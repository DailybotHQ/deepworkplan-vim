# DeepWorkPlan Vim v2: terminal UI design

Status: v2 target - being implemented by PLAN_020_v2_from_scratch_rebuild.

## Scope and voice

This document fixes where every surface of v2 sits, which highlight role
paints it, how a destructive action asks and how the editor speaks. Read it
before building any interface: the theme smoke and the render smokes check
against it.

Labels are short English words with a literal meaning. A state is shown with
its name and never inferred: a command that failed says so, and is never
rendered as idle or done.

## Layout

```text
+-- tab line (only when more than one buffer is listed) ---------------+
| +------------+------------------------------------------------------+ |
| | left dock  | edit area                                            | |
| | explorer   |  +-----------------------+-----------------------+  | |
| | or review  |  | a/ path (base)        | b/ path (working)     |  | |
| | list       |  | diff window           | diff window           |  | |
| |            |  +-----------------------+-----------------------+  | |
| +------------+------------------------------------------------------+ |
+---------------------------------------------------------------------+
| status line                                                         |
+---------------------------------------------------------------------+
```

- **Left dock.** One vertical window at the top left, 32 columns wide by
  default. It holds the explorer, or the review list while the review panel
  is open.
- **Explorer.** The scratch buffer `dwpvim://explorer`: the root path on the
  first row, then the tree, indented two cells per level, with `+` for a
  collapsed folder and `-` for an expanded one, a one-cell git mark and the
  name; a link ends in `@`. The explorer draws ASCII only, so no font is needed and the screen
  grid can be tested exactly.
- **Edit area.** Every window that is neither the dock nor a float. Files
  open in the edit window: the window that was current before the explorer
  or a picker was used, or else the first window of the area.
- **Review panel.** The list, the scratch buffer `dwpvim://review`, takes
  the left dock; the explorer folds while the panel is open and keeps its
  state. The list shows the groups Staged, Unstaged and Untracked, each a
  header row with its count, then its files by path. `Enter` opens the diff
  of that file in the edit area as two vertical windows: `a/ path` (the
  index) and `b/ path` (the working file), or HEAD and the index for a staged
  file; both are scratch buffers with the whole text. The focus goes to the
  right one, at the first hunk. Rows of `-` fill the shorter side, so equal
  lines stay level. The diff follows its file, and closes when the file leaves
  its group; a file that opens takes the window back.
  `q` in a diff closes the two windows and returns to the list; `q` in the
  list closes the panel, and the explorer returns if it was open. `SPC e`
  swaps the dock back to the explorer while the panel stays.
- **Picker.** One floating window, centered: 80 % of the width and 60 % of
  the height of the editor, at most 120 columns and 30 rows. Its first row
  is the prompt, where the cursor stays; the rows below are the results, the
  current one highlighted and marked with `>`, at most `picker.max_results` of
  them; the right end of the first row counts the matches. With the preview
  on, the two floats share up to 90 % of the width (180 columns at most): the
  second, of the same height, sits to the right and shows the candidate
  through the preview callback. Under 90 columns there is no preview. A list
  without rows says why: `Searching`, `Nothing to choose from` or `No match`.

  A query is one or more words; each must match, in any order, its characters
  in sequence. A match is better when its characters are consecutive, start
  words, or are in the file name, best at its start; between equals the
  shorter text wins, then the alphabet. A capital letter makes its word
  respect the case.
- **Terminals.** One in a split below the edit window, about a third of its
  height, and one floating, 80 % by 70 % of the editor. Hiding one keeps its
  job; it goes when its shell ends. `Esc` belongs to the program in the
  split; in the float it goes to normal mode, and a second one hides it.
- **Commit buffer.** The buffer `dwpvim://commit` in a split above the edit
  window: the message area on top, a line that cuts it off, and below it the
  branch and the staged files. Writing and closing it commits; an empty
  message does nothing. A message that was not written, or that git or a hook
  refused, is there the next time. A line that starts with `#` above the cut
  is part of the message.
- **One commit.** The scratch buffer `dwpvim://commit/<id>` in the edit window:
  the message, the files and the patch; `q` closes it.
- **Start page.** The scratch buffer `dwpvim://start`, text only, in the
  edit window when Neovim opens with no file: the product name, the most
  useful chords (each with its description), and the working directory. It
  goes when a file opens; `i`, `a` and `o` start an empty buffer in its place.
- **Status line.** One line per window, in this order: mode, branch,
  relative path, the modified `+` and read-only `-` flags, the diagnostics
  (`E` and `W` counts), the search count, line and column, the position in
  the file. An inactive window draws the same segments without the mode. The
  groups of the branch and the diagnostics have no background, so the line
  keeps its own.
- **Tab line.** The listed buffers as tabs, each its name and `+` when
  modified, the active one highlighted; its folder goes in front when two
  buffers share a name. Tabs that do not fit are dropped from the sides, with
  `<` or `>` in their place, and the active one always stays. A click on a tab
  shows its buffer in the edit window.

## Semantic highlight roles

A surface names a role and the theme gives it a value. No module and no
document other than `lua/dwpvim/palette.lua` holds a color value. Where v2
has no group of its own, a role is reached through the groups of Neovim.

| Role | Paints | Groups of Neovim that carry it |
|---|---|---|
| background | the canvas | `Normal` |
| alt background | secondary chrome: the tab line, inactive status lines, the current row | `TabLineFill`, `StatusLineNC` |
| float background | floating windows and popups | `NormalFloat`, `Pmenu` |
| foreground | body text | `Normal` |
| dim | secondary text, guides, indicators | `Comment`, `LineNr`, `NonText`, `WinSeparator` |
| bright | titles, the root row, group headers | `Title` |
| border | window and float borders | `WinSeparator`, `FloatBorder` |
| accent | folders, the matched part of a candidate, the keys of the start page | `Directory`, `PmenuSel` |
| added | added lines and signs, staged files | `DiffAdd` |
| changed | changed lines and signs, unstaged files | `DiffChange` |
| removed | removed lines and signs, deletions | `DiffDelete` |
| error | errors and failure messages | `ErrorMsg`, `DiagnosticError` |
| warning | warnings | `WarningMsg`, `DiagnosticWarn` |
| information | information diagnostics | `DiagnosticInfo`, `MoreMsg` |
| hint | hint diagnostics | `DiagnosticHint` |

The syntax roles are keyword, string, comment, function, type, variable,
constant, number and boolean. The theme gives each its value on its
tree-sitter capture (`@keyword`, `@string`, `@comment`, `@function`, `@type`,
`@variable`, `@constant`, `@number`, `@boolean`) and the same value on the
classic group of Neovim (`Statement`, `String`, `Comment`, `Function`,
`Type`, `Identifier`, `Constant`, `Number`, `Boolean`), so a filetype without
a parser reads the same way.

## Our own highlight groups

Every group of v2 starts with one of five prefixes. The role is in parentheses.

- `Explorer*`: `ExplorerRoot` (bright), `ExplorerFolder` (accent),
  `ExplorerFile` (foreground), `ExplorerDim` (dim), `ExplorerCursorLine` (alt
  background), `ExplorerMarkStaged` (added), `ExplorerMarkChanged`
  (changed), `ExplorerMarkDeleted` (removed), `ExplorerMarkUntracked`
  (changed).
- `Picker*`: `PickerPrompt` (bright), `PickerMatch` (accent),
  `PickerSelected` (alt background), `PickerDim` (dim), `PickerBorder`
  (border).
- `Start*`: `StartName` (bright), `StartKey` (accent), `StartHint`
  (foreground), `StartDim` (dim).
- `GitSign*`: `GitSignAdd` (added), `GitSignChange` (changed),
  `GitSignDelete` (removed): the sign column of a modified buffer, with the
  text `+`, `~` and `_`.
- `Review*`: `ReviewGroup` (bright), `ReviewFile` (foreground),
  `ReviewSelected` (alt background), `ReviewDim` (dim), `ReviewAdded`,
  `ReviewChanged`, `ReviewRemoved` (the line highlights of the diff windows).

The mark of the explorer is one cell before the name: `?` untracked, `A`
added, `R` renamed, `M` modified, `D` deleted. A path with unstaged changes
paints its mark in `ExplorerMarkChanged`, or `ExplorerMarkDeleted` when it is
a deletion; a path that is only staged paints it in `ExplorerMarkStaged`. `U`
is a conflict. A folder that holds changes carries `*`, as staged only when all
of them are. The
status line and the tab line use only the groups of Neovim: `StatusLine`,
`StatusLineNC`, `TabLine`, `TabLineSel`, `TabLineFill`, and `Directory`,
`ErrorMsg` and `WarningMsg` for the branch and the diagnostics.

## The two themes

`dwp` is the dark theme and `dwp-light` the light one. Both are selected with
`:colorscheme`, switched with `:DwpTheme dark`, `:DwpTheme light`,
`:DwpTheme toggle` or `SPC T t`, and chosen at start by `theme.variant`.
Applying a variant also sets `background` to match, so everything in Neovim
that keys on it agrees, and setting `background` applies the variant it
names. Another color scheme is left alone.

With true color every role has its exact value. Without it every role falls
back to an index of one 16-color map (`system` in `lua/dwpvim/palette.lua`),
the same map in both themes. Sixteen colors leave no room for a second
background that keeps the contrast, so there a surface that is only a tint is
shown with an attribute: the selection, the search and the current row of a
list are reversed, the cursor line is underlined, and an added, changed or
removed line paints its text in the color of the state.

Beside the roles above, the palette holds the tints they are drawn on:
`selection` (the selection, the status line, the references of a symbol),
`search`, the three line tints `added_line`, `changed_line` and
`removed_line`, and `changed_text` for the changed words of a line.

## The contrast rule

Contrast is the ratio of relative luminance between a text and the background
it is drawn on. The rule holds in both themes and in both color modes:

- Normal-text roles keep at least 4.5:1 against the background, the alt
  background and the float background: foreground, bright, accent, added,
  changed, removed, error, warning, information, hint, and every syntax role
  except comment.
- Dim roles keep at least 3:1: dim, comment and border.
- `ReviewAdded`, `ReviewChanged` and `ReviewRemoved` tint the background of a
  line; the text on them stays the normal foreground and keeps its own
  ratio.

- On a tint the body text keeps 4.5:1, and so do the branch and the
  diagnostics on the status line.

`tests/smoke/theme.lua` computes the ratios from the palette for every role.

## The confirmation pattern

Nothing destructive happens without an explicit yes: deleting a file or a
folder, overwriting through a rename or a paste, discarding a file or a hunk,
removing the configuration. The pattern is one `vim.ui.select`:

- The prompt names the exact object and the loss: `Discard changes in
  src/a.lua?`, `Delete docs/old.md?`, `Rename notes.md to README.md? README.md
  exists and is replaced.`
- There are two choices: the safe one first (`Keep` or `Cancel`) and the
  destructive one (`Discard`, `Delete`, `Overwrite`). `Enter` on the first
  choice is the safe answer; `Esc`, `q` and `Ctrl-c` mean the same.
- Answered no, nothing changes and nothing is reported. Answered yes, the
  action runs and one notification reports the outcome or the error.

One confirmation covers one object: a file, a hunk, the configuration. v2 has
no bulk discard. `uninstall.sh` asks the same question in the terminal and
removes nothing on a run without a terminal.

## The notification pattern

A message is one line through `vim.notify`, at a level. Information reports
an outcome (`Staged src/a.lua`), a warning reports a fallback or something
skipped (`rg not found: searching with the built-in walk`), an error reports
a failure with the output of the tool that failed. A notification never asks
a question (a question is the confirmation pattern) and never opens a window.
The warnings of the configuration use the same channel.

## Keybinding style

- The leader is `<Space>`. Every chord has exactly one action, and every
  mapping has a description: a short verb phrase in English that starts with
  the verb (`Find a file by name`), with no key names and no trailing period.
- Chords group by noun under the leader: `SPC f` find, `SPC b` buffers, `SPC
  w` windows, `SPC t` terminal and toggles, `SPC g` git, `SPC c` code, `SPC
  T` theme, `SPC h` help. A noun inside a noun takes a third key (`SPC g h`
  for hunks).
- A surface with keys of its own (the explorer, the review panel, a picker,
  a diff window) uses buffer-local mappings, `q` to leave and `?` for help
  when it has more than six keys.
- Every chord is a row of [KEYBINDINGS.md](KEYBINDINGS.md), and the keys
  smoke proves the two are the same.

## Window rules

- One explorer window at most, and one left dock. No other module opens a
  second explorer, and close-others keeps the dock.
- A floating window closes on `Esc` and when it loses focus. It never takes
  the place of an edit window.
- A scratch buffer (`buftype` `nofile`) is never listed, is not modifiable
  and is never written. Every scratch buffer of v2 is named with the scheme
  `dwpvim://` followed by its surface: `dwpvim://explorer`,
  `dwpvim://review`, `dwpvim://start`, `dwpvim://blame`, and the preview and
  the diff buffers.
- A file opens in the edit window, never inside the dock or a float. A split
  from a picker or a window chord starts from the current edit window.
- Widths and indents count display cells, so a wide character counts as two.
  A name longer than its window is shortened to fit and never pushes the row
  out of the window.
- The keyboard reaches everything. The mouse only adds: a click opens in the
  explorer, toggles a folder, and switches tabs.
- A close that would lose unsaved changes does not close that buffer: it
  stays open and is named in one notification.

## Accessibility of the text interface

- Contrast holds in both themes and both color modes, by the rule above.
- No meaning is carried by color alone. Every state also has text: a
  modified buffer shows `+`, a changed file shows its letter mark, added,
  changed and removed lines carry `+`, `~` and `-`, diagnostics show `E`,
  `W`, `I` and `H`, and the current row of a list is the cursor row.
- Everything works from the keyboard, in an 80-column window as in a wide
  one: the floats shrink with the editor and long names are shortened, never
  cut out of the window.
