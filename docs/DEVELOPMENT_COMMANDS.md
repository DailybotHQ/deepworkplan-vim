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
bash install.sh --version 2.0.1 --nvim 0.12.5 --skip-packages --strict   # images and CI
bash install.sh --tools --lsp           # also ripgrep, fd and the language servers the package manager knows
```

Manual (there is nothing else to run):

```bash
git clone --branch v2.0.1 https://github.com/DailybotHQ/deepworkplan-vim.git ~/.config/nvim
nvim
```

Windows: clone into `%LOCALAPPDATA%\nvim`.

Uninstall: `bash ~/.config/nvim/uninstall.sh` (lists, asks; `--dir <path>` for
another destination).

## Contributor container

```bash
bash dev.sh up         # start it; builds the image the first time
bash dev.sh shell      # a shell as dev in /workspace (== ~/.config/nvim)
bash dev.sh down       # stop it
bash dev.sh build      # the image alone, with the cache
bash dev.sh rebuild    # without the cache, and a new container
bash tests/container/run.sh        # its test; needs Docker and network
bash tests/container/run.sh mesh   # the mesh commands alone; no Docker
```

Coding CLIs, the SSH port, the volume and the mesh rules:
[`docker/README.md`](../docker/README.md). VS Code / Cursor: copy
`.devcontainer_example/` → `.devcontainer/`.

## Mesh

```bash
bash dev.sh agents                        # list live Herdr machines/agents
bash dev.sh ask <#> "Prompt..."           # send with reply grant (# from that listing)
bash dev.sh ask <machine-id> <pane> "<prompt>"
```

## Validation (gates)

```bash
bash scripts/lint.sh                    # every Lua file and shell script parses; or the paths given
bash tests/smoke/run.sh                 # the smoke suite; or the names given: boot keys
bash tests/perf/startup.sh              # the startup budgets; --runs N, --json
bash scripts/boot-check.sh              # this checkout boots and saves a file; or the folder given
bash scripts/check-docs.sh              # links, placeholders, nothing of v1 as current
bash scripts/check-public-hygiene.sh    # no personal path, private name, secret shape
bash scripts/check-provenance.sh        # no line of the old import; needs the full history
bash scripts/check-workflows.sh         # the workflows; needs ruby
bash tests/docs/run.sh                  # the self-tests of the gates above
bash tests/hygiene/run.sh
bash tests/provenance/run.sh
bash tests/release/run.sh
```

What each one proves, which change needs which, and what to do when one cannot
run: [TESTING_GUIDE.md](TESTING_GUIDE.md).

## The editor from this checkout

```bash
ln -s "$PWD" ~/.config/dwpvim-dev       # once; next to your own configuration
NVIM_APPNAME=dwpvim-dev nvim
```

## Installer harness (host)

```bash
bash tests/installer/run.sh               # all scenarios
bash tests/installer/run.sh 'uninstall*'  # the ones whose name matches
bash tests/installer/container.sh         # in a real image; needs Docker and network
```

The first runs the real `install.sh` and `uninstall.sh` of the working tree in
synthetic homes: no network, no Docker, no Neovim, no Lua interpreter. Success
sentinel: `INSTALLER HARNESS: OK (40 scenarios)`. The second installs in Debian
as a non-root user and starts the real editor; sentinel `CONTAINER INSTALL:
OK`. Scope and bounds: [`tests/installer/README.md`](../tests/installer/README.md).

## DWP harness (plan work)

```text
/dwp-create "<goal>"   /dwp-execute   /dwp-resume   /dwp-status   /dwp-verify   /dwp-upgrade
```

(`#deepworkplan-create …` or plain text on hosts without slash commands; the
flows live in `.agents/skills/deepworkplan/`, discovery is local.)

## Release

Automatic: a push to `main` runs `.github/workflows/auto-release.yml`, which
publishes only when the tree names a version without a tag. The steps of a
release pull request: [CONTRIBUTING.md](../CONTRIBUTING.md#releases). From the
Actions tab the same workflow only reports, unless `publish` is ticked.

```bash
bash scripts/release-plan.sh                       # would this commit be a release, and which?
bash scripts/release-notes.sh v2.0.1               # the notes of a release
bash scripts/release-assets.sh v2.0.1 tmp/assets   # its assets and SHA256SUMS, from its tag
```

Verify a downloaded release: `sha256sum -c SHA256SUMS` (macOS:
`shasum -a 256 -c SHA256SUMS`) in the directory holding the assets.
