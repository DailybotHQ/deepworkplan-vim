# Smoke suite - headless Neovim over the real configuration

One command, host-runnable with **bash 3.2+ and Neovim 0.12+** (no
container, no plugin sync, no network):

```bash
bash tests/smoke/run.sh              # every smoke, in name order
bash tests/smoke/run.sh boot keys    # the named smokes
```

A smoke is a `tests/smoke/<name>.lua` that asserts on the editor. A smoke is
green only when it prints its `OK <name>:` line, exits 0 and reports no Lua
error on the command line: Neovim exits 0 after a Lua error, so the exit code
alone is not a pass. The runner prints one line per smoke (`boot: OK (N
assertions)`) and `smokes: OK` at the end, or `smokes: FAILED (1 of 2)` and
the output of every failed smoke on stderr. An unknown name fails before any
smoke runs. A run that selects zero smokes is not a pass.

## What a smoke sees

The runner boots the real editor for every smoke:

```bash
nvim --headless -u <repository>/init.lua -c "luafile tests/smoke/<name>.lua" +qa!
```

The boot is hermetic. Each smoke gets its own scratch configuration, state,
cache and data directories; the scratch configuration directory links `nvim`
to the repository, so `stdpath("config")` is the repository. The user's own
Neovim state is never read or written. `$XDG_DATA_DIRS` is set to the
documented default (`/usr/local/share:/usr/share`), so a terminal that adds a
site directory to the runtime path (Ghostty does) cannot change the boot. The
scratch root of a smoke is in `$DWP_SMOKE_ROOT`; `tests/smoke/boot.lua`
checks that every stdpath directory lies under it.

## Writing a smoke

A smoke starts and ends with the harness:

```lua
local h = dofile("tests/smoke/harness.lua")

local config = require("dwpvim.config")
h.eq(config.get("theme.variant"), "dark", "the default theme")
h.check(vim.o.number == true, "number is on")

h.done()
```

- `h.check(cond, fmt, ...)` counts one assertion; `fmt` formats the failure.
- `h.eq(got, want, label)` counts one assertion; tables compare deeply.
- `h.scratch()` returns a fresh, empty temporary directory; it is removed
  when the smoke ends.
- `h.wait(fn, timeout_ms)` runs the event loop until `fn()` is true (1000 ms
  by default) and returns whether it happened.
- `h.child(opts)` boots the real configuration in a second headless editor
  that finishes starting: a smoke itself runs on the command line of its
  editor, where `VimEnter` has not fired and `OptionSet` stays silent. Assert
  in a child what happens at or after the start; the comment above the
  function lists what a child can do.
- A chord that ends in insert mode (every picker) is typed with
  `child.type()`; the synchronous `child.keys()` would wait for ever. A smoke
  that still runs after three minutes fails.
- `h.repository(files)` gives a git repository with one commit that ignores
  the git settings of the person who runs the smoke.
- `h.done()` is the last line. Everything green, it prints
  `OK <name>: <N> assertions` and quits; otherwise it prints every failure
  and exits with a non-zero status.

The name of a smoke is the name of its file. The output is always valid
UTF-8: the harness prints raw bytes as `<80>` and control characters as
`^P`. Check `:messages` before printing anything, so that only the messages
of the boot are seen. Read the editor through `package.loaded` when a module
must not be loaded twice, and let a smoke load a feature module only when
the smoke is about that feature.

## The smokes

| Smoke | Asserts |
|---|---|
| `addon_surface.lua` | Every claim of `addon/surface.json` against the tree: versions, checksum, identity files, options, license, keys and commands. |
| `boot.lua` | The editor boots headless with nothing besides the own runtime of Neovim: no runtime path lies outside `$VIMRUNTIME` (with its `pack/dist`), its parser directory, the configuration directory, the scratch stdpath directories and the directories Neovim lists by itself from `$XDG_CONFIG_DIRS` and `$XDG_DATA_DIRS`; nothing is sourced from a pack directory other than the own `pack/dist`; no error message was produced; the options of `lua/dwpvim/options.lua` are applied; no module beyond the boot chain and no Lua module outside Neovim and `dwpvim` is loaded; the health module agrees. A package left in the data directory does not start; the self-check of the installer passes, and names what broke. |
| `find.lua` | The files by `rg`, `fd` and the walk, each under its own `PATH`, with what each leaves out; the kept listing; the text search with `rg` and with the built-in reader; the recent store over two sessions, its limit and a broken file; the buffers; the help tags. |
| `git_history.lua` | The commit buffer (empty, unwritten, written, refused by a hook, `:wqa`) and the amend; the log with its preview; the blame with and without unsaved lines; push and pull through a recording runner and against a scratch remote, also when both sides moved; every chord outside a repository. |
| `git_hunks.lua` | The parser of a diff; one hunk of three staged or discarded exactly, from the file and from both sides of the review diff; a deletion, the first and the last line, CRLF, a name that is a pattern, a new file; neighbors that cannot be parted; unsaved, outdated and failing cases that change nothing. |
| `git_review.lua` | The groups; the diff, its paint and its rows on the screen grid; stage, unstage and discard of one file (a deletion, a rename, an untracked file, a name that is a pattern) with both answers; what is refused; the diff after a change outside; the windows and the dock after closing. |
| `git_status.lua` | The parser over a real repository (renames, spaces, non-ASCII, deletions, a name that is a pattern) and over conflicts; the marks of files and folders; the signs, the hunk jumps, the branch; a stage, an edit and a branch switch made outside; silence outside a repository and without git. |
| `keys.lua` | The Live table of `docs/KEYBINDINGS.md` and the live global mappings of the editor are the same, mode by mode, with exactly the documented descriptions; every chord is registered through the table of `lua/dwpvim/keys.lua`; `SPC h h` and `SPC ?` list every live mapping through the picker, and choosing one runs it. |
| `buffers.lua` | Closing keeps the windows and the unsaved changes; the modified buffers that stay are named; the moves go around the list; the chords act on the edit window from the dock; a terminal asks before its job ends. |
| `config.lua` | In an editor directory of its own: the defaults, the sample and the example of the document; the merge at every depth; each kind of bad input with its warning and the value that stays; the report with its sources; the reload of what is on screen; `:DwpConfig edit`. |
| `edit.lua` | The comment toggle on a line, a count, a motion, a selection and an embedded language, with the dot and undo; every toggle and its message; the yank to a fake clipboard; select all; the format without a client and through a fake one. |
| `explorer.lua` | Over scratch trees: the dock at the start for each `auto_open` value, lazy listing, the ignore rule, one window at most, the toggle, follow and re-root, the marks of a stub provider, rows that fit the width, files created and deleted from outside, every file operation on disk with the confirmation answered both ways, links that are never followed, a failure as a message, the help, a click, and the last edit window that quits. |
| `lsp.lua` | The registry; nothing starts without the command, its filetype and the setting; the report and the health text of a missing server; over the fake server `fixtures/lsp_server.py` the keys against `docs/KEYBINDINGS.md`, navigation, completion with a snippet, diagnostics, rename and format. |
| `picker.lua` | The ranking, case by case; the rows, the counter and the marker on the grid; every key; each way to open a choice; the quickfix list; the preview, debounced and failing; items that arrive later; the close when the focus is lost; keys typed in one go; a long list searched in slices. |
| `safety.lua` | The findings of the review of version 2: a file name that looks like a command; a repository whose git settings name programs, also one hidden in a clone; a settings file that is a device; the review panel over a folder, a submodule, a conflict and an unstaged rename; a file that changes while a question waits; a replaced file that is open; a folder that cannot be read; a terminal; a commit refused at the exit; an amend after another commit; a push with a local upstream; a link. |
| `start.lua` | The start page beside the explorer with its chords; it goes when a file opens or typing starts; never over a file or a text. |
| `statusline.lua` | Every segment from a table of facts; the live line on the grid: mode, branch, relative path, flags, diagnostics, search count, position; a redraw starts no process and reads no file. |
| `tabline.lua` | The tabs with the active one and the modified marker, the narrow line, two buffers with one name; the line appears with the second listed buffer and goes with it; a click switches in the edit window; a redraw starts no process and reads no file. |
| `terminal.lua` | The split and the floating terminal: the toggles, the job that survives them, the configured shell, `Esc` in each, the end of the shell, a shell that does not exist. |
| `theme.lua` | Both variants define every group the theme promises, including each group `docs/DESIGN.md` names, with true color and on 16 colors; every role keeps its contrast on every surface, computed from the palette; `:DwpTheme`, `SPC T t`, `:colorscheme` and `background` switch the variant, and another color scheme is left alone. |
| `windows.lua` | Splits, moves with both sets of chords, sizes, the zoom there and back, close and close the others; the dock keeps its place and width through all of them. |

## Running one smoke by hand

Always through the runner, which provides the scratch directories:

```bash
bash tests/smoke/run.sh boot
```

## Not covered

- How a real terminal paints a frame: the render smokes read the screen grid of
  a headless editor, not a terminal. The startup budgets have their own gate
  ([docs/PERFORMANCE.md](../../docs/PERFORMANCE.md)).
- What a drawn session costs. A performance flag is measured by hand before
  it enters `lua/dwpvim/options.lua`.
