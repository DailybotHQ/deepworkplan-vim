# Keybindings: the mapping contract of v2

The leader is `<Space>`, written `SPC` in the tables. A chord such as
`SPC f f` is the leader, then `f`, then `f`. `<C-p>` is Ctrl-p, `]c` is `]`
then `c`, and a capital letter is typed as written (`SPC T t`, `SPC g C`).
Mode is `n` (normal), `v` (visual and select), `i` (insert) or `t`
(terminal). `n v` marks a chord that is an operator in normal mode and acts
on the selection in visual mode. Module is the module under `lua/dwpvim/`
that owns the callback ([ARCHITECTURE.md](ARCHITECTURE.md)).

Global rows are registered at boot from one table, with a callback that
loads its module on the first press. The keys of a language server are
buffer-local and have a section of their own. This document is the
contract: [DESIGN.md](DESIGN.md#keybinding-style) fixes the style of a row,
and `tests/smoke/keys.lua` proves the live table against the editor.

## Live mappings

| Mode | Keys | Action | Module |
|---|---|---|---|
| n | `SPC h h` | Help: open the mapping index | keys |
| n | `SPC ?` | Help: open the mapping index | keys |
| n | `SPC e` | Toggle the file explorer | explorer |
| n | `SPC T t` | Toggle the theme variant | theme |
| n | `SPC f f` | Find a file by name | find |
| n | `<C-p>` | Find a file by name | find |
| n | `SPC f o` | Open a recent file | find |
| n | `SPC f w` | Search the project text | find |
| n | `SPC /` | Search the project text | find |
| n | `SPC f b` | Find an open buffer | find |
| n | `SPC f h` | Search the help tags | find |
| n | `SPC b b` | Switch to an open buffer | find |
| n | `SPC b d` | Close the current buffer | buffers |
| n | `SPC b o` | Close the other buffers (modified ones stay) | buffers |
| n | `SPC s` | Save the file | buffers |
| n | `SPC q q` | Quit the editor (stays when a change is unsaved) | buffers |
| n | `SPC q w` | Save every file and quit the editor | buffers |
| n | `SPC <Tab>` | Jump to the alternate file | buffers |
| n | `[b` | Go to the previous listed buffer | buffers |
| n | `]b` | Go to the next listed buffer | buffers |
| n | `SPC w h` | Move to the window on the left | windows |
| n | `SPC w j` | Move to the window below | windows |
| n | `SPC w k` | Move to the window above | windows |
| n | `SPC w l` | Move to the window on the right | windows |
| n | `<C-h>` | Move to the window on the left | windows |
| n | `<C-j>` | Move to the window below | windows |
| n | `<C-k>` | Move to the window above | windows |
| n | `<C-l>` | Move to the window on the right | windows |
| n | `SPC w v` | Split vertically | windows |
| n | `SPC w s` | Split horizontally | windows |
| n | `SPC w c` | Close the window | windows |
| n | `SPC w o` | Close the other windows (the left dock stays) | windows |
| n | `SPC w =` | Equalize the window sizes | windows |
| n | `SPC w z` | Toggle the zoom of the current window | windows |
| n | `SPC w <` | Make the window narrower | windows |
| n | `SPC w >` | Make the window wider | windows |
| n | `SPC w -` | Make the window shorter | windows |
| n | `SPC w +` | Make the window taller | windows |
| n | `SPC t t` | Toggle a terminal in a split below | terminal |
| n | `SPC t f` | Toggle a floating terminal | terminal |
| n | `SPC t n` | Toggle line numbers | edit |
| n | `SPC t r` | Toggle relative line numbers | edit |
| n | `SPC t w` | Toggle line wrap | edit |
| n | `SPC t s` | Toggle spell checking | edit |
| n | `SPC t i` | Toggle inlay hints | edit |
| n | `SPC t d` | Toggle diagnostic virtual text | edit |
| n | `SPC t c` | Toggle the color column | edit |
| n | `gcc` | Toggle a comment on the current line | edit |
| n | `gc` | Toggle a comment over a motion | edit |
| v | `gc` | Toggle a comment on the selection | edit |
| n v | `SPC y` | Yank to the system clipboard | edit |
| v | `SPC c` | Copy the selection to the system clipboard | edit |
| n v | `SPC v` | Paste from the system clipboard | edit |
| n | `SPC z` | Undo the last change | edit |
| n | `<C-a>` | Select all | edit |
| n | `SPC =` | Format the buffer through the LSP client | edit |
| n | `]c` | Jump to the next hunk | git.signs |
| n | `[c` | Jump to the previous hunk | git.signs |
| n | `SPC g s` | Open the review panel | git.review |
| n | `SPC g d` | Open the review panel on the first changed file | git.review |
| n | `SPC g h s` | Stage the hunk under the cursor | git.hunks |
| n | `SPC g h r` | Discard the hunk under the cursor (asks first) | git.hunks |
| n | `SPC g c` | Commit the staged files | git.commit |
| n | `SPC g C` | Amend the last commit | git.commit |
| n | `SPC g l` | Browse the commit log | git.log |
| n | `SPC g b` | Show the blame of the current line | git.blame |
| n | `SPC g f` | Pull, fast-forward only | git.remote |
| n | `SPC g P` | Push the current branch | git.remote |

Every row above is a live global mapping with exactly this description, and
every live global mapping of the editor with a description is a row above;
`tests/smoke/keys.lua` proves both ways.

`SPC v` pastes after the cursor, or in place of the selection, which does not
take the place of what was copied. In normal mode `SPC c` starts the code chords.
`SPC z` is about the file of the edit window, also from the explorer, and takes
a count; `<C-r>`, a key of Neovim, brings an undone change back.

`SPC s` asks for a name when the file has none, and never replaces another
file. `SPC q q` names the files with unsaved changes and stays; it asks before it
ends a terminal that still runs. `SPC q w` stays when a file cannot be saved, and
while a commit message is open and not written, since writing it would commit.

## Language server keys

Buffer-local: they exist while a language client is attached to the buffer
and go with the last one. `tests/smoke/lsp.lua` proves this table.

| Mode | Keys | Action |
|---|---|---|
| n | `gd` | Go to definition |
| n | `gr` | List references |
| n | `gi` | Go to implementation |
| n | `K` | Show hover documentation |
| n | `gK` | Show signature help |
| i | `<C-s>` | Show signature help |
| n | `SPC c r` | Rename the symbol under the cursor |
| n | `SPC c a` | Run a code action |
| n | `gl` | Show the diagnostics of the current line |
| n | `[d` | Go to the previous diagnostic |
| n | `]d` | Go to the next diagnostic |

The completion opens while a word is typed and after the trigger characters of
the server, with nothing selected: `<C-n>` and `<C-p>` select, `<C-y>`
accepts, `<C-e>` closes, and `Enter` stays a new line until an entry is
selected. `<Tab>` and `<S-Tab>` jump between the fields of a snippet. These
are the keys of Neovim itself.

## Explorer keys

Buffer-local, inside the explorer window:

- `j` and `k` move down and up; `gg` and `G` jump to the first and the last
  row.
- `h` collapses a folder, or the folder that holds the row; `l` expands a folder or opens a file.
- `Enter` opens the file under the cursor in the edit window and toggles a
  folder; a click does the same.
- `.` roots the tree at the working directory; `R` refreshes it.
- `a` creates a file, `A` creates a folder, in the folder under the cursor or
  the one that holds the row; a name with slashes creates the folders on the
  way. `r` renames, `d` deletes after a confirmation.
- `x` cuts, `c` copies, `p` pastes; a paste over an existing name asks first.
  `y` yanks the path. An open buffer follows its file when it is renamed or
  moved.
- `<` and `>` change the width by two columns, never below 20 or above 120.
- `H` toggles the dotfiles; `?` shows these keys; `q` closes the explorer.

## Picker keys

Inside every picker (find, recent, grep, buffers, help tags, the mapping
index, the commit log):

- Typing filters. `<C-n>` and `<C-p>` move down and up; `<C-u>` and `<C-d>`
  scroll half a page.
- `Enter` chooses and opens in the current window. `<C-v>`, `<C-s>` and
  `<C-t>` choose and open in a vertical split, a horizontal split or a new
  tab.
- `<C-q>` sends the visible items to the quickfix list; `Esc` closes without
  choosing.
- In the text search every keystroke asks the search tool. Choosing a match
  jumps to it and leaves all the matches in the quickfix list.
- In the mapping index, choosing a mapping of the normal mode runs it.

## Review panel keys

Buffer-local, inside the review list:

- `Enter` shows the diff of the file under the cursor.
- `s` stages the file, `u` unstages it, `d` discards it after a Discard or
  Keep confirmation. A staged file is unstaged first. Left alone, with a message: a
  file with unsaved changes; a conflict, until its markers are gone and `s`
  marks it resolved; a submodule or another repository inside this one, which
  is never discarded here; a file whose place a folder took, or the other way; and a rename that
  is not staged, because git has no copy of it.
- `R` refreshes the panel; `q` closes it. The panel also follows what changes
  outside the editor.

Inside a review diff window, `q` closes the two diff windows and returns to
the list, and `SPC g h s` and `SPC g h r` act on the hunk under the cursor, on
either side.

## Commit, log, blame, pull and push

- `SPC g c` and `SPC g C` open the commit buffer. Write and close it (`:wq`) to
  commit; close it without a message to stop. A message that was not used
  comes back the next time, also after the editor was closed: it is kept
  under the state directory until its commit is made, or until
  the buffer is closed empty. The text of an amend belongs to the commit it was
  opened on, and is not offered for another one. An amend replaces the commit it was opened on: when
  another program committed meanwhile, nothing is amended.
- In the log, typing filters by id, date, subject and author, and `Enter`
  opens the commit; `q` closes it.
- `SPC g b` shows who changed the line last, also while the file has unsaved
  changes; `q` or `Esc` closes it.
- `SPC g f` only moves the branch forward and never merges. `SPC g P` pushes
  the current branch to the branch of the same name and never forces; without
  an upstream it creates that branch on the remote. Neither asks for a
  password: without stored credentials the command fails with the message of
  git.

## Hunks

`SPC g h s` and `SPC g h r` act on the one change under the cursor, in the file
or in its review diff. The sign of a deletion is on the line above it. The
patch is the one of git, and it applies whole or not at all:

- Two changes with less than three unchanged lines between them are one hunk
  for git; the editor says so and changes nothing.
- In the diff of a staged file `SPC g h s` takes the hunk out of the index
  again; a staged hunk is not discarded.
- A new file is staged whole. It is discarded in the review panel only.
- A file with unsaved changes, or changed on disk since it was read, is left
  alone with a message. The hunk is read again after the question, so a file
  that changes while it waits loses nothing.
