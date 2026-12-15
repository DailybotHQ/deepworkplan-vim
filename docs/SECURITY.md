# Security — deepworkplan-vim

This repository ships code that runs on end-user machines **with sudo** (the
installer) and builds containers that touch the developer's SSH setup. Every
change is reviewed against the surfaces below; the AI Diff Reviewer extension
at [`.review/extension.md`](../.review/extension.md) encodes the same rules as
review severities.

## Secrets

- **The committed `docker/local/.env.example` carries placeholders only.** The
  real `.env` is gitignored and created **0600** from it by
  `ensure_env_from_examples` in `dev.sh` — never loosen that umask.
- No API keys, tokens, or private hostnames in any tracked file, ever
  (explicit `AGENTS.md` rule).
- Coding-CLI auth inside the container lives in the volume `~/.persist`, set up
  by `entrypoint.sh`; it never enters the image or the repo.

## Public hygiene

This repository is public. `scripts/check-public-hygiene.sh` (run in CI on
every pull request and push to `main`) fails on personal absolute paths,
private organization, repository and internal tool names, `@dailybot.com`
addresses other than the public aliases (`security@`, `support@`, `ops@`,
`conduct@`), and secret-shaped strings — whose values it never prints.
Deliberate exceptions go in `.public-hygiene-allow` with a reason; a
secret-shaped test fixture must be obviously fake (`fake`, `test`,
`planted` or `example` on the line). History is never rewritten to remove
a non-secret name; a real secret is rotated first, then removed.

## SSH surface

- Host `~/.ssh` is mounted into the dev container **read-only** at
  `/home/dev/.ssh_host` (`docker/local/docker-compose.yaml`).
- Herdr SSH publishes on **loopback only**:
  `127.0.0.1:${HERDR_SSH_HOST_PORT:-22035}:2222`. The server runs as `dev`, takes
  public keys only (the `*.pub` of the mounted folder) and forwards no agent.
- **Never** bake SSH host **private** keys into the image (hard rule): the
  Dockerfile drops the ones of the package in the same layer, and the
  entrypoint makes one in the volume. `tests/container/run.sh` checks both.
- The container runs without root, without capabilities and with
  `no-new-privileges`.
- Trust host keys (ED25519) before `herdr agent list`. Of the host's SSH
  configuration only the optional `config.d/herdr-peers` is read.

## Installer safety

- `install.sh` uses sudo **only** for package installation
  (apt/dnf/pacman; never with Homebrew); config writes happen as the user.
- The user's previous config is moved to `~/.config/previous-deepworkplan-vim`,
  never deleted; reruns are idempotent.
- An existing config is only ever touched with real consent: `install.sh`
  asks on the terminal and stops without one. The answer comes from
  `/dev/tty`; an empty line or the end of the input is a no.
- Updates fetch the release from `DWP_VIM_SOURCE` or the DeepWorkPlan Vim
  repository — never from the checkout's own origin. A checkout that tracks
  another repository (an install from the older `mu-vim` fork) or has local
  edits to tracked files is never switched or reset: interactively the
  installer offers to move it to `~/.config/previous-deepworkplan-vim`
  (moved, not deleted) and install fresh; without a terminal it stops with
  instructions. Updates never follow origin: a mirror install sets
  `DWP_VIM_SOURCE` to its mirror. URLs are printed without anything that
  can carry a credential (user-info, query, fragment); asking about local
  changes uses `git --no-optional-locks` (no write before consent); a
  status that cannot be read stops the run; the backup path is re-checked
  right before the move. Accepted: keys typed ahead on the terminal can
  answer the prompt (the user's own keyboard).
- "Is this ours" is decided by the contents of the checkout (the boot chain
  next to `install.sh`; for version 1 its pair `install.lua` + `lua/plugins.lua`;
  the remote URL as fallback), so clones from mirrors or
  renamed forks update in place instead of being treated as foreign configs.
- `dwpvim.json` is tracked and is also the settings file of the user. An
  update moves an edited one into the `.git` directory of the checkout for
  the length of the checkout and puts it back, through an exit trap when the
  run fails; a leftover of an interrupted run is never overwritten.
- `uninstall.sh` removes one directory, only when it holds a DeepWorkPlan Vim
  (version 2 by its files, version 1 or a partial checkout by its origin),
  never `/` or the home directory, and never without a yes typed on the
  terminal: piped answers do not count and there is no flag that skips the
  question. A link is removed as a link. It counts changed files and
  unpublished commits first, and names what it leaves in place.
- Any destructive path operation (`rm`, `rm -rf`, symlink replacement in
  `entrypoint.sh`) must be guarded by existence checks — a wrong path here is
  user-data loss, review-severity `critical`.

## The editor and its supply chain

- The configuration has no plugins and no plugin manager: what runs is this
  repository at the release tag, and the runtime of Neovim. At boot the
  package path is the one of Neovim alone, so plugins that another setup or
  version 1 left under the data directory do not start
  (`tests/smoke/boot.lua`).
- The editor installs no language server and downloads nothing. `--lsp` and
  `--tools` ask the package manager of the system, under its own trust.
- A project file (`.dwpvim.json`) comes with a cloned repository: it cannot
  name a program to run. `terminal.shell` counts in the editor file only.

## Opening a repository you do not trust

What the editor does not run when it opens one, each proven by
`tests/smoke/safety.lua`:

- A file name, a branch or a search pattern is never a command: no shell is
  used, and a name that starts with `+` is a name.
- Looking at a repository does not run the programs its git settings name: the
  file system monitor, external diff and text conversion drivers, and the
  signature check are off when the editor reads a repository, and a missing
  object is not fetched (`GIT_NO_LAZY_FETCH`, git 2.45 or newer). In a partial
  clone the editor therefore says so instead of showing what is not there yet. A bare repository
  hidden in a folder of a clone is ignored
  (`safe.bareRepository=explicit`, git 2.38 or newer).
- The settings file of a project cannot name a program, and a device or a pipe
  in its place is skipped.

What can still run, so open such a repository in a container, or not at all:

- **Language servers.** The ones you installed start for their files. Some run
  code of the project: rust-analyzer runs build scripts and procedural macros,
  and the TypeScript server can load the `typescript` of the project.
  `"lsp": { "servers": [] }` in your `dwpvim.json` turns them off.
- **Filter drivers** (`filter.<name>.clean`) in the `.git/config` of an unpacked
  archive. A clone does not bring one, and git needs them for Git LFS.
- **Hooks** and everything else its git settings name, when you commit, pull or
  push: those run as in a terminal.

## Mesh trust

- The `[herdr-mesh]` stamp in a message body is an **authorization grant**:
  the receiver may reply now, must reply itself, must not ask a person. A
  body already carrying the stamp is a reply — never answer it again.
- Remote installer pipes are forbidden (Herdr install on the host: show the
  command, get consent, never pipe a downloaded script into a shell).

## Installer distribution

- Options and versions are validated before anything runs: versions match a
  strict semver form (`X.Y.Z`, `vX.Y.Z`, `latest`, `>=X.Y.Z`), refs a plain
  name, `--nvim` `X.Y.Z` — nothing can reach git or a URL as an option; a
  version and a ref that disagree are an error.
- `--nvim` installs only a tarball whose sha256 equals the one Neovim
  publishes (the GitHub release asset digest, else the asset's
  `.sha256sum`); a mismatch or no published checksum installs nothing. The
  optional `GITHUB_TOKEN` is sent only to `api.github.com`, through curl's
  config on stdin (never argv), never printed, must look like a token
  (`[A-Za-z0-9_.-]`), and is removed from the environment before package
  managers and Neovim run. The mirror overrides
  `DWP_VIM_NVIM_DOWNLOAD_BASE` / `DWP_VIM_NVIM_API_BASE` (https:// or
  file://) are **fully trusted** — the checksum then comes from the mirror
  too, so it guards against corruption, not a hostile mirror; the run
  prints a note when one is set.
- The destination is never `/` or `$HOME`, never an option-like value, and
  always absolute; an unpack failure leaves nothing installed; an existing
  non-link `~/.local/bin/nvim` is moved aside.
- `--yes` / `DWP_VIM_YES` is the only way an unattended run moves a foreign
  or blocked config aside (to the backup path, never deleted); without it
  such a run stops and touches nothing.

- Every shipped text teaches download → verify → run: `install.sh` is
  fetched to a file, checked against `install.sh.sha256` (published next to
  it on the website and on each GitHub release, with `SHA256SUMS`), then
  run with `bash install.sh`. No file in this repository spells a download
  run by a shell; the `pipe-to-shell` rule of
  `scripts/check-public-hygiene.sh` catches the common forms in CI (piped
  into a shell — path-qualified, via sudo/env, after intermediate pipes —,
  process and command substitution, PowerShell `iex`).
- Piping the URL into bash still works (some users will), and stays safe:
  the script is one `main` function called on its last line, so bash
  parses all of it before running anything (a truncated download never runs
  partially); the headless Neovim and the optional packages read
  `/dev/null`, never the pipe carrying the script; without a terminal an
  existing config is never touched (harness: `piped_fresh`,
  `foreign_no_terminal`).
- `install.sh` installs the release tag baked into it (`RELEASE_REF`),
  never a moving branch unless `DWP_VIM_REF=main` asks for it. The tag is
  fetched into a private ref (`refs/dwp-vim/release`), so a user's own tag
  of the same name is never rewritten. Release tags `v*` are immutable on
  GitHub (a repository ruleset blocks updating or deleting them), and
  `install.sh.sha256` / `SHA256SUMS` on the release give a second origin to
  verify the website's copy against. `DWP_VIM_REF` / `DWP_VIM_SOURCE`
  values starting with `-` are refused (they would reach git as options).
- `install.sh` installs 2.0.0 or newer. An older release is refused by name
  before anything is touched: it needs the installer published with it.

## Release workflow

- `auto-release.yml` passes every computed value to the shell through `env`,
  never as `${{ }}` inside `run:`; the pre-release suffix is restricted to
  letters, digits and dots. Only the release job has `contents: write`, and
  only `main` publishes.
- Accepted: the checkout keeps the job's token in `.git/config` for the tag
  push, so the repository's own release scripts run with it; they come from
  the reviewed, merged tree.

## Supply chain (contributor image)

- Neovim, Herdr and Node.js are pinned by version in
  `docker/local/dwpvim/Dockerfile` and checked with `sha256sum -c` before they
  are installed; the base image is pinned by digest. Vendor install scripts are
  never piped to a shell. Two exceptions: Debian packages follow the pinned
  release, and the opt-in coding CLIs are npm packages pinned at the top level,
  whose dependencies resolve (and whose install scripts run) at build time. The
  bump procedure: [`docker/README.md`](../docker/README.md#pinned-tools).
- Contributor tooling carries no organization-specific paths: the only
  host SSH include is the neutral, optional `herdr-peers`.

## CI / release

- `.github/workflows/auto-release.yml` holds `permissions: contents: write`
  and interpolates commit messages into shell — treat changes there as
  release-blocking and keep inputs escaped.
- No review workflow is installed for now; if the AI Diff Reviewer's CI
  surface is added later, its provider secret lives in GitHub Actions
  secrets, never in the repo tree.

## What agents MUST NOT write into docs or code

Real credential values, real hostnames or mesh peer addresses, SSH key
material (public or private), and any `.env` content beyond placeholders.
