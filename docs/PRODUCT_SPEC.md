# DeepWorkPlan Vim v2: product specification

Status: v2 target - being implemented by PLAN_020_v2_from_scratch_rebuild.

## What v2 is

DeepWorkPlan Vim v2 is a Neovim configuration rebuilt from scratch: native
Lua on Neovim 0.12 or newer, with **zero plugins at startup**. Every feature
is our own Lua over the built-in APIs of Neovim (`vim.lsp` with
`vim.lsp.completion`, `vim.snippet`, `vim.text.diff`, `vim.system`, `vim.fs`, the
tree-sitter highlighter with the parsers Neovim bundles, `vim.ui` and
`vim.notify`); starting the editor installs, clones and bootstraps nothing.

Performance is the first requirement, stated as a budget: at most 30 ms of
median startup overhead over bare Neovim when opening a file, at most 45 ms
with no argument ([PERFORMANCE.md](PERFORMANCE.md)). The file explorer is
the center of the editor: on screen from the first frame, docked on the
left, folded with one key, `SPC e`. The rest stays minimal, by the decision
of the owner: v2 opens files, walks the folder structure and reviews
changes, with no plugin and no Deep Work Plan surface.

v2 is an independent implementation: it shares no line with the editor it
replaces, which descended from a third-party configuration. It is licensed
MIT, and `CREDITS.md` keeps a short mention of the editor that inspired it.

## Positioning

DeepWorkPlan Vim is the terminal editor for
[Deep Work Plan](https://deepworkplan.com), which offers it as its optional
`vim` addon, pinned by tag; the addon reads the machine-readable surface in
`addon/` instead of guessing. The independence holds in both directions:

- **Deep Work Plan never requires the editor.** The methodology is complete
  with any other editor, and with none; a repository that declines the addon
  is as conformant as one that takes it.
- **The editor never requires Deep Work Plan.** It needs no skill to install
  or run. It reads no plans, so a repository without them is no special case
  and nothing fails for their absence.

## Product focus

> A fast, friendly terminal editor for walking a repository, seeing what
> changed, reading each diff and approving or discarding it - with zero
> plugins at startup, the file explorer always at hand, and a keyboard
> contract that a person and a coding agent can both rely on.

Every change is judged against this sentence: a feature that serves none of
the six pillars below needs a reason to exist.

| Pillar | What it lets the user do | Done when |
|---|---|---|
| Navigate | Walk the folder tree, find a file by name, reopen a recent file, search the project text, move between buffers, windows and a terminal | any file of a project is two or three keystrokes away, and the explorer is on screen from the first frame |
| See what changed | Tell which files changed (marks in the explorer), which lines changed (signs in the margin) and which branch is checked out | a change made by an agent is visible without running a command |
| Review the diff | Open the changed files by group and read each one as a side-by-side diff | reading a change set takes one chord and no git command |
| Approve or discard | Stage, unstage or discard a whole file or one hunk, then commit | each of these is one obvious action, and nothing is lost without an explicit yes |
| Agent-first | Rely on a documented mapping contract, a headless smoke suite and a validated JSON configuration | the keybinding document equals the live mappings, proven by a smoke, and an agent in a terminal pane gets the same surface as a person |
| Friendly and lightweight | Start fast, read every word, lose nothing by accident | both startup budgets hold in CI and every text meets its contrast rule |

## Who it is for

- **The person reviewing agent work.** The central user: sees what an agent
  changed, reads each diff and keeps or discards each change in a few
  keystrokes.
- **Coding agents.** A predictable editor: a mapping contract that is
  written down and tested, and a configuration a machine can check.
- **Contributors.** They build the editor inside the contributor container,
  with headless gates that need only bash, Neovim, git and python3.

## Key capabilities

Grouped by pillar. Each capability names the module that owns it
([ARCHITECTURE.md](ARCHITECTURE.md#capability-map)); the chords are in
[KEYBINDINGS.md](KEYBINDINGS.md).

### Navigate

- **Explorer** (`explorer`). Docked on the left, visible from the first
  frame, collapsible with `SPC e`. It lists lazily and asynchronously,
  follows the current file, and creates, renames, moves and deletes files
  and folders after a confirmation.
- **Find** (`find`, `recent`, `picker`). `SPC f f` and `<C-p>` find a file
  by name, `SPC f o` a recent file, `SPC f w` and `SPC /` the project text,
  `SPC f b` and `SPC b b` a buffer, `SPC f h` the help tags. One floating
  picker serves them all.
- **Buffers, windows and terminal** (`buffers`, `windows`, `terminal`).
  Switch, close, split, move, zoom and resize; a terminal in a split
  (`SPC t t`) and a floating one (`SPC t f`), each toggled by its chord.
- **Native LSP** (`lsp`, `lsp/servers`). Definition, references, hover,
  signature help, rename, code actions and diagnostics on the built-in LSP
  client, with completion and snippets from Neovim. A server starts only for
  its filetypes and only when its command exists.
- **Start page** (`start`). A small text-only page with the most useful
  chords, drawn when Neovim opens with no file, after the first frame.

### See what changed

- **Git status** (`git/status`, `git/signs`). Changed files carry a mark in
  the explorer, changed lines carry signs with `]c` and `[c` to jump between
  hunks, and the status line shows the branch. All asynchronous; outside a
  repository nothing is marked and nothing errors.

### Review the diff

- **Review panel** (`git/review`, `git/diff`). `SPC g s` lists the changed
  files as Staged, Unstaged and Untracked; `Enter` shows one as two windows
  side by side; `SPC g d` opens the panel on the first changed file.
- **History** (`git/log`, `git/blame`). `SPC g l` browses the commits and
  `SPC g b` shows the blame of the current line.

### Approve or discard

- **Stage, unstage, discard** (`git/review`, `git/hunks`). `s`, `u` and `d`
  in the panel act on one file; `SPC g h s` and `SPC g h r` on the hunk
  under the cursor. A discard asks first, and a git command that writes acts
  on one path or one hunk, never on the whole tree.
- **Commit, pull, push** (`git/commit`, `git/remote`). `SPC g c` commits
  from a status buffer, `SPC g C` amends, `SPC g f` pulls fast-forward only
  and `SPC g P` pushes the current branch.

### Agent-first

- **A mapping contract.** [KEYBINDINGS.md](KEYBINDINGS.md) is the contract;
  a smoke proves that every documented row is a live mapping with that
  description and that every live leader mapping with a description is a
  row. `SPC h h` and `SPC ?` show that index.
- **A headless-testable configuration.** The real `init.lua` boots under a
  hermetic harness, and every behavior has a smoke over a scratch tree.
- **A checked configuration.** `dwpvim.json` and `.dwpvim.json` are
  validated: bad input warns and falls back, never crashes
  ([CONFIGURATION.md](CONFIGURATION.md)). `:checkhealth dwpvim` reports the
  runtime paths, the tools and the missing servers.
- **A contributor container.** A small image with a pinned Neovim and Herdr
  runs the working tree as the configuration (`docker/local/`, `dev.sh`).

### Friendly and lightweight

- **Theme** (`palette`, `theme`). Two own color schemes, `dwp` (dark) and
  `dwp-light`, switched with `SPC T t` ([DESIGN.md](DESIGN.md)).
- **Status line and tab line** (`statusline`, `tabline`). Mode, branch,
  path, flags, diagnostics, search count and position; the open buffers as
  tabs. Both render from cached facts: no process and no disk read during a
  redraw.
- **Comment toggle and toggles** (`edit`). `gcc` and `gc` toggle comments;
  the chords under `SPC t` switch line numbers, wrap, spell, inlay hints and
  diagnostic text; `SPC y`, `<C-a>` and `SPC =` are the small editing chords.
- **Installer** (`install.sh`, `uninstall.sh`). One command, pinned to a
  release tag and verified by checksum, with consent and a backup before it
  moves an existing configuration; nothing to bootstrap. The uninstaller
  removes only what the installer created, after listing it and asking.

## Deferred: the plan surfaces

v1 showed the plans of a repository inside the editor. v2 does not: by the
decision of the owner, these surfaces are deferred to a later plan: the plan
sidebar, the plan reader, the lanes view, the plan segment of the status
line, and the plans on the start page.

v2 has none of them. It does not read `.dwp/`, shows no empty state for a
repository without plans, and never fails because a repository has none.
The v1 modules stay in history at the v1 tags.

## Non-goals

- **No plugin manager and no marketplace.** Nothing loads from a `pack/`
  path at startup, and v2 ships no mechanism to add a plugin.
- **No dashboard art, no snippet library, no server-installer plugin, no
  formatter plugins, no tree-sitter parser manager.** Servers and search
  tools come from the system; snippets and highlighting come from Neovim.
- **No Deep Work Plan surface in v2.** The editor is an optional addon in
  both directions: it does not install the skill, and the methodology does
  not require the editor.
- **No support for Neovim below 0.12.**
- **Not an IDE, not a framework, not a wrapper around a coding CLI.** No
  debugger, no scaffolding, no feature outside the pillars. The coding CLIs
  are opt-in build arguments of the contributor container; nothing in the
  editor depends on one vendor.

## Success criteria

- **Startup.** The median startup overhead over `nvim --clean`, on the same
  machine and in the same run, is at most 30 ms when opening a file and at
  most 45 ms with no argument (`bash tests/perf/startup.sh`).
- **Zero plugins.** The real configuration boots with zero plugins at
  startup: no runtime path outside Neovim's own and the configuration
  directory, and nothing sourced from a `pack/` directory.
- **Clean room.** No code, palette, mapping or text of v1 is copied or
  closely imitated: `bash scripts/check-provenance.sh` proves that no
  non-trivial line is shared with the import v1 descended from, and the
  license is MIT with a credit that names the inspiration.
- **The review loop.** From "the agent is done" to every changed file seen,
  every diff read and every change staged or discarded, without typing a
  git command and without losing anything that was not confirmed.
- **Safety.** Every deletion, overwrite, discard and removal asks first; a
  git command that writes acts on one path or one hunk.
- **The contract.** `docs/KEYBINDINGS.md` equals the live mappings in every
  task.
- **Install.** On a fresh machine one verified command produces a working
  editor, and an upgrade from v1 works in place.
- **Independence.** The editor runs with no plan, no skill and no
  repository, and never fails for their absence.
- **Delivery.** Every change reaches `main` through a pull request whose
  `CI gate` passes.
