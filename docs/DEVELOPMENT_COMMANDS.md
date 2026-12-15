# Development commands — deepworkplan-vim

Every command verbatim, with preconditions. The short table lives in
[AGENTS.md](../AGENTS.md); this is the authoritative expansion.

## Install (end user, host)

Download → verify → run (the installer pins its own release):

```bash
curl -fsSL -o install.sh https://deepworkplan.com/vim/install.sh
curl -fsSL -o install.sh.sha256 https://deepworkplan.com/vim/install.sh.sha256
shasum -a 256 -c install.sh.sha256      # Linux: sha256sum -c install.sh.sha256
bash install.sh                         # --help lists the options; --version latest|X.Y.Z|'>=X.Y.Z'
bash install.sh --version 2.0.0 --nvim 0.12.5 --skip-packages --strict   # images and CI
bash install.sh --tools --lsp           # also ripgrep, fd and the language servers the package manager knows
```

Manual (there is nothing else to run):

```bash
git clone --branch v2.0.0 https://github.com/DailybotHQ/deepworkplan-vim.git ~/.config/nvim
nvim
```

Windows: clone into `%LOCALAPPDATA%\nvim`.

Uninstall: `bash ~/.config/nvim/uninstall.sh` (lists, asks; `--dir <path>` for
another destination).

## Contributor container

```bash
cp docker/local/dwpvim/.env.example docker/local/dwpvim/.env   # placeholders only
bash dev.sh build      # build image (cache on)
bash dev.sh up         # start compose service (detached)
bash dev.sh shell      # shell as dev in /workspace (== ~/.config/nvim)
bash dev.sh down       # stop
bash dev.sh rebuild    # rebuild image and recreate
```

Selective coding CLIs (all default **false**):

```bash
docker compose -f docker/local/docker-compose.yaml build \
  --build-arg INSTALL_CLAUDE_CLI=true --build-arg INSTALL_CODEX_CLI=true
```

(Build args: `INSTALL_CLAUDE_CLI` `INSTALL_CURSOR_CLI` `INSTALL_CODEX_CLI`
`INSTALL_PI_CLI` `INSTALL_OPENCODE_CLI` `INSTALL_CLINE_CLI` `INSTALL_GROK_CLI`.)

Herdr SSH publishes at `127.0.0.1:22035` (override `HERDR_SSH_HOST_PORT`).
VS Code / Cursor: copy `.devcontainer_example/` → `.devcontainer/`.

## Mesh

```bash
bash dev.sh agents                        # list live Herdr machines/agents
bash dev.sh ask <#> "Prompt..."           # send with reply grant (# from that listing)
bash dev.sh ask <machine-id> <pane> "<prompt>"
```

## Validation (gates)

```bash
bash -n dev.sh
bash -n docker/local/dwpvim/entrypoint.sh
find lua utilities pckr -name '*.lua' -print0 | xargs -0 luac5.4 -p   # full Lua parse
luac5.4 -p lua/mapping/git.lua                                  # scoped Lua parse
bash scripts/check-public-hygiene.sh                            # public-hygiene rules (offline)
bash tests/hygiene/run.sh                                       # hygiene check self-test
bash scripts/boot-check.sh                                      # real config + plugins boot clean (needs the plugins installed)
bash tests/run.sh                                               # contract suite — needs Podman/Docker
cd tests && go test -count=1 -parallel 8 .                      # contract suite — needs Go on host
```

Status of each gate on a bare dev host (bash + lua + git): the first six run;
the last two need a container or Go. See [TESTING_GUIDE.md](TESTING_GUIDE.md)
for the evidence and the fallback.

## Boot check (host, plugins installed)

```bash
bash scripts/boot-check.sh
```

Starts the real configuration headless (a throwaway `XDG_CONFIG_HOME` links
`nvim` to this checkout; plugins and Mason packages come from the data
directory) and fails on any error message, on a core module that does not
load (LSP chain, completion, greeter, telescope, nvim-tree, lualine) and on a
retired plugin that still loads. The smoke suite is hermetic and cannot see a
stale `require` of a plugin; this can. Exit 2 means it could not run (no nvim
or no plugins installed). It installs nothing.

## dwp runtime smokes (host)

```bash
bash tests/smoke/run.sh
```

Headless Neovim over the repo's `lua/` tree with a minimal runtime — no
container, no plugin sync, no network. Five sections (model, sidebar,
reader, statusline, greeter, render, consistency, self-contained, addon surface, plugin lock; 789 assertions) over the committed fixtures
in `tests/fixtures/dwp_plans/`. Required for any change under `lua/dwp/`;
per-section scope and honest non-coverage: `tests/smoke/README.md`. Read
the output for the `assertions OK` sentinel — nvim exits 0 even after a
mid-script crash, so the exit code alone is not a pass.

## Installer harness (host)

```bash
bash tests/installer/run.sh               # all scenarios
bash tests/installer/run.sh 'uninstall*'  # the ones whose name matches
bash tests/installer/container.sh         # in a real image; needs Docker and network
```

The first runs the real `install.sh` and `uninstall.sh` of the working tree in
synthetic homes: no network, no Docker, no Neovim, no Lua interpreter. Success
sentinel: `INSTALLER HARNESS: OK (36 scenarios)`. The second installs in Debian
as a non-root user and starts the real editor; sentinel `CONTAINER INSTALL:
OK`. Scope and bounds: [`tests/installer/README.md`](../tests/installer/README.md).

## DWP harness (plan work)

```text
/dwp-create "<goal>"   /dwp-execute   /dwp-resume   /dwp-status   /dwp-verify   /dwp-upgrade
```

(`#deepworkplan-create …` or plain text on hosts without slash commands; the
flows live in `.agents/skills/deepworkplan/`, discovery is local.)

## Release

Automatic: merge (or push) to `main` triggers
`.github/workflows/auto-release.yml` — nothing to do while
`addon/surface.json` names a released version; otherwise semver from commit
prefixes, refused unless the surface version and a `CHANGELOG.md` section
name it; annotated tag; release notes from the CHANGELOG; assets +
`SHA256SUMS`. `[skip release]` in the merge body also suppresses. Only `main`
publishes; manual dispatch defaults to a dry run; `prerelease: rc.1` cuts
`vX.Y.Z-rc.1`; a re-run after a failed publish finishes that release.

```bash
bash scripts/release-notes.sh v0.4.0               # the notes a release would carry
bash scripts/release-assets.sh v0.4.0 /tmp/assets  # rebuild a release's assets + SHA256SUMS from its tag
```

Verify a downloaded release: `sha256sum -c SHA256SUMS` (macOS:
`shasum -a 256 -c SHA256SUMS`) in the directory holding the assets.

## Orchestra view

- `SPC O` / `:DwpLanes`: select an orchestrator plan and open its read-only lanes.
- `L` in the plans sidebar: lanes for the selected plan.
- `r` in the lanes view: refresh disk and optional live status; `q` / `Esc`: close.
- Optional helper on PATH: `herdr-peers lanes --json` (lanes-v1, protocol 1).

See [PLANS_SIDEBAR.md](PLANS_SIDEBAR.md#orchestra-lanes) for the table and snapshot
contract. No agent CLI, Herdr or helper is required to read recorded lanes.
