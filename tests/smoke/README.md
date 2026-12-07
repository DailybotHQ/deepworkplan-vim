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
| `boot.lua` | The editor boots headless with nothing besides the own runtime of Neovim: no runtime path lies outside `$VIMRUNTIME` (with its `pack/dist`), its parser directory, the configuration directory, the scratch stdpath directories and the directories Neovim lists by itself from `$XDG_CONFIG_DIRS` and `$XDG_DATA_DIRS`; nothing is sourced from a pack directory other than the own `pack/dist`; no error message was produced; the options of `lua/dwpvim/options.lua` are applied; no module beyond the boot chain and no Lua module outside Neovim and `dwpvim` is loaded; the health module agrees. |
| `keys.lua` | The Live table of `docs/KEYBINDINGS.md` and the live global mappings of the editor are the same, mode by mode, with exactly the documented descriptions; every chord is registered through the table of `lua/dwpvim/keys.lua`; `SPC h h` opens the mapping index (a scratch, unlisted, read-only buffer with one line per mapping) and `q` closes it. |

## Running one smoke by hand

Always through the runner, which provides the scratch directories:

```bash
bash tests/smoke/run.sh boot
```

## Not covered

- Anything the first frame draws: a headless run has no screen. The theme,
  the status line and the explorer are proven by their own smokes on the
  grid; the startup budgets have their own gate
  ([docs/PERFORMANCE.md](../../docs/PERFORMANCE.md)).
- What a drawn session costs. A performance flag is measured by hand before
  it enters `lua/dwpvim/options.lua`.
