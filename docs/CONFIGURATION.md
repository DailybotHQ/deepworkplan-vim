# Configuration of DeepWorkPlan Vim v2

Status: v2 target - being implemented by PLAN_020_v2_from_scratch_rebuild.

v2 is configured in JSON. Two files are read at start, in layers; a later
layer wins.

## Where the settings live

1. **The built-in defaults**, the table below.
2. **`dwpvim.json` in the editor directory.** The editor directory is the
   Neovim configuration directory, which is this repository itself. So
   the sample is already there after an installation, and an update keeps
   the file you edited. What is set here applies to every project.
3. **`.dwpvim.json` in the project.** The project is the working directory
   Neovim was started in. What is set here applies to that project only;
   commit the file to share it. A project file comes with the repository, so
   it cannot name a program to run: `terminal.shell` is ignored there, with a
   warning.

A file that does not exist is not an error. Tables merge key by key at every
depth. A list, a string, a number or a boolean replaces the value above it as
a whole. A key whose name starts with `$` is documentation and is ignored
without a warning (JSON has no comments).

## Rules for bad input

Nothing in a configuration file can stop the editor from starting.

- **An invalid value** (a wrong type, or a value outside the allowed ones)
  is ignored: the value of the layer below stays, which is the default when
  no other file sets it. The warning names the file, the key, the value and
  what the key takes.
- **An unknown key** is warned and ignored. So is an unknown name in
  `lsp.servers`; the other names of the list count.
- **A malformed file** (not valid JSON) is warned and skipped; the layers
  below and above it still apply.
- A warning is one line through `vim.notify` with everything that is wrong in
  a file, once per start or reload.

## Schema and defaults

| Key | Type and allowed values | Default | What it changes |
|---|---|---|---|
| `explorer.auto_open` | `always`, `no_args` or `never` | `always` | `always`: the explorer is visible at start. `no_args`: only when Neovim opens with no file. `never`: only on `SPC e` |
| `explorer.width` | whole number, 20 to 120 | `32` | the width of the explorer window, in columns |
| `explorer.ignore` | list of glob patterns | empty | entries whose name matches a pattern are not listed, at any depth |
| `explorer.show_hidden` | `true` or `false` | `false` | dotfiles are listed at start; `H` toggles them for the session |
| `explorer.follow` | `true` or `false` | `true` | the tree reveals the current file, and re-roots when the working directory changes |
| `theme.variant` | `dark` or `light` | `dark` | the theme at start: `dwp` or `dwp-light` |
| `picker.preview` | `true` or `false` | `true` | the preview window of the picker |
| `picker.max_results` | whole number, 10 to 1000 | `200` | how many candidates the picker renders |
| `picker.recent_size` | whole number, 10 to 1000 | `100` | how many recent files are kept |
| `lsp.servers` | list of server names from the registry | the nine names below | the servers that may start |
| `lsp.diagnostics.signs` | `true` or `false` | `true` | signs in the sign column |
| `lsp.diagnostics.virtual_text` | `true` or `false` | `true` | the diagnostic text after the line |
| `lsp.diagnostics.underline` | `true` or `false` | `true` | the underline of a diagnostic range |
| `git.signs` | `true` or `false` | `true` | the change signs in modified buffers; the explorer marks and the review panel stay |
| `terminal.shell` | a string | empty | the shell of the terminal; empty means `$SHELL`; not from a project file |

Whatever `explorer.auto_open` says, the explorer does not open by itself for a
commit message, a rebase list or a manual page, in diff mode (`nvim -d`), or
when fewer than 20 columns would remain beside it. Started with no file, the
focus is in the explorer; started with a file, it is in the file. Started with
a folder (`nvim src`), that folder becomes the working directory.

The registry of servers (`lua/dwpvim/lsp/servers.lua`) names `lua_ls`,
`ts_ls`, `jsonls`, `yamlls`, `taplo`, `marksman`, `dockerls`,
`rust_analyzer` and `jedi_language_server`. A listed server starts only for
its filetypes and only when its command exists. A name outside the registry
is warned and ignored. `:checkhealth dwpvim` and `:DwpLsp` say which servers
are missing and how to install them. A pattern of `explorer.ignore` is a
glob (`*`, `?` and a bracket class) matched against the name of the entry:
`*.min.js` hides every minified script at any depth.

## The built-in junk list of the explorer

An entry with one of these names is never listed, at any depth, whatever
`show_hidden` and `ignore` say:

```text
.git  node_modules  .cache  dist  build  target  .venv  __pycache__
```

## Commands

- `:DwpConfig` shows every effective value with its source (`default`,
  `editor` or `project`), then the path of each file and the warnings of the
  last load, in a window that `q` closes.
- `:DwpConfig edit` opens `dwpvim.json` of the editor directory, as a new
  file when it does not exist yet.
- `:DwpConfig reload` reads and validates the files again without a restart.
  Every module reads the effective table when it acts, so the new values
  reach the open surfaces. What was decided at start (the opening of the
  explorer, the start page) keeps its effect until the next start.
- `:DwpTheme dark`, `:DwpTheme light` and `:DwpTheme toggle` switch the theme
  for the session. `theme.variant` is the value of the next start; to keep a
  switch, edit the file.

## A complete example file

Every key, at its default except `explorer.ignore`, which shows a value of
its own:

```json
{
  "$comment": "DeepWorkPlan Vim settings. Later layers win: this file in the editor directory, then .dwpvim.json in the project. See docs/CONFIGURATION.md.",
  "explorer": {
    "auto_open": "always",
    "width": 32,
    "ignore": ["*.min.js", ".DS_Store"],
    "show_hidden": false,
    "follow": true
  },
  "theme": { "variant": "dark" },
  "picker": { "preview": true, "max_results": 200, "recent_size": 100 },
  "lsp": {
    "servers": [
      "lua_ls", "ts_ls", "jsonls", "yamlls", "taplo",
      "marksman", "dockerls", "rust_analyzer", "jedi_language_server"
    ],
    "diagnostics": { "signs": true, "virtual_text": true, "underline": true }
  },
  "git": { "signs": true },
  "terminal": { "shell": "" }
}
```

The file at the root of the repository is this one with every value at its
default. It is your settings file after an installation.
