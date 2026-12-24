<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/DailybotHQ/deepworkplan-vim/main/assets/logo-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="https://raw.githubusercontent.com/DailybotHQ/deepworkplan-vim/main/assets/logo-light.png">
    <img alt="DeepWorkPlan Vim" src="https://raw.githubusercontent.com/DailybotHQ/deepworkplan-vim/main/assets/logo-light.png" width="340">
  </picture>
</p>

# DeepWorkPlan Vim

**A fast terminal editor to walk a repository, see what changed, read each diff
and keep or discard it. Neovim 0.12, native Lua, zero plugins.**

[![CI](https://github.com/DailybotHQ/deepworkplan-vim/actions/workflows/ci.yml/badge.svg)](https://github.com/DailybotHQ/deepworkplan-vim/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/DailybotHQ/deepworkplan-vim)](https://github.com/DailybotHQ/deepworkplan-vim/releases)
[![License: MIT](https://img.shields.io/github/license/DailybotHQ/deepworkplan-vim)](./LICENSE)

Coding agents change many files at once, and somebody has to read the result.
DeepWorkPlan Vim puts the file tree, the changed files and a side-by-side diff
one or two keys apart. It works on its own: no plugin, no account and no other
tool of the ecosystem is needed.

- **Fast.** The configuration adds a few milliseconds to bare Neovim (about 3 in CI),
  and CI refuses a change above 30 ms ([how it is measured](docs/PERFORMANCE.md)).
- **Nothing to download at start.** Every feature is Lua in this repository over
  the built-in APIs of Neovim.
- **Safe.** A deletion, an overwrite and a discard ask first, and a git write
  touches one file or one hunk.
- **Predictable.** [Every key](docs/KEYBINDINGS.md) is a tested contract, for
  people and for agents.

## Install and quickstart

The current release is **v2.0.1**, for macOS, Linux or WSL, with
[Neovim 0.12+](https://github.com/neovim/neovim/wiki/Installing-Neovim).
Download the tag-pinned installer and release checksums, verify the installer,
then run it from a terminal:

```bash
curl -fsSL -o install.sh https://github.com/DailybotHQ/deepworkplan-vim/releases/download/v2.0.1/install.sh
curl -fsSL -o SHA256SUMS https://github.com/DailybotHQ/deepworkplan-vim/releases/download/v2.0.1/SHA256SUMS
awk '$2 == "install.sh" { print }' SHA256SUMS | shasum -a 256 -c -
bash install.sh --version 2.0.1
nvim
```

The verification prints `install.sh: OK`. On Linux, `sha256sum -c -` can replace
`shasum -a 256 -c -`. Stop if verification fails. The
[release assets](https://github.com/DailybotHQ/deepworkplan-vim/releases/tag/v2.0.1)
also include `install.sh.sha256`, `surface.json` and the source archive.
The website's [installer mirror](https://deepworkplan.com/vim/install.sh) is usable
when its checksum matches the pinned release.

The installer clones the configuration to `~/.config/nvim`, or to the `nvim` folder
of `XDG_CONFIG_HOME` when that is set, as Neovim reads it. It needs git and curl,
and there are no plugins to download. It closes with a health check of the
installed editor. `--tools` also installs ripgrep and `fd`, and `--lsp` the
language servers your package manager knows.
It asks before moving an existing foreign configuration to
`~/.config/previous-deepworkplan-vim`; without a terminal it stops unless backup
is explicitly authorized with `--yes`. Local edits are preserved through that
backup path rather than overwritten. Rerunning updates an existing installation,
version 1 included, and keeps your `dwpvim.json`.

For an image or CI environment that already provides git and curl, run the
verified installer as a non-root user:

```bash
bash install.sh --version 2.0.1 --nvim 0.12.5 --skip-packages --strict
```

This installs checksum-verified Neovim into `~/.local/opt`, links it under
`~/.local/bin` and fails when the installed editor does not pass its check. Put
`~/.local/bin` on PATH (`/home/dev/.local/bin` for the contributor image’s `dev`
user). `bash install.sh --help` lists version selection, offline
sources and all other options; [development commands](docs/DEVELOPMENT_COMMANDS.md)
cover the contributor container and mesh.

On Windows, install Neovim with `winget install -e --id Neovim.Neovim`, then use
Git Bash with git on PATH (in PowerShell the folder is `"$env:LOCALAPPDATA\nvim"`):

```bash
git clone --branch v2.0.1 https://github.com/DailybotHQ/deepworkplan-vim.git "$LOCALAPPDATA/nvim"
nvim
```

For a manual Unix install, clone the same tag into `~/.config/nvim` and start
`nvim`. To uninstall, run `bash ~/.config/nvim/uninstall.sh`: it lists what it
removes, asks, and offers to bring your earlier configuration back. Neovim
itself stays installed.

## Core usage

`SPC` is the leader key, Space. The explorer is on the left when the editor
opens. `SPC h h` lists every key, searchable, and runs the one you choose.

| Do this | Keys | What you see |
| --- | --- | --- |
| Walk the folders | `SPC e` | The explorer, opened or folded; `?` inside it lists its keys. |
| Find a file | `SPC f f` or `Ctrl-p` | A fuzzy picker with a preview; `SPC f o` has the recent files. |
| Search the text | `SPC f w` | Matches as you type. |
| Review changes | `SPC g s` | The changed files; Enter opens the side-by-side diff. |
| Keep or discard | `s`, `u`, `d` in that list | Stage, unstage or discard the file; a discard asks first. |
| One hunk only | `]c`, `SPC g h s`, `SPC g h r` | Jump to a change, stage it or discard it. |
| Commit | `SPC g c` | A commit buffer; `SPC g P` pushes, `SPC g f` pulls fast-forward. |
| Code | `gd`, `gr`, `K`, `SPC c a` | Definition, references, documentation and code actions, with a language server. |
| Terminal | `SPC t t`, `SPC t f` | A terminal in a split or floating. |
| Copy, paste | `SPC c`, `SPC v` | The system clipboard; `SPC c` copies the selection. |
| Undo, redo | `SPC z`, `Ctrl-r` | One change at a time. |
| Save, quit | `SPC s`, `SPC q q` | `SPC q q` stays when a change is unsaved; `SPC q w` saves all and quits. |
| Light or dark | `SPC T t` | The other theme. |

**Language servers** come from your system. `:DwpLsp` shows the nine the editor
knows, which of them you have and how to install the rest; `install.sh --lsp`
asks your package manager for them.

**Settings** live in `dwpvim.json` in the configuration directory, and in
`.dwpvim.json` for one project. `:DwpConfig` shows what is in effect and where
each value comes from ([all settings](docs/CONFIGURATION.md)).

**Trouble?** `:checkhealth dwpvim` reports the tools, the settings and the servers.

### Coming from version 1

`install.sh` updates a clean checkout of version 1 in place and keeps your
`dwpvim.json`. With local edits, or another origin, it asks before it moves the
configuration aside. The keys are new, and the plan views of version 1 are not in
this release. The plugins it downloaded stay in the data directory, unused; the
installer says where. The [changelog](CHANGELOG.md) lists what changed.

## How it fits with DeepWorkPlan

DeepWorkPlan offers this editor as its optional
[vim addon](https://deepworkplan.com/kit/vim), pinned by tag; the
[addon surface](addon/surface.json) describes it to machines. Neither needs the
other: the methodology works with any editor, and this editor reads no plans.
Adoption starts at [the quickstart](https://deepworkplan.com/quickstart).

## Part of the DeepWorkPlan ecosystem

[DeepWorkPlan](https://deepworkplan.com) turns any repository into an AI-first,
agent-pilotable codebase. These projects ship together; every addon is optional.

| Repository | Role | Purpose |
| --- | --- | --- |
| [deepworkplan-skill](https://github.com/DailybotHQ/deepworkplan-skill) | Pack | The methodology, specification and kit as an installable agent skill |
| [coding-agents-kit](https://github.com/DailybotHQ/coding-agents-kit) | Addon: agentkit | One command for every coding agent: accounts, quota, `ak pick`, headless runs |
| [devcontainer-kit](https://github.com/DailybotHQ/devcontainer-kit) | Addon: devcontainer | A reproducible dev container per repository, wired to Herdr and the host's accounts |
| [herdr-peers](https://github.com/DailybotHQ/herdr-peers) | Addon: Herdr | Ask an agent in another Herdr pane, on any machine, and get one authorized reply |
| [deepworkplan-vim](https://github.com/DailybotHQ/deepworkplan-vim) (this repository) | Addon: DeepWorkPlan Vim | The terminal editor: file explorer, change review, side-by-side diff |
| [ai-diff-reviewer](https://github.com/DailybotHQ/ai-diff-reviewer) | Required local review | Reviews a change set locally and in CI; every Final Review runs it |
| [agent-skill](https://github.com/DailybotHQ/agent-skill) | Addon: Dailybot | The Dailybot agent skill: progress reports, check-ins, chat and more |
| [deepworkplan.com](https://deepworkplan.com) ([source](https://github.com/DailybotHQ/deepworkplan-website)) | Site and hub | The methodology, specification, kit catalog and `/init.md`; coordinates the ecosystem |

## Security and trust

Verify a release asset before you run it. The installer uses `sudo` for packages
only, and moves a configuration aside only after a yes. The editor downloads
nothing; it reaches a network only when you pull or push. A project's
`.dwpvim.json` cannot name a program to run. The contributor container publishes
SSH on loopback and mounts the SSH files of the host read-only. Report
vulnerabilities privately through [SECURITY.md](SECURITY.md); the
[security guide](docs/SECURITY.md) has the details.

## Documentation and contributing

| Topic | Guide |
| --- | --- |
| Every key | [Keybindings](docs/KEYBINDINGS.md) |
| Settings | [Configuration](docs/CONFIGURATION.md) |
| What the editor is, and is not | [Product specification](docs/PRODUCT_SPEC.md) |
| Why there are no plugins, and how to add one | [Plugins and tools](docs/PLUGINS.md) |
| Boot chain, modules and releases | [Architecture](docs/ARCHITECTURE.md) |
| Startup budgets | [Performance](docs/PERFORMANCE.md) |
| Tests and required gates | [Testing guide](docs/TESTING_GUIDE.md) |
| Every command | [Development commands](docs/DEVELOPMENT_COMMANDS.md) |
| Contributor container | [Container guide](docker/README.md) |
| Addon integration contract | [Addon guide](addon/README.md) |
| Agent instructions | [AGENTS.md](AGENTS.md) |

Read [CONTRIBUTING.md](CONTRIBUTING.md) for setup, gates and the pull-request
process, and [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md) for community expectations.
[CHANGELOG.md](CHANGELOG.md) records each release. Merges publish a new release
only when the tree declares a new version.

## License

[MIT](LICENSE). Inspired by
[mu-vim](https://github.com/AndresMpa/mu-vim) and rebuilt from scratch; the
versions up to v1.1.4 were derived from it and stay under GPL-3.0 at their tags
([CREDITS.md](CREDITS.md)).
