# DeepWorkPlan Vim v2: architecture

## Shape

One product, one repository. The editor is `init.lua` plus `lua/dwpvim/`.
Around it are the installer (`install.sh`, `uninstall.sh`), the contributor
container (`docker/local/`, `dev.sh`), the tests under `tests/`, the gate
scripts under `scripts/` and the machine-readable addon surface in `addon/`.
There is no plugin, no plugin manager and no runtime path besides Neovim's
own and the configuration directory. The deployment shape is the repository
itself: it is the configuration directory of Neovim.

`.agents/` carries the vendored skills of the Deep Work Plan harness, never
hand-edited. `.dwp/` holds plan output and is ignored except its tracked
`config.json`; `tmp/` holds scratch and is ignored. None of it is part of
the editor.

## Boot chain

```text
init.lua
  \-- require("dwpvim")      lua/dwpvim/init.lua, the only module on the path
       1. options.apply()    the vim.opt defaults; mounts the status line and the tab line
       2. config.load()      defaults, then dwpvim.json, then .dwpvim.json
       3. keys.register()    the mapping table; a callback loads its module on first press
       4. theme.setup()      the colorscheme of the first frame, from theme.variant
       5. lazy events        autocommands that load a feature when its event fires
```

These five steps are the whole boot. No feature module is loaded, no process
is started and no file is read besides the configuration. The status line
and the tab line are options whose expression calls the module that renders
them, so those two load on the first redraw.

The lazy events: `VimEnter` loads `explorer` (when `explorer.auto_open`
allows it) and `start` (when there is no file), each drawing after the first
frame; `FileType` loads `lsp` after the event, for a
file and never for a surface, so a server starts only for its filetypes;
`VimEnter` loads `git` after the first frame, for the marks, the signs and the
branch, and `git` then listens by itself (a save, `FocusGained`, another
working directory, its own folder, the folders the explorer watches);
`BufEnter` and `BufWritePost` load `recent`, which records a file once it is
shown.

## Module map

Everything lives under `lua/dwpvim/`. One line on what each module owns.

Core:

- `init`: the boot chain above and the table of lazy events.
- `config`: the defaults, the schema, the two JSON files and the merge, with the source of each value and the warnings; `:DwpConfig` with `edit` and `reload`. A reload calls `configure()` of every loaded module that has one.
- `options`: the Neovim options v2 sets: the sane defaults and the performance flags that measured as wins; and the package path, which is the one of Neovim alone.
- `keys`: the mapping table and its registration; `index()`, the live mappings through the picker.
- `health`: `:checkhealth dwpvim`: runtime paths, the tools `git`, `rg` and `fd`, the configuration in effect, the missing servers.

Surfaces:

- `start`: the start page, with its chords from the mapping table.
- `scratch`: the one way to make, fill and paint a scratch buffer, and to shorten a text to its window.
- `float`: the floating window for text that is read and closed (the keys of the explorer, a report).
- `confirm`: the confirmation pattern, the one way a destructive action asks.
- `palette`: the semantic roles as values, for the dark and the light theme.
- `theme`: `setup({ variant })`, which applies the palette to every group of [DESIGN.md](DESIGN.md); `:DwpTheme`.
- `statusline`: `render()` over a state table, and `set()`, through which other modules cache their facts in.
- `tabline`: the buffer tab line.
- `layout`: which window is the dock, a float or part of the edit area; `edit_window()`, where files open; `open_dock()` and `guard_dock()` for the surface that takes the dock; `give_back`, for the one that borrows an edit window.
- `picker`: `pick({ items, prompt, preview, on_choice, format, quickfix })`: the scoring (`rank()`, pure), the floating window and its keys; items may arrive later.
- `find`: the sources over the picker: files (one tool per working directory: `rg`, `fd`, or an asynchronous walk), the live text search (`rg`, or a reader of our own), the recent files, the buffers, the help tags.
- `recent`: the ordered, deduplicated store of recent files under the state directory, merged with what other open editors wrote.
- `buffers`: close, close the others, the alternate file, previous and next; the buffer used last and the empty buffer, for a window that needs one.
- `windows`: moves, splits, close, close the others, equalize, zoom, resize.
- `terminal`: the terminal in a split and the floating one, each toggled by its chord.
- `edit`: the comment toggle, the toggles, the clipboard, select all, format on demand.
- `lsp`: one `vim.lsp.config` per server of the setting, enabled the first time one of its filetypes shows up and only when its command exists; the keys and the completion on attach, gone with the last client; the diagnostics settings; `status()` and `report()`, which the health report and `:DwpLsp` show.
- `lsp/servers`: the registry: name, command, filetypes, root markers, install hint.

Explorer (`lua/dwpvim/explorer/`):

- `init`: the public API: `open`, `close`, `toggle`, `is_open`, `reveal`, `set_mark_provider`; the events for follow, re-root and refresh.
- `model`: the tree: lazy asynchronous listing (`vim.uv.fs_scandir` with a callback, so no folder is read on the main loop), the cache and the watcher per open folder, the ignore rule.
- `view`: the dock window and its scratch buffer: the rows from the model, the marks, the keys of the explorer.
- `actions`: the file operations and their confirmations.

Git (`lua/dwpvim/git/`):

- `init`: what is known about the current repository (`current`, `refresh()`, `entry()`, `with()`, `run()`) and the wiring: the mark provider of the explorer, the branch in the status line, the events and the watcher that refresh. `User DwpvimGitChanged` fires after each refresh.
- `runner`: the asynchronous runner over `vim.system`: a timeout, literal file names, no lock for a read, no password prompt in the terminal, no program that the settings of a repository name, one callback, errors as messages.
- `status`: repository detection and the parser of `git status --porcelain=v1 -z --untracked-files=all`.
- `signs`: the changed lines of a buffer against the index through `vim.text.diff`, the signs, and the jumps between hunks.
- `review`: the review panel: the groups, the list, its keys, and the stage, unstage and discard of one file.
- `diff`: the two diff windows and their highlights, computed with `vim.text.diff`.
- `hunks`: the one change that covers a line, staged or discarded with the patch that `git diff` printed, through `git apply`; `parse()` and `at()` are pure.
- `commit`: the commit buffer and the amend, with the message that was not used.
- `log`: the commit log through the picker.
- `blame`: the blame of the current line in a floating window.
- `remote`: pull, fast-forward only; push of the current branch to the branch of the same name; the only module that reaches the network.

## Dependency rule

`dwpvim.*` requires only `dwpvim.*` and the built-ins of Neovim. No
third-party module, nothing under a `pack/` path, no tool at boot. The editor
reaches a feature lazily: a module loads when its key or its event fires,
never because a sibling required it while loading. Two seams keep the
dependencies one-way:

- The explorer owns the mark provider and never requires `git`; `git` calls
  `explorer.set_mark_provider(fn)`.
- The status line owns its state table and never requires `git` or `lsp`;
  they push their facts through `statusline.set()`.

The boot smoke asserts the rule: after boot no runtime path lies outside
Neovim's own and the configuration directory, and nothing was sourced from a
`pack/` directory.

## The async rule

No synchronous process, disk read or network call on the boot path or on a
redraw. An external process runs only through `git/runner` or `vim.system`
with callbacks and a timeout. A result updates a state table and a surface
re-renders from it. [PERFORMANCE.md](PERFORMANCE.md) states what each path
may do.

## Capability map

Where each pillar of the [product focus](PRODUCT_SPEC.md#product-focus)
lives, and which smoke guards it.

| Pillar | Modules | Smokes |
|---|---|---|
| Navigate | `explorer/*`, `find`, `recent`, `picker`, `buffers`, `windows`, `terminal`, `lsp` | `explorer`, `picker`, `find`, `buffers`, `windows`, `terminal`, `lsp` |
| See what changed | `git/status`, `git/signs`, `statusline` | `git_status`, `statusline` |
| Review the diff | `git/review`, `git/diff`, `git/log`, `git/blame` | `git_review`, `git_history` |
| Approve or discard | `git/review`, `git/hunks`, `git/commit`, `git/remote` | `git_review`, `git_hunks`, `git_history` |
| Agent-first | `keys`, `config`, `health`, the smoke suite | `keys`, `config`, `boot` |
| Friendly and lightweight | `palette`, `theme`, `statusline`, `tabline`, `edit`, `start`, `options` | `theme`, `statusline`, `tabline`, `edit`, `boot`, `tests/perf/startup.sh` |

## Test layout

```text
tests/smoke/             headless Neovim over scratch trees
  harness.lua            check and equality helpers; done() exits through cquit when anything failed
  minimal_init.lua       hermetic: state, cache and data under a scratch path, then the real init.lua
  run.sh                 no argument runs every smoke; arguments select smokes; an unknown name fails
  boot.lua keys.lua theme.lua statusline.lua tabline.lua explorer.lua picker.lua
  find.lua buffers.lua windows.lua terminal.lua edit.lua lsp.lua config.lua
  git_status.lua git_review.lua git_hunks.lua git_history.lua addon_surface.lua
  safety.lua start.lua
  fixtures/              the fake language server
tests/perf/startup.sh    the startup budgets
tests/provenance/run.sh  the self-test of the provenance gate, in throwaway repositories
tests/installer/         the installer harness: run.sh and container.sh
tests/docs/run.sh        the self-test of the docs check
tests/release/run.sh     the release scripts, in throwaway repositories
tests/hygiene/run.sh     the self-test of the public-hygiene check
tests/container/run.sh   builds the image and boots the editor inside it
```

A smoke is green only when it prints its `OK <name>:` line and exits 0. A
gate that selects zero smokes is not a pass. The gate scripts:

- `scripts/lint.sh`: every Lua file under `lua/` and `tests/` parses, through Neovim itself (`loadfile`), and every shell script passes `bash -n`.
- `scripts/check-provenance.sh`: no tracked file shares a non-trivial line with the import v1 descended from; exceptions are listed verbatim in `.provenance-allow` with a reason.
- `scripts/check-docs.sh`: every relative link of the Markdown files resolves, no placeholder remains, and nothing that only v1 had is presented as current.
- `scripts/check-workflows.sh`: every workflow is valid and every `run:` step names a repository script that exists.
- `scripts/check-public-hygiene.sh`: no tracked file carries a personal path, a private name, a secret shape or a download piped into a shell.
- `scripts/boot-check.sh`: the installed editor boots headless without errors.

The gates need bash, Neovim, git and python3 only. There is no Go and no
separate Lua interpreter; Docker and network are needed by the container
jobs alone.

## Install shape

- **Hosted installer.** `install.sh` is a release asset, pinned to its tag.
  The user downloads it and `SHA256SUMS`, verifies the installer against
  them, and only then runs `bash install.sh --version v2.0.1`. It keeps the
  consent and backup envelope: an existing foreign configuration is moved
  aside, never destroyed, and rerunning it updates in place. It has nothing
  to bootstrap. Its options: `--version`, `--nvim`, `--yes`,
  `--skip-packages`, `--strict`, `--tools` (ripgrep and `fd`, best effort)
  and `--lsp` (the servers the package manager knows, off by default). A
  headless self-check (`health.self_check`) closes the install; `--strict`
  makes it fatal. It installs 2.0.0 or newer, and an update keeps the
  `dwpvim.json` of the user.
- **Manual.** Clone the tag into the Neovim configuration directory and
  start Neovim. There is nothing else to run.
- **Uninstall.** `uninstall.sh` removes the configuration directory only when
  it is a DeepWorkPlan Vim install, lists what it will remove, asks, never
  removes anything on a run without a terminal, and can restore the previous
  backup.
- **v1 in place.** The update path replaces a v1 installation. The plugin
  data that v1 left under the data directory is not touched and is named in
  the final output.

## CI and the release flow

`.github/workflows/ci.yml` runs on every pull request and on every push to
`main`. Its jobs: the hygiene check and the provenance gate, each with its
self-test; lint, with the docs check, the workflow check and the self-test of
the release scripts; the smoke suite; the startup gate; the installer harness; and the
container install, which also runs `scripts/boot-check.sh` on the installed
editor. A last job named `CI gate` depends on all of them and fails unless
every one succeeded; that single check is what branch protection requires
([BRANCH_PROTECTION.md](BRANCH_PROTECTION.md)). No job parses mappings in Go,
and none needs a Lua parser outside Neovim.

`.github/workflows/auto-release.yml` runs on a push to `main`.
`scripts/release-plan.sh` decides: while `addon/surface.json` names a released
version there is nothing to publish; otherwise it must name the version the
conventional commits since the last tag compute (`feat` the minor version, a
`!` or a `BREAKING CHANGE` footer the major, anything else the patch) and
`CHANGELOG.md` must have its section, or the run fails. Then it tags and
publishes a GitHub Release with the source archive, `install.sh`,
`install.sh.sha256`, `surface.json` and `SHA256SUMS`; the notes are the section
of the changelog. Only the owner
merges a pull request. No workflow and no agent pushes to `main`, merges,
tags or releases on its own.
