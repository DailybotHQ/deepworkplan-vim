# Addon surface — `addon/surface.json`

`surface.json` is the machine-readable contract between DeepWorkPlan Vim
and anything that integrates it — first of all the DeepWorkPlan `vim`
addon, which reads this file instead of guessing paths, versions or
features. The editor never requires DeepWorkPlan, and DeepWorkPlan never
requires the editor; this file only makes the optional integration exact.

## Versioning

| Field | Meaning |
|---|---|
| `interface` | Integer version of **this file's shape and semantics**: `2` since v2.0.0. A breaking change (a key removed or renamed, a meaning changed) bumps it **and** the product's major version. Integrators refuse an unknown interface with one warning and treat the editor as not available — never as an error. |
| `version` | The release tag this tree is (or becomes). It never lags the newest `vX.Y.Z` tag; at a tagged commit it equals that tag. |

Additive changes (a new optional key, a new feature entry) keep the
interface. Pin the editor by tag (`v2.0.1`), never by branch.

### From interface 1 to 2

| Interface 1 (v0.4.0 to v1.1.4) | Interface 2 |
|---|---|
| `identity_files` are the pair of v1, `install.lua` and `lua/plugins.lua` | `lua/dwpvim/init.lua` and `install.sh`; the old pair is `version_1_identity_files` |
| `detect.marker` and `legacy_marker` | gone: there is no bootstrap, so there is no marker |
| `install.skip_packages_env` and its note | `install.options`, every option with its environment twin |
| `capabilities.plan_reader`, `orchestra_lanes` | `capabilities` is empty: version 2 reads no plan |
| `uninstall` runs `delete.lua` of v1 with Lua | runs `uninstall.sh` with bash, on a terminal |

## Sections

- **`detect`** — read-only detection. The config dir
  (`${XDG_CONFIG_HOME:-$HOME/.config}/nvim`, `%LOCALAPPDATA%\nvim` on Windows,
  or `DWP_VIM_DIR`) is DeepWorkPlan Vim when it holds every identity file; then
  read `interface` and `version` from its `addon/surface.json`. `states` spells
  out the four cases and what each one implies.
- **`install`** — the tag-pinned path: download `install.sh`, verify
  `script.sha256`, run it with `bash install.sh`. They are three steps on
  purpose: none pipes a download into a shell. `manual` and `windows` list the
  clone at the tag, which is a complete installation. `consent` restates the
  rule: an existing config is moved aside only after an interactive yes (or
  `--yes`), and a run without a terminal leaves it untouched.
- **`features`** — what a person gets, with the keys, the commands and the first
  tag that ships it in its current form. Only what is in the tagged tree.

## How it stays true

`tests/smoke/addon_surface.lua` (part of `bash tests/smoke/run.sh`) fails when a
claim stops describing the tree: the version against `install.sh`,
`CHANGELOG.md` and the release tags, the checksum against the bytes of
`install.sh`, the identity files and the options against the scripts, the
license against `LICENSE`, and every key and command against the editor.

When `install.sh` changes, update `install.script.sha256` in the same commit.
The steps of a release: [CONTRIBUTING.md](../CONTRIBUTING.md#releases).
