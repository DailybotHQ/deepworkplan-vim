# Performance: the startup budgets of v2

Speed is the first requirement of v2. This document states the budgets, how
they are measured, what each path of the editor may do, and when a change
must run the startup gate.

## The two budgets

| Start | Median overhead over `nvim --clean`, at most |
|---|---|
| Opening a file | 30 ms |
| With no argument | 45 ms |

The overhead is the median of the configuration minus the median of bare
Neovim on the same machine, in the same run. It is never an absolute time: a
slow runner slows both legs alike, so the gate means the same on every
machine. The second budget is larger because with no argument the explorer
opens and fills and the start page draws.

## How they are measured

`bash tests/perf/startup.sh [--runs N] [--json]`:

- Four cases run headless with `--startuptime`, with the configuration,
  state, cache and data directories under a scratch path: bare Neovim
  (`nvim --clean`) and the configuration, each opening `README.md` and each
  with no argument. They take turns within a round, so a busy moment of the
  machine falls on all of them.
- One warm-up round is discarded. The number of a run is the last clock entry
  of its `--startuptime` log; a case reports the median of N runs, 10 by
  default.
- The overhead of a start is the median of the configuration minus the median
  of bare Neovim started the same way: the file case against the bare file
  case, the empty case against the bare empty case.
- The script prints every median (`--json`: one object) and exits 1 when a
  budget is exceeded, 2 when Neovim did not start cleanly.

A limit, stated: a headless run ends before the editor draws its first
frame, so work that v2 defers past that frame by design (the start page, the
first fill of the explorer) is not in the number. The budgets guard the boot
path itself; the deferred work is guarded by the rule that it never blocks
the first frame.

## The frozen v1 numbers

Measured on 2026-12-07, headless, on the installed v1 with its 40 plugins
(Neovim 0.12.6, macOS). Medians of 10 warm runs, in milliseconds:

| Case | Bare Neovim | v1 | Overhead of v1 |
|---|---|---|---|
| Opening a file | 30.8 | 241.8 | +210.9 |
| With no argument | 9.8 | 206.3 | +196.5 |

Most of it was code loaded eagerly: about 182 ms of Lua modules required by
the plugins and 32 ms of their VimScript. The language was not the cost; the
amount of code loaded before the first file opened was. v2 loads none of it.

## The numbers of v2

Measured on 2026-12-15 with `bash tests/perf/startup.sh`; medians of 10 runs, in
milliseconds:

| Case | Bare Neovim | v2 | Overhead of v2 | Budget |
|---|---|---|---|---|
| Opening a file (Neovim 0.12.6, macOS) | 22.0 | 24.8 | +2.9 | 30 |
| With no argument (Neovim 0.12.6, macOS) | 7.2 | 10.3 | +3.1 | 45 |

In the contributor container (Neovim 0.12.5, Linux) the overheads were +5.7 and
+4.4 ms.

## What is forbidden where

- **Boot path** (from `init.lua` to the first frame): no process, no
  network, and no disk read beyond the configuration files and the Lua
  modules of the boot chain itself. No feature module is loaded.
- **Redraw paths** (the status line, the tab line, the explorer rows, the
  signs): no process, no file read, no git call. A redraw reads a state
  table and renders it.
- **Per-keystroke paths** (the picker prompt, completion while typing, every
  `TextChanged` hook): no synchronous process and no disk read; each
  keystroke works on data already in memory.
- **Event and save hooks** (signs on save, the explorer refresh, the
  recent-file store): asynchronous, and debounced when the event fires in
  bursts.

## The async rule

No synchronous process, disk read or network call on the boot path or on a
redraw. An external process runs only through `vim.system` with callbacks and
a timeout. Its result updates a state table, a result that arrives after the
user moved on is discarded, and a failure reaches the user as one message
with the output of the tool, never as an error that interrupts.

## The rules that keep it true

- **Nothing under a `pack/` path at boot.** The only runtime paths are
  Neovim's own and the configuration directory; the boot smoke asserts it.
- **A feature loads when its key or its event fires.** A mapping callback
  loads its module on the first press; an autocommand loads a module when
  its event fires. The chain is in [ARCHITECTURE.md](ARCHITECTURE.md#boot-chain).
- **Work that the first frame does not need waits for it.** The first fill
  of the explorer and the start page are scheduled after the frame.
- **No shell-outs on hot paths.** Git facts (the branch, the status, the
  hunks) are fetched asynchronously and cached; an event triggers a refresh,
  never a render.
- **Cached facts in the status line.** The render function is pure over a
  state table; events and async callbacks update the table.

## Running the startup gate

A change touches the boot path when it edits `init.lua`,
`lua/dwpvim/init.lua`, `options.lua`, `config.lua` or `keys.lua`, adds
anything that is required at boot, or changes what is scheduled after the
first frame. For such a change, run `bash tests/perf/startup.sh` before and
after, and record both results in the log of the task. A median overhead
above its budget fails the task, and a regression against the base is
reported even when the budget still holds. CI runs the gate on every pull
request: a change that exceeds a budget does not merge.
