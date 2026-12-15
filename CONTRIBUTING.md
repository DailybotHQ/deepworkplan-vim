# Contributing to DeepWorkPlan Vim

Thanks for helping. This is one curated Neovim configuration (GPL-3.0,
derived from mu-vim — see [CREDITS.md](CREDITS.md)); changes are welcome
when they keep it fast, consent-first and usable by both people and coding
agents. AI agents start at [AGENTS.md](AGENTS.md), which links every guide.

By participating you agree to the [Code of Conduct](CODE_OF_CONDUCT.md).
Security problems go through [SECURITY.md](SECURITY.md), never a public issue.

## Development setup

Host tools for the gates (no container needed):

| Tool | Used by |
|---|---|
| `bash`, `git`, `grep`, coreutils | everything |
| Neovim 0.12+ (`nvim` on PATH) | smoke suite |
| Lua 5.4 (`lua5.4`, `luac5.4` on PATH) | Lua parse, installer harness |
| `script` (util-linux or BSD/macOS) | installer harness |
| Go 1.23 (optional) | mapping contracts — CI runs them for every PR |

Homebrew now ships Lua 5.5 only; build Lua 5.4 from the lua.org tarball
(verify its published sha256) and put it on PATH —
[docs/TESTING_GUIDE.md](docs/TESTING_GUIDE.md) explains why `luac5.5` is
not a substitute. Optional: the contributor container
(`bash dev.sh build && bash dev.sh up`, see
[docs/DEVELOPMENT_COMMANDS.md](docs/DEVELOPMENT_COMMANDS.md)).

To try your branch as your editor, clone it to `~/.config/nvim` (back up
your own config first) or use `NVIM_APPNAME`:

```bash
git clone <your-fork> ~/.config/dwpvim-dev && NVIM_APPNAME=dwpvim-dev nvim
```

## Pull requests only

Nothing reaches `main` except through a pull request, for people and for
agents alike. No direct pushes, no force-pushes, no history rewrites.

1. Branch from `main` (`feat/…`, `fix/…`, `chore/…`, `docs/…`); one concern per
   branch.
2. Run the [gate](#the-gate) locally. The smoke suite and the boot check must
   pass; keymap changes update `tests/contract.go` in the same change.
3. Open a pull request with a **Conventional Commit title** (`feat: …`,
   `fix: …`): the release flow reads commit prefixes, so a squash merge turns the
   title into the release note. Fill in the template, with the gate results.
4. CI runs on the pull request. **`CI gate` is the one required check** — it
   passes only when hygiene, lint, the smoke suite, the installer harness, the
   mapping contracts and the container install (with the boot check) all passed.
   Fix failures on the branch; never merge around a red gate.
5. The owner ([CODEOWNERS](.github/CODEOWNERS)) reviews and merges. Before
   asking, review your own diff; the local AI Diff Reviewer
   (`.agents/skills/ai-diff-reviewer/`) is available for that.

The rules are enforced by a GitHub ruleset the owner applies once:
[docs/BRANCH_PROTECTION.md](docs/BRANCH_PROTECTION.md).

## The gate

Run the full host gate before opening a pull request — CI runs the same
commands (plus the Go mapping contracts) and branch protection requires them:

```bash
bash scripts/check-public-hygiene.sh && bash tests/hygiene/run.sh
find lua utilities pckr -name '*.lua' -print0 | xargs -0 luac5.4 -p
for f in dev.sh install.sh docker/local/dwpvim/entrypoint.sh scripts/*.sh; do bash -n "$f"; done
bash tests/smoke/run.sh
bash tests/installer/run.sh
bash tests/installer/container.sh   # needs Docker + network; CI runs it too
(cd tests && go test -count=1 -parallel 8 .)   # if you have Go; otherwise CI runs it
```

Scoped variants and the source-to-test mapping (which change needs which
test in the same commit) are in [docs/TESTING_GUIDE.md](docs/TESTING_GUIDE.md).
A keymap change updates `tests/contract.go`; a `lua/dwp` change keeps its
smoke green; an `install.sh` change updates `install.script.sha256` in
`addon/surface.json`.

## Public hygiene

This repository is public. Never commit secrets, personal absolute paths,
private repository or internal tool names, non-public email addresses,
customer data or internal hostnames. `scripts/check-public-hygiene.sh`
enforces the rules; a deliberate exception goes in `.public-hygiene-allow`
with a reason (secret-shaped test fixtures must be obviously fake).

## Commits

[Conventional Commits](https://www.conventionalcommits.org/):
`<type>(<optional scope>): <description>`, in English, imperative mood.
Types: `feat`, `fix`, `perf`, `docs`, `style`, `refactor`, `test`, `ci`,
`chore`. The type drives the release bump (SemVer): `feat` → minor,
`fix`/`perf` and every other type → patch,
a `BREAKING CHANGE` footer or `type!:` → major.

A DCO sign-off is **not** required.

## Pull requests

1. Branch from `main` (`feat/…`, `fix/…`, `docs/…`).
2. Keep one concern per PR; run the gate; fill in the PR template
   (summary, linked issue, test evidence, the no-secrets checklist).
3. CI must be green and one maintainer review is required; head branches
   are deleted on merge.
4. Never rewrite published history (`main`, tags).

## Plugin lock

Every plugin in `lua/plugin_specs.lua` (dependencies included) and pckr
itself is pinned to a commit in `pckr/lockfile.lua`; installs and updates
check those commits out, and `install.sh --strict` refuses any other.
Plugins move only through the refresh script:

```bash
bash scripts/update-plugin-lock.sh            # update + test; review the lock diff
bash scripts/update-plugin-lock.sh --commit   # same, then commit the lock alone
```

It syncs every plugin to its branch tip in a throwaway `HOME` (your
`~/.config/nvim` and `~/.local/share/nvim` are never touched), writes the
lock, reinstalls from it and requires every commit to match, then runs the
smoke suite and the installer harness. It needs `nvim`, `git`, `lua5.4` and
network. **It runs unreviewed upstream code** (each branch tip and its
build hooks) with only `PATH`, `LANG`, `TERM` and `TMPDIR` from your
environment — run it in the contributor container (`bash dev.sh shell`)
or another disposable machine, not next to your credentials. Read the
moved plugins' upstream changes before you open the PR: the lock is the
line between upstream and every install. Do not use `:Pckr lock` instead —
it drops pckr's own pin.

Adding or removing a plugin: edit `lua/plugin_specs.lua`, then run the
script — `tests/smoke/plugin_lock.lua` fails while a plugin has no lock
entry or the lock names one that is gone. A lock change reaches users in
the next release (below).

## Releases

A merge to `main` publishes a release only when the tree describes a new
one: while `addon/surface.json` names an already-released version (docs, CI,
dependency merges), the release run ends with a notice and publishes
nothing. `[skip release]` in the merge commit body also skips it. A release PR:

1. Renames `## [Unreleased]` in [CHANGELOG.md](CHANGELOG.md) to
   `## [vX.Y.Z] - YYYY-MM-DD` (the version the commit types compute) and
   adds a fresh `## [Unreleased]`.
2. Sets `version` and every tag in `install` of `addon/surface.json` to
   `vX.Y.Z`; sets `RELEASE_REF` and the release named in the header of
   `install.sh` to `vX.Y.Z` (then `install.script.sha256` to the new
   `sha256(install.sh)`); and moves the README's and AGENTS' tag pins. The
   smoke suite fails until all of them agree.
3. Merges without `[skip release]`.

`scripts/release-plan.sh` refuses a release whose surface version differs from
the one the commit types compute, or whose CHANGELOG section is missing. A
major version needs a `!` after the type or a `BREAKING CHANGE:` footer in a
commit that reaches `main`: with a squash merge that is the title or the body of
the pull request. The workflow then creates an annotated tag, publishes the
CHANGELOG section as the notes and attaches the source archive, `install.sh`,
`install.sh.sha256`, `surface.json` and `SHA256SUMS`. Only `main` publishes;
re-running a run whose publish step failed finishes the same release. From the
Actions tab it only reports, unless `publish` is ticked.

## License

By contributing you agree that your contributions are licensed under
[GPL-3.0](LICENSE), the license of this project.
