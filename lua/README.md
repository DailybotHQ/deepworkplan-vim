# lua/ - the modules of DeepWorkPlan Vim

The `init.lua` at the root of the repository requires `dwpvim` and does
nothing else. The editor lives under `lua/dwpvim/`. Its boot chain is five
steps, in this order, and nothing else runs at boot: no feature module is
loaded, no process is started and no file is read besides the configuration.

1. `options.apply()` - the sane defaults and the performance flags.
2. `config.load()` - the defaults, then `dwpvim.json` in the editor directory,
   then `.dwpvim.json` in the project.
3. `keys.register()` - the mapping table; a callback loads its module on the
   first press.
4. `theme.setup()` - the color scheme of the first frame.
5. The lazy events - the autocommands that load a feature when its event fires.

The target architecture, with every module of the finished editor, is
[docs/ARCHITECTURE.md](../docs/ARCHITECTURE.md).

## Module map

What exists now. One line on what each module owns.

| Module | Owns |
|---|---|
| `dwpvim/init` | The boot chain above. |
| `dwpvim/options` | The Neovim options the editor sets, each with its reason; `apply()`. |
| `dwpvim/config` | The defaults of [docs/CONFIGURATION.md](../docs/CONFIGURATION.md), the two JSON files and their merge; `load()`, `reload()`, `get("explorer.width")`, `all()`, `report()`; the `files`, `sources`, `warnings` and `project` of the last load. A module that keeps something of a value has a `configure()`, which a reload calls. |
| `dwpvim/keys` | The mapping table `rows`, registered by `register()`; `registered()`, the live mappings of the editor; `index()`, the same through the picker. |
| `dwpvim/palette` | Every color of the editor, by semantic role, for both themes, with its fallback on 16 colors. |
| `dwpvim/theme` | The highlight groups by role; `setup({ variant })`, `toggle()`, `colors()`; `:DwpTheme`; the theme follows `background`. `colors/dwp.lua` and `colors/dwp-light.lua` make both reachable through `:colorscheme`. |
| `dwpvim/explorer` | The explorer: `open()`, `close()`, `toggle()`, `is_open()`, `reveal(path)`, `refresh()`, `set_mark_provider(fn)`, `start()`; its events and its keys. |
| `dwpvim/explorer/model` | The tree: asynchronous listings, one cache and one watcher per open folder, the ignore rule; no window. |
| `dwpvim/explorer/view` | The dock window and its buffer, drawn from the rows of the tree. |
| `dwpvim/explorer/actions` | Create, rename, delete, cut, copy, paste and yank, with their confirmations. |
| `dwpvim/confirm` | The confirmation pattern: the safe choice first, anything but the destructive choice is safe. |
| `dwpvim/float` | One float for text that is read and closed. |
| `dwpvim/picker` | `pick(opts)`: prompt, ranked list, preview; `rank(query, texts, limit)`, the pure ranking. |
| `dwpvim/scratch` | `new(opts)` and `write(buf, lines)`: every scratch buffer is made and filled here. |
| `dwpvim/find` | The sources over the picker: `files()`, `recent()`, `grep()`, `buffers()`, `help()`; `sources`, the replaceable list of file tools; `search(root, query, done)`. |
| `dwpvim/recent` | The recent files: `add(buf)`, `list()`, the JSON store. |
| `dwpvim/buffers` | `close()`, `others()`, `alternate()`, `step(n)`; `recent()` and `empty()`, what a window shows when its buffer goes. |
| `dwpvim/windows` | `move()`, `split()`, `close()`, `others()`, `equalize()`, `zoom()`, `resize()`; the dock is never touched. |
| `dwpvim/terminal` | `toggle("split")` and `toggle("float")`. |
| `dwpvim/edit` | `comment()`, the comment operator; `toggle()` and the other toggles; `yank()`, `select_all()`, `format()`. |
| `dwpvim/lsp` | `enable(filetype)`, `status()`, `report()`, `show()` for `:DwpLsp`; `keys`, the buffer-local rows. |
| `dwpvim/lsp/servers` | The registry of language servers. |
| `dwpvim/git` | `current`, `refresh(done)`, `entry(path)`, `with(run)`, `run(arguments, opts, done)`; `User DwpvimGitChanged`. |
| `dwpvim/git/runner` | `run(arguments, opts, done)`, the one way to start git; `report(what, result)`. |
| `dwpvim/git/status` | `parse(text)`, `locate(folder, done)`, `read(root, done)`. |
| `dwpvim/git/signs` | `update(buf)`, `hunks(buf)`, `compare(old, new)`, `jump(step)`. |
| `dwpvim/git/review` | `open(first)`, `close()`, `is_open()`. |
| `dwpvim/git/diff` | `show(entry, staged, opts, done)`, `current()`, `close()`. |
| `dwpvim/git/hunks` | `stage()`, `discard()`; `parse(text)`, `at(parsed, line, side)`. |
| `dwpvim/git/commit` | `open(amend)`. |
| `dwpvim/git/log` | `open()`, `show(root, id, how)`. |
| `dwpvim/git/blame` | `show()`, `parse(text)`. |
| `dwpvim/git/remote` | `pull()`, `push()`; `run`, replaceable by a test. |
| `dwpvim/start` | `open()`, the start page. |
| `dwpvim/layout` | The windows by their part: the dock, the floats, the edit area; `edit_window()`, where files open. |
| `dwpvim/statusline` | `render(view)`, pure over a table of facts; `set(facts)`, how the owner of a fact hands it over; the events that count diagnostics and search matches. |
| `dwpvim/tabline` | The listed buffers as tabs; `start()` shows the line while there is more than one. |
| `dwpvim/health` | `:checkhealth dwpvim`: the runtime paths, the tools `git`, `rg` and `fd`, and the configuration in effect. |

## Dependency rule

`dwpvim.*` requires only `dwpvim.*` and the built-ins of Neovim. No
third-party module, nothing under a `pack/` path, no tool at boot. A feature
loads when its key or its event fires, never because a sibling required it
while loading. [tests/smoke/boot.lua](../tests/smoke/boot.lua) asserts the
rule after every boot: the runtime paths, what was sourced, and the modules
that are loaded.

## A mapping

Every global mapping is one row of `keys.rows`: `{ mode, keys, desc, callback }`.
`keys` is the left-hand side in the key notation of Neovim (`<Space>hh`), and
`callback` loads its module on its first press
(`require("dwpvim.find").files()`), never at boot. The same row goes into the
Live table of [docs/KEYBINDINGS.md](../docs/KEYBINDINGS.md), in its notation
(`SPC h h`). `bash tests/smoke/run.sh keys` proves that the two are the same.

The mappings Neovim ships with (`gc`, `[b`, `grn`, ...) are left alone: the
mapping index leaves them out, and the keys smoke does not count them as rows
of the document. A chord of the editor may take over one of them; its row
then replaces the default.

## A configuration value

A module reads the value in effect when it acts:
`require("dwpvim.config").get("explorer.width")`. Tables merge key by key at
every depth and a later layer wins; a list replaces the list below it as a
whole. The configuration file of the editor directory is the `dwpvim.json` of
this repository.

## An option

An option goes into `options.values` with the reason next to it, and into the
list of `tests/smoke/boot.lua`. A performance flag stays only when a
measurement showed a difference.
